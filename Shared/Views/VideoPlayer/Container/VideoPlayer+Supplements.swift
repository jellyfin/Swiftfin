//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.UIContainerViewController {

    struct SupplementContainerView: View {

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @AdaptiveLayout
        private var viewLayout

        @FocusState
        private var focusedElement: String?

        #if os(iOS)
        @ContentBuilder
        private var closeButton: some View {
            Button {
                viewState.selectedSupplementID = nil
                UIDevice.impact(.light)
            } label: {
                Label(L10n.close, systemImage: "chevron.down")
            }
            .modifier(
                VideoPlayer.PlaybackControls.OverlayBarButtonStyleModifier()
            )
        }
        #endif

        private var defaultTabFocus: String? {
            viewState.selectedSupplementID ?? viewState.supplements.first?.id
        }

        private var focusedSupplementID: String? {
            guard viewState.visibleElements.contains(.supplements) else { return nil }

            return viewState.supplements
                .first {
                    $0.id == focusedElement
                }?.id
        }

        @ContentBuilder
        private func supplementContainer(for supplement: some VideoPlayerSupplement) -> some View {
            AlternateLayoutView(alignment: .topLeading) {
                Color.clear
            } content: {
                supplement
                    .coordinatedFocus(ViewState.Focus.supplementContent(supplement.id))
                    .padding(.top, viewLayout.supplementContentSpacing)
            }
            .environment(viewState)
            .environmentObject(viewState.focusCoordinator)
            .environment(mediaSession)
            #if os(iOS)
            .background {
                GestureView()
                    .environment(\.panGestureDirection, .vertical)
            }
            #endif
        }

        @ContentBuilder
        private var tabButtons: some View {
            AlternateLayoutView {
                // swiftlint:disable:next hard_coded_display_string
                Button("Hidden") {}
                    .frame(maxWidth: .infinity)
                    #if os(iOS)
                    .frame(minHeight: viewState.isPresentingFullScreenSupplement ? viewLayout.toolbarButtonSize : nil)
                    #endif
                    .disabled(true)
            } content: {
                HStack(spacing: viewLayout.supplementButtonSpacing) {
                    #if os(iOS)
                    if viewState.isPresentingFullScreenSupplement {
                        closeButton
                    }
                    #endif

                    SelectionTrack(
                        viewState.supplements,
                        id: \.id,
                        title: \.displayTitle,
                        selection: viewState.selectedSupplementID,
                        focus: $focusedElement,
                        spacing: viewLayout.supplementButtonSpacing
                    ) { supplement in
                        if viewLayout.isLarge {
                            viewState.selectedSupplementID = supplement.id
                        } else {
                            viewState.selectedSupplementID = viewState.selectedSupplementID == supplement.id ? nil : supplement.id
                            UIDevice.impact(.light)
                        }
                    }
                    .coordinatedFocus(ViewState.Focus.supplementTabs)
                }
                .scrollIfLargerThanContainer(axes: .horizontal, alignment: .leading)
            }
            #if os(tvOS)
            .edgePadding(.horizontal)
                // Menu dismissal can restore a tab before the content finishes appearing.
                // Keep tabs out of the focus engine until the requested control receives focus.
                .disabled(viewState.isSupplementFocusPending)
                .defaultFocus(
                    $focusedElement,
                    defaultTabFocus,
                    priority: .userInitiated
                )
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .up, viewState.isPresentingSupplement {
                        viewState.selectedSupplementID = nil
                    }
                }
            #else
                .padding(.leading, max(viewState.supplementInsets.leading, viewLayout.edgePadding))
                .padding(.trailing, max(viewState.supplementInsets.trailing, viewLayout.edgePadding))
            #endif
            .buttonStyle(.capsule)
            .controlSize(viewLayout.value(standard: .large, large: .regular))
            .lineLimit(1)
            .foregroundStyle(.white)
        }

        @ContentBuilder
        var body: some View {
            ZStack {
                #if os(iOS)
                GestureView()
                    .environment(
                        \.panGestureDirection,
                        viewState.supplements.isEmpty ? [] : (viewState.presentationControllerShouldDismiss ? .up : .vertical)
                    )
                #endif

                VStack(alignment: .leading, spacing: 0) {
                    tabButtons

                    SupplementTabView(
                        data: viewState.supplements,
                        selection: Binding(
                            get: { viewState.selectedSupplementID },
                            set: { viewState.selectedSupplementID = $0 }
                        )
                    ) { supplement in
                        supplementContainer(for: supplement)
                            .eraseToAnyView()
                    }
                    #if os(tvOS)
                    .onSelectionPresented { id in
                            viewState.focusSupplementIfNeeded(id)
                        }
                        .onFocusExit(.up, perform: viewState.singleSupplement == nil ? nil : {
                            viewState.selectedSupplementID = nil
                        })
                    #endif
                    .animation(.linear(duration: 0.25)) { content in
                        content.isVisible(viewState.isPresentingSupplement)
                    }
                    .enabled(viewState.isPresentingSupplement)
                }
                .isVisible(viewState.visibleElements.contains(.supplements))
                .enabled(viewState.visibleElements.contains(.supplements))
                .padding(.top, viewLayout.edgeInsets.bottom / (viewLayout.isLarge ? 2 : 1))
                .animation(.linear(duration: 0.25), value: viewState.isPresentingControls)
                .animation(.linear(duration: 0.1), value: viewState.isScrubbing)
                .animation(.bouncy(duration: 0.25, extraBounce: 0.1), value: viewState.supplements.map(\.id))
            }
            .withViewContext(.isOverComplexContent)
            #if os(tvOS)
            .task(id: focusedSupplementID) {
                let previousSelection = viewState.selectedSupplementID
                guard !viewState.isSupplementFocusPending,
                      let id = focusedSupplementID,
                      id != previousSelection
                else { return }

                if previousSelection != nil {
                    do {
                        try await Task.sleep(for: .milliseconds(500))
                    } catch {
                        return
                    }
                }

                guard !Task.isCancelled,
                      !viewState.isSupplementFocusPending,
                      focusedSupplementID == id,
                      viewState.selectedSupplementID == previousSelection
                else { return }

                viewState.selectedSupplementID = id
            }
            #endif
            #if os(iOS)
            .environment(
                \.panAction,
                .init(
                    action: {
                        viewState.containerView?.handlePanGesture(
                            translation: $0,
                            velocity: $1,
                            location: $2,
                            unitPoint: $3,
                            state: $4
                        )
                    }
                )
            )
            .environment(
                \.tapGestureAction,
                .init(
                    action: {
                        viewState.containerView?.handleTapGesture(
                            location: $0,
                            unitPoint: $1,
                            count: $2
                        )
                    }
                )
            )
            #endif
        }
    }
}
