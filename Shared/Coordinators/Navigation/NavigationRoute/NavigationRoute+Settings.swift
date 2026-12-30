//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import PulseUI
import SwiftUI

extension NavigationRoute {

    static func actionBarButtonSelector(selection: Binding<[VideoPlayerActionButton]>) -> NavigationRoute {
        NavigationRoute(id: "actionBarButtonSelector") {
            OrderedSectionSelectorView(
                L10n.barButtons.localizedCapitalized,
                selection: selection.supported(),
                sources: VideoPlayerActionButton.supportedCases
            )
        }
    }

    static func actionMenuButtonSelector(selection: Binding<[VideoPlayerActionButton]>) -> NavigationRoute {
        NavigationRoute(id: "actionMenuButtonSelector") {
            OrderedSectionSelectorView(
                L10n.menuButtons.localizedCapitalized,
                selection: selection.supported(),
                sources: VideoPlayerActionButton.supportedCases
            )
        }
    }

    static func itemActionBarButtonSelector(selection: Binding<[ItemActionButton]>) -> NavigationRoute {
        NavigationRoute(id: "itemActionBarButtonSelector") {
            OrderedSectionSelectorView(L10n.barButtons.localizedCapitalized, selection: selection, sources: ItemActionButton.allCases)
        }
    }

    static func itemActionMenuButtonSelector(selection: Binding<[ItemActionButton]>) -> NavigationRoute {
        NavigationRoute(id: "itemActionMenuButtonSelector") {
            OrderedSectionSelectorView(L10n.menuButtons.localizedCapitalized, selection: selection, sources: ItemActionButton.allCases)
        }
    }

    static func supplementSelector(selection: Binding<[VideoPlayerSupplementType]>) -> NavigationRoute {
        NavigationRoute(id: "supplementSelector") {
            OrderedSectionSelectorView(
                L10n.supplements.localizedCapitalized,
                selection: selection,
                sources: VideoPlayerSupplementType.allCases,
                removable: VideoPlayerSupplementType.allCases.subtracting(VideoPlayerSupplementType.supportedCases)
            )
        }
    }

    #if os(iOS)
    static var adminDashboard: NavigationRoute {
        NavigationRoute(
            id: "adminDashboard"
        ) {
            AdminDashboardView()
        }
    }
    #endif

    static var createDeviceProfile: NavigationRoute {
        NavigationRoute(
            id: "createDeviceProfile",
            style: .sheet
        ) {
            CustomDeviceProfilesView.EditDeviceProfileView(profile: nil)
                .navigationTitle(L10n.customProfile.localizedCapitalized)
        }
    }

    static var customDeviceProfilesSettings: NavigationRoute {
        NavigationRoute(
            id: "customDeviceProfilesSettings"
        ) {
            CustomDeviceProfilesView()
        }
    }

    static var customizeSettingsView: NavigationRoute {
        NavigationRoute(
            id: "customizeSettingsView"
        ) {
            CustomizeSettingsView()
        }
    }

    #if DEBUG
    static var debugSettings: NavigationRoute {
        NavigationRoute(
            id: "debugSettings"
        ) {
            DebugSettingsView()
        }
    }
    #endif

    static func editDeviceProfile(profile: Binding<CustomDeviceProfile>) -> NavigationRoute {
        NavigationRoute(
            id: "editDeviceProfile",
            style: .sheet
        ) {
            CustomDeviceProfilesView.EditDeviceProfileView(profile: profile)
                .navigationTitle(L10n.customProfile.localizedCapitalized)
        }
    }

    private static var profileSelectionStyle: TransitionStyle {
        UIDevice.isTV ? .fullscreen : .push(.automatic)
    }

    static func editDeviceProfileAudio(selection: Binding<[AudioCodec]>) -> NavigationRoute {
        NavigationRoute(id: "editDeviceProfileAudio", style: profileSelectionStyle) {
            OrderedSectionSelectorView(L10n.audio, selection: selection, sources: AudioCodec.allCases)
        }
    }

    static func editDeviceProfileContainer(selection: Binding<[MediaContainer]>) -> NavigationRoute {
        NavigationRoute(id: "editDeviceProfileContainer", style: profileSelectionStyle) {
            OrderedSectionSelectorView(L10n.containers, selection: selection, sources: MediaContainer.allCases)
        }
    }

    static func editDeviceProfileVideo(selection: Binding<[VideoCodec]>) -> NavigationRoute {
        NavigationRoute(id: "editDeviceProfileVideo", style: profileSelectionStyle) {
            OrderedSectionSelectorView(L10n.video, selection: selection, sources: VideoCodec.allCases)
        }
    }

    static func editLocalServer(server: ServerState, isEditing: Bool = false) -> NavigationRoute {
        NavigationRoute(id: "editServer") {
            EditLocalServerView(
                server: server,
                isDeletePresented: isEditing
            )
        }
    }

    @MainActor
    static func serverConnections(viewModel: ServerConnectionViewModel) -> NavigationRoute {
        NavigationRoute(
            id: "serverConnections-\(viewModel.server.id)"
        ) {
            ServerConnectionView(viewModel: viewModel)
        }
    }

    @MainActor
    static func editServerConnection(
        viewModel: ServerConnectionViewModel,
        connection: ServerConnection
    ) -> NavigationRoute {
        NavigationRoute(
            id: "serverConnection-\(viewModel.server.id)-\(connection.id)",
            style: .sheet
        ) {
            EditServerConnectionView(
                viewModel: viewModel,
                connection: connection
            )
        }
    }

    static var experimentalSettings: NavigationRoute {
        NavigationRoute(
            id: "experimentalSettings"
        ) {
            ExperimentalSettingsView()
        }
    }

    #if os(iOS)
    static var gestureSettings: NavigationRoute {
        NavigationRoute(
            id: "gestureSettings"
        ) {
            GestureSettingsView()
        }
    }
    #endif

    static var itemSettings: NavigationRoute {
        NavigationRoute(
            id: "itemSettings"
        ) {
            CustomizeSettingsView.ItemSection()
        }
    }

    static var librarySettings: NavigationRoute {
        NavigationRoute(
            id: "librarySettings"
        ) {
            CustomizeSettingsView.LibrarySection()
        }
    }

    static var savedFilters: NavigationRoute {
        NavigationRoute(id: "savedFilters") {
            SavedFiltersView()
        }
    }

    static var posterSettings: NavigationRoute {
        NavigationRoute(
            id: "posterSettings"
        ) {
            CustomizeSettingsView.PosterSection()
        }
    }

    static var indicatorSettings: NavigationRoute {
        NavigationRoute(
            id: "indicatorSettings"
        ) {
            IndicatorSettingsView()
        }
    }

    static func itemFilterDrawerSelector(selection: Binding<[ItemFilterType]>) -> NavigationRoute {
        NavigationRoute(id: "itemFilterDrawerSelector") {
            OrderedSectionSelectorView(L10n.filters, selection: selection, sources: ItemFilterType.allCases)
        }
    }

    static func posterSubtitlesSelector(selection: Binding<[PosterSubtitleField]>) -> NavigationRoute {
        NavigationRoute(id: "posterSubtitlesSelector") {
            OrderedSectionSelectorView(L10n.subtitle, selection: selection, sources: PosterSubtitleField.allCases)
        }
    }

    static func itemViewAttributes(selection: Binding<[ItemViewAttribute]>) -> NavigationRoute {
        NavigationRoute(id: "itemViewAttributes") {
            OrderedSectionSelectorView(
                L10n.mediaAttributes.localizedCapitalized,
                selection: selection,
                sources: ItemViewAttribute.allCases
            )
        }
    }

    static var localUserSecurity: NavigationRoute {
        NavigationRoute(
            id: "localUserSecurity"
        ) {
            LocalUserSecurityView()
                .modifier(LocalUserAuthenticationModifier())
        }
    }

    static func localUserSettings(user: UserDto) -> NavigationRoute {
        NavigationRoute(id: "localUserSettings") {
            LocalUserSettingsView(user: user)
        }
    }

    static var log: NavigationRoute {
        NavigationRoute(
            id: "log"
        ) {
            ConsoleView()
        }
    }

    static var mediaSegmentSettings: NavigationRoute {
        NavigationRoute(
            id: "mediaSegmentSettings"
        ) {
            MediaSegmentSettingsView()
        }
    }

    static var playbackQualitySettings: NavigationRoute {
        NavigationRoute(
            id: "playbackQualitySettings"
        ) {
            PlaybackQualitySettingsView()
        }
    }

    #if os(iOS)
    static func resetUserPassword(userID: String) -> NavigationRoute {
        NavigationRoute(
            id: "resetUserPassword",
            style: .sheet
        ) {
            ResetUserPasswordView(userID: userID, requiresCurrentPassword: true)
        }
    }
    #endif

    static var settings: NavigationRoute {
        NavigationRoute(
            id: "settings",
            style: .sheet
        ) {
            SettingsView()
        }
    }

    static var videoPlayerSettings: NavigationRoute {
        NavigationRoute(
            id: "videoPlayerSettings"
        ) {
            VideoPlayerSettingsView()
        }
    }
}
