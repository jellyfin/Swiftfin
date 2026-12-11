//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import CoreStore
import Defaults
import Foundation
import JellyfinAPI
import Logging

@MainActor
final class DownloadManager: ObservableObject {

    struct Entry: Codable, Identifiable {

        enum State: String, Codable {

            case queued
            case downloading
            case paused
            case failed
            case completed
        }

        let id: String
        let directoryName: UUID
        let createdAt: Date
        var state: State = .queued
        var items: [DownloadItemDto] = []
        var mediaIDs: [String] = []

        var completedCount: Int {
            items.count(where: { $0.mediaSize != nil })
        }

        var directory: URL {
            URL.applicationSupportDirectory
                .appending(path: relativeDirectory, directoryHint: .isDirectory)
        }

        var relativeDirectory: String {
            "Downloads/\(directoryName.uuidString)"
        }

        var completedBytes: Int64 {
            items.compactMap(\.mediaSize).reduce(0, +)
        }
    }

    private static let field = "localDownloads"
    private static let logger = Logger.swiftfin()

    @Published
    private(set) var entries: [Entry] = []
    @Published
    private(set) var progress: DownloadTask.Progress?

    private weak var userSession: UserSession?
    private var worker: Task<Void, Never>?
    private var activeID: String?
    private var transfer: DownloadTask?
    private var resumeData: [String: (itemID: String, serverURL: URL, data: Data)] = [:]
    private var activeMediaID: String?
    private var storageError: Error?

    private let transferSession = URLSession(configuration: .ephemeral)

    private var ownerID: String? {
        userSession.map { "\($0.server.id)/\($0.user.id)" }
    }

    var downloadedItems: [DownloadItemDto] {
        var items: [DownloadItemDto] = []
        var indexByID: [String: Int] = [:]
        for item in entries.filter({ $0.state == .completed }).flatMap(\.items) {
            if let index = indexByID[item.id] {
                items[index].parentIDs.formUnion(item.parentIDs)
            } else {
                indexByID[item.id] = items.count
                items.append(item)
            }
        }

        return items
    }

    func entry(for itemID: String) -> Entry? {
        entries.first { $0.id == itemID }
    }

    func isAvailable(for item: BaseItemDto) -> Bool {
        guard let itemID = item.id, let userSession else { return false }

        if entry(for: itemID) != nil {
            return true
            }

        return userSession.userData.policy?.enableContentDownloading == true
            && (item.isDownloadContainer || (item.isDownloadVideo && item.canDownload == true))
    }

    func enqueue(_ item: BaseItemDto) throws {
        guard Defaults[.Experimental.downloads],
              let itemID = item.id,
              isAvailable(for: item),
              entry(for: itemID) == nil
        else { return }

        try save(Entry(id: itemID, directoryName: UUID(), createdAt: .now))
        startNext()
    }

    func pause(_ itemID: String) throws {
        guard let entry = entry(for: itemID), entry.state == .queued || entry.state == .downloading else { return }

        try setState(.paused, for: entry)
        guard activeID == itemID else { return }

        worker?.cancel()
        if let mediaID = activeMediaID, let serverURL = userSession?.client.configuration.url {
            transfer?.cancel { [weak self] data in
                guard let self,
                      self.userSession != nil,
                      let data,
                      let currentEntry = self.entry(for: itemID),
                      currentEntry.directoryName == entry.directoryName,
                      currentEntry.state == .paused
                else { return }

                self.resumeData[itemID] = (mediaID, serverURL, data)
            }
        }
    }

    func resume(_ itemID: String) throws {
        guard let entry = entry(for: itemID), entry.state == .paused || entry.state == .failed else { return }

        try setState(.queued, for: entry)
        startNext()
    }

    func delete(_ itemID: String) throws {
        guard let ownerID, let entry = entry(for: itemID), entry.state != .downloading else { return }

        let fileManager = FileManager.default
        let directory = entry.directory
        let trash = directory.deletingLastPathComponent()
            .appending(component: ".\(entry.directoryName.uuidString)", directoryHint: .isDirectory)
        let hasFiles = fileManager.fileExists(atPath: directory.path)
        if hasFiles {
            try fileManager.moveItem(at: directory, to: trash)
        }

        do {
            try AnyStoredData.delete(ownerID: ownerID, field: Self.field, key: itemID)
        } catch {
            if hasFiles {
                try fileManager.moveItem(at: trash, to: directory)
                }
            throw error
        }

        entries.removeAll { $0.id == itemID }
        resumeData[itemID] = nil
        if hasFiles {
            try fileManager.removeItem(at: trash)
        }
    }

    private func startNext() {
        guard worker == nil,
              let userSession,
              Defaults[.Experimental.downloads],
              let entry = entries.first(where: { $0.state == .queued || $0.state == .downloading })
        else { return }

        activeID = entry.id
        worker = Task { [weak self] in
            await self?.download(entry, userSession: userSession)
        }
    }

    private func download(_ entry: Entry, userSession: UserSession) async {
        var entry = entry
        defer {
            worker = nil
            activeID = nil
            progress = nil
            startNext()
        }

        do {
            try Task.checkCancellation()
            entry.state = .downloading
            try save(entry)

            if entry.items.isEmpty {
                (entry.items, entry.mediaIDs) = try await loadItems(for: entry, userSession: userSession)
                try Task.checkCancellation()
                try save(entry)
            }

            var downloadsDirectory = entry.directory.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try downloadsDirectory.setResourceValues(values)

            for item in entry.items {
                try Task.checkCancellation()
                try await downloadArtwork(for: item, userSession: userSession)
            }

            for index in entry.items.indices {
                try Task.checkCancellation()
                let item = entry.items[index]
                guard entry.mediaIDs.contains(item.id), item.mediaSize == nil else { continue }

                entry.items[index].mediaSize = try await downloadMedia(for: item, entryID: entry.id, userSession: userSession)
                try save(entry)
            }

            try setState(.completed, for: entry)
        } catch {
            guard !Task.isCancelled else { return }

            report(error, itemID: entry.id)
            entry.state = .failed
            do {
                try save(entry)
            } catch {
                report(error, itemID: entry.id)
                // Keep the queue moving if the store itself is unavailable.
                if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                    entries[index] = entry
                }
            }
        }
    }

    private func downloadMedia(for item: DownloadItemDto, entryID: String, userSession: UserSession) async throws -> Int64 {
        let destination = item.mediaFile
        if let size = try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 {
            return Int64(size)
        }

        let client = userSession.client
        guard let url = client.url(with: Paths.getDownload(itemID: item.id)) else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        if let accessToken = client.accessToken {
            request.setValue("MediaBrowser Token=\"\(accessToken)\"", forHTTPHeaderField: "Authorization")
        }

        let stagingURL = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .notDirectory)
        let transfer = DownloadTask()
        self.transfer = transfer
        activeMediaID = item.id
        defer {
            try? FileManager.default.removeItem(at: stagingURL)
            self.transfer = nil
            activeMediaID = nil
            progress = nil
        }

        let size: Int64
        if let partial = resumeData.removeValue(forKey: entryID), partial.itemID == item.id, partial.serverURL == client.configuration.url {
            do {
                size = try await transferFile(transfer, request: request, resumeData: partial.data, to: stagingURL)
            } catch {
                try Task.checkCancellation()
                size = try await transferFile(transfer, request: request, to: stagingURL)
            }
        } else {
            size = try await transferFile(transfer, request: request, to: stagingURL)
        }

        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: stagingURL)
        } else {
            try FileManager.default.moveItem(at: stagingURL, to: destination)
        }
        return size
    }

    private func transferFile(
        _ transfer: DownloadTask,
        request: URLRequest,
        resumeData: Data? = nil,
        to destination: URL
    ) async throws -> Int64 {
        try await transfer.download(using: transferSession, request: request, resumeData: resumeData, to: destination) { [
            weak self,
            weak transfer
        ] update in
            guard let self, let transfer, self.transfer === transfer else { return }

            self.progress = update
        }
    }

    private func setState(_ state: Entry.State, for entry: Entry) throws {
        var entry = entry
        entry.state = state
        try save(entry)
    }

    private func save(_ entry: Entry) throws {
        if let storageError {
            throw storageError
            }
        guard let ownerID else { throw CancellationError() }

        try AnyStoredData.store(value: entry, ownerID: ownerID, field: Self.field, key: entry.id)

        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }

    private func report(_ error: Error, itemID: String) {
        Self.logger.error("Local download failed", metadata: ["itemID": .string(itemID), "error": .string(error.localizedDescription)])
        userSession?.itemActionErrors.send(error)
    }
}

extension DownloadManager: UserSessionService {

    func willStart(userSession: UserSession) async {
        self.userSession = userSession
        guard let ownerID else { return }

        do {
            let records = try SwiftfinStore.dataStack.fetchAll(AnyStoredData.fetchClause(ownerID: ownerID, field: Self.field))
            entries = try records.compactMap(\.data)
                .map { try JSONDecoder().decode(Entry.self, from: $0) }
                .sorted(using: \.createdAt)
        } catch {
            storageError = error
        }
    }

    func didStart(userSession: UserSession) {
        startNext()
    }

    func willStop(userSession: UserSession) {
        self.userSession = nil
        worker?.cancel()
        transfer?.cancel()
        resumeData.removeAll()
    }

    func updateAvailability() {
        startNext()
    }
}
