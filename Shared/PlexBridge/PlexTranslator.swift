//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Turns Plex metadata into the JSON of Jellyfin's `BaseItemDto` and related types.
struct PlexTranslator {

    typealias JSON = [String: Any]

    let serverID: String

    /// The guids on the person's Watchlist, which are shown as favorites.
    var watchlist: Set<String> = []

    static func ticks(_ milliseconds: Int) -> Int {
        milliseconds * 10000
    }

    static func milliseconds(_ ticks: Int) -> Int {
        ticks / 10000
    }

    static func date(_ seconds: Int?) -> String? {
        seconds.map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval($0))) }
    }

    static func sectionID(_ key: String) -> String {
        "section-\(key)"
    }

    static func sectionKey(_ id: String) -> String? {
        id.hasPrefix("section-") ? String(id.dropFirst("section-".count)) : nil
    }

    // MARK: Libraries

    /// Music and photo libraries are left out because the app has no Plex support for them.
    func library(_ section: PlexNode) -> JSON? {
        guard let key = section["key"].string else { return nil }

        let collectionType: String
        switch section["type"].string {
        case "movie":
            collectionType = section["agent"].string == "com.plexapp.agents.none" ? "homevideos" : "movies"
        case "show":
            collectionType = "tvshows"
        default:
            return nil
        }

        var result: JSON = [
            "Id": Self.sectionID(key),
            "ServerId": serverID,
            "Name": section["title"].string ?? "",
            "Type": "CollectionFolder",
            "CollectionType": collectionType,
            "IsFolder": true,
            "UserData": ["Key": Self.sectionID(key), "ItemId": Self.sectionID(key)],
        ]
        if let image = section["composite"].string ?? section["art"].string {
            result["ImageTags"] = ["Primary": PlexEncoding.encode(image)]
        }
        return result
    }

    // MARK: Items

    static func kind(_ metadata: PlexNode) -> String? {
        switch metadata["type"].string {
        case "movie": "Movie"
        case "show": "Series"
        case "season": "Season"
        case "episode": "Episode"
        case "collection": "BoxSet"
        case "clip": metadata["subtype"].string == "trailer" ? "Trailer" : "Video"
        default: nil
        }
    }

    func items(_ metadata: [PlexNode]) -> [JSON] {
        metadata.compactMap { item($0) }
    }

    /// - Parameter isFull: Whether to include the fields only the item page and the player use.
    func item(_ node: PlexNode, isFull: Bool = false) -> JSON? {
        guard let id = node["ratingKey"].string, let kind = Self.kind(node) else { return nil }

        let isFolder = ["Series", "Season", "BoxSet"].contains(kind)
        var result: JSON = [
            "Id": id,
            "ServerId": serverID,
            "Name": node["title"].string ?? "",
            "Type": kind,
            "IsFolder": isFolder,
            "UserData": userData(node),
        ]
        result["SortName"] = node["titleSort"].string ?? node["title"].string
        result["OriginalTitle"] = node["originalTitle"].string
        result["Overview"] = node["summary"].string
        result["ProductionYear"] = node["year"].int
        result["OfficialRating"] = node["contentRating"].string
        result["DateCreated"] = Self.date(node["addedAt"].int)
        result["PremiereDate"] = node["originallyAvailableAt"].string.map { $0.prefix(10) + "T00:00:00Z" }
        result["RunTimeTicks"] = node["duration"].int.map(Self.ticks)
        result["Taglines"] = node["tagline"].string.map { [$0] }

        if !isFolder {
            result["MediaType"] = "Video"
            result["LocationType"] = "FileSystem"
        }

        addRatings(node, to: &result)
        addImages(node, to: &result)
        addParents(node, kind: kind, to: &result)

        let genres = node["Genre"].array.compactMap { $0["tag"].string }
        if !genres.isEmpty || isFull {
            result["Genres"] = genres
            result["GenreItems"] = genres.map { ["Id": PlexEncoding.encode($0), "Name": $0] }
        }

        if !isFolder, !node["Media"].array.isEmpty {
            let sources = PlexPlayback.mediaSources(for: node)
            result["MediaSources"] = sources
            result["MediaStreams"] = sources.first?["MediaStreams"]
            result["Container"] = sources.first?["Container"]
            result["Width"] = node["Media"].array.first?["width"].int
            result["Height"] = node["Media"].array.first?["height"].int
        }

        if isFull {
            addDetails(node, to: &result)
        }
        return result
    }

    func userData(_ node: PlexNode) -> JSON {
        let id = node["ratingKey"].string ?? ""
        var result: JSON = ["Key": id, "ItemId": id]
        result["IsFavorite"] = node["guid"].string.map(watchlist.contains) ?? false
        let duration = node["duration"].int ?? 0

        if let leafCount = node["leafCount"].int, node["type"].string != "collection" {
            let viewed = node["viewedLeafCount"].int ?? 0
            result["UnplayedItemCount"] = max(0, leafCount - viewed)
            result["Played"] = leafCount > 0 && viewed >= leafCount
            result["PlayedPercentage"] = leafCount > 0 ? Double(viewed) / Double(leafCount) * 100 : 0
            result["PlaybackPositionTicks"] = 0
        } else {
            let offset = node["viewOffset"].int ?? 0
            result["Played"] = (node["viewCount"].int ?? 0) > 0
            result["PlaybackPositionTicks"] = Self.ticks(offset)
            result["PlayedPercentage"] = duration > 0 ? Double(offset) / Double(duration) * 100 : 0
        }
        result["PlayCount"] = node["viewCount"].int ?? 0
        result["LastPlayedDate"] = Self.date(node["lastViewedAt"].int)
        return result
    }

    private func addRatings(_ node: PlexNode, to result: inout JSON) {
        let all = node["Rating"].array
        let imdb = all.first { $0["image"].string?.hasPrefix("imdb://") == true }?["value"].double

        result["CommunityRating"] = imdb ?? node["audienceRating"].double ?? node["rating"].double

        // Jellyfin shows critic scores out of 100, as Rotten Tomatoes does.
        if node["ratingImage"].string?.hasPrefix("rottentomatoes://") == true {
            result["CriticRating"] = node["rating"].double.map { $0 * 10 }
        }
    }

    private func addImages(_ node: PlexNode, to result: inout JSON) {
        var tags: [String: String] = [:]
        tags["Primary"] = node["thumb"].string.map(PlexEncoding.encode)
        tags["Logo"] = node["Image"].array
            .first { $0["type"].string == "clearLogo" }?["url"].string
            .map(PlexEncoding.encode)
        result["ImageTags"] = tags
        result["BackdropImageTags"] = node["art"].string.map { [PlexEncoding.encode($0)] } ?? []
    }

    private func addParents(_ node: PlexNode, kind: String, to result: inout JSON) {
        switch kind {
        case "Episode":
            result["IndexNumber"] = node["index"].int
            result["ParentIndexNumber"] = node["parentIndex"].int
            result["SeriesId"] = node["grandparentRatingKey"].string
            result["SeriesName"] = node["grandparentTitle"].string
            result["SeasonId"] = node["parentRatingKey"].string
            result["SeasonName"] = node["parentTitle"].string
            result["ParentId"] = node["parentRatingKey"].string
            result["SeriesPrimaryImageTag"] = node["grandparentThumb"].string.map(PlexEncoding.encode)
            addParentImages(node, thumb: "parentThumb", parentID: "parentRatingKey", artID: "grandparentRatingKey", to: &result)
        case "Season":
            result["IndexNumber"] = node["index"].int
            result["SeriesId"] = node["parentRatingKey"].string
            result["SeriesName"] = node["parentTitle"].string
            result["ParentId"] = node["parentRatingKey"].string
            result["ChildCount"] = node["leafCount"].int
            result["SeriesPrimaryImageTag"] = node["parentThumb"].string.map(PlexEncoding.encode)
            addParentImages(node, thumb: "parentThumb", parentID: "parentRatingKey", artID: "parentRatingKey", to: &result)
        case "Series":
            result["ChildCount"] = node["childCount"].int
            result["RecursiveItemCount"] = node["leafCount"].int
        default:
            result["ChildCount"] = node["childCount"].int
        }
    }

    private func addParentImages(_ node: PlexNode, thumb: String, parentID: String, artID: String, to result: inout JSON) {
        if let image = node[thumb].string {
            result["ParentPrimaryImageItemId"] = node[parentID].string
            result["ParentPrimaryImageTag"] = PlexEncoding.encode(image)
        }
        if let art = node["grandparentArt"].string ?? node["parentArt"].string ?? node["art"].string {
            result["ParentBackdropItemId"] = node[artID].string
            result["ParentBackdropImageTags"] = [PlexEncoding.encode(art)]
        }
    }

    private func addDetails(_ node: PlexNode, to result: inout JSON) {
        result["People"] = people(node)
        result["PartCount"] = 1

        let studios = [node["studio"].string].compactMap { $0 }
        result["Studios"] = studios.map { ["Id": PlexPerson.studioID($0), "Name": $0] }
        result["ProductionLocations"] = node["Country"].array.compactMap { $0["tag"].string }

        var providers: [String: String] = [:]
        for guid in node["Guid"].array.compactMap({ $0["id"].string }) {
            let parts = guid.components(separatedBy: "://")
            guard parts.count == 2, let name = ["imdb": "Imdb", "tmdb": "Tmdb", "tvdb": "Tvdb"][parts[0]] else { continue }
            providers[name] = parts[1]
        }
        result["ProviderIds"] = providers
        if let imdb = providers["Imdb"] {
            result["ExternalUrls"] = [["Name": "IMDb", "Url": "https://www.imdb.com/title/\(imdb)"]]
        }

        let chapters = node["Chapter"].array
        if !chapters.isEmpty {
            result["Chapters"] = chapters.enumerated().map { index, chapter -> JSON in
                [
                    "Name": chapter["tag"].string ?? "Chapter \(index + 1)",
                    "StartPositionTicks": Self.ticks(chapter["startTimeOffset"].int ?? 0),
                ]
            }
        }
    }

    private func people(_ node: PlexNode) -> [JSON] {
        let groups = [("Role", "actor", "Actor"), ("Director", "director", "Director"), ("Writer", "writer", "Writer")]
        return groups.flatMap { key, field, type in
            node[key].array.compactMap { person -> JSON? in
                guard let id = person["id"].string, let name = person["tag"].string else { return nil }
                let thumb = person["thumb"].string
                var result: JSON = [
                    "Id": PlexPerson(field: field, tagID: id, name: name, thumb: thumb).id,
                    "Name": name,
                    "Type": type,
                    "Role": person["role"].string ?? "",
                ]
                result["PrimaryImageTag"] = thumb.map(PlexEncoding.encode)
                return result
            }
        }
    }

    func person(_ person: PlexPerson) -> JSON {
        var result: JSON = [
            "Id": person.id,
            "ServerId": serverID,
            "Name": person.name,
            "Type": "Person",
            "UserData": ["Key": person.id, "ItemId": person.id, "IsFavorite": false] as JSON,
        ]
        if let thumb = person.thumb {
            result["ImageTags"] = ["Primary": PlexEncoding.encode(thumb)]
        }
        return result
    }

    // MARK: Segments

    func segments(_ node: PlexNode, itemID: String) -> [JSON] {
        node["Marker"].array.compactMap { marker in
            let types = ["intro": "Intro", "credits": "Outro", "commercial": "Commercial"]
            guard let type = marker["type"].string.flatMap({ types[$0] }),
                  let start = marker["startTimeOffset"].int,
                  let end = marker["endTimeOffset"].int else { return nil }
            return [
                "Id": "\(itemID)-\(type)-\(start)",
                "ItemId": itemID,
                "Type": type,
                "StartTicks": Self.ticks(start),
                "EndTicks": Self.ticks(end),
            ]
        }
    }
}

/// Plex has no page for a person, only a filter. The identifier keeps what is needed to show one.
struct PlexPerson: Equatable {

    /// The Plex filter that finds this person's work: `actor`, `director` or `writer`.
    let field: String
    let tagID: String
    let name: String
    let thumb: String?

    init(field: String, tagID: String, name: String, thumb: String?) {
        self.field = field
        self.tagID = tagID
        self.name = name
        self.thumb = thumb
    }

    var id: String {
        ["person", field, tagID, PlexEncoding.encode(name), PlexEncoding.encode(thumb ?? "")].joined(separator: ".")
    }

    init?(id: String) {
        let parts = id.components(separatedBy: ".")
        guard parts.count == 5, parts[0] == "person", let name = PlexEncoding.decode(parts[3]) else { return nil }
        self.init(
            field: parts[1],
            tagID: parts[2],
            name: name,
            thumb: PlexEncoding.decode(parts[4]).flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    static func studioID(_ name: String) -> String {
        "studio." + PlexEncoding.encode(name)
    }

    static func studioName(_ id: String) -> String? {
        id.hasPrefix("studio.") ? PlexEncoding.decode(String(id.dropFirst("studio.".count))) : nil
    }
}
