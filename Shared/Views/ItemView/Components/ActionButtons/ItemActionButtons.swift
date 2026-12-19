//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

private struct ItemActionButtonLabelStyle: LabelStyle {

    @AdaptiveLayout
    private var viewLayout

    @Environment(\.isSelected)
    private var isSelected

    var activeColor: Color?

    private var iconSize: CGFloat {
        viewLayout.value(standard: 24, large: 40)
    }

    private var tint: Color {
        guard isSelected, let activeColor else {
            return .gray.opacity(0.15)
        }

        return activeColor
    }

    private var foregroundColor: Color {
        guard isSelected, let activeColor else {
            return .primary
        }

        return activeColor.overlayColor
    }

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration)
            .labelStyle(.iconOnly)
            .font(.system(size: viewLayout.value(standard: 20, large: 30)))
            .frame(width: iconSize, height: iconSize)
            .padding(viewLayout.value(standard: 8, large: 16))
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .backport
            .glassEffect(
                .regular.selection(
                    tint: tint,
                    foregroundColor: foregroundColor
                ),
                in: .capsule
            )
    }
}

struct ItemActionButtons: View {

    @AdaptiveLayout
    private var viewLayout

    static let maximumButtons = 4

    @ObservedObject
    var provider: ItemContentGroupProvider

    let buttons: [ItemActionButton]
    let overflowButtons: [ItemActionButton]
    let menuButtons: [ItemActionButton]
    let focusedButton: FocusState<String?>.Binding

    private static func hasTrailers(
        for provider: ItemContentGroupProvider,
        enabledTrailers: TrailerSelection
    ) -> Bool {
        if enabledTrailers.contains(.local), provider.localTrailers.isNotEmpty {
            return true
        }

        if enabledTrailers.contains(.external), provider.item.remoteTrailers?.isNotEmpty == true {
            return true
        }

        return false
    }

    private static func isAvailable(
        _ button: ItemActionButton,
        for provider: ItemContentGroupProvider,
        enabledTrailers: TrailerSelection,
        isDownloadsEnabled: Bool
    ) -> Bool {
        switch button {
        case .played:
            provider.item.canBePlayed
        case .favorited:
            provider.item.canBeFavorited
        case .trailers:
            hasTrailers(for: provider, enabledTrailers: enabledTrailers)
        case .playback:
            provider.item.presentPlayButton && provider.playbackIntent?.mediaSource != nil
        case .shuffle:
            provider.item.canShuffle
        case .record:
            provider.item.canBeRecorded
        case .refresh:
            provider.item.canEditMetadata
        case .subtitles:
            provider.item.canEditSubtitles
        case .delete:
            provider.item.canDelete == true
        #if os(iOS)
        case .editMetadata:
            provider.item.canEditMetadata
        case .download:
            isDownloadsEnabled && provider.userSession?.downloadManager.isAvailable(for: provider.item) == true
        #endif
        }
    }

    static func resolvedButtons(
        bar: [ItemActionButton],
        menu: [ItemActionButton],
        for provider: ItemContentGroupProvider,
        enabledTrailers: TrailerSelection,
        isDownloadsEnabled: Bool
    ) -> (visible: [ItemActionButton], overflow: [ItemActionButton], menu: [ItemActionButton]) {
        func isAvailable(_ button: ItemActionButton) -> Bool {
            Self.isAvailable(button, for: provider, enabledTrailers: enabledTrailers, isDownloadsEnabled: isDownloadsEnabled)
        }

        let bar = bar.filter(isAvailable)
        let menu = menu.filter(isAvailable)

        let hasBarMenu = ViewLayout.platformDefault.isLarge && (menu.isNotEmpty || bar.count > maximumButtons)
        let visible = Array(bar.prefix(hasBarMenu ? maximumButtons - 1 : maximumButtons))
        let overflow = Array(bar.dropFirst(visible.count))

        return (
            visible: visible,
            overflow: overflow,
            menu: menu.subtracting(overflow)
        )
    }

    @ContentBuilder
    static func view(for button: ItemActionButton, provider: ItemContentGroupProvider) -> some View {
        Group {
            switch button {
            case .played:
                Played()
            case .favorited:
                Favorited()
            case .trailers:
                Trailers()
            case .playback:
                Playback()
            case .shuffle:
                Shuffle()
            case .record:
                Record()
            case .refresh:
                Refresh()
            case .subtitles:
                Subtitles()
            case .delete:
                Delete()
            #if os(iOS)
            case .editMetadata:
                Edit()
            case .download:
                if let manager = provider.userSession?.downloadManager {
                    Download(manager: manager, provider: provider)
                }
            #endif
            }
        }
        .symbolRenderingMode(.monochrome)
        .foregroundStyle(.primary, .secondary)
    }

    @ContentBuilder
    var body: some View {
        let hasBarMenu = viewLayout.isLarge && (overflowButtons.isNotEmpty || menuButtons.isNotEmpty)

        if buttons.isNotEmpty || hasBarMenu {
            HStack(alignment: .center, spacing: viewLayout.value(standard: 8, large: 24)) {
                ForEach(buttons) { button in
                    Self.view(for: button, provider: provider)
                        .labelStyle(ItemActionButtonLabelStyle(activeColor: button.activeColor))
                        .coordinatedFocus(button.id, selection: focusedButton)
                }

                if hasBarMenu {
                    Menu {
                        MenuContent(
                            provider: provider,
                            buttons: overflowButtons,
                            menuButtons: menuButtons
                        )
                    } label: {
                        Label(L10n.menu, systemImage: "ellipsis")
                    }
                    .menuStyle(.button)
                    .labelStyle(ItemActionButtonLabelStyle())
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.primary, .secondary)
                    .coordinatedFocus(ItemView.Component.menu, selection: focusedButton)
                }
            }
            .focusSection()
            .defaultFocus(
                focusedButton,
                buttons.first?.id ?? ItemView.Component.menu,
                priority: .userInitiated
            )
            .frame(height: viewLayout.controlHeight)
            .environmentObject(provider)
            .buttonBorderShape(.capsule)
            .buttonStyle(BasicHoverButtonStyle())
            .font(.title3)
            .fontWeight(.semibold)
        }
    }
}

extension ItemActionButtons {

    @MainActor
    struct Configuration: DynamicProperty {

        @StoredValue(.User.enabledTrailers)
        private var enabledTrailers: TrailerSelection

        @Default(.Customization.itemBarActionButtons)
        private var barActionButtons
        @Default(.Customization.itemMenuActionButtons)
        private var menuActionButtons
        @Default(.Experimental.downloads)
        private var isDownloadsEnabled

        func resolvedButtons(
            for provider: ItemContentGroupProvider
        ) -> (visible: [ItemActionButton], overflow: [ItemActionButton], menu: [ItemActionButton]) {
            ItemActionButtons.resolvedButtons(
                bar: barActionButtons,
                menu: menuActionButtons,
                for: provider,
                enabledTrailers: enabledTrailers,
                isDownloadsEnabled: isDownloadsEnabled
            )
        }
    }

    struct MenuContent: View {

        @ObservedObject
        var provider: ItemContentGroupProvider

        let buttons: [ItemActionButton]
        let menuButtons: [ItemActionButton]

        @ContentBuilder
        var body: some View {
            Group {
                ForEach(buttons) { button in
                    ItemActionButtons.view(for: button, provider: provider)
                }

                if buttons.isNotEmpty, menuButtons.isNotEmpty {
                    Divider()
                }

                ForEach(menuButtons) { button in
                    ItemActionButtons.view(for: button, provider: provider)
                }
            }
            .environmentObject(provider)
            .withViewContext(.isInMenu)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.primary)
        }
    }
}
