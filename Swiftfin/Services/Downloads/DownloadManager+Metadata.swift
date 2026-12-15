//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CryptoKit
import Foundation
import JellyfinAPI

@MainActor
extension DownloadManager {

    func loadItems(
        for entry: Entry,
        userSession: UserSession
    ) async throws -> (items: [DownloadItemDto], mediaIDs: [String]) {
        struct Request {

            let id: String
            let parentID: String?
            let includesMedia: Bool
        }

        var pending = [Request(id: entry.id, parentID: nil, includesMedia: true)]
        var indexByID: [String: Int] = [:]
        var items: [DownloadItemDto] = []
        var mediaIDs: [String] = []
        var visited = Set<String>()
        var index = 0

        while index < pending.count {
            try Task.checkCancellation()
            let request = pending[index]
            index += 1

            let itemIndex: Int
            if let existingIndex = indexByID[request.id] {
                itemIndex = existingIndex
            } else {
                let response = try await userSession.client.send(Paths.getItem(itemID: request.id, userID: userSession.user.id))
                let item = response.value
                guard item.id == request.id, !item.isMissing else { continue }

                itemIndex = items.count
                indexByID[request.id] = itemIndex
                items.append(
                    DownloadItemDto(
                        id: request.id,
                        item: item,
                        directory: entry.directory.appending(path: item.downloadDirectory(id: request.id), directoryHint: .isDirectory),
                        parentIDs: Set(item.downloadParentID.map { [$0] } ?? [])
                    )
                )

                if let parentID = item.downloadParentID {
                    pending.append(Request(id: parentID, parentID: nil, includesMedia: false))
                }
            }

            if let parentID = request.parentID, parentID != request.id {
                items[itemIndex].parentIDs.insert(parentID)
            }

            guard request.includesMedia, visited.insert(request.id).inserted else { continue }

            let item = items[itemIndex].item
            if item.isDownloadContainer {
                let children = try await childIDs(for: item, itemID: request.id, userSession: userSession)
                pending.append(contentsOf: children.map { Request(id: $0, parentID: request.id, includesMedia: true) })
            } else if item.isDownloadVideo, item.canDownload == true {
                mediaIDs.append(request.id)
            }
        }

        guard mediaIDs.isNotEmpty else { throw ErrorMessage(L10n.noItems) }

        // A collection can contain items that cannot download. Keep only
        // the downloaded videos and the ancestors needed to browse them.
        var retainedIDs = Set(mediaIDs)
        var ancestors = mediaIDs
        while let id = ancestors.popLast(), let index = indexByID[id] {
            ancestors.append(contentsOf: items[index].parentIDs.filter { retainedIDs.insert($0).inserted })
        }

        return (items.filter { retainedIDs.contains($0.id) }, mediaIDs)
    }

    private func childIDs(for item: BaseItemDto, itemID: String, userSession: UserSession) async throws -> [String] {
        let userID = userSession.user.id
        if item.type == .series {
            let parameters = Paths.GetSeasonsParameters(userID: userID, isMissing: false)
            let response = try await userSession.client.send(Paths.getSeasons(seriesID: itemID, parameters: parameters))
            return response.value.items?.compactMap(\.id) ?? []
        }

        let pageSize = 100
        return try await childIDs { offset in
            if item.type == .season, let seriesID = item.seriesID {
                let parameters = Paths.GetEpisodesParameters(
                    userID: userID,
                    seasonID: itemID,
                    isMissing: false,
                    startIndex: offset,
                    limit: pageSize
                )
                return try await userSession.client.send(Paths.getEpisodes(seriesID: seriesID, parameters: parameters)).value
            }

            var parameters = Paths.GetItemsParameters()
            parameters.userID = userID
            parameters.parentID = itemID
            parameters.isRecursive = false
            parameters.isMissing = false
            parameters.limit = pageSize
            parameters.startIndex = offset
            parameters.sortBy = [.name]
            return try await userSession.client.send(Paths.getItems(parameters: parameters)).value
        }
    }

    private func childIDs(
        _ fetch: (Int) async throws -> BaseItemDtoQueryResult
    ) async throws -> [String] {
        var offset = 0
        var result: [String] = []
        while true {
            try Task.checkCancellation()
            let response = try await fetch(offset)
            let page = response.items ?? []
            result.append(
                contentsOf: page
                    .filter { $0.isDownloadContainer || $0.isDownloadVideo }
                    .compactMap(\.id)
            )
            offset += page.count

            if page.isEmpty || offset >= (response.totalRecordCount ?? offset) {
                return result
            }
        }
    }

    func downloadArtwork(for item: DownloadItemDto, userSession: UserSession) async throws {
        try FileManager.default.createDirectory(at: item.directory, withIntermediateDirectories: true)

        let artwork: [(ImageType, String?)] = [
            (.primary, item.item.imageTags?[ImageType.primary.rawValue]),
            (.backdrop, item.item.backdropImageTags?.first),
            (.logo, item.item.imageTags?[ImageType.logo.rawValue]),
        ]

        for (type, tag) in artwork {
            try Task.checkCancellation()
            guard let tag, item.artworkURL(for: type) == nil else { continue }

            let request = Paths.getItemImage(
                itemID: item.id,
                imageType: type.rawValue,
                parameters: .init(tag: tag, format: type == .logo ? .png : nil)
            )
            let data = try await userSession.client.data(for: request).value
            try Task.checkCancellation()
            try data.write(to: item.file(named: type.rawValue), options: .atomic)
        }
    }
}

extension BaseItemDto {

    var isDownloadContainer: Bool {
        type == .series || type == .season || type == .boxSet
    }

    var isDownloadVideo: Bool {
        switch type {
        case .movie, .episode, .musicVideo, .video, .trailer:
            !isMissing
        default:
            false
        }
    }

    fileprivate var downloadParentID: String? {
        switch type {
        case .episode:
            seasonID ?? seriesID
        case .season:
            seriesID
        default:
            nil
        }
    }

    fileprivate func downloadDirectory(id: String) -> String {
        func directoryName(for id: String) -> String {
            SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        }

        var components: [String] = []
        if type == .episode || type == .season, let seriesID {
            components += [BaseItemKind.series.rawValue, directoryName(for: seriesID)]
        }
        if type == .episode, let seasonID {
            components += [BaseItemKind.season.rawValue, directoryName(for: seasonID)]
        }
        components += [type?.rawValue ?? "Item", directoryName(for: id)]
        return components.joined(separator: "/")
    }
}
