//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

struct SearchView: View {

    @AdaptiveLayout
    private var viewLayout

    @Default(.Customization.Search.enabledDrawerFilters)
    private var enabledDrawerFilters

    @FocusState
    private var isSearchFocused: Bool

    @State
    private var viewModel = SearchViewModel()

    @Router
    private var router

    @StateObject
    private var focusCoordinator: FocusCoordinator = .init()

    @TabItemSelected
    private var tabItemSelected

    private var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
        viewLayout.isRegularWidth ? .automatic : .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }

    @ContentBuilder
    private var suggestionsView: some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: viewLayout.posterMinimumWidth(for: .portrait)),
                    spacing: viewLayout.itemSpacing,
                    alignment: .top
                ),
            ],
            spacing: viewLayout.itemSpacing
        ) {
            ForEach(viewModel.suggestions) { item in
                PosterButton(
                    item: item,
                    displayType: .portrait
                ) { namespace in
                    item.libraryDidSelectElement(router: router, in: namespace)
                }
            }
        }
        .edgePadding(.horizontal)
    }

    @ContentBuilder
    private var results: some View {
        switch viewModel.state {
        case .error:
            viewModel.error.map(ErrorView.init)

        case .initial:
            if !viewModel.canSearch {
                suggestionsView
            } else if viewModel.isEmpty {
                Text(L10n.noResults)
            } else {
                ContentGroupVStack(groups: viewModel.itemContentGroupViewModel.groups)
            }

        case .searching:
            ProgressView()
        }
    }

    @ContentBuilder
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                #if os(tvOS)
                if enabledDrawerFilters.isNotEmpty {
                    SearchFilters(types: enabledDrawerFilters, viewModel: viewModel.filterViewModel)
                }
                #endif

                results
                    .frame(maxWidth: .infinity)
                    .focusSection()
            }
        }
        .ignoresSafeArea(edges: viewLayout.scrollContentEdges(extendsTop: false))
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.linear(duration: 0.2), value: viewModel.state)
        .ignoresSafeArea(.keyboard)
        .navigationTitle(L10n.search)
        .toolbarTitleDisplayMode(.inline)
        .onReceive(tabItemSelected) { event in
            if event.isRepeat, event.isRoot {
                isSearchFocused = true
            }
        }
        .onFirstAppear {
            viewModel.getSuggestions()
        }
        .searchable(
            text: $viewModel.query,
            placement: searchPlacement,
            prompt: L10n.search
        )
        .searchFocused($isSearchFocused)
        .environmentObject(focusCoordinator)
        #if os(tvOS)
        .modifier(SearchSafeAreaModifier())
        #endif
        #if os(iOS)
        .navigationBarFilterDrawer(
            viewModel: viewModel.filterViewModel,
            types: enabledDrawerFilters
        )
        #endif
    }
}

#if os(tvOS)
private struct SearchFilters: View {

    @AdaptiveLayout
    private var viewLayout

    @FocusState
    private var focus: FilterTrack.FocusTarget?

    let types: [ItemFilterType]
    let viewModel: FilterViewModel

    @ContentBuilder
    var body: some View {
        let availableTypes = viewModel.availableFilterTypes(from: types)

        ScrollView(.horizontal) {
            HStack(spacing: 20) {
                FilterTrack(focus: $focus, types: availableTypes, viewModel: viewModel)
            }
        }
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
        .frame(height: FilterTrack.metrics(for: viewLayout).minimumHeight)
        .coordinatedFocusScope(
            $focus,
            values: availableTypes.map(FilterTrack.FocusTarget.filter)
                .appending(.options, if: viewModel.hasFilterOptions)
        )
        .edgePadding(.horizontal)
        .padding(.vertical, viewLayout.itemSpacing)
    }
}
#endif
