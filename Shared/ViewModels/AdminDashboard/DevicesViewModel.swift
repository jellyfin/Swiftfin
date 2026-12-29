//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import OrderedCollections
import SwiftUI

@MainActor
@Observable
@StatefulObservable
final class DevicesViewModel: ViewModel {

    @CasePathable
    enum Action {

        case refresh
        case delete(ids: Set<String>)
        case update(id: String, options: DeviceOptionsDto)

        var transition: Transition {
            switch self {
            case .refresh:
                .loop(.refreshing)
                    .whenBackground(.refreshing)

            case .delete, .update:
                .background(.updating)
            }
        }
    }

    enum BackgroundState {

        case refreshing
        case updating
    }

    enum Event {

        case error
        case updated
    }

    enum State {

        case error
        case initial
        case refreshing
    }

    private(set) var devices: [DeviceInfoDto] = []

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        let request = Paths.getDevices()
        let response = try await send(request)

        guard let devices = response.value.items else {
            return
        }

        let sortedDevices = Array(
            devices.sorted(using: \.dateLastActivity)
                .reversed()
        )

        self.devices = sortedDevices
    }

    @Function(\Action.Cases.update)
    private func _update(_ id: String, _ options: DeviceOptionsDto) async throws {
        let request = Paths.updateDeviceOptions(id: id, options)
        try await send(request)

        let deviceIndices = devices.indices.filter { devices[$0].id == id }

        for index in deviceIndices {
            devices[index].customName = options.customName
        }

        events.send(.updated)
    }

    @Function(\Action.Cases.delete)
    private func _delete(_ ids: Set<String>) async throws {
        guard ids.isNotEmpty else { return }

        // TODO: allow deleting same-device entry, but cannot delete the same-device/same-user pair (current session)
        let currentDeviceID = try authenticatedClient.configuration.deviceID
        let deviceIdsToDelete = ids.filter { $0 != currentDeviceID }

        guard deviceIdsToDelete.isNotEmpty else { return }

        let request = Paths.deleteDevice(id: Array(deviceIdsToDelete))
        try await send(request)

        devices = devices.subtracting(deviceIdsToDelete, using: \.id)
    }
}
