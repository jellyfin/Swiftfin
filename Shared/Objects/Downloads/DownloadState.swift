//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import SwiftUI

enum DownloadWaitReason: String, Codable, Displayable, Hashable, Sendable {

    case wifiRequired
    case offline
    case lowPowerMode
    case lowStorage
    case storageBudgetExceeded

    var displayTitle: String {
        switch self {
        case .wifiRequired:
            L10n.downloadWaitingWifi
        case .offline:
            L10n.downloadWaitingOffline
        case .lowPowerMode:
            L10n.downloadWaitingLowPower
        case .lowStorage:
            L10n.downloadWaitingLowStorage
        case .storageBudgetExceeded:
            L10n.downloadWaitingStorageBudget
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    var systemImage: String {
        switch self {
        case .wifiRequired:
            "wifi.exclamationmark"
        case .offline:
            "wifi.slash"
        case .lowPowerMode:
            "battery.25"
        case .lowStorage, .storageBudgetExceeded:
            "internaldrive.trianglebadge.exclamationmark"
        }
    }
}

enum DownloadError: Codable, Displayable, Hashable, LocalizedError, Sendable {

    case notEnoughStorage(required: Int64?, available: Int64)
    case storageBudgetExceeded(budget: Int64, current: Int64)
    case permissionDenied
    case networkUnavailable
    case wifiRequired
    case missingMediaSource
    case invalidDownloadURL
    case serverItemDeleted
    case corruptMediaFile
    case fileSystemError(String)
    case transferFailed(String)
    case cancelled

    var displayTitle: String {
        switch self {
        case .notEnoughStorage:
            L10n.downloadErrorNotEnoughStorage
        case .storageBudgetExceeded:
            L10n.downloadErrorStorageBudget
        case .permissionDenied:
            L10n.downloadErrorPermissionDenied
        case .networkUnavailable:
            L10n.downloadErrorNetworkUnavailable
        case .wifiRequired:
            L10n.downloadErrorWifiRequired
        case .missingMediaSource:
            L10n.downloadErrorMissingSource
        case .invalidDownloadURL:
            L10n.downloadErrorInvalidURL
        case .serverItemDeleted:
            L10n.downloadErrorServerDeleted
        case .corruptMediaFile:
            L10n.downloadErrorCorrupt
        case let .fileSystemError(detail):
            detail
        case let .transferFailed(detail):
            detail
        case .cancelled:
            L10n.cancel
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    var errorDescription: String? {
        displayTitle
    }

    /// Indicates whether transient automatic retries make sense for this error.
    var isTransient: Bool {
        switch self {
        case .networkUnavailable, .transferFailed:
            true
        case .notEnoughStorage,
             .storageBudgetExceeded,
             .permissionDenied,
             .wifiRequired,
             .missingMediaSource,
             .invalidDownloadURL,
             .serverItemDeleted,
             .corruptMediaFile,
             .fileSystemError,
             .cancelled:
            false
        }
    }
}

enum DownloadOrigin: Codable, Hashable, Sendable {

    case manual
    case autoRule(UUID)

    var isAutoRule: Bool {
        if case .autoRule = self {
            return true
        }

        return false
    }

    var ruleID: UUID? {
        if case let .autoRule(id) = self {
            return id
        }

        return nil
    }
}

enum DownloadTaskState: Codable, Hashable, Sendable {

    case queued
    case waiting(DownloadWaitReason)
    case downloading(progress: Double, bytesWritten: Int64, totalBytes: Int64)
    case paused(progress: Double, bytesWritten: Int64, totalBytes: Int64)
    case processing
    case completed(completedAt: Date)
    case missing
    case failed(DownloadError, retryCount: Int, nextRetryAt: Date?)

    var isActiveTransfer: Bool {
        switch self {
        case .downloading, .processing:
            true
        default:
            false
        }
    }

    var isPendingOrActive: Bool {
        switch self {
        case .queued, .waiting, .downloading, .paused, .processing:
            true
        case .completed, .missing, .failed:
            false
        }
    }

    var isCompleted: Bool {
        if case .completed = self {
            return true
        }

        return false
    }

    var isPaused: Bool {
        if case .paused = self {
            return true
        }

        return false
    }

    var isWaiting: Bool {
        if case .waiting = self {
            return true
        }

        return false
    }

    var isFailed: Bool {
        if case .failed = self {
            return true
        }

        return false
    }

    var progress: Double {
        switch self {
        case let .downloading(progress, _, _),
             let .paused(progress, _, _):
            min(max(progress, 0), 1)
        case .processing, .completed:
            1
        case .queued, .waiting, .missing, .failed:
            0
        }
    }

    var bytesWritten: Int64 {
        switch self {
        case let .downloading(_, bytesWritten, _),
             let .paused(_, bytesWritten, _):
            bytesWritten
        default:
            0
        }
    }

    var totalBytes: Int64 {
        switch self {
        case let .downloading(_, _, totalBytes),
             let .paused(_, _, totalBytes):
            totalBytes
        default:
            0
        }
    }

    var statusDisplayTitle: String {
        switch self {
        case .queued:
            L10n.downloadQueued
        case let .waiting(reason):
            reason.displayTitle
        case .downloading:
            L10n.downloading
        case .paused:
            L10n.downloadStatusPaused
        case .processing:
            L10n.downloadStatusProcessing
        case .completed:
            L10n.downloadCompleted
        case .missing:
            L10n.missing
        case .failed:
            L10n.downloadStatusFailed
        }
    }
}

enum DownloadStateEvent: Equatable, Sendable {

    case start
    case updateProgress(bytesWritten: Int64, totalBytes: Int64)
    case wait(DownloadWaitReason)
    case pause
    case resume
    case beginProcessing
    case complete(at: Date)
    case markMissing
    case fail(DownloadError, nextRetryAt: Date?)
    case retry
}

/// Pure, explicit state machine governing download task lifecycle transitions.
enum DownloadStateMachine {

    static func transition(
        from current: DownloadTaskState,
        event: DownloadStateEvent
    ) -> DownloadTaskState? {
        switch (current, event) {
        case (.queued, .start),
             (.waiting, .start),
             (.paused, .start):
            return .downloading(
                progress: current.progress,
                bytesWritten: current.bytesWritten,
                totalBytes: current.totalBytes
            )

        case let (.downloading, .updateProgress(bytesWritten, totalBytes)),
             let (.queued, .updateProgress(bytesWritten, totalBytes)):
            let clampedWritten = max(0, bytesWritten)
            let clampedTotal = max(0, totalBytes)
            let progress = clampedTotal > 0 ? min(Double(clampedWritten) / Double(clampedTotal), 1.0) : 0
            return .downloading(progress: progress, bytesWritten: clampedWritten, totalBytes: clampedTotal)

        case let (.queued, .wait(reason)),
             let (.downloading, .wait(reason)),
             let (.waiting, .wait(reason)):
            return .waiting(reason)

        case let (.downloading(progress, bytesWritten, totalBytes), .pause):
            return .paused(progress: progress, bytesWritten: bytesWritten, totalBytes: totalBytes)

        case (.queued, .pause),
             (.waiting, .pause):
            return .paused(progress: 0, bytesWritten: 0, totalBytes: 0)

        case (.paused, .resume),
             (.waiting, .resume):
            return .queued

        case (.downloading, .beginProcessing):
            return .processing

        case let (.processing, .complete(date)),
             let (.downloading, .complete(date)):
            return .completed(completedAt: date)

        case (.completed, .markMissing):
            return .missing

        case let (.failed(_, retryCount, _), .fail(error, nextRetryAt)):
            return .failed(error, retryCount: retryCount + 1, nextRetryAt: nextRetryAt)

        case let (.queued, .fail(error, nextRetryAt)),
             let (.waiting, .fail(error, nextRetryAt)),
             let (.downloading, .fail(error, nextRetryAt)),
             let (.paused, .fail(error, nextRetryAt)),
             let (.processing, .fail(error, nextRetryAt)),
             let (.missing, .fail(error, nextRetryAt)):
            return .failed(error, retryCount: 1, nextRetryAt: nextRetryAt)

        case (.failed, .retry),
             (.missing, .retry):
            return .queued

        default:
            return nil
        }
    }
}
