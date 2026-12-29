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

    #if os(iOS)
    @State
    private var isSearchPresented = false
    #endif
    @State
    private var viewModel = SearchViewModel()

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
        VStack(spacing: 20) {
            ForEach(viewModel.suggestions) { item in
                Button {
                    viewModel.query = item.displayTitle
                } label: {
                    item.displayText
                }
                #if os(tvOS)
                .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                #endif
            }
        }
        .multilineTextAlignment(.center)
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
        .defaultScrollAnchor(viewLayout.isLarge || viewModel.canSearch ? .top : .center, for: .alignment)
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
        #if os(iOS)
        .searchable(
            text: $viewModel.query,
            isPresented: $isSearchPresented,
            placement: searchPlacement,
            prompt: L10n.search
        )
        .background {
            SearchDismissalObserver {
                isSearchPresented = false
                isSearchFocused = false
                viewModel.query = ""
            }
        }
        #else
        .searchable(
            text: $viewModel.query,
            placement: searchPlacement,
            prompt: L10n.search
        )
        #endif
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
