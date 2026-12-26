//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI
import UIKit

enum VideoPlayerActionButton: String, Displayable, Equatable, Identifiable, Storable, SupportedCaseIterable, SystemImageable {

    case aspectFill
    case audio
    case audioOffset
    case autoPlay
    case pictureInPicture
    case playbackSpeed
    case playbackSettings
    case playNextItem
    case playPreviousItem
    case nextChapter
    case previousChapter
    case sleepTimer
    case subtitles
    case subtitleOffset
    #if os(iOS)
    case audioOnly
    case gestureLock
    case playbackDestination
    case rotate
    #endif

    var displayText: Text {
        switch self {
        case .aspectFill:
            L10n.aspectFill
        case .audio:
            L10n.audio
        case .audioOffset:
            L10n.audioOffset
        case .autoPlay:
            L10n.autoPlay
        case .pictureInPicture:
            L10n.pictureInPicture
        case .playbackSpeed:
            L10n.playbackSpeed
        case .playbackSettings:
            L10n.playback
        case .playNextItem:
            L10n.playNextItem
        case .playPreviousItem:
            L10n.playPreviousItem
        case .nextChapter:
            L10n.nextChapter
        case .previousChapter:
            L10n.previousChapter
        case .sleepTimer:
            L10n.sleepTimer
        case .subtitles:
            L10n.subtitles
        case .subtitleOffset:
            L10n.subtitleOffset
        #if os(iOS)
        case .audioOnly:
            L10n.audioOnly
        case .gestureLock:
            L10n.gestureLock
        case .playbackDestination:
            L10n.cast
        case .rotate:
            L10n.rotate
        #endif
        }
    }

    var id: String {
        rawValue
    }

    #if os(tvOS)
    var systemImage: String {
        switch self {
        case .aspectFill: "arrow.up.left.and.arrow.down.right"
        case .audio: "speaker.wave.2"
        case .audioOffset: "waveform.path"
        case .autoPlay: "play.fill"
        case .pictureInPicture: "pip.enter"
        case .playbackSpeed: "speedometer"
        case .playbackSettings: "tv"
        case .playNextItem: "forward.end.fill"
        case .playPreviousItem: "backward.end.fill"
        case .nextChapter: "forward.frame.fill"
        case .previousChapter: "backward.frame.fill"
        case .sleepTimer: "moon.zzz"
        case .subtitles: "captions.bubble.fill"
        case .subtitleOffset: "textformat.abc"
        }
    }

    var secondarySystemImage: String {
        switch self {
        case .aspectFill: "arrow.down.right.and.arrow.up.left"
        case .audio: "speaker.wave.2"
        case .autoPlay: "stop.fill"
        case .pictureInPicture: "pip.exit"
        case .sleepTimer: "moon.zzz.fill"
        case .subtitles: "captions.bubble"
        default:
            systemImage
        }
    }
    #else
    var systemImage: String {
        let usesLiquidGlassSymbols = UIDevice.supportsLiquidGlass

        return switch self {
        case .aspectFill: "arrow.up.left.and.arrow.down.right"
        case .audio: "speaker.wave.2.fill"
        case .audioOffset: "waveform.path"
        case .audioOnly: "video.slash"
        case .autoPlay: usesLiquidGlassSymbols ? "play.fill" : "play.circle.fill"
        case .playbackDestination: "airplayvideo"
        case .rotate: "rectangle.landscape.rotate"
        case .gestureLock: usesLiquidGlassSymbols ? "lock.fill" : "lock.circle.fill"
        case .pictureInPicture: "pip.enter"
        case .playbackSpeed: "speedometer"
        case .playbackSettings: usesLiquidGlassSymbols ? "tv" : "tv.circle.fill"
        case .playNextItem: usesLiquidGlassSymbols ? "forward.end.fill" : "forward.end.circle.fill"
        case .playPreviousItem: usesLiquidGlassSymbols ? "backward.end.fill" : "backward.end.circle.fill"
        case .nextChapter: usesLiquidGlassSymbols ? "forward.frame.fill" : "forward.frame"
        case .previousChapter: usesLiquidGlassSymbols ? "backward.frame.fill" : "backward.frame"
        case .sleepTimer: "moon.zzz"
        case .subtitles: "captions.bubble.fill"
        case .subtitleOffset: "textformat.abc"
        }
    }

    var secondarySystemImage: String {
        switch self {
        case .aspectFill: "arrow.down.right.and.arrow.up.left"
        case .audio: "speaker.wave.2"
        case .audioOnly: "video"
        case .autoPlay: UIDevice.supportsLiquidGlass ? "stop" : "stop.circle"
        case .gestureLock: "lock.open.fill"
        case .pictureInPicture: "pip.exit"
        case .sleepTimer: "moon.zzz.fill"
        case .subtitles: "captions.bubble"
        default: systemImage
        }
    }
    #endif

    var isSupported: Bool {
        switch self {
        #if os(iOS)
        case .playbackDestination:
            Defaults[.Experimental.chromecast]
        case .rotate:
            UIDevice.isPhone
        #elseif os(tvOS)
        case .pictureInPicture:
            false
        #endif
        default:
            true
        }
    }

    static var supportedCases: [Self] {
        allCases.filter(\.isSupported)
    }

    static let defaultBarActionButtons: [VideoPlayerActionButton] = [
        .aspectFill,
        .autoPlay,
        .playPreviousItem,
        .playNextItem,
    ]

    static let defaultMenuActionButtons: [VideoPlayerActionButton] = {
        var buttons: [VideoPlayerActionButton] = [
            .audio,
            .audioOffset,
            .subtitles,
            .subtitleOffset,
            .playbackSpeed,
            .sleepTimer,
            .pictureInPicture,
            .playbackSettings,
        ]

        #if os(iOS)
        buttons.append(.audioOnly)
        #endif

        return buttons.filter(\.isSupported)
    }()
}
