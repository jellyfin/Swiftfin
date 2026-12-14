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

    private enum CodingKeys: String, CodingKey {

        case id
        case item
        case directory
        case parentIDs
        case mediaSize
    }

    let id: String
    let item: BaseItemDto
    let directory: URL
    var parentIDs: Set<String>
    var mediaSize: Int64?

    init(id: String, item: BaseItemDto, directory: URL, parentIDs: Set<String>) {
        self.id = id
        self.item = item
        self.directory = directory
        self.parentIDs = parentIDs
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let relativePath = try values.decode(String.self, forKey: .directory)
        id = try values.decode(String.self, forKey: .id)
        item = try values.decode(BaseItemDto.self, forKey: .item)
        directory = URL(filePath: relativePath, directoryHint: .isDirectory, relativeTo: .applicationSupportDirectory)
        parentIDs = try values.decode(Set<String>.self, forKey: .parentIDs)
        mediaSize = try values.decodeIfPresent(Int64.self, forKey: .mediaSize)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(item, forKey: .item)
        try values.encode(directory.relativePath, forKey: .directory)
        try values.encode(parentIDs, forKey: .parentIDs)
        try values.encodeIfPresent(mediaSize, forKey: .mediaSize)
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
        directory.appending(component: name, directoryHint: .notDirectory)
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
