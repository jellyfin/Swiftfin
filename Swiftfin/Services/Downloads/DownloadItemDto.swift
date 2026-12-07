//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

struct DownloadItemDto: Codable, Poster {

    let id: String
    let item: BaseItemDto
    let directory: String
    var parentIDs: Set<String>
    var mediaSize: Int64?

    var directoryURL: URL {
        URL.applicationSupportDirectory.appending(path: directory, directoryHint: .isDirectory)
    }

    var displayTitle: String {
        item.displayTitle
    }

    var preferredPosterDisplayType: PosterDisplayType {
        item.preferredPosterDisplayType
    }

    var subtitle: String? {
        item.subtitle
    }

    var systemImage: String {
        item.systemImage
    }

    var mediaFile: URL {
        let extensionValue = item.mediaSources?.first?.container ?? item.container
        let supportedCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard let extensionValue, !extensionValue.isEmpty, extensionValue.unicodeScalars.allSatisfy(supportedCharacters.contains) else {
            return file(named: "media")
        }

        return file(named: "media").appendingPathExtension(extensionValue)
    }

    var mediaURL: URL? {
        mediaSize.map { _ in mediaFile }
    }

    func artworkURL(for type: ImageType) -> URL? {
        let url = file(named: type.rawValue)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func imageSources(for displayType: PosterDisplayType, environment: Empty) -> [ImageSource] {
        let types: [ImageType] = displayType == .landscape ? [.backdrop, .primary] : [.primary, .backdrop]
        return types.compactMap { type in
            artworkURL(for: type).map { ImageSource(url: $0) }
        }
    }

    func file(named name: String) -> URL {
        directoryURL.appending(component: name, directoryHint: .notDirectory)
    }
}

extension DownloadItemDto {

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.directory == rhs.directory
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(directory)
    }
}
