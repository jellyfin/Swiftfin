//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import Foundation
import SwiftUI

struct AppPermission: CaseIterable, Displayable, Identifiable, Hashable {

    let id: String
    let displayTitle: String
    let privacyDescription: String

    private let canRequestProvider: @Sendable () -> Bool
    private let requestAction: @Sendable (String?) async throws -> PermissionStatus
    private let statusProvider: @Sendable () -> PermissionStatus

    var displayText: Text {
        displayTitle
    }

    var status: PermissionStatus {
        statusProvider()
    }

    var canRequest: Bool {
        canRequestProvider()
    }

    static let allCases: [AppPermission] = [
        .deviceAuthentication,
        .location,
    ]

    init(
        id: String,
        displayTitle: String,
        privacyDescriptionKey: String,
        canRequest: @escaping @Sendable () -> Bool,
        request: @escaping @Sendable (String?) async throws -> PermissionStatus,
        status: @escaping @Sendable () -> PermissionStatus
    ) {
        self.id = id
        self.displayTitle = displayTitle
        self.privacyDescription = Bundle.main.object(forInfoDictionaryKey: privacyDescriptionKey) as? String ?? ""
        self.canRequestProvider = canRequest
        self.requestAction = request
        self.statusProvider = status
    }

    func request(reason: String?) async throws -> PermissionStatus {
        try await requestAction(reason)
    }

    static func == (lhs: AppPermission, rhs: AppPermission) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
#endif
