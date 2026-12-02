//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get
import JellyfinAPI

extension PlaybackRequest {

    func discard() async {
        guard let reportingSession else { return }

        await Task {
            _ = await reportingSession.finish(at: startAt, reportedStart: false, failed: false)
        }.value
    }
}

struct JellyfinPlaybackSession {

    let client: JellyfinClient
    let itemID: String
    let sourceID: String
    let playSessionID: String
    let method: PlayMethod
    let tracks: ServerTrackSelection

    func progress(at position: Double, paused: Bool) -> PlaybackStateInfo {
        var info = PlaybackStateInfo()
        info.itemID = itemID
        info.mediaSourceID = sourceID
        info.playSessionID = playSessionID
        info.playMethod = method
        info.positionTicks = ticks(position)
        info.isPaused = paused
        info.canSeek = true
        info.audioStreamIndex = tracks.audio
        info.subtitleStreamIndex = tracks.subtitle
        return info
    }

    func finish(at position: Double, reportedStart: Bool, failed: Bool) async -> Bool {
        if reportedStart {
            var info = PlaybackStopInfo()
            info.itemID = itemID
            info.mediaSourceID = sourceID
            info.playSessionID = playSessionID
            info.positionTicks = ticks(position)
            info.isFailed = failed
            do {
                try await client.send(Paths.reportPlaybackStopped(info))
                return !failed
            } catch {
                // Older servers and failed stop reports can still release the encoder separately.
            }
        }

        if method == .transcode {
            let request = Request<Void>(
                path: "/Videos/ActiveEncodings",
                method: .delete,
                query: [("deviceId", client.configuration.deviceID), ("playSessionId", playSessionID)]
            )
            _ = try? await client.send(request)
        }
        return false
    }

    private func ticks(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 0 else { return 0 }

        return Int(min(seconds, Double(Int.max / 10_000_000)) * 10_000_000)
    }
}

@MainActor
final class PlaybackReporting {

    private var session: JellyfinPlaybackSession?
    private var saved: () -> Void = {}
    private var lastReport: ContinuousClock.Instant?
    private var lastPaused = false
    private var queue: Task<Void, Never>?

    func open(_ session: JellyfinPlaybackSession?, saved: @escaping () -> Void) {
        self.session = session
        self.saved = saved
        lastReport = nil
        lastPaused = false
    }

    func observe(position: Double, isPlaying: Bool, paused: Bool) {
        guard let session else { return }

        let now = ContinuousClock.now
        let info = session.progress(at: position, paused: paused)
        if let lastReport {
            guard lastPaused != paused || (isPlaying && now - lastReport >= .seconds(10)) else { return }

            enqueue { _ = try? await session.client.send(Paths.reportPlaybackProgress(info)) }
        } else {
            guard isPlaying else { return }

            enqueue { _ = try? await session.client.send(Paths.reportPlaybackStart(info)) }
        }
        lastPaused = paused
        lastReport = now
    }

    func finish(position: Double, failed: Bool) {
        guard let session else { return }

        self.session = nil
        let reportedStart = lastReport != nil
        let saved = saved
        self.saved = {}
        enqueue {
            if await session.finish(at: position, reportedStart: reportedStart, failed: failed) {
                saved()
            }
        }
    }

    func drain() async {
        await queue?.value
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            await operation()
        }
    }
}
