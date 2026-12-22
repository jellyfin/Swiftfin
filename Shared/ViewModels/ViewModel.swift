//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import FactoryKit
import Get
import JellyfinAPI
import Logging

@MainActor
@Observable
class ViewModel {

    /// The current signed-in user session, if the app is authenticated.
    @ObservationIgnored
    @Injected(\.currentUserSession)
    var userSession: UserSession?
    @ObservationIgnored
    var cancellables = Set<AnyCancellable>()

    let logger = Logger.swiftfin()

    init() {
        Notifications[.didChangeServerConnection]
            .publisher
            .sink { [weak self] _ in
                self?.$userSession.resolve(reset: .scope)
            }
            .store(in: &cancellables)
    }

    func requireUserSession() throws -> UserSession {
        guard let userSession else {
            logger.error("Missing user session for authenticated view model")
            throw UserSessionError.missingCurrentSession
        }

        return userSession
    }

    var authenticatedClient: JellyfinClient {
        get throws {
            try requireUserSession().client
        }
    }

    var authenticatedServer: ServerState {
        get throws {
            try requireUserSession().server
        }
    }

    var authenticatedUser: UserState {
        get throws {
            try requireUserSession().user
        }
    }

    func send<Value: Decodable & Sendable>(_ request: Request<Value>) async throws -> (value: Value, items: [ItemRecord]) {
        try await requireUserSession().send(request)
    }

    func send(_ request: Request<Void>) async throws {
        try await requireUserSession().send(request)
    }
}
