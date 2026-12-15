//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import Get
import JellyfinAPI
import Logging
import OrderedCollections
import Pulse

@MainActor
@Observable
@StatefulObservable
final class ConnectToServerViewModel {

    @CasePathable
    enum Action {

        case addConnection(serverState: ServerState)
        case cancel
        case connect(url: String)
        case searchForServers

        var transition: Transition {
            switch self {
            case .addConnection, .searchForServers: .none
            case .cancel: .to(.initial)
            case .connect: .loop(.connecting)
            }
        }
    }

    enum Event {

        case connected(ServerState)
        case duplicateServer(ServerState)
        case error
    }

    enum State {

        case connecting
        case initial
    }

    let logger = Logger.swiftfin()

    private(set) var localServers: OrderedSet<ServerState> = []

    @Function(\Action.Cases.connect)
    private func connectToServer(_ url: String) async throws {
        let formattedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .objectReplacement)
            .trimmingCharacters(in: ["/"])
            .prepending("http://", if: !url.contains("://"))

        guard let parsedURL = URL(string: formattedURL)
        else {
            throw ErrorMessage(L10n.invalidURL)
        }

        let url = parsedURL.normalizedServerConnectionURL ?? parsedURL

        guard url.host != nil else {
            throw ErrorMessage(L10n.invalidURL)
        }

        let client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: url),
            sessionDelegate: URLSessionProxyDelegate.swiftfin()
        )

        let response: Response<PublicSystemInfo>

        do {
            response = try await client.send(Paths.getPublicSystemInfo)
        } catch {
            try Task.checkCancellation()

            // Show why the TLS connection failed, so that a certificate can be imported
            if let failure = ServerCertificateStore.shared.failure(for: error, url: url) {
                throw failure
            }

            throw error
        }

        try Task.checkCancellation()

        guard let name = response.value.serverName,
              let id = response.value.id
        else {
            logger.critical("Missing server data from network call")
            throw ErrorMessage(L10n.unknownError)
        }

        let connectionURL = processConnectionURL(
            initial: url,
            response: response.response.url
        )

        let newServerState = ServerState(
            urls: [connectionURL],
            currentURL: connectionURL,
            name: name,
            id: id,
            userIDs: []
        )

        let isDuplicateServer = StoredValues[.Server.servers]
            .contains { $0.id == newServerState.id }

        guard !isDuplicateServer else {
            events.send(.duplicateServer(newServerState))
            return
        }

        try await save(server: newServerState)
        try Task.checkCancellation()

        events.send(.connected(newServerState))
    }

    private func processConnectionURL(initial url: URL, response: URL?) -> URL {
        let normalizedURL = url.normalizedServerConnectionURL ?? url

        guard let response else { return normalizedURL }

        if url.scheme != response.scheme ||
            url.host != response.host {
            let newURL = response.absoluteString.trimmingSuffix(
                Paths.getPublicSystemInfo.url?.absoluteString ?? ""
            )
            return URL(string: newURL)?.normalizedServerConnectionURL ?? normalizedURL
        }

        return normalizedURL
    }

    private func save(server: ServerState) async throws {
        let publicInfo = try await server.getPublicSystemInfo()
        try Task.checkCancellation()

        let newServers = StoredValues[.Server.servers]
            .appending(server)

        StoredValues[.Server.servers] = newServers
        StoredValues[.Server.publicInfo(id: server.id)] = publicInfo
    }

    @Function(\Action.Cases.addConnection)
    private func _addConnection(_ server: ServerState) throws {
        guard let existingServer = StoredValues[.Server.servers].first(where: { $0.id == server.id }) else {
            logger.critical("Could not find server to add new url")
            throw ErrorMessage("An internal error has occurred")
        }

        var connections = existingServer.ensureServerConnections()

        let normalizedURL = server.currentURL.normalizedServerConnectionURL ?? server.currentURL

        let connection = connections.first { $0.url == normalizedURL } ?? {
            let connection = ServerConnection(
                id: UUID().uuidString,
                name: normalizedURL.absoluteString,
                url: normalizedURL,
                interface: .any,
                priority: connections.count
            )
            connections.append(connection)
            return connection
        }()

        existingServer.serverConnections = connections

        existingServer.activeServerConnection = connection
        Notifications[.didChangeServerConnection].post(connection)
    }

    @Function(\Action.Cases.searchForServers)
    private func _searchForServers() async {
        do {
            for try await server in JellyfinClient.discover() {
                guard !Task.isCancelled else { return }

                localServers.append(
                    ServerState(
                        urls: [server.url],
                        currentURL: server.url,
                        name: server.name,
                        id: server.id,
                        userIDs: []
                    )
                )
            }
        } catch {
            guard !Task.isCancelled else { return }

            logger.error("Local server discovery failed: \(error.localizedDescription)")
        }
    }
}
