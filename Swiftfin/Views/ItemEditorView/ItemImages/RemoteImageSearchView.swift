//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CollectionVGrid
import JellyfinAPI
import SwiftUI

struct RemoteImageSearchView: View {

    @AdaptiveLayout
    private var viewLayout

    @Router
    private var router

    @State
    private var remoteImageInfoViewModel: RemoteImageInfoViewModel

    private let viewModel: ItemImageViewModel

    private var imageType: ImageType {
        remoteImageInfoViewModel.remoteImageLibrary.library.imageType
    }

    private var layout: CollectionVGridLayout {
        .minWidth(
            posterType == .landscape ? 170 : 120,
            itemSpacing: viewLayout.itemSpacing,
            lineSpacing: viewLayout.itemSpacing
        )
    }

    private var posterType: PosterDisplayType {
        imageType.posterDisplayType(for: viewModel.item.type)
    }

    init(viewModel: ItemImageViewModel, imageType: ImageType) {
        self.viewModel = viewModel
        self.remoteImageInfoViewModel = .init(
            itemID: viewModel.item.id ?? "unknown",
            imageType: imageType
        )
    }

    @ContentBuilder
    var body: some View {
        ImageElementsView(
            itemImageViewModel: viewModel,
            layout: layout,
            posterType: posterType,
            viewModel: remoteImageInfoViewModel.remoteImageLibrary
        )
        .toolbarTitleDisplayMode(.inline)
        .navigationTitle(imageType.displayTitle.localizedCapitalized)
        .navigationBarBackButtonHidden(viewModel.background.is(.updating))
        .navigationBarMenuButton(isLoading: viewModel.background.is(.updating)) {
            ImageProvidersMenuContent(viewModel: remoteImageInfoViewModel)
        }
        .navigationBarCloseButton {
            router.dismiss()
        }
        .onFirstAppear {
            remoteImageInfoViewModel.refresh()
        }
        .refreshable {
            remoteImageInfoViewModel.refresh()
        }
        .onReceive(viewModel.events) { event in
            if case .updated = event {
                router.dismiss()
            }
        }
    }
}

extension RemoteImageSearchView {

    private struct ImageElementsView: View {

        @Router
        private var router

        let itemImageViewModel: ItemImageViewModel
        let layout: CollectionVGridLayout
        let posterType: PosterDisplayType
        let viewModel: PagingLibraryViewModel<RemoteImageLibrary>

        @ContentBuilder
        private var gridView: some View {
            if viewModel.elements.isEmpty {
                ContentUnavailableView(
                    L10n.noResults.localizedCapitalized,
                    systemImage: "photo"
                )
            } else {
                CollectionVGrid(
                    uniqueElements: viewModel.elements,
                    layout: layout
                ) { image in
                    imageButton(image)
                }
                .onReachedBottomEdge(offset: .offset(300)) {
                    viewModel.getNextPage()
                }
            }
        }

        @ContentBuilder
        private func imageButton(_ image: RemoteImageInfo) -> some View {
            PosterButton(
                item: image,
                displayType: posterType
            ) { namespace in
                router.route(
                    to: .remoteImageDetail(
                        viewModel: itemImageViewModel,
                        remoteImageInfo: image
                    ),
                    in: namespace
                )
            }
        }

        @ContentBuilder
        var body: some View {
            ZStack {
                switch viewModel.state {
                case .content:
                    gridView
                case .initial, .refreshing:
                    ProgressView()
                case .error:
                    viewModel.error.map(ErrorView.init)
                }
            }
            .animation(.linear(duration: 0.1), value: viewModel.state)
        }
    }

    private struct ImageProvidersMenuContent: View {

        let viewModel: RemoteImageInfoViewModel

        @ContentBuilder
        var body: some View {
            @Bindable
            var remoteImagesViewModel = viewModel.remoteImageLibrary
            let providersViewModel = viewModel.remoteImageProvidersLibrary

            Group {
                Toggle(
                    L10n.allLanguages,
                    isOn: $remoteImagesViewModel.environment.includeAllLanguages
                )

                if providersViewModel.elements.isNotEmpty {
                    Picker(selection: $remoteImagesViewModel.environment.provider) {
                        Text(L10n.all)
                            .tag(nil as String?)

                        ForEach(providersViewModel.elements) { provider in
                            Text(provider.name ?? L10n.unknown)
                                .tag(provider.name)
                        }
                    } label: {
                        Text(L10n.provider)
                        Text(remoteImagesViewModel.environment.provider ?? L10n.all)
                    }
                    .pickerStyle(.menu)
                }
            }
            .onChange(of: remoteImagesViewModel.environment) {
                remoteImagesViewModel.refresh()
            }
        }
    }
}
