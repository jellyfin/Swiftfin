//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

@MainActor
struct ItemLibrary: MediaLibrary, SearchablePagingLibrary, WithRandomElementLibrary {

    struct Environment: WithDefaultValue {

        var grouping: BaseItemDto.Grouping?
        var filters: ItemFilterCollection

        static let `default`: Self = .init(
            grouping: nil,
            filters: .default
        )
    }

    let environment: Environment?
    let filterViewModel: FilterViewModel
    @SharedBaseItem
    var parent: BaseItemDto
    let useRememberedFilters: Bool
    let useRememberedGrouping: Bool

    init(
        parent: BaseItemDto,
        filters: ItemFilterCollection? = nil,
        staticFilters: ItemFilterCollection = .default,
        grouping: BaseItemDto.Grouping? = nil,
        useRememberedFilters: Bool = true,
        useRememberedGrouping: Bool = true
    ) {
        var filters = filters ?? .default

        if useRememberedFilters,
           let id = parent.id,
           Defaults[.Customization.Library.rememberFilters],
           staticFilters.union(filters).itemTypes.isEmpty {
            filters = filters.union(StoredValues[.User.libraryFilters(parentID: id)])
        }

        var resolvedGrouping = grouping

        if useRememberedGrouping,
           resolvedGrouping == nil,
           let groupings = parent.groupings,
           Defaults[.Customization.Library.rememberLayout] {
            let storedGrouping = StoredValues[
                .User.libraryGrouping(id: parent.pagingLibraryID, default: groupings.defaultSelection)
            ]

            resolvedGrouping = groupings.elements.first { $0.id == storedGrouping.id }
        }

        self.environment = .init(
            grouping: resolvedGrouping ?? parent.groupings?.defaultSelection,
            filters: staticFilters.union(filters)
        )
        self.filterViewModel = .init(
            parent: parent,
            currentFilters: filters,
            staticFilters: staticFilters
        )
        self.parent = parent
        self.useRememberedFilters = useRememberedFilters
        self.useRememberedGrouping = useRememberedGrouping
    }

    func makeMenuContent(environment: Binding<Environment>) -> AnyView {
        Group {
            if let groupings = parent.groupings, groupings.elements.isNotEmpty {
                Picker(
                    selection: environment.grouping
                ) {
                    ForEach(groupings.elements) { grouping in
                        Text(grouping.displayTitle)
                            .tag(grouping as BaseItemDto.Grouping?)
                    }
                } label: {
                    Text(L10n.grouping)

                    if let grouping = environment.wrappedValue.grouping {
                        Text(grouping.displayTitle)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .eraseToAnyView()
    }

    func makeLibraryBody(
        viewModel: PagingLibraryViewModel<Self>,
        @ContentBuilder content: @escaping () -> some View
    ) -> AnyView {
        ItemLibraryBody(
            filterViewModel: filterViewModel,
            viewModel: viewModel,
            content: content
        )
        .eraseToAnyView()
    }

    func libraryStyleOptions(environment: Environment) -> LibraryStyleOptions {
        let itemTypes = environment.filters.itemTypes.isEmpty ?
            parent.supportedItemTypes(for: environment.grouping) :
            environment.filters.itemTypes

        return BaseItemKind.libraryStyleOptions(for: itemTypes)
    }

    func retrievePage(
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = attachPage(
            to: attachFilters(
                to: makeBaseItemParameters(environment: environment),
                using: environment.filters
            ),
            pageState: pageState
        )
        parameters.userID = pageState.userSession.user.id

        return try await retrieveItems(parameters: parameters, environment: environment, pageState: pageState)
    }

    func retrieveRandomElement(
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> ItemPatch? {
        var parameters = attachFilters(
            to: makeBaseItemParameters(environment: environment),
            using: environment.filters
        )
        parameters.limit = 1
        parameters.sortBy = [.random]
        parameters.userID = pageState.userSession.user.id

        return try await retrieveItems(parameters: parameters, environment: environment, pageState: pageState).first
    }

    func retrieveSearchPage(
        query: String,
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = attachPage(
            to: attachFilters(
                to: makeBaseItemParameters(environment: environment),
                using: environment.filters
            ),
            pageState: pageState
        )
        parameters.searchTerm = filterViewModel.staticFilters.query ?? query
        parameters.userID = pageState.userSession.user.id

        return try await retrieveItems(parameters: parameters, environment: environment, pageState: pageState)
    }

    private func retrieveItems(
        parameters: Paths.GetItemsParameters,
        environment: Environment,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = parameters
        let groupedFolders: [String]?

        if environment.grouping == .folders,
           parent.libraryType == .userView,
           parent.collectionType == .movies || parent.collectionType == .tvshows {
            groupedFolders = pageState.userSession.userData.configuration?.groupedFolders ?? []
            guard let groupedFolders, groupedFolders.isNotEmpty else { return [] }

            parameters.parentID = nil
            parameters.ids = groupedFolders

            if parameters.sortBy == [.random] {
                parameters.limit = nil
            }
        } else {
            groupedFolders = nil
        }

        let request = Paths.getItems(parameters: parameters)
        let response = try await pageState.userSession.client.send(request)

        return try pageState.items(from: response).filter { patch in
            guard let groupedFolders else { return true }

            return groupedFolders.contains(patch.value.id ?? "") &&
                (patch.value.collectionType == nil || patch.value.collectionType == parent.collectionType)
        }
    }

    private func makeBaseItemParameters(environment: Environment) -> Paths.GetItemsParameters {
        var parameters = Paths.GetItemsParameters()
        parameters.enableUserData = true
        parameters.fields = PosterSubtitleField.itemFields
        parameters.includeItemTypes = parent.supportedItemTypes(for: environment.grouping)
        parameters.isRecursive = parent.isRecursiveCollection(for: environment.grouping)
        parameters.sortBy = [.name]
        parameters.sortOrder = [.ascending]

        guard let parentID = parent.id else { return parameters }

        switch parent.libraryType {
        case .person:
            parameters.personIDs = [parentID]

        case .studio:
            parameters.studioIDs = [parentID]

        default:
            parameters.parentID = parentID
        }

        return parameters
    }

    func materialize(_ page: [ItemPatch], pageState: LibraryPageState) throws -> [ItemEntry] {
        try page.compactMap { patch in
            if let type = patch.value.collectionType, !CollectionType.supportedCases.contains(type) {
                return nil
            }
            guard let record = try pageState.userSession.items.merge(patch, token: pageState.itemRequest) else {
                return nil
            }

            return ItemEntry(
                item: record,
                occurrence: patch.value.playlistItemID,
                grouping: patch.value.type == .collectionFolder ? .folders : nil
            )
        }
    }

    func includes(_ element: ItemEntry, environment: Environment) -> Bool {
        element.item.confirmedUserData?.matches(environment.filters.traits) != false
    }

    func shouldRefreshForUserDataChange(environment: Environment) -> Bool {
        environment.filters.traits.contains {
            switch $0 {
            case .isFavorite, .isPlayed, .isUnplayed, .isResumable, .likes, .dislikes, .isFavoriteOrLikes: true
            default: false
            }
        } || environment.filters.sortBy.contains {
            switch $0 {
            case .datePlayed, .playCount, .isUnplayed, .isPlayed, .isFavoriteOrLiked, .seriesDatePlayed: true
            default: false
            }
        }
    }

    private func attachFilters(
        to parameters: Paths.GetItemsParameters,
        using filters: ItemFilterCollection
    ) -> Paths.GetItemsParameters {
        var parameters = parameters
        parameters.audioLanguages = filters.audioLanguages.map(\.value)
        parameters.filters = filters.traits
        parameters.genres = filters.genres.map(\.value)
        parameters.officialRatings = filters.officialRatings.map(\.value)
        parameters.sortBy = filters.sortBy
        parameters.sortOrder = filters.sortOrder
        parameters.subtitleLanguages = filters.subtitleLanguages.map(\.value)
        parameters.tags = filters.tags.map(\.value)
        parameters.years = filters.years.compactMap { Int($0.value) }

        parameters.isMovie = filters.categories.contains(.movies) ? true : nil
        parameters.isSeries = filters.categories.contains(.series) ? true : nil
        parameters.isNews = filters.categories.contains(.news) ? true : nil
        parameters.isKids = filters.categories.contains(.kids) ? true : nil
        parameters.isSports = filters.categories.contains(.sports) ? true : nil

        if let query = filters.query {
            parameters.searchTerm = query
        }

        if filters.itemTypes.isNotEmpty {
            parameters.includeItemTypes = filters.itemTypes
        }

        if let letter = filters.letter.first {
            if letter.value == "#" {
                parameters.nameLessThan = "A"
            } else {
                parameters.nameStartsWith = letter.value
            }
        }

        return parameters
    }

    private func attachPage(
        to parameters: Paths.GetItemsParameters,
        pageState: LibraryPageState
    ) -> Paths.GetItemsParameters {
        var parameters = parameters
        parameters.limit = pageState.pageSize
        parameters.startIndex = pageState.pageOffset
        return parameters
    }
}

private struct ItemLibraryBody<Content: View>: View {

    @Default(.Customization.Library.enabledDrawerFilters)
    private var enabledDrawerFilters

    @Router
    private var router

    private let content: Content
    private let filterViewModel: FilterViewModel
    private let viewModel: PagingLibraryViewModel<ItemLibrary>

    private var filterTypes: [ItemFilterType] {
        enabledDrawerFilters.filter { !filterViewModel.staticFilters.containsFilters(ofType: $0) }
    }

    init(
        filterViewModel: FilterViewModel,
        viewModel: PagingLibraryViewModel<ItemLibrary>,
        @ContentBuilder content: () -> Content
    ) {
        self.filterViewModel = filterViewModel
        self.viewModel = viewModel
        self.content = content()
    }

    @ContentBuilder
    var body: some View {
        content
            .onFirstAppear {
                Task {
                    await filterViewModel.getQueryFilters()
                }
            }
            .onChange(of: filterViewModel.currentFilters) {
                rememberFilters(from: filterViewModel.currentFilters)
            }
            .task {
                await DebouncedObservation.run(
                    { [filterViewModel] in
                        filterViewModel.staticFilters.union(filterViewModel.currentFilters)
                    },
                    for: .seconds(1)
                ) { [viewModel] filters in
                    guard viewModel.environment.filters != filters else { return }

                    viewModel.environment.filters = filters
                }
            }
            .onChange(of: viewModel.environment.grouping) { _, grouping in
                guard viewModel.library.useRememberedGrouping,
                      let grouping,
                      Defaults[.Customization.Library.rememberLayout]
                else { return }

                StoredValues[
                    .User.libraryGrouping(id: viewModel.library.parent.pagingLibraryID, default: grouping)
                ] = grouping
            }
            #if os(tvOS)
            .filterBar(
                viewModel: filterViewModel,
                types: filterTypes
            )
            #endif
            .letterPickerBar(filterViewModel: filterViewModel)
            #if os(tvOS)
            .background(alignment: .top) {
                if !router.isRootOfPath {
                    FocusedPosterCinematicBackgroundView()
                }
            }
            #else
            .navigationBarFilterDrawer(
                viewModel: filterViewModel,
                types: filterTypes
            )
            #endif
    }

    private func rememberFilters(from filters: ItemFilterCollection) {
        guard viewModel.library.useRememberedFilters,
              let id = viewModel.library.parent.id,
              Defaults[.Customization.Library.rememberFilters],
              filterViewModel.libraryItemTypes.isEmpty
        else { return }

        StoredValues[.User.libraryFilters(parentID: id)] = filters.mutating(\.query, with: nil)
    }
}
