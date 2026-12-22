//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

extension String {

    /// Produces a safe, readable single path component compatible with iOS Files.app and APFS.
    func sanitizedForFilename(fallback: String = "Item", maxLength: Int = 80) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|\n\r\t")
        let replaced = unicodeScalars.map { forbidden.contains($0) ? " " : String($0) }.joined()
        let collapsed = replaced
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        guard !collapsed.isEmpty else {
            return fallback
        }

        if collapsed.count <= maxLength {
            return collapsed
        }

        return String(collapsed.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }
}

struct DownloadDiskUsage: Equatable, Sendable {

    let downloadedBytes: Int64
    let availableDiskBytes: Int64
    let totalDiskBytes: Int64

    var otherUsedBytes: Int64 {
        max(0, totalDiskBytes - availableDiskBytes - downloadedBytes)
    }

    var downloadedFraction: Double {
        guard totalDiskBytes > 0 else { return 0 }

        return min(max(Double(downloadedBytes) / Double(totalDiskBytes), 0), 1)
    }

    var otherUsedFraction: Double {
        guard totalDiskBytes > 0 else { return 0 }

        return min(max(Double(otherUsedBytes) / Double(totalDiskBytes), 0), 1)
    }
}

/// Manages human-readable relative file paths under Documents/Downloads/
/// so downloads survive iOS container UUID rotations and stay browsable in Files.app.
struct DownloadFileLayout: Sendable {

    static let rootFolderName = "Downloads"

    let baseDirectory: URL

    init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            self.baseDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
        }
    }

    var downloadsRootURL: URL {
        baseDirectory.appendingPathComponent(Self.rootFolderName, isDirectory: true)
    }

    func userRootRelativePath(userID: String) -> String {
        let safeUser = userID.sanitizedForFilename(fallback: "default", maxLength: 40)
        return "\(Self.rootFolderName)/\(safeUser)"
    }

    func relativeDirectoryPath(for item: BaseItemDto, userID: String) -> String {
        let userRoot = userRootRelativePath(userID: userID)
        let shortID = String((item.id ?? UUID().uuidString).prefix(8))
        let itemTitle = (item.name ?? shortID).sanitizedForFilename(fallback: shortID)

        switch item.type {
        case .movie:
            let yearSuffix = item.productionYear.map { " (\($0))" } ?? ""
            return "\(userRoot)/Movies/\(itemTitle)\(yearSuffix) [\(shortID)]"

        case .series:
            return "\(userRoot)/Series/\(itemTitle) [\(shortID)]"

        case .season:
            let seriesName = (item.seriesName ?? "Series").sanitizedForFilename(fallback: "Series")
            let seasonLabel: String = if let index = item.indexNumber {
                String(format: "Season %02d", index)
            } else {
                itemTitle
            }
            return "\(userRoot)/Series/\(seriesName)/\(seasonLabel) [\(shortID)]"

        case .episode:
            let seriesName = (item.seriesName ?? "Series").sanitizedForFilename(fallback: "Series")
            let seasonNum = item.parentIndexNumber ?? 0
            let episodeNum = item.indexNumber ?? 0
            let seasonLabel = String(format: "Season %02d", seasonNum)
            let code = String(format: "S%02dE%02d", seasonNum, episodeNum)
            return "\(userRoot)/Series/\(seriesName)/\(seasonLabel)/\(code) - \(itemTitle) [\(shortID)]"

        case .boxSet:
            return "\(userRoot)/Collections/\(itemTitle) [\(shortID)]"

        case .playlist:
            return "\(userRoot)/Playlists/\(itemTitle) [\(shortID)]"

        default:
            return "\(userRoot)/Other/\(itemTitle) [\(shortID)]"
        }
    }

    func relativeMediaFilePath(
        for item: BaseItemDto,
        directoryRelativePath: String,
        fileExtension: String
    ) -> String {
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let ext = cleanExt.isEmpty ? "mkv" : cleanExt
        let shortID = String((item.id ?? "media").prefix(8))
        let baseName: String = switch item.type {
        case .episode:
            String(
                format: "S%02dE%02d - %@",
                item.parentIndexNumber ?? 0,
                item.indexNumber ?? 0,
                (item.name ?? shortID).sanitizedForFilename(fallback: shortID)
            )

        default:
            (item.name ?? shortID).sanitizedForFilename(fallback: shortID)
        }

        return "\(directoryRelativePath)/\(baseName).\(ext)"
    }

    func relativeSubtitleFilePath(
        directoryRelativePath: String,
        streamIndex: Int,
        language: String?,
        fileExtension: String
    ) -> String {
        let lang = (language ?? "und").sanitizedForFilename(fallback: "und", maxLength: 16)
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let safeExt = ext.isEmpty ? "srt" : ext
        return "\(directoryRelativePath)/subtitles/\(streamIndex)_\(lang).\(safeExt)"
    }

    func relativeImageFilePath(
        directoryRelativePath: String,
        imageKey: String,
        fileExtension: String = "jpg"
    ) -> String {
        let safeKey = imageKey.sanitizedForFilename(fallback: "image", maxLength: 40)
        return "\(directoryRelativePath)/images/\(safeKey).\(fileExtension)"
    }

    func relativeResumeDataPath(directoryRelativePath: String) -> String {
        "\(directoryRelativePath)/resume.data"
    }

    func absoluteURL(forRelativePath relativePath: String) -> URL {
        baseDirectory.appendingPathComponent(relativePath)
    }

    /// Ensures the directory exists and excludes the root Downloads directory from iCloud backups.
    func ensureDirectory(relativePath: String) throws -> URL {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: downloadsRootURL.path) {
            try fileManager.createDirectory(at: downloadsRootURL, withIntermediateDirectories: true)
        }
        excludeFromBackup(downloadsRootURL)

        let directoryURL = absoluteURL(forRelativePath: relativePath)
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    func fileExistsAndNonEmpty(relativePath: String) -> Bool {
        let url = absoluteURL(forRelativePath: relativePath)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return false
        }

        return size.int64Value > 0
    }

    func fileSize(relativePath: String) -> Int64 {
        let url = absoluteURL(forRelativePath: relativePath)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return 0
        }

        return size.int64Value
    }

    func directorySize(relativePath: String) -> Int64 {
        let rootURL = absoluteURL(forRelativePath: relativePath)
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize
            else { continue }

            total += Int64(size)
        }
        return total
    }

    /// Removes an item directory and climbs upward deleting any now-empty parent directories up to Downloads/<user>.
    func removeDirectoryAndPruneEmptyParents(relativePath: String, userID: String) {
        let fileManager = FileManager.default
        let targetURL = absoluteURL(forRelativePath: relativePath)
        try? fileManager.removeItem(at: targetURL)

        let stopURL = absoluteURL(forRelativePath: userRootRelativePath(userID: userID)).standardizedFileURL
        var current = targetURL.deletingLastPathComponent().standardizedFileURL

        while current.path.hasPrefix(stopURL.path), current.path != stopURL.path {
            let contents = (try? fileManager.contentsOfDirectory(atPath: current.path)) ?? []
            guard contents.isEmpty else { break }

            try? fileManager.removeItem(at: current)
            current = current.deletingLastPathComponent().standardizedFileURL
        }
    }

    func volumeCapacity() -> (available: Int64, total: Int64) {
        let probeURL: URL = FileManager.default.fileExists(atPath: baseDirectory.path)
            ? baseDirectory
            : URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        var keys: Set<URLResourceKey> = [
            .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey,
        ]
        #if os(iOS)
        keys.insert(.volumeAvailableCapacityForImportantUsageKey)
        #endif
        let values = try? probeURL.resourceValues(forKeys: keys)
        #if os(iOS)
        let available = values?.volumeAvailableCapacityForImportantUsage
            ?? values?.volumeAvailableCapacity.map(Int64.init)
            ?? 0
        #else
        let available = values?.volumeAvailableCapacity.map(Int64.init) ?? 0
        #endif
        let total = values?.volumeTotalCapacity.map(Int64.init) ?? 0
        return (available, total)
    }

    func diskUsage(userID: String) -> DownloadDiskUsage {
        let downloadedBytes = directorySize(relativePath: userRootRelativePath(userID: userID))
        let capacity = volumeCapacity()

        return DownloadDiskUsage(
            downloadedBytes: downloadedBytes,
            availableDiskBytes: capacity.available,
            totalDiskBytes: capacity.total
        )
    }
}
