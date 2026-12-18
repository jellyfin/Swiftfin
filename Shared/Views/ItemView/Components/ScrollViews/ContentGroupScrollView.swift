//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CollectionHStack
import JellyfinAPI
import SwiftUI

// TODO: tvOS black background if not enhanced?

extension ItemView {

    struct ContentGroupScrollView: View {

        @Environment(\.frameForParentView)
        private var frameForParentView

        @AdaptiveLayout
        private var viewLayout

        @ObservedObject
        var provider: ItemContentGroupProvider

        let groups: [any ContentGroup]
        let isEnhanced: Bool

        private var backgroundImageItem: BaseItemDto {
            if provider.item.type == .person || provider.item.type == .musicArtist,
               let randomItem = provider.randomBackdropItem {
                randomItem
            } else {
                provider.item
            }
        }

        @ContentBuilder
        private var background: some View {
            AlternateLayoutView {
                Color.clear
            } content: {
                ImageView(backgroundImageItem.imageSources(
                    for: .landscape,
                    environment: .init(maxWidth: 1920)
                ))
                .failure {
                    Color.black
                }
                .aspectRatio(contentMode: .fill)
            }
            .accessibilityHidden(true)
            .overlay {
                HeaderFocusMaterial()
            }
        }

        @ContentBuilder
        private var scrollView: some View {
            ScrollView {
                ContentGroupVStack(groups: groups)
                    .edgePadding(.bottom)
                    .padding(.top, isEnhanced ? 0 : (frameForParentView[.tabView]?.safeAreaInsets.top ?? 0))
            }
        }

        @ContentBuilder
        var body: some View {
            ZStack {
                if viewLayout.isLarge, isEnhanced {
                    background
                        .ignoresSafeArea()
                }

                Group {
                    #if os(tvOS)
                    CollectionHStackFocusScope {
                        scrollView
                            .scrollClipDisabled()
                    }
                    #else
                    scrollView
                    #endif
                }
                .trackingFrame(for: .scrollView)
                .ignoresSafeArea(.container, edges: viewLayout.value(standard: [], large: isEnhanced ? .all : [.horizontal, .top]))
                .scrollIndicators(.hidden)
            }
        }
    }

    private struct HeaderFocusMaterial: View {

        @EnvironmentObject
        private var focusCoordinator: FocusCoordinator

        private var isHeaderFocused: Bool {
            focusCoordinator.lastFocusedIDs.contains(Component.header)
        }

        @ContentBuilder
        var body: some View {
            Rectangle()
                .fill(Material.regular)
                .mask(gradient: .linear) {
                    if isHeaderFocused {
                        (location: 0.3, opacity: 0)
                    } else {
                        (location: 0, opacity: 1)
                    }

                    (location: 1, opacity: 1)
                }
                .animation(.linear(duration: 0.2), value: isHeaderFocused)
        }
    }
}
