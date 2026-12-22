//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Defaults
import FactoryKit
import Get
import JellyfinAPI
import SwiftUI

final class ItemContentGroupProvider: ViewModel, ContentGroupProvider {

    @SharedBaseItem
    private(set) var item: BaseItemDto
    @SharedBaseItems
    private(set) var localTrailers: [BaseItemDto] = []
    @OptionalSharedBaseItem
    private(set) var randomBackdropItem: BaseItemDto?

    @Published
    var isPresentingDeleteConfirmation = false
    @Published
    private(set) var playbackIntent: PlaybackIntent?

    let id: String

    var displayText: Text {
        item.displayText
    }

    var refreshRequests: AnyPublisher<ContentGroupRefreshRequest, Never> {
        guard let store = userSession?.items else {
            return Combine.Empty().eraseToAnyPublisher()
        }

        return store.changes
            .compactMap { [weak self, weak store] change -> ContentGroupRefreshRequest? in
                guard let self, case let .updated(update) = change else { return nil }

                if update.itemID == self.id, update.metadataChanged {
                    return ContentGroupRefreshRequest()
                }

                // Series and season playback selection depends on their children's progress
                guard self.item.type == .series || self.item.type == .season,
                      update.userDataChanged else { return nil }

                let changedItem = store?[update.itemID]?.value

                if update.itemID == self.id || changedItem?.seriesID == self.id || changedItem?.seasonID == self.id ||
                    changedItem?.type == nil {
                    return ContentGroupRefreshRequest()
                }

                return nil
            }
            .eraseToAnyPublisher()
    }

    init(item: BaseItemDto) {
        self.id = item.id ?? "Unknown"
        self.item = item
        super.init()
    }

    init(id: String) {
        self.id = id
        self.item = .init(id: id)
        super.init()
    }

    func makeGroups(environment: Empty) async throws -> [any ContentGroup] {
        let userSession = try requireUserSession()

        #if os(iOS)
        let downloadManager = Container.shared.downloadManager()
        if downloadManager.isEffectivelyOffline, let localRecord = downloadManager.record(for: id) {
            return makeOfflineGroups(
                localItem: localRecord.item,
                downloadManager: downloadManager,
                userSession: userSession
            )
        }
        #endif

        let entry: ItemEntry
        do {
            entry = try await userSession.getFullItem(item)
        } catch {
            #if os(iOS)
            let downloadManager = Container.shared.downloadManager()
            if let localRecord = downloadManager.record(for: id) {
                return makeOfflineGroups(
                    localItem: localRecord.item,
                    downloadManager: downloadManager,
                    userSession: userSession
                )
            }
            #endif
            throw error
        }

        let fullItem = entry.snapshot

        let newPlaybackIntent = try await resolvePlaybackIntent(
            for: fullItem,
            userSession: userSession
        )

        let newLocalTrailers = try? await localTrailers(for: fullItem)
        let newRandomBackdropItem = try? await randomBackdropItem(for: fullItem)

        guard $item.value != nil, let fullItem = entry.value else { throw ItemStore.StoreError.itemUnavailable }

        $item = entry
        localTrailers = newLocalTrailers ?? []
        playbackIntent = newPlaybackIntent
        randomBackdropItem = newRandomBackdropItem

        return try await _makeGroups(
            item: fullItem,
            itemID: id
        )
    }

    #if os(iOS)
    private func makeOfflineGroups(
        localItem: BaseItemDto,
        downloadManager: DownloadManager,
        userSession: UserSession
    ) -> [any ContentGroup] {
        if let record = try? userSession.items.record(for: localItem) {
            $item = ItemEntry(item: record)
        } else {
            item = localItem
        }

        localTrailers = []
        randomBackdropItem = nil

        let playTarget: BaseItemDto? = switch localItem.type {
        case .series, .season:
            downloadManager.downloadedItems(forParentID: id)
                .first { $0.userData?.isPlayed != true }
                ?? downloadManager.downloadedItems(forParentID: id).first

        default:
            downloadManager.localMediaURL(for: id) != nil ? localItem : nil
        }

        playbackIntent = playTarget?.getPlaybackIntent(userSession: userSession)

        return _makeOfflineGroups(item: localItem, downloadManager: downloadManager)
    }

    @ContentGroupBuilder
    private func _makeOfflineGroups(
        item: BaseItemDto,
        downloadManager: DownloadManager
    ) -> [any ContentGroup] {
        if item.type == .series {
            let seasons = downloadManager.downloadedSeasons(forSeriesID: id)
            if !seasons.isEmpty {
                PosterGroup(
                    id: "offline-seasons",
                    library: StaticLibrary(
                        title: L10n.seasons,
                        id: "offline-seasons",
                        elements: seasons
                    ),
                    posterDisplayType: .portrait,
                    posterSize: .small
                )
            }

            let episodes = downloadManager.downloadedItems(forParentID: id)
            if !episodes.isEmpty {
                PosterGroup(
                    id: "offline-episodes",
                    library: StaticLibrary(
                        title: L10n.episodes,
                        id: "offline-episodes",
                        elements: episodes
                    ),
                    posterDisplayType: .landscape,
                    posterSize: .small
                )
            }
        } else if item.type == .season || item.type == .boxSet || item.type == .playlist {
            let children = downloadManager.downloadedItems(forParentID: id)
            if !children.isEmpty {
                PosterGroup(
                    id: "offline-children",
                    library: StaticLibrary(
                        title: item.type == .season ? L10n.episodes : L10n.downloads,
                        id: "offline-children",
                        elements: children
                    ),
                    posterDisplayType: item.type == .season ? .landscape : .portrait,
                    posterSize: .small
                )
            }
        }

        if let castAndCrew = item.mergedPeople, castAndCrew.isNotEmpty {
            PosterGroup(
                id: "cast-and-crew",
                library: StaticLibrary(
                    title: L10n.castAndCrew.localizedCapitalized,
                    id: "cast-and-crew",
                    elements: castAndCrew
                ),
                posterDisplayType: .portrait,
                posterSize: .small
            )
        }

        AboutItemGroup(
            id: "about",
            item: item
        )
    }
    #endif

    @ContentGroupBuilder
    private func _makeGroups(item: BaseItemDto, itemID: String) async throws -> [any ContentGroup] {
        if let birthday = item.birthday {
            LabeledContentGroup(
                L10n.born,
                value: Text(birthday, format: Date.FormatStyle(date: .long, time: .omitted))
            )
        }

        if let deathday = item.deathday {
            LabeledContentGroup(
                L10n.died,
                value: Text(deathday, format: Date.FormatStyle(date: .long, time: .omitted))
            )
        }

        if let birthplace = item.birthplace {
            LabeledContentGroup(
                L10n.birthplace,
                value: birthplace
            )
        }

        switch item.type {
        case .season, .series:
            SeriesEpisodeContentGroup(
                parent: item,
                playButtonItem: playbackIntent?.item
            )

        default:
            []
        }

        if let genres = item.itemGenres, genres.isNotEmpty {
            PillGroup(
                title: Text(L10n.genres),
                id: "genres",
                elements: genres
            ) { router, element in
                router.route(
                    to: .contentGroup(
                        provider: ItemTypeContentGroupProvider(
                            itemTypes: [
                                BaseItemKind.movie,
                                .series,
                                .boxSet,
                                .episode,
                                .musicVideo,
                                .video,
                                .liveTvProgram,
                                .tvChannel,
                                .person,
                            ],
                            parent: BaseItemDto(name: element.displayTitle),
                            environment: .init(filters: .init(genres: [element]))
                        )
                    )
                )
            }
        }

        if let studios = item.studios, studios.isNotEmpty {
            PillGroup(
                title: Text(L10n.studios),
                id: "studios",
                elements: studios
            ) { router, element in
                router.route(
                    to: .contentGroup(
                        provider: ItemTypeContentGroupProvider(
                            itemTypes: [
                                BaseItemKind.movie,
                                .series,
                                .boxSet,
                                .episode,
                                .musicVideo,
                                .video,
                                .liveTvProgram,
                                .tvChannel,
                                .person,
                            ],
                            parent: BaseItemDto(id: element.id, name: element.displayTitle, type: .studio)
                        )
                    )
                )
            }
        }

        switch item.type {
        case .movie:
            if item.partCount ?? 0 > 1 {
                PosterGroup(
                    id: "additional-parts",
                    library: AdditionalPartsLibrary(itemID: itemID),
                    posterDisplayType: .landscape,
                    posterSize: .small
                )
            }

        case .boxSet, .person, .musicArtist:
            try await ItemTypeContentGroupProvider(
                itemTypes: BaseItemKind.supportedCases
                    .appending(.season, if: item.type == .boxSet)
                    .appending(.episode)
                    .appending(.person)
                    .appending(.tvChannel),
                parent: item
            )
            .makeGroups(environment: item.type == .boxSet ? .orderedFolder : .default)

        case .series:
            try await ItemTypeContentGroupProvider(
                itemTypes: [.season],
                parent: item
            )
            .makeGroups(environment: .default)

        case .channel, .liveTvChannel, .tvChannel:
            PosterGroup(
                id: "channel-programs",
                library: ChannelScheduleLibrary(channel: item),
                posterDisplayType: .landscape,
                posterSize: .small
            )

        default:
            []
        }

        if item.type == .episode {
            PosterGroup(
                library: StaticMediaLibrary(
                    title: L10n.season,
                    id: "seasons",
                    elements: [BaseItemDto(
                        id: item.seasonID,
                        imageTags: item.parentPrimaryImageItemID == item.seasonID
                            ? item.parentPrimaryImageTag.map { [ImageType.primary.rawValue: $0] }
                            : nil,
                        name: item.seasonName,
                        parentBackdropImageTags: item.parentBackdropImageTags,
                        parentBackdropItemID: item.parentBackdropItemID,
                        parentThumbImageTag: item.parentThumbImageTag,
                        parentThumbItemID: item.parentThumbItemID,
                        seriesID: item.seriesID,
                        seriesName: item.seriesName,
                        seriesPrimaryImageTag: item.seriesPrimaryImageTag,
                        seriesThumbImageTag: item.seriesThumbImageTag,
                        type: .season
                    )]
                ),
                posterSize: .small,
                environment: .init(isHeaderButtonEnabled: false)
            )
        }

        if let castAndCrew = item.mergedPeople, castAndCrew.isNotEmpty {
            PosterGroup(
                id: "cast-and-crew",
                library: StaticLibrary(
                    title: L10n.castAndCrew.localizedCapitalized,
                    id: "cast-and-crew",
                    elements: castAndCrew
                ),
                posterDisplayType: .portrait,
                posterSize: .small
            )
        }

        PosterGroup(
            id: "special-features",
            library: SpecialFeaturesLibrary(itemID: itemID),
            posterDisplayType: .landscape,
            posterSize: .small
        )

        PosterGroup(
            id: "item-collections",
            library: ItemCollectionsLibrary(itemID: itemID),
            posterDisplayType: .portrait,
            posterSize: .small
        )

        if Defaults[.Customization.shouldShowRecommendations] {
            PosterGroup(
                id: "similar-items",
                library: SimilarItemsLibrary(itemID: itemID, itemType: item.type),
                posterDisplayType: .landscape,
                posterSize: .small
            )
        }

        AboutItemGroup(
            id: "about",
            item: item
        )
    }

    @Published
    var actionError: Error?

    func toggleIsFavorite() async {
        let nextValue = item.userData?.isFavorite != true
        #if os(iOS)
        let downloadManager = Container.shared.downloadManager()
        if downloadManager.isEffectivelyOffline {
            downloadManager.setLocalFavorite(nextValue, for: id)
            var updated = item
            OfflineProgressSyncEngine.applyFavorite(nextValue, to: &updated)
            item = updated
            return
        }
        #endif

        do {
            let session = try requireUserSession()
            try await session.setFavorite($item, to: nextValue)
        } catch {
            actionError = error
        }
    }

    func toggleIsPlayed() async {
        let nextValue = item.userData?.isPlayed != true
        #if os(iOS)
        let downloadManager = Container.shared.downloadManager()
        if downloadManager.isEffectivelyOffline {
            downloadManager.setLocalPlayed(nextValue, for: id)
            var updated = item
            OfflineProgressSyncEngine.applyPlayed(nextValue, to: &updated)
            item = updated
            return
        }
        #endif

        do {
            let session = try requireUserSession()
            try await session.setPlayed($item, to: nextValue)
        } catch {
            actionError = error
        }
    }

    enum PlaybackSelection {

        case mediaSource(MediaSourceInfo?)
        case audioStreamIndex(Int?)
        case subtitleStreamIndex(Int?)
        case bitrate(PlaybackBitrate)
    }

    func select(_ selection: PlaybackSelection) {
        guard var intent = playbackIntent else { return }

        switch selection {
        case let .mediaSource(source):
            intent.configuration.selectMediaSource(id: source?.id)
        case let .audioStreamIndex(index):
            intent.configuration.selectTracks(audio: index ?? -1)
        case let .subtitleStreamIndex(index):
            intent.configuration.selectTracks(subtitle: index ?? -1)
        case let .bitrate(bitrate):
            intent.configuration.requestedBitrate = bitrate
        }

        playbackIntent = intent
    }

    private func resolvePlaybackIntent(
        for item: BaseItemDto,
        userSession: UserSession
    ) async throws -> PlaybackIntent? {
        let playbackItem: BaseItemDto? = switch item.type {
        case .series:
            if let nextUp = try await nextUpItem(for: item) {
                nextUp
            } else if let resumeItem = try await resumeItem(for: item) {
                resumeItem
            } else {
                try await firstAvailableItem(for: item)
            }

        case .season:
            if let resumeItem = try await resumeItem(for: item) {
                resumeItem
            } else {
                try await firstAvailableItem(for: item)
            }

        default:
            item.isPlayable ? item : nil
        }

        guard let playbackItem else { return nil }

        if item.type == .series || item.type == .season {
            let entry = try await userSession.getFullItem(playbackItem)

            // Keep the record alive until the playback intent takes ownership
            return withExtendedLifetime(entry) {
                entry.snapshot.getPlaybackIntent(userSession: userSession)
            }
        }

        return playbackItem.getPlaybackIntent(userSession: userSession)
    }

    private func nextUpItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetNextUpParameters()
        parameters.seriesID = item.id

        let request = Paths.getNextUp(parameters: parameters)
        let response = try await send(request)

        guard let item = response.value.items?.first, !item.isMissing else {
            return nil
        }

        return item
    }

    private func resumeItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetResumeItemsParameters()
        parameters.limit = 1
        parameters.parentID = item.id

        let request = Paths.getResumeItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }

    private func firstAvailableItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        var parameters = Paths.GetItemsParameters()
        parameters.includeItemTypes = [.episode]
        parameters.isMissing = false
        parameters.isRecursive = true
        parameters.limit = 1
        parameters.parentID = item.id
        parameters.sortOrder = [.ascending]

        let request = Paths.getItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }

    private func localTrailers(for item: BaseItemDto) async throws -> [BaseItemDto] {
        guard let itemID = item.id else { return [] }

        let request = try Paths.getLocalTrailers(itemID: itemID, userID: authenticatedUser.id)
        let response = try await send(request)

        return response.value
    }

    private func randomBackdropItem(for item: BaseItemDto) async throws -> BaseItemDto? {
        guard item.type == .person || item.type == .musicArtist || item.type == .boxSet else {
            return nil
        }

        var parameters = Paths.GetItemsParameters()
        parameters.includeItemTypes = [.movie, .series]
        parameters.isRecursive = true
        parameters.limit = 1
        parameters.sortBy = [.random]
        parameters.userID = try authenticatedUser.id

        switch item.libraryType {
        case .boxSet, .collectionFolder, .userView:
            parameters.parentID = item.id
        case .person:
            parameters.personIDs = item.id.map { [$0] }
        default:
            parameters.parentID = item.id
        }

        let request = Paths.getItems(parameters: parameters)
        let response = try await send(request)

        return response.value.items?.first
    }
}
