//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls {

    struct OverlayMenuStyle: MenuStyle {

        @ContentBuilder
        func makeBody(configuration: Configuration) -> some View {
            Menu(configuration)
                .menuStyle(.button)
                .buttonStyle(OverlayButtonStyle(isMenu: true))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.primary, .secondary)
        }
    }

    struct OverlayBarButtonStyleModifier: ViewModifier {

        @AdaptiveLayout
        private var viewLayout

        @Namespace
        private var glassNamespace

        var sizing: OverlayButtonStyle.Sizing = .toolbar

        @ContentBuilder
        func body(content: Content) -> some View {
            Group {
                if #available(iOS 26.0, tvOS 26.0, *), UIDevice.supportsLiquidGlass {
                    GlassEffectContainer(spacing: 8) {
                        content
                            .glassEffectUnion(
                                id: sizing == .toolbar && !viewLayout.isLarge ? "toolbar" : nil,
                                namespace: glassNamespace
                            )
                    }
                } else {
                    content
                }
            }
            .font(viewLayout.playerButtonMetrics.font)
            .buttonStyle(OverlayButtonStyle(sizing: sizing))
            .menuStyle(OverlayMenuStyle())
            #if os(iOS)
            .if(sizing == .playback) { view in
                view.background { EmptyHitTestView() }
            }
            #endif
        }
    }

    struct OverlayButtonStyle: ButtonStyle {

        enum Sizing {

            case toolbar
            case playback
        }

        @AdaptiveLayout
        private var viewLayout

        @Environment(\.isEnabled)
        private var isEnabled
        @Environment(\.isFocused)
        private var isFocused
        #if os(iOS)
        @Environment(\.verticalSizeClass)
        private var verticalSizeClass
        #endif

        @Environment(ViewState.self)
        private var viewState

        @State
        private var interactionID = UUID()

        var sizing: Sizing = .toolbar
        var isMenu: Bool = false

        private var labelSize: CGFloat? {
            switch sizing {
            case .toolbar: viewLayout.playerButtonMetrics.contentSize
            case .playback: nil
            }
        }

        private var padding: CGFloat {
            switch sizing {
            case .toolbar: viewLayout.playerButtonMetrics.padding
            case .playback: 0
            }
        }

        private var interaction: ViewState.Interaction {
            isMenu ? .menu(interactionID) : .button(interactionID)
        }

        @ContentBuilder
        func makeBody(configuration: Configuration) -> some View {
            styledLabel(configuration)
                #if os(iOS)
                    .contentShape(.interaction, Rectangle())
                #else
                    .contentShape(.circle)
                #endif
                .onChange(of: configuration.isPressed) {
                    // Button menus remain pressed through their nested menu hierarchy.
                    viewState.setInteraction(interaction, active: configuration.isPressed)
                }
                .onDisappear {
                    viewState.setInteraction(interaction, active: false)
                }
        }

        @ContentBuilder
        private func label(_ configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(
                    isEnabled ? isFocused ? AnyShapeStyle(Color.black) : AnyShapeStyle(HierarchicalShapeStyle.primary) :
                        AnyShapeStyle(Color.gray)
                )
                .labelStyle(.iconOnly)
                .if(sizing == .toolbar) { label in
                    #if os(iOS)
                    label
                        .font(UIDevice.supportsLiquidGlass ? .body.weight(.medium) : .body)
                        .imageScale(UIDevice.supportsLiquidGlass || verticalSizeClass != .compact ? .large : .medium)
                        .dynamicTypeSize(.large ... .xxLarge)
                    #else
                    label.imageScale(.small)
                    #endif
                }
                // Menu's outer frame does not size the styled label or its focus surface.
                .frame(width: labelSize, height: labelSize)
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
        }

        @ContentBuilder
        private func styledLabel(_ configuration: Configuration) -> some View {
            if #available(iOS 26.0, tvOS 26.0, *), UIDevice.supportsLiquidGlass {
                label(configuration)
                    .padding(padding)
                    .glassEffect(.regular.tint(isFocused ? .white : nil).interactive(isEnabled), in: .capsule)
            } else {
                legacyLabel(configuration)
            }
        }

        @ContentBuilder
        private func legacyLabel(_ configuration: Configuration) -> some View {
            label(configuration)
                .scaleEffect(configuration.isPressed && sizing == .toolbar ? 0.8 : 1)
                .opacity(configuration.isPressed && sizing == .playback ? 0.6 : 1)
                .animation(.bouncy(duration: 0.25, extraBounce: 0.25), value: configuration.isPressed)
                .padding(padding / 2)
                .animation(nil, value: configuration.isPressed)
                .background {
                    Circle()
                        .foregroundStyle(Color.white.opacity(configuration.isPressed ? 0.25 : isFocused ? 1 : 0))
                        .scaleEffect(configuration.isPressed ? 1 : 0.9)
                }
                .animation(.linear(duration: 0.1).delay(configuration.isPressed ? 0.2 : 0), value: configuration.isPressed)
                .padding(padding / 2)
                #if os(tvOS)
                .backport
                .glassEffect(.regular.tint(isFocused ? .white : nil), in: .circle)
                #else
                .if(sizing == .playback) { label in
                    label.backport.glassEffect(.regular, in: .circle)
                }
                #endif
        }
    }
}
