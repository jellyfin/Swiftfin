//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

enum DownloadNetworkStatus: String, Codable, Equatable, Sendable {

    case wifi
    case wired
    case cellular
    case offline

    var isConnected: Bool {
        self != .offline
    }

    var isUnmeteredPreferred: Bool {
        self == .wifi || self == .wired
    }
}

struct DownloadEnvironmentSnapshot: Equatable, Sendable {

    var networkStatus: DownloadNetworkStatus
    var isExpensive: Bool
    var isConstrained: Bool
    var isLowPowerMode: Bool
    var availableDiskBytes: Int64
    var currentDownloadsBytes: Int64

    static let defaultOnlineWifi = DownloadEnvironmentSnapshot(
        networkStatus: .wifi,
        isExpensive: false,
        isConstrained: false,
        isLowPowerMode: false,
        availableDiskBytes: 20_000_000_000,
        currentDownloadsBytes: 0
    )
}

struct DownloadPolicySettings: Equatable, Sendable {

    /// Wi-Fi only by default to avoid unexpected cellular data charges.
    var wifiOnly: Bool = true
    var respectLowDataMode: Bool = true
    var pauseOnLowPowerMode: Bool = true
    var maxConcurrentDownloads: Int = 2
    var maxRetryAttempts: Int = 3
    var maxStorageBytes: Int64?
    var minimumFreeSpaceBytes: Int64 = 1_073_741_824 // 1 GB
}

enum DownloadPolicyDecision: Equatable, Sendable {

    case allow
    case wait(DownloadWaitReason)

    var isAllowed: Bool {
        self == .allow
    }
}

/// Pure policy gate determining whether a queued download can run right now.
enum DownloadPolicyGate {

    static func evaluate(
        environment: DownloadEnvironmentSnapshot,
        settings: DownloadPolicySettings,
        allowCellularOverride: Bool = false,
        expectedFileSize: Int64? = nil
    ) -> DownloadPolicyDecision {
        if !environment.networkStatus.isConnected {
            return .wait(.offline)
        }

        if settings.wifiOnly, !allowCellularOverride {
            if environment.networkStatus == .cellular || environment.isExpensive {
                return .wait(.wifiRequired)
            }
        }

        if settings.respectLowDataMode, environment.isConstrained, !allowCellularOverride {
            return .wait(.wifiRequired)
        }

        if settings.pauseOnLowPowerMode, environment.isLowPowerMode {
            return .wait(.lowPowerMode)
        }

        let requiredBytes = max(0, expectedFileSize ?? 0)
        if environment.availableDiskBytes - requiredBytes < settings.minimumFreeSpaceBytes {
            return .wait(.lowStorage)
        }

        if let maxStorageBytes = settings.maxStorageBytes,
           environment.currentDownloadsBytes + requiredBytes > maxStorageBytes {
            return .wait(.storageBudgetExceeded)
        }

        return .allow
    }

    /// True when the user should see a Spotify-style cellular confirmation prompt before queueing.
    static func shouldPromptCellularGuardrail(
        environment: DownloadEnvironmentSnapshot,
        settings: DownloadPolicySettings
    ) -> Bool {
        settings.wifiOnly && (environment.networkStatus == .cellular || environment.isExpensive)
    }
}

/// Exponential backoff retry policy for transient download transfer errors.
enum DownloadRetryPolicy {

    static let baseDelaySeconds: TimeInterval = 15

    static func shouldRetry(
        error: DownloadError,
        currentRetryCount: Int,
        maxRetries: Int
    ) -> Bool {
        error.isTransient && currentRetryCount < maxRetries
    }

    static func nextRetryDelay(forAttempt attempt: Int) -> TimeInterval {
        let clampedAttempt = max(1, min(attempt, 6))
        // 15s, 60s, 240s, ...
        return baseDelaySeconds * pow(4.0, Double(clampedAttempt - 1))
    }
}
