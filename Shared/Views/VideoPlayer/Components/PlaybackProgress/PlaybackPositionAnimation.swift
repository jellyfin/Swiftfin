//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls {

    struct PlaybackProgress: View {

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @State
        private var positionedSessionID: String?

        private var sessionIDWithProgress: String? {
            guard mediaSession.state == .playback,
                  mediaSession.hasPlaybackPosition,
                  let id = mediaSession.playbackItem?.playSessionID else { return nil }

            return positionedSessionID == id || viewState.scrubbedPercentage > 0 ? id : nil
        }

        private var positionAnimation: PlaybackPositionAnimation {
            if viewState.isScrubbing {
                return mediaSession.isRewinding ? .rewind : .scrub
            }

            if mediaSession.isSeeking {
                return .seek
            }

            guard let positionedSessionID, positionedSessionID == mediaSession.playbackItem?.playSessionID else { return .immediate }

            return .playback
        }

        @ContentBuilder
        var body: some View {
            PlaybackProgressContent(positionAnimation: positionAnimation)
                .onChange(of: sessionIDWithProgress, initial: true) { _, id in
                    positionedSessionID = id
                }
        }
    }
}

extension VideoPlayer.ViewState {

    func playbackPercentage(at position: Duration) -> Double? {
        guard let runtime = mediaSession?.itemRuntime, runtime > .zero else { return nil }

        return clamp((position / runtime) * 100, min: 0, max: 100)
    }

    var scrubbedPercentage: Double {
        get {
            playbackPercentage(at: scrubbedSeconds) ?? 0
        }
        set {
            let percentage = newValue.isFinite ? clamp(newValue, min: 0, max: 100) : 0
            scrubbedSeconds = (mediaSession?.itemRuntime ?? .zero) * (percentage / 100)
        }
    }
}

struct PlaybackPositionAnimation: CustomAnimation {

    static let playback = Self(curve: .linear(duration: 0.12))
    static let seek = Self(curve: .easeInOut(duration: 0.2))
    static let scrub = Self(curve: .linear(duration: 0.05))
    static let rewind = Self(curve: .linear(duration: 0.1))
    static let immediate = Self(curve: nil)

    private let curve: Animation?

    func animation(at progress: Double) -> Animation {
        Animation(progress > 0 && progress < 1 ? self : .immediate)
    }

    private func shouldSnap(_ value: some VectorArithmetic) -> Bool {
        let distanceSquared = value.magnitudeSquared
        return curve == nil || distanceSquared <= 0.5 * 0.5 || distanceSquared > 48 * 48
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard !shouldSnap(value) else { return nil }

        return curve?.animate(value: value, time: time, context: &context)
    }

    func shouldMerge<V: VectorArithmetic>(
        previous: Animation,
        value: V,
        time: TimeInterval,
        context: inout AnimationContext<V>
    ) -> Bool {
        shouldSnap(value)
    }
}
