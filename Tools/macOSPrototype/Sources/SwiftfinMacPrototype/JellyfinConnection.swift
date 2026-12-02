//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

struct JellyfinConnection {

    let client: JellyfinClient
    let username: String
    private let userID: String
    private static let pageSize = 48

    static func connect(address: String, username: String, password: String) async throws -> Self {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              let url = components.url else { throw CatalogError.invalidAddress }

        let client = makeClient(address: url)
        let result = try await client.signIn(username: username, password: password)
        guard let userID = result.user?.id, client.accessToken != nil else {
            Task { try? await client.signOut() }
            throw CatalogError.loginRejected
        }

        return Self(client: client, username: result.user?.name ?? username, userID: userID)
    }

    static func restore(_ session: SavedCatalogSession) -> Self {
        Self(
            client: makeClient(address: session.address, token: session.token),
            username: session.username,
            userID: session.userID
        )
    }

    func savedSession() throws -> SavedCatalogSession {
        guard let token = client.accessToken else { throw CatalogError.loginRejected }

        return SavedCatalogSession(address: client.configuration.url, username: username, userID: userID, token: token)
    }

    private static func makeClient(address: URL, token: String? = nil) -> JellyfinClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return JellyfinClient(
            configuration: .init(
                url: address,
                accessToken: token,
                client: "Swiftfin Mac Prototype",
                deviceName: "Mac",
                deviceID: deviceID,
                version: "0.1"
            ),
            sessionConfiguration: configuration
        )
    }

    private static var deviceID: String {
        let key = "JellyfinDeviceID"
        if let existing = UserDefaults.standard.string(forKey: key) {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    func libraries() async throws -> [CatalogLibrary] {
        let result = try await client.send(Paths.getUserViews(parameters: .init(userID: userID)))
        return (result.value.items ?? []).compactMap { item -> CatalogLibrary? in
            guard let id = item.id, let name = item.name else { return nil }

            switch item.collectionType {
            case .movies: return CatalogLibrary(id: id, name: name, icon: "film.stack")
            case .tvshows: return CatalogLibrary(id: id, name: name, icon: "tv")
            case .homevideos, .folders, .unknown, nil: return CatalogLibrary(id: id, name: name, icon: "folder")
            default: return nil
            }
        }
    }

    func page(for query: CatalogQuery, offset: Int) async throws -> CatalogPage {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = userID
        parameters.isRecursive = true
        parameters.enableUserData = true
        parameters.fields = [.overview, .genres]
        parameters.startIndex = offset
        parameters.limit = Self.pageSize
        parameters.includeItemTypes = [.movie, .series]
        parameters.isPlayed = query.watched.isPlayed

        if !query.search.isEmpty {
            parameters.searchTerm = query.search
            parameters.includeItemTypes = [.movie, .series, .episode]
        } else {
            switch query.destination {
            case .home, .library, .favorites: break
            case .movies: parameters.includeItemTypes = [.movie]
            case .series: parameters.includeItemTypes = [.series]
            }

            if case let .library(library) = query.destination {
                parameters.parentID = library.id
                parameters.includeItemTypes = [.movie, .series, .video]
            }
            if query.destination == .favorites {
                parameters.filters = [.isFavorite]
                parameters.includeItemTypes = [.movie, .series, .episode, .video]
            }
        }

        let sort = query.destination == .home && query.search.isEmpty ? CatalogSort.recent : query.sort
        let field: ItemSortBy = switch sort {
        case .title: .sortName
        case .recent: .dateCreated
        case .year: .productionYear
        case .rating: .communityRating
        }
        parameters.sortBy = sort == .title ? [field] : [field, .sortName]
        parameters.sortOrder = sort == .title ? [.ascending] : [.descending, .ascending]

        let response = try await client.send(Paths.getItems(parameters: parameters))
        let items = response.value.items ?? []
        let hasMore = response.value.totalRecordCount.map { offset + items.count < $0 } ?? (items.count == Self.pageSize)
        return CatalogPage(items: items.compactMap(makeItem), nextOffset: hasMore && !items.isEmpty ? offset + items.count : nil)
    }

    func resumeItems() async throws -> [CatalogItem] {
        var parameters = Paths.GetResumeItemsParameters()
        parameters.userID = userID
        parameters.fields = [.overview, .genres]
        parameters.limit = 12
        parameters.mediaTypes = [.video]
        let result = try await client.send(Paths.getResumeItems(parameters: parameters))
        return (result.value.items ?? []).compactMap(makeItem)
    }

    func nextUp() async throws -> [CatalogItem] {
        var parameters = Paths.GetNextUpParameters()
        parameters.userID = userID
        parameters.fields = [.overview, .genres]
        parameters.limit = 12
        let result = try await client.send(Paths.getNextUp(parameters: parameters))
        return (result.value.items ?? []).compactMap(makeItem)
    }

    func details(for item: CatalogItem) async throws -> CatalogDetails {
        let full = try await client.send(Paths.getItem(itemID: item.id, userID: userID)).value
        let people: [CatalogPerson] = (full.people ?? []).enumerated().compactMap { offset, person in
            guard let name = person.name else { return nil }

            let image = person.id.flatMap { artwork($0, .primary, tag: person.primaryImageTag, width: 220) }
            return CatalogPerson(id: "\(offset)-\(name)", name: name, role: person.role ?? person.type?.rawValue, artwork: image)
        }
        var versions = (full.mediaSources ?? []).enumerated().map { index, source in
            CatalogMediaVersion(
                id: source.id ?? "version-\(index)",
                sourceID: source.id,
                name: source.name ?? MacText.format("Version %lld", index + 1),
                container: source.container?.uppercased(),
                tracks: (source.mediaStreams ?? []).enumerated().compactMap { mediaTrack($1, id: $0) }
            )
        }
        if versions.isEmpty, full.container != nil || !(full.mediaStreams ?? []).isEmpty {
            versions = [
                CatalogMediaVersion(
                    id: full.id ?? item.id,
                    sourceID: nil,
                    name: item.name,
                    container: full.container?.uppercased(),
                    tracks: (full.mediaStreams ?? []).enumerated().compactMap { mediaTrack($1, id: $0) }
                ),
            ]
        }
        return CatalogDetails(
            item: makeItem(full) ?? item,
            tagline: full.taglines?.first,
            studios: (full.studios ?? []).compactMap(\.name),
            people: people,
            chapters: chapters(full),
            versions: versions
        )
    }

    private func mediaTrack(_ stream: MediaStream, id: Int) -> CatalogMediaTrack? {
        let kind: CatalogTrackKind
        let technical: [String?]
        switch stream.type {
        case .video:
            kind = .video
            let resolution = stream.width.flatMap { width in stream.height.map { "\(width) × \($0)" } }
            technical = [resolution, stream.videoRangeType?.rawValue]

        case .audio:
            kind = .audio
            let channels = stream.channelLayout ?? stream.channels.map { MacText.format("%lld canaux", $0) }
            let bitrate = stream.bitRate.map { "\(($0 / 1000).formatted()) kbit/s" }
            technical = [
                stream.localizedLanguage ?? stream.language,
                channels,
                bitrate,
                stream.isDefault == true ? MacText.tr("Par défaut") : nil
            ]

        case .subtitle:
            kind = .subtitle
            technical = [
                stream.localizedLanguage ?? stream.language,
                stream.isForced == true ? MacText.tr("Forcé") : nil,
                stream.isHearingImpaired == true ? MacText.tr("Malentendants") : nil,
                stream.isExternal == true ? MacText.tr("Externe") : nil,
            ]

        default:
            return nil
        }

        let codec = stream.codec?.uppercased()
        let title = stream.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTitle = title?.isEmpty == false
        let specifications = (hasTitle ? [codec] + technical : technical)
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: "  ·  ")
        return CatalogMediaTrack(
            id: id,
            kind: kind,
            title: (hasTitle ? title : codec) ?? MacText.tr(kind.rawValue),
            specifications: specifications
        )
    }

    func seasons(for series: CatalogItem) async throws -> [CatalogSeason] {
        let result = try await client.send(Paths.getSeasons(
            seriesID: series.id,
            parameters: .init(userID: userID, isMissing: false, enableUserData: true)
        ))
        return (result.value.items ?? []).compactMap { item in
            guard let id = item.id, let name = item.name else { return nil }

            return CatalogSeason(id: id, name: name)
        }
    }

    func episodes(for series: CatalogItem, seasonID: String?) async throws -> [CatalogItem] {
        var parameters = Paths.GetEpisodesParameters()
        parameters.userID = userID
        parameters.enableUserData = true
        parameters.isMissing = false
        parameters.fields = [.overview]
        parameters.seasonID = seasonID
        let result = try await client.send(Paths.getEpisodes(seriesID: series.id, parameters: parameters))
        return (result.value.items ?? []).compactMap(makeItem)
    }

    func setFavorite(_ isFavorite: Bool, itemID: String) async throws {
        let request = isFavorite
            ? Paths.markFavoriteItem(itemID: itemID, userID: userID)
            : Paths.unmarkFavoriteItem(itemID: itemID, userID: userID)
        _ = try await client.send(request)
    }

    func playback(for item: CatalogItem, resume: Bool) async throws -> PlaybackRequest {
        let full = try? await client.send(Paths.getItem(itemID: item.id, userID: userID)).value
        return try await resolvePlayback(
            for: item,
            position: resume ? (full?.userData?.playbackPositionTicks.map { Double($0) / 10_000_000 } ?? item.position) : 0,
            chapters: full.map(chapters) ?? [],
            sourceID: item.playbackSourceID
        )
    }

    private func resolvePlayback(
        for item: CatalogItem,
        position: Double,
        chapters: [PlaybackChapter],
        sourceID: String? = nil,
        selection: ServerTrackSelection = .init()
    ) async throws -> PlaybackRequest {
        var profile = DeviceProfile()
        profile.name = "Swiftfin Mac (AVPlayer)"
        profile.maxStreamingBitrate = 25_000_000
        profile.directPlayProfiles = [
            .init(audioCodec: "aac,ac3,eac3", container: "mp4,mov,m4v", type: .video, videoCodec: "h264,hevc"),
        ]
        profile.transcodingProfiles = [
            .init(
                protocol: .hls,
                audioCodec: "aac",
                container: "ts",
                context: .streaming,
                enableSubtitlesInManifest: true,
                maxAudioChannels: "2",
                minSegments: 2,
                type: .video,
                videoCodec: "h264"
            ),
        ]
        if selection.subtitle != nil {
            profile.subtitleProfiles = [
                "pgssub",
                "dvbsub",
                "dvdsub",
                "vobsub",
                "srt",
                "subrip",
                "ass",
                "ssa",
                "webvtt",
                "mov_text",
            ].map { SubtitleProfile(format: $0, method: .encode) }
        }
        var info = PlaybackInfoDto()
        info.userID = userID
        info.deviceProfile = profile
        info.maxStreamingBitrate = profile.maxStreamingBitrate
        info.enableDirectStream = false
        info.mediaSourceID = sourceID
        info.audioStreamIndex = selection.audio
        info.subtitleStreamIndex = selection.subtitle
        if selection.audio != nil || selection.subtitle != nil {
            info.enableDirectPlay = false
        }

        let result = try await client.send(Paths.getPostedPlaybackInfo(itemID: item.id, info)).value
        guard let playSessionID = result.playSessionID, !playSessionID.isEmpty else { throw CatalogError.noPlayableStream }

        let sources = (result.mediaSources ?? []).filter { sourceID == nil || $0.id == sourceID }
        if let source = sources.first(where: { $0.isSupportsDirectPlay == true && info.enableDirectPlay != false }) {
            let parameters = Paths.GetVideoStreamParameters(
                isStatic: true,
                tag: source.eTag,
                playSessionID: playSessionID,
                mediaSourceID: source.id ?? item.id
            )
            guard let url = client.url(with: Paths.getVideoStream(itemID: item.id, parameters: parameters), queryAPIKey: true)
            else { throw CatalogError.noPlayableStream }

            return PlaybackRequest(
                title: item.name,
                url: url,
                startAt: position,
                chapters: chapters,
                serverPlayback: ServerPlayback(
                    description: MacText.tr("Lecture directe"),
                    audio: [],
                    subtitles: [],
                    selection: .init(),
                    changeTracks: nil
                ),
                reportingSession: JellyfinPlaybackSession(
                    client: client,
                    itemID: item.id,
                    sourceID: source.id ?? item.id,
                    playSessionID: playSessionID,
                    method: .directPlay,
                    tracks: .init()
                )
            )
        }

        guard let source = sources.first(where: { $0.transcodingURL != nil }),
              let path = source.transcodingURL,
              let stream = client.url(path: path),
              var components = URLComponents(url: stream, resolvingAgainstBaseURL: false)
        else { throw CatalogError.noPlayableStream }

        let query = components.queryItems ?? []
        if let token = client.accessToken,
           !query.contains(where: { ["apikey", "api_key"].contains($0.name.lowercased()) }) {
            components.queryItems = query + [URLQueryItem(name: "api_key", value: token)]
        }
        guard let url = components.url else { throw CatalogError.noPlayableStream }

        let effective = ServerTrackSelection(
            audio: selection.audio ?? streamIndex("AudioStreamIndex", in: query) ?? source.defaultAudioStreamIndex,
            subtitle: selection.subtitle ?? streamIndex("SubtitleStreamIndex", in: query) ?? -1
        )
        return PlaybackRequest(
            title: item.name,
            url: url,
            startAt: position,
            chapters: chapters,
            serverPlayback: ServerPlayback(
                description: MacText.tr("Flux HLS Jellyfin"),
                audio: tracks(.audio, from: source),
                subtitles: tracks(.subtitle, from: source),
                selection: effective,
                changeTracks: { next, time in
                    try await resolvePlayback(
                        for: item,
                        position: time,
                        chapters: chapters,
                        sourceID: source.id,
                        selection: next
                    )
                }
            ),
            reportingSession: JellyfinPlaybackSession(
                client: client,
                itemID: item.id,
                sourceID: source.id ?? item.id,
                playSessionID: playSessionID,
                method: .transcode,
                tracks: effective
            )
        )
    }

    private func streamIndex(_ key: String, in query: [URLQueryItem]) -> Int? {
        query.first { $0.name.caseInsensitiveCompare(key) == .orderedSame }?.value.flatMap(Int.init)
    }

    private func tracks(_ type: MediaStreamType, from source: MediaSourceInfo) -> [ServerTrack] {
        (source.mediaStreams ?? []).filter { $0.type == type }.compactMap { stream in
            guard let index = stream.index else { return nil }

            return ServerTrack(id: index, title: stream.displayTitle ?? stream.language ?? MacText.format("Piste %lld", index))
        }
    }

    private func chapters(_ item: BaseItemDto) -> [PlaybackChapter] {
        (item.chapters ?? []).enumerated().compactMap { index, chapter in
            guard let ticks = chapter.startPositionTicks, ticks >= 0 else { return nil }

            return PlaybackChapter(
                id: index,
                title: chapter.name ?? MacText.format("Chapitre %lld", index + 1),
                position: Double(ticks) / 10_000_000
            )
        }
    }

    func imageData(for artwork: CatalogArtworkReference) async throws -> Data {
        try await client.data(for: Paths.getItemImage(
            itemID: artwork.itemID,
            imageType: artwork.type.rawValue,
            parameters: .init(maxWidth: artwork.width, tag: artwork.tag)
        ))
        .data
    }

    private func artwork(_ id: String, _ type: ImageType, tag: String?, width: Int) -> CatalogArtworkReference? {
        guard let tag, !tag.isEmpty else { return nil }

        return CatalogArtworkReference(itemID: id, type: type, tag: tag, width: width)
    }

    private func makeItem(_ item: BaseItemDto) -> CatalogItem? {
        guard let id = item.id, let name = item.name else { return nil }

        let kind: CatalogKind
        switch item.type {
        case .movie, .video: kind = .movie
        case .series: kind = .series
        case .episode: kind = .episode
        default: return nil
        }

        let primaryTag = item.imageTags?[ImageType.primary.rawValue]
        let poster = artwork(id, .primary, tag: primaryTag, width: 520)
        let backdrop = artwork(id, .backdrop, tag: item.backdropImageTags?.first, width: 1400)
        let thumb = artwork(id, .thumb, tag: item.imageTags?[ImageType.thumb.rawValue], width: 900)
        let parentBackdrop = item.parentBackdropItemID.flatMap {
            artwork($0, .backdrop, tag: item.parentBackdropImageTags?.first, width: 1400)
        }
        let episodeStill = kind == .episode ? poster : nil
        let landscape = episodeStill ?? backdrop ?? thumb ?? parentBackdrop ?? poster

        let suffix: String? = if let season = item.parentIndexNumber, let number = item.indexNumber, kind == .episode {
            "S\(season) E\(number)"
        } else {
            nil
        }

        return CatalogItem(
            id: id,
            name: name,
            kind: kind,
            description: item.overview ?? "",
            genre: item.genres?.first ?? "",
            year: item.productionYear,
            suffix: suffix,
            season: item.parentIndexNumber,
            runtime: item.runTimeTicks.map { Double($0) / 10_000_000 },
            position: Double(item.userData?.playbackPositionTicks ?? 0) / 10_000_000,
            isFavorite: item.userData?.isFavorite ?? false,
            isPlayed: item.userData?.isPlayed ?? false,
            landscapeArtwork: landscape,
            posterArtwork: poster,
            seriesName: item.seriesName,
            certification: item.officialRating,
            rating: item.communityRating
        )
    }
}
