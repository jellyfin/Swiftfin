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

    func sendReport(_ request: Request<Void>, timeout: Duration = .seconds(2)) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [client] in
                _ = try await client.send(request)
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            try await group.next()
        }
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
                try await sendReport(Paths.reportPlaybackStopped(info))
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
            try? await sendReport(request, timeout: .seconds(1))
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
    private(set) var queue: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?
    private var pendingProgress: PlaybackStateInfo?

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

            enqueueProgress(info, session: session)
        } else {
            guard isPlaying else { return }

            enqueue { try? await session.sendReport(Paths.reportPlaybackStart(info)) }
        }
        lastPaused = paused
        lastReport = now
    }

    func finish(position: Double, failed: Bool) {
        guard let session else { return }

        self.session = nil
        progressTask?.cancel()
        progressTask = nil
        pendingProgress = nil
        let reportedStart = lastReport != nil
        let saved = saved
        self.saved = {}
        enqueue {
            if await session.finish(at: position, reportedStart: reportedStart, failed: failed) {
                saved()
            }
        }
    }

    func drain(timeout: Duration = .seconds(3)) async {
        await Self.wait(for: queue, timeout: timeout)
    }

    static func wait(for task: Task<Void, Never>?, timeout: Duration) async {
        guard let task else { return }

        // Let the caller continue if the server is slow while preserving report order.
        let (completion, continuation) = AsyncStream<Void>.makeStream()
        Task {
            await task.value
            continuation.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            continuation.finish()
        }
        var iterator = completion.makeAsyncIterator()
        _ = await iterator.next()
        timer.cancel()
    }

    private func enqueueProgress(_ info: PlaybackStateInfo, session: JellyfinPlaybackSession) {
        pendingProgress = info
        guard progressTask == nil else { return }

        progressTask = enqueue {
            while !Task.isCancelled, let info = self.pendingProgress {
                self.pendingProgress = nil
                _ = try? await session.client.send(Paths.reportPlaybackProgress(info))
            }
            if !Task.isCancelled {
                self.progressTask = nil
            }
        }
    }

    @discardableResult
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = queue
        let task = Task {
            await previous?.value
            await operation()
        }
        queue = task
        return task
    }
}
