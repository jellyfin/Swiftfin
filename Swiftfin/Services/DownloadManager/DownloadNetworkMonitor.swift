//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Network

/// Observes live network path (Wi-Fi / Cellular / Wired / Offline, expensive, Low Data Mode)
/// and Low Power Mode to dynamically gate downloads.
final class DownloadNetworkMonitor {

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "org.jellyfin.swiftfin.downloads.networkMonitor")
    private var powerObserver: NSObjectProtocol?
    private var latestStatus: DownloadNetworkStatus = .wifi
    private var latestIsExpensive = false
    private var latestIsConstrained = false

    private var onUpdate: (@MainActor @Sendable (DownloadNetworkStatus, Bool, Bool, Bool) -> Void)?

    func start(onUpdate: @escaping @MainActor @Sendable (DownloadNetworkStatus, Bool, Bool, Bool) -> Void) {
        self.onUpdate = onUpdate

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }

            let status = Self.mapNetworkStatus(path)
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

            self.latestStatus = status
            self.latestIsExpensive = expensive
            self.latestIsConstrained = constrained

            Task { @MainActor in
                onUpdate(status, expensive, constrained, lowPower)
            }
        }

        monitor.start(queue: queue)

        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }

            let status = self.latestStatus
            let expensive = self.latestIsExpensive
            let constrained = self.latestIsConstrained
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

            Task { @MainActor in
                onUpdate(status, expensive, constrained, lowPower)
            }
        }
    }

    func stop() {
        monitor.cancel()
        if let powerObserver {
            NotificationCenter.default.removeObserver(powerObserver)
            self.powerObserver = nil
        }
        onUpdate = nil
    }

    private static func mapNetworkStatus(_ path: NWPath) -> DownloadNetworkStatus {
        guard path.status == .satisfied else {
            return .offline
        }

        if path.usesInterfaceType(.wiredEthernet) {
            return .wired
        }

        if path.usesInterfaceType(.wifi) {
            return .wifi
        }

        if path.usesInterfaceType(.cellular) {
            return .cellular
        }

        return .wifi
    }
}
