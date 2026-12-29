//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import Pulse

/// Runs "Sign in with Plex": approval on Plex's website, picking a server, then saving the server and the user.
@MainActor
@Observable
final class PlexSignInViewModel {

    enum State: Equatable {
        case idle
        case working
        case waitingForApproval(PlexAccount.Pin)
        case choosingServer([PlexServer])
    }

    private(set) var state: State = .idle
    var error: ErrorMessage?

    #if os(iOS)
    @ObservationIgnored
    private let webSession = PlexWebSession()
    #endif

    @ObservationIgnored
    private let logger = Logger.swiftfin()
    @ObservationIgnored
    private var pin: PlexAccount.Pin?
    @ObservationIgnored
    private var task: Task<Void, Never>?
    @ObservationIgnored
    @Injected(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    var isRunning: Bool {
        state != .idle
    }

    private static func client(url: URL) -> JellyfinClient {
        JellyfinClient(
            configuration: .swiftfinConfiguration(url: url),
            sessionConfiguration: .swiftfin,
            sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.swiftfin())
        )
    }

    /// Plex ties a sign-in to the device that started it, so use the same details as later requests.
    private var device: PlexDevice {
        let configuration = JellyfinClient.Configuration.swiftfinConfiguration(url: PlexClient.accountURL)
        return PlexDevice.update(from: [
            "Device": configuration.deviceName,
            "DeviceId": configuration.deviceID,
            "Version": configuration.version,
        ])
    }

    // MARK: Actions

    /// Signs in, finds the account's servers and saves the chosen one.
    func signIn(onFinish: @escaping () -> Void) {
        run { [self] in
            let account = PlexAccount(device: device)
            let token = try await approve(with: account)
            let servers = try await account.servers(token: token)
            try Task.checkCancellation()

            switch servers.count {
            case 0:
                throw ErrorMessage(L10n.plexNoServers)
            case 1:
                try await connect(to: servers[0])
                onFinish()
                state = .idle
            default:
                state = .choosingServer(servers)
            }
        }
    }

    func select(_ server: PlexServer, onFinish: @escaping () -> Void) {
        run { [self] in
            try await connect(to: server)
            onFinish()
            state = .idle
        }
    }

    /// Only gets approval, for signing in to a server that is already saved.
    ///
    /// - Parameter onApproval: Receives the secret to use with Quick Connect.
    func approve(onApproval: @escaping (String) -> Void) {
        run { [self] in
            _ = try await approve(with: PlexAccount(device: device))
            guard let pin else { return }
            state = .idle
            onApproval(pin.id)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        #if os(iOS)
        webSession.close()
        #endif
        state = .idle
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        task?.cancel()
        state = .working
        error = nil

        task = Task {
            do {
                try await operation()
            } catch {
                // A cancelled run was already cleaned up, and another may have started since.
                guard !Task.isCancelled else { return }

                #if os(iOS)
                webSession.close()
                #endif
                state = .idle
                self.error = message(for: error)
            }
        }
    }

    private func message(for error: Error) -> ErrorMessage {
        switch error {
        case let error as ErrorMessage: error
        case PlexAccount.SignInError.expired: ErrorMessage(L10n.plexSignInExpired)
        case is PlexError: ErrorMessage(L10n.unknownError)
        default: ErrorMessage(error.localizedDescription)
        }
    }

    // MARK: Steps

    private func approve(with account: PlexAccount) async throws -> String {
        #if os(iOS)
        let pin = try await account.makePin(isTyped: false)
        guard let url = account.signInURL(for: pin) else { throw ErrorMessage(L10n.unknownError) }
        try Task.checkCancellation()

        self.pin = pin
        state = .waitingForApproval(pin)

        try webSession.open(url) { [weak self] in
            // The person may close the page just after approving, so check a little longer.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                guard let self, self.state == .waitingForApproval(pin) else { return }
                self.cancel()
            }
        }

        let token = try await account.token(for: pin)
        state = .working
        webSession.close()
        // Nothing else can be presented until the page has gone.
        try await Task.sleep(for: .seconds(0.7))
        return token
        #else
        let pin = try await account.makePin(isTyped: true)
        try Task.checkCancellation()

        self.pin = pin
        state = .waitingForApproval(pin)

        let token = try await account.token(for: pin)
        state = .working
        try await Task.sleep(for: .seconds(0.7))
        return token
        #endif
    }

    private func connect(to server: PlexServer) async throws {
        guard let pin else { throw ErrorMessage(L10n.unknownError) }

        let usable = await server.usableConnections(device: device)
        try Task.checkCancellation()

        guard let best = usable.first else {
            throw ErrorMessage(L10n.plexServerUnreachable(server.name))
        }

        PlexServerName.store(server.name, id: server.id)

        let client = Self.client(url: Self.storedURL(best.url))
        let publicInfo = try await client.send(Paths.getPublicSystemInfo).value
        let response = try await client.signIn(quickConnectSecret: pin.id)
        try Task.checkCancellation()

        guard let accessToken = response.accessToken,
              let userData = response.user,
              let userID = userData.id,
              let username = userData.name
        else {
            logger.critical("Missing user data from network call")
            throw ErrorMessage(L10n.unknownError)
        }

        let serverState = save(server, connections: usable)
        StoredValues[.Server.publicInfo(id: server.id)] = publicInfo

        let user: UserState
        if let existingUser = StoredValues[.User.users].first(where: { $0.id == userID }) {
            existingUser.accessToken = accessToken
            existingUser.data = userData
            user = existingUser
        } else {
            let newUser = UserState(id: userID, serverID: server.id, username: username)
            user = UserSignInViewModel.store(((newUser, accessToken), userData), accessPolicy: .none)
        }

        Notifications[.didConnectToServer].post(serverState)

        // Someone who protects this user with a PIN or Face ID picks it from the list as usual.
        if user.accessPolicy == .none {
            try await userSessionManager.signIn(userID: user.id)
        }
    }

    private static func storedURL(_ url: URL) -> URL {
        let bridgeURL = PlexBridge.bridgeURL(forPlexServer: url)
        return bridgeURL.normalizedServerConnectionURL ?? bridgeURL
    }

    private func save(_ server: PlexServer, connections: [PlexServer.Connection]) -> ServerState {
        let urls = connections.map { Self.storedURL($0.url) }
        let serverState: ServerState

        if let existing = StoredValues[.Server.servers].first(where: { $0.id == server.id }) {
            serverState = existing
        } else {
            serverState = ServerState(
                urls: Set(urls),
                currentURL: urls[0],
                name: server.name,
                id: server.id,
                userIDs: []
            )
            StoredValues[.Server.servers] = StoredValues[.Server.servers].appending(serverState)
        }

        // Looking for a home server over cellular only wastes time, when there is another way in.
        let hasRemote = connections.contains { $0.reach != .local }

        var result = zip(connections, urls).map { connection, url in
            ServerConnection(
                id: UUID().uuidString,
                name: Self.name(of: connection.reach),
                url: url,
                interface: Self.interface(for: connection.reach, hasRemote: hasRemote),
                priority: 0
            )
        }

        // Keep addresses the person typed. Plex's own ones change, so replace them.
        result += StoredValues[.Server.connections(id: server.id)].filter { connection in
            !urls.contains(connection.url) && connection.url.host?.hasSuffix(".plex.direct") != true
        }

        serverState.serverConnections = result
        serverState.activeServerConnection = result.first
        serverState.isAutoSwitchEnabled = true
        return serverState
    }

    private static func name(of reach: PlexServer.Reach) -> String {
        switch reach {
        case .local: L10n.plexConnectionLocal
        case .remote: L10n.plexConnectionRemote
        case .relay: L10n.plexConnectionRelay
        }
    }

    private static func interface(for reach: PlexServer.Reach, hasRemote: Bool) -> ServerConnection.Interface {
        #if os(iOS)
        reach == .local && hasRemote ? .wifi : .any
        #else
        // An Apple TV may be wired.
        .any
        #endif
    }
}
