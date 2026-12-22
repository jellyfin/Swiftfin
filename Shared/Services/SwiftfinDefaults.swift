//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import Foundation
import SwiftUI
import UIKit

// TODO: organize
// TODO: all user settings could be moved to `StoredValues`?

// Note: Only use Defaults for basic single-value settings.
//       For larger data types and collections, use `StoredValue` instead.

// MARK: Suites

extension UserDefaults {

    // MARK: App

    /// Settings that should apply to the app
    static let appSuite = UserDefaults(suiteName: "swiftfinApp")!

    // MARK: User

    static var currentUserSuite: UserDefaults {
        userSuite(id: currentUserSuiteName)
    }

    fileprivate static var currentUserSuiteName: String {
        switch Defaults[.lastSignedInUserID] {
        case .signedOut:
            "default"

        case let .signedIn(userID):
            userID
        }
    }

    static func userSuite(id: String) -> UserDefaults {
        UserDefaults(suiteName: id)!
    }
}

private extension Defaults.Keys {

    static let userKeys = DefaultsKeyCache()

    static func AppKey<Value: Defaults.Serializable>(_ name: String) -> Key<Value?> {
        Key(name, suite: .appSuite)
    }

    static func AppKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        Key(name, default: `default`, suite: .appSuite)
    }

    static func UserKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        userKeys.key(name, default: `default`, suiteName: UserDefaults.currentUserSuiteName)
    }
}

// MARK: App

extension Defaults.Keys {

    /// The appearance default for non-user contexts.
    static let appAppearance: Key<AppAppearance> = AppKey("appAppearance", default: .system)

    static let backgroundSignOutInterval: Key<TimeInterval> = AppKey("backgroundSignOutInterval", default: 3600)
    static let backgroundTimeStamp: Key<Date> = AppKey("backgroundTimeStamp", default: Date.now)
    static let lastSignedInUserID: Key<UserSessionState> = AppKey("lastSignedInUserID", default: .signedOut)
    static let lastServerInformationRefreshDate: Key<Date> = AppKey("lastServerInformationRefreshDate", default: .distantPast)

    static let selectUserDisplayType: Key<LibraryDisplayType> = AppKey("selectUserDisplayType", default: .grid)
    static let selectUserServerSelection: Key<SelectUserServerSelection> = AppKey("selectUserServerSelection", default: .all)
    static let selectUserSortOrder: Key<SelectUserSortOrder> = AppKey("selectUserSortOrder", default: .name)
    static let selectUserAllServersSplashscreen: Key<SelectUserServerSelection> = AppKey("selectUserAllServersSplashscreen", default: .all)
    static let selectUserUseSplashscreen: Key<Bool> = AppKey("selectUserUseSplashscreen", default: true)

    static let signOutOnBackground: Key<Bool> = AppKey("signOutOnBackground", default: true)
    static let signOutOnClose: Key<Bool> = AppKey("signOutOnClose", default: false)
}

// MARK: User

extension Defaults.Keys {

    /// The saved accent color for a specific user.
    static func userAccentColor(userID: String) -> Key<Color> {
        userKeys.key("userAccentColor", default: .jellyfinPurple, suiteName: userID)
    }

    /// The saved appearance for a specific user.
    static func userAppearance(userID: String) -> Key<AppAppearance> {
        userKeys.key("userAppearance", default: .system, suiteName: userID)
    }

    enum Customization {

        static var itemViewType: Key<ItemViewType> {
            UserKey("mediaItemViewType", default: .enhanced)
        }

        static var itemBarActionButtons: Key<[ItemActionButton]> {
            UserKey(
                "itemBarActionButtons",
                default: ItemActionButton.defaultBarActionButtons
            )
        }

        static var itemMenuActionButtons: Key<[ItemActionButton]> {
            UserKey(
                "itemMenuActionButtons",
                default: ItemActionButton.defaultMenuActionButtons
            )
        }

        static var nextUpPosterType: Key<PosterDisplayType> {
            UserKey("nextUpPosterType", default: .portrait)
        }

        static var recentlyAddedPosterType: Key<PosterDisplayType> {
            UserKey("recentlyAddedPosterType", default: .portrait)
        }

        static var latestInLibraryPosterType: Key<PosterDisplayType> {
            UserKey("latestInLibraryPosterType", default: .portrait)
        }

        static var shouldShowRecommendations: Key<Bool> {
            UserKey("shouldShowRecommendations", default: true)
        }

        static var shouldShowMissingSeasons: Key<Bool> {
            UserKey("shouldShowMissingSeasons", default: true)
        }

        static var shouldShowMissingEpisodes: Key<Bool> {
            UserKey("shouldShowMissingEpisodes", default: true)
        }

        static var similarPosterType: Key<PosterDisplayType> {
            UserKey("similarPosterType", default: .portrait)
        }

        // TODO: have search poster type by types of items if applicable
        static var searchPosterType: Key<PosterDisplayType> {
            UserKey("searchPosterType", default: .portrait)
        }

        static var tabBarPlacement: Key<TabBarPlacement> {
            UserKey("tabBarPlacement", default: .sidebar)
        }

        enum Poster {

            static var configuration: Key<PosterConfiguration> {
                UserKey("posterConfiguration", default: .default)
            }
        }

        enum Library {

            static var cinematicBackground: Key<Bool> {
                UserKey("libraryCinematicBackground", default: true)
            }

            static var enabledDrawerFilters: Key<[ItemFilterType]> {
                UserKey(
                    "libraryEnabledDrawerFilters",
                    default: ItemFilterType.allCases
                )
            }

            static var letterPickerOrientation: Key<LetterPickerOrientation> {
                UserKey("letterPickerOrientation", default: .disabled)
            }

            static var style: Key<LibraryStyle> {
                UserKey(
                    "libraryStyle",
                    default: .init(
                        displayType: .grid,
                        posterDisplayType: .portrait,
                        listColumnCount: 1
                    )
                )
            }

            static var randomImage: Key<Bool> {
                UserKey("libraryRandomImage", default: true)
            }

            static var showFavorites: Key<Bool> {
                UserKey("libraryShowFavorites", default: true)
            }

            static var rememberLayout: Key<Bool> {
                UserKey("libraryRememberLayout", default: false)
            }

            static var rememberFilters: Key<Bool> {
                UserKey("libraryRememberFilters", default: false)
            }
        }

        enum Home {

            static var showRecentlyAdded: Key<Bool> {
                UserKey("showRecentlyAdded", default: true)
            }

            static var resumeNextUp: Key<Bool> {
                UserKey("homeResumeNextUp", default: false)
            }

            static var maxNextUp: Key<TimeInterval> {
                UserKey(
                    "homeMaxNextUp",
                    default: 366 * 86400
                )
            }

            static var showRecentlyPlayed: Key<Bool> {
                UserKey("showRecentlyPlayed", default: false)
            }
        }

        enum Search {

            static var enabledDrawerFilters: Key<[ItemFilterType]> {
                UserKey(
                    "searchEnabledDrawerFilters",
                    default: ItemFilterType.allCases
                )
            }
        }
    }

    enum VideoPlayer {

        static var autoPlayEnabled: Key<Bool> {
            UserKey("autoPlayEnabled", default: true)
        }

        static var barActionButtons: Key<[VideoPlayerActionButton]> {
            UserKey(
                "barActionButtons",
                default: VideoPlayerActionButton.defaultBarActionButtons
            )
        }

        static var jumpBackwardInterval: Key<MediaJumpInterval> {
            UserKey("jumpBackwardLength", default: .fifteen)
        }

        static var jumpForwardInterval: Key<MediaJumpInterval> {
            UserKey("jumpForwardLength", default: .fifteen)
        }

        static var mediaSegments: Key<MediaSegmentConfiguration> {
            UserKey("videoPlayerMediaSegments", default: .default)
        }

        static var menuActionButtons: Key<[VideoPlayerActionButton]> {
            UserKey(
                "menuActionButtons",
                default: VideoPlayerActionButton.defaultMenuActionButtons
            )
        }

        static var resumeOffset: Key<Int> {
            UserKey("resumeOffset", default: 0)
        }

        static var sleepTimerAction: Key<SleepTimerAction> {
            UserKey("sleepTimerAction", default: .pause)
        }

        static var startInLandscape: Key<Bool> {
            UserKey("videoPlayerStartInLandscape", default: false)
        }

        static var supplements: Key<[VideoPlayerSupplementType]> {
            UserKey(
                "videoPlayerSupplements",
                default: VideoPlayerSupplementType.supportedCases
            )
        }

        static var mediaPlayerType: Key<MediaPlayerType> {
            UserKey("videoPlayerType", default: .mpv)
        }

        enum Gesture {

            static var horizontalPanAction: Key<PanGestureAction> {
                UserKey("videoPlayerHorizontalPanGesture", default: .none)
            }

            static var horizontalSwipeAction: Key<SwipeGestureAction> {
                UserKey("videoPlayerhorizontalSwipeAction", default: .none)
            }

            static var longPressAction: Key<LongPressGestureAction> {
                UserKey("videoPlayerLongPressGesture", default: .gestureLock)
            }

            static var longPressSpeedMultiplier: Key<PlaybackSpeed> {
                UserKey(
                    "videoPlayerLongPressSpeedMultiplier",
                    default: .two
                )
            }

            static var multiTapGesture: Key<MultiTapGestureAction> {
                UserKey("videoPlayerMultiTapGesture", default: .none)
            }

            static var doubleTouchGesture: Key<DoubleTouchGestureAction> {
                UserKey("videoPlayerDoubleTouchGesture", default: .none)
            }

            static var pinchGesture: Key<PinchGestureAction> {
                UserKey("videoPlayerSwipeGesture", default: .aspectFill)
            }

            static var verticalPanLeftAction: Key<PanGestureAction> {
                UserKey("videoPlayerverticalPanLeftAction", default: .none)
            }

            static var verticalPanRightAction: Key<PanGestureAction> {
                UserKey("videoPlayerverticalPanRightAction", default: .none)
            }
        }

        enum Overlay {

            static var chapterSlider: Key<Bool> {
                UserKey("chapterSlider", default: true)
            }

            /// Timestamp
            static var trailingTimestampType: Key<TrailingTimestampType> {
                UserKey("trailingTimestamp", default: .timeLeft)
            }
        }

        enum Playback {

            static var appMaximumResolution: Key<PlaybackResolution> {
                UserKey("appMaximumResolution", default: .max)
            }

            static var appMaximumBitrate: Key<PlaybackBitrate> {
                UserKey("appMaximumBitrate", default: .auto)
            }

            static var appMaximumBitrateTest: Key<PlaybackBitrateTestSize> {
                UserKey("appMaximumBitrateTest", default: .regular)
            }

            static var compatibilityMode: Key<PlaybackCompatibility> {
                UserKey("compatibilityMode", default: .auto)
            }

            static var customDeviceProfileAction: Key<CustomDeviceProfileAction> {
                UserKey("customDeviceProfileAction", default: .add)
            }

            static var rates: Key<[Double]> {
                UserKey("videoPlayerPlaybackRates", default: [0.5, 1.0, 1.25, 1.5, 2.0])
            }

            static var playbackRate: Key<Double> {
                UserKey("playbackRate", default: 1.0)
            }
        }

        enum Transition {

            static var automaticPictureInPicture: Key<Bool> {
                UserKey("automaticPictureInPicture", default: false)
            }

            static var pauseOnBackground: Key<Bool> {
                UserKey("playInBackground", default: true)
            }
        }
    }

    /// Offline downloads settings
    enum Downloads {

        static var wifiOnly: Key<Bool> {
            UserKey("downloadsWifiOnly", default: true)
        }

        static var respectLowDataMode: Key<Bool> {
            UserKey("downloadsRespectLowDataMode", default: true)
        }

        static var pauseOnLowPowerMode: Key<Bool> {
            UserKey("downloadsPauseOnLowPowerMode", default: true)
        }

        static var defaultQuality: Key<DownloadQuality> {
            UserKey("downloadsDefaultQuality", default: .original)
        }

        static var maxConcurrentDownloads: Key<Int> {
            UserKey("downloadsMaxConcurrent", default: 2)
        }

        static var includeSubtitles: Key<Bool> {
            UserKey("downloadsIncludeSubtitles", default: true)
        }

        static var includeTrickplay: Key<Bool> {
            UserKey("downloadsIncludeTrickplay", default: false)
        }

        static var includeChapters: Key<Bool> {
            UserKey("downloadsIncludeChapters", default: false)
        }

        static var defaultRetentionPreset: Key<DownloadRetentionPreset> {
            UserKey("downloadsDefaultRetentionPreset", default: .days90)
        }

        static var applyAgeExpiryToManualDownloads: Key<Bool> {
            UserKey("downloadsApplyAgeExpiryToManual", default: false)
        }

        static var watchedPurgePolicy: Key<WatchedPurgePolicy> {
            UserKey("downloadsWatchedPurgePolicy", default: .never)
        }

        static var storageBudgetPreset: Key<DownloadStorageBudgetPreset> {
            UserKey("downloadsStorageBudgetPreset", default: .unlimited)
        }

        static var minimumFreeSpaceBytes: Key<Int64> {
            UserKey("downloadsMinimumFreeSpaceBytes", default: 1_073_741_824)
        }

        static var preferLocalPlayback: Key<Bool> {
            UserKey("downloadsPreferLocalPlayback", default: true)
        }

        static var offlineMode: Key<Bool> {
            UserKey("downloadsOfflineMode", default: false)
        }

        static var autoSyncOnWifi: Key<Bool> {
            UserKey("downloadsAutoSyncOnWifi", default: true)
        }
    }

    /// Experimental settings
    enum Experimental {

        static var serverConnectionAutoSwitch: Key<Bool> {
            UserKey("experimentalServerConnectionAutoSwitch", default: false)
        }

        #if os(iOS)
        static var chromecast: Key<Bool> {
            UserKey("experimentalChromecast", default: false)
        }
        #endif

        static var videoPlayerEPG: Key<Bool> {
            UserKey("experimentalVideoPlayerEPG", default: false)
        }
    }

    // tvos specific

    static var confirmClose: Key<Bool> {
        UserKey("confirmClose", default: false)
    }
}

// MARK: Debug

#if DEBUG

extension UserDefaults {

    static let debugSuite = UserDefaults(suiteName: "swiftfinstore-debug-defaults")!
}

extension Defaults.Keys {

    static func DebugKey<Value: Defaults.Serializable>(_ name: String, default: Value) -> Key<Value> {
        Key(name, default: `default`, suite: .appSuite)
    }

    static let sendProgressReports: Key<Bool> = DebugKey("sendProgressReports", default: true)
}
#endif
