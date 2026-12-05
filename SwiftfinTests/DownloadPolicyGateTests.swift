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

@Suite("DownloadPolicyGate")
struct DownloadPolicyGateTests {

    @Test
    func `Default settings enforce Wi-Fi only and block cellular`() {
        let settings = DownloadPolicySettings()
        #expect(settings.wifiOnly == true)

        var env = DownloadEnvironmentSnapshot.defaultOnlineWifi
        env.networkStatus = .cellular
        env.isExpensive = true

        let decision = DownloadPolicyGate.evaluate(environment: env, settings: settings)
        #expect(decision == .wait(.wifiRequired))
        #expect(DownloadPolicyGate.shouldPromptCellularGuardrail(environment: env, settings: settings) == true)
    }

    @Test
    func `Cellular override or disabling wifiOnly allows cellular transfer`() {
        var env = DownloadEnvironmentSnapshot.defaultOnlineWifi
        env.networkStatus = .cellular
        env.isExpensive = true

        let strictSettings = DownloadPolicySettings(wifiOnly: true)
        #expect(
            DownloadPolicyGate.evaluate(
                environment: env,
                settings: strictSettings,
                allowCellularOverride: true
            ) == .allow
        )

        let cellularEnabledSettings = DownloadPolicySettings(wifiOnly: false)
        #expect(
            DownloadPolicyGate.evaluate(
                environment: env,
                settings: cellularEnabledSettings
            ) == .allow
        )
        #expect(DownloadPolicyGate.shouldPromptCellularGuardrail(environment: env, settings: cellularEnabledSettings) == false)
    }

    @Test
    func `Offline, Low Power Mode, Low Data Mode, Low Storage, and Storage Budget are gated`() {
        let settings = DownloadPolicySettings(
            wifiOnly: true,
            respectLowDataMode: true,
            pauseOnLowPowerMode: true,
            maxStorageBytes: 5_000_000_000,
            minimumFreeSpaceBytes: 1_000_000_000
        )

        var offline = DownloadEnvironmentSnapshot.defaultOnlineWifi
        offline.networkStatus = .offline
        #expect(DownloadPolicyGate.evaluate(environment: offline, settings: settings) == .wait(.offline))

        var lowData = DownloadEnvironmentSnapshot.defaultOnlineWifi
        lowData.isConstrained = true
        #expect(DownloadPolicyGate.evaluate(environment: lowData, settings: settings) == .wait(.wifiRequired))

        var lowPower = DownloadEnvironmentSnapshot.defaultOnlineWifi
        lowPower.isLowPowerMode = true
        #expect(DownloadPolicyGate.evaluate(environment: lowPower, settings: settings) == .wait(.lowPowerMode))

        var lowDisk = DownloadEnvironmentSnapshot.defaultOnlineWifi
        lowDisk.availableDiskBytes = 1_500_000_000
        #expect(
            DownloadPolicyGate.evaluate(
                environment: lowDisk,
                settings: settings,
                expectedFileSize: 600_000_000
            ) == .wait(.lowStorage)
        )

        var overBudget = DownloadEnvironmentSnapshot.defaultOnlineWifi
        overBudget.currentDownloadsBytes = 4_500_000_000
        #expect(
            DownloadPolicyGate.evaluate(
                environment: overBudget,
                settings: settings,
                expectedFileSize: 700_000_000
            ) == .wait(.storageBudgetExceeded)
        )
    }

    @Test
    func `Retry policy uses exponential backoff and only retries transient errors`() {
        #expect(DownloadRetryPolicy.shouldRetry(error: .networkUnavailable, currentRetryCount: 0, maxRetries: 3) == true)
        #expect(DownloadRetryPolicy.shouldRetry(error: .networkUnavailable, currentRetryCount: 3, maxRetries: 3) == false)
        #expect(DownloadRetryPolicy.shouldRetry(error: .permissionDenied, currentRetryCount: 0, maxRetries: 3) == false)
        #expect(DownloadRetryPolicy.shouldRetry(error: .serverItemDeleted, currentRetryCount: 0, maxRetries: 3) == false)

        #expect(DownloadRetryPolicy.nextRetryDelay(forAttempt: 1) == 15)
        #expect(DownloadRetryPolicy.nextRetryDelay(forAttempt: 2) == 60)
        #expect(DownloadRetryPolicy.nextRetryDelay(forAttempt: 3) == 240)
    }
}
