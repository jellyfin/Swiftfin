//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI

extension MediaSession {

    enum Capability {

        case controlPlayback
        case seek
        case scrub
        case rewind
        case changePlaybackRate
        case boostPlaybackSpeed
        case playNextItem
        case playPreviousItem
        case playNextChapter
        case playPreviousChapter
        case toggleAutoPlay
        case selectTracks
        case selectAudioTrack
        case selectSubtitleTrack
        case useSecondarySubtitles
        case adjustAudioOffset
        case adjustSubtitleOffset
        case changePlaybackSettings
        case changeVideoLayout
        case togglePictureInPicture
        case returnToLocalPlayback
        #if os(iOS)
        case cast
        #endif
    }

    func can(_ capability: Capability) -> Bool {
        switch capability {
        case .controlPlayback:
            return (state == .preparing || state == .playback) && playbackState.isReady

        case .seek:
            return can(.controlPlayback) && playbackState.isSeekable && !item.isLiveStream

        case .scrub:
            return can(.seek) && itemRuntime != nil

        case .rewind:
            return isActivelyPlaying && can(.seek) && seconds > .zero

        case .changePlaybackRate:
            return !item.isLiveStream

        case .boostPlaybackSpeed:
            return isActivelyPlaying && can(.changePlaybackRate)

        case .playNextItem:
            return queue?.hasNextItem == true

        case .playPreviousItem:
            return queue?.hasPreviousItem == true

        case .playNextChapter:
            return can(.seek) && nextChapterStart != nil

        case .playPreviousChapter:
            return can(.seek) && previousChapterStart != nil

        case .toggleAutoPlay:
            return queue != nil && !item.isLiveStream

        case .selectTracks:
            return can(.controlPlayback) && playbackItem?.mediaSession === self

        case .selectAudioTrack:
            return can(.selectTracks) && playbackItem?.audioStreams.contains { ($0.index ?? -1) >= 0 } == true

        case .selectSubtitleTrack:
            return can(.selectTracks) && playbackItem?.subtitleStreams.contains { ($0.index ?? -1) >= 0 } == true

        case .useSecondarySubtitles:
            return player is MediaPlayerSecondarySubtitleProviding

        case .adjustAudioOffset:
            return player is MediaPlayerOffsetProviding && playbackItem?.audioStreams.isNotEmpty == true

        case .adjustSubtitleOffset:
            return player is MediaPlayerOffsetProviding && playbackItem?.subtitleStreams.isNotEmpty == true

        case .changePlaybackSettings:
            guard can(.controlPlayback), let playbackItem else { return false }

            let item = playbackItem.baseItem
            guard !item.isLiveStream else { return false }

            return item.mediaType == .video
                || (item.mediaSources?.count ?? 0) > 1
                || playbackItem.mediaSource.supportedBitrates.isNotEmpty

        case .changeVideoLayout:
            return !isRemotePlayback && item.mediaType != .audio && item.channelType != .radio

        case .togglePictureInPicture:
            guard can(.changeVideoLayout),
                  let provider = player as? MediaPlayerPictureInPictureProviding,
                  !provider.isPiPTransitioning else { return false }

            return provider.isPiPActive || (state == .playback && provider.isPiPAvailable)

        case .returnToLocalPlayback:
            return hasActivePlayback && isRemotePlayback && localPlayer != nil

        #if os(iOS)
        case .cast:
            return Defaults[.Experimental.chromecast] && can(.controlPlayback) && item.mediaType == .video
        #endif
        }
    }
}
