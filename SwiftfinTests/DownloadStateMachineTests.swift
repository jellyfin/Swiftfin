//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
@testable import Swiftfin
import Testing

@Suite("DownloadStateMachine")
struct DownloadStateMachineTests {

    @Test
    func `Happy path queued -> downloading -> progress -> processing -> completed`() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let started = DownloadStateMachine.transition(from: .queued, event: .start)
        #expect(started == .downloading(progress: 0, bytesWritten: 0, totalBytes: 0))

        let half = try DownloadStateMachine.transition(
            from: #require(started),
            event: .updateProgress(bytesWritten: 500, totalBytes: 1000)
        )
        #expect(half == .downloading(progress: 0.5, bytesWritten: 500, totalBytes: 1000))

        let processing = try DownloadStateMachine.transition(from: #require(half), event: .beginProcessing)
        #expect(processing == .processing)

        let completed = try DownloadStateMachine.transition(from: #require(processing), event: .complete(at: now))
        #expect(completed == .completed(completedAt: now))
        #expect(completed?.isCompleted == true)
        #expect(completed?.progress == 1.0)
    }

    @Test
    func `Pause preserves progress and resume returns to queued`() throws {
        let downloading = DownloadTaskState.downloading(progress: 0.42, bytesWritten: 420, totalBytes: 1000)

        let paused = DownloadStateMachine.transition(from: downloading, event: .pause)
        #expect(paused == .paused(progress: 0.42, bytesWritten: 420, totalBytes: 1000))
        #expect(paused?.isPaused == true)

        let resumed = try DownloadStateMachine.transition(from: #require(paused), event: .resume)
        #expect(resumed == .queued)
    }

    @Test
    func `Waiting for Wi-Fi transitions cleanly from queued or downloading and resumes on start`() throws {
        let waited = DownloadStateMachine.transition(from: .queued, event: .wait(.wifiRequired))
        #expect(waited == .waiting(.wifiRequired))
        #expect(waited?.isWaiting == true)

        let restarted = try DownloadStateMachine.transition(from: #require(waited), event: .start)
        #expect(restarted == .downloading(progress: 0, bytesWritten: 0, totalBytes: 0))
    }

    @Test
    func `Failure increments retry count and retry re-queues`() throws {
        let retryDate = Date(timeIntervalSince1970: 1_700_000_030)
        let firstFail = DownloadStateMachine.transition(
            from: .downloading(progress: 0.3, bytesWritten: 300, totalBytes: 1000),
            event: .fail(.networkUnavailable, nextRetryAt: retryDate)
        )
        #expect(firstFail == .failed(.networkUnavailable, retryCount: 1, nextRetryAt: retryDate))

        let secondFail = try DownloadStateMachine.transition(
            from: #require(firstFail),
            event: .fail(.networkUnavailable, nextRetryAt: retryDate)
        )
        #expect(secondFail == .failed(.networkUnavailable, retryCount: 2, nextRetryAt: retryDate))

        let requeued = try DownloadStateMachine.transition(from: #require(secondFail), event: .retry)
        #expect(requeued == .queued)
    }

    @Test
    func `Completed items can become missing on disk corruption/removal and retry`() throws {
        let completed = DownloadTaskState.completed(completedAt: Date())
        let missing = DownloadStateMachine.transition(from: completed, event: .markMissing)
        #expect(missing == .missing)

        let requeued = try DownloadStateMachine.transition(from: #require(missing), event: .retry)
        #expect(requeued == .queued)

        // Completed cannot be paused directly.
        #expect(DownloadStateMachine.transition(from: completed, event: .pause) == nil)
    }
}
