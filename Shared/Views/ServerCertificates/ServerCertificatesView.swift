//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Algorithms
import SwiftUI

/// All server addresses that have certificates, plus the addresses of the current server.
struct ServerCertificatesView: View {

    @Router
    private var router

    /// Addresses of the current server, shown even when they have no certificates yet.
    let serverURLs: [URL]

    @State
    private var endpoints: [TLSEndpoint] = []
    @State
    private var isPresentingAddPrompt = false
    @State
    private var newAddress = ""
    @State
    private var isAddressInvalid = false

    init(serverURLs: [URL] = []) {
        self.serverURLs = serverURLs
    }

    private var serverEndpoints: [TLSEndpoint] {
        Array(serverURLs.compactMap(TLSEndpoint.init(url:)).uniqued())
    }

    private var otherEndpoints: [TLSEndpoint] {
        endpoints.filter { !serverEndpoints.contains($0) }
    }

    private func refresh() {
        endpoints = ServerCertificateStore.shared.endpoints
    }

    private func route(to endpoint: TLSEndpoint) {
        let testURL = serverURLs.first { TLSEndpoint(url: $0) == endpoint }
        router.route(to: .endpointCertificates(endpoint: endpoint, testURL: testURL))
    }

    private func addAddress() {
        guard let endpoint = TLSEndpoint(url: TLSEndpoint.httpsURL(fromAddress: newAddress)) else {
            isAddressInvalid = true
            return
        }

        router.route(to: .endpointCertificates(endpoint: endpoint))
    }

    @ContentBuilder
    private func endpointButton(_ endpoint: TLSEndpoint) -> some View {
        let configuration = ServerCertificateStore.shared.configuration(for: endpoint)

        ChevronButton {
            route(to: endpoint)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(endpoint.description)

                Text(summary(of: configuration))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func summary(of configuration: ServerCertificateStore.Configuration) -> String {
        var parts: [String] = []

        if configuration.ca.isNotEmpty {
            parts.append(L10n.caCertificatesCount(configuration.ca.count))
        }

        if configuration.client != nil {
            parts.append(L10n.clientCertificate)
        }

        return parts.isEmpty ? L10n.noCertificates : parts.joined(separator: ", ")
    }

    @ContentBuilder
    var body: some View {
        Form(systemImage: "lock.shield") {
            if serverEndpoints.isNotEmpty {
                Section(L10n.server) {
                    ForEach(serverEndpoints) { endpoint in
                        endpointButton(endpoint)
                    }
                }
            }

            if otherEndpoints.isNotEmpty {
                Section(L10n.other) {
                    ForEach(otherEndpoints) { endpoint in
                        endpointButton(endpoint)
                    }
                }
            }

            Section {
                Button(L10n.addServerAddress, systemImage: "plus") {
                    newAddress = ""
                    isPresentingAddPrompt = true
                }
            } footer: {
                Text(L10n.certificatesDescription)
            }
        }
        .navigationTitle(L10n.certificates)
        .onAppear(perform: refresh)
        .onReceive(ServerCertificateStore.shared.changes) { _ in
            refresh()
        }
        .alert(L10n.addServerAddress, isPresented: $isPresentingAddPrompt) {
            TextField(L10n.serverAddressPlaceholder, text: $newAddress)
                #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                #endif

            Button(L10n.cancel, role: .cancel) {}

            Button(L10n.add, action: addAddress)
        } message: {
            Text(L10n.certificatesHTTPSOnly)
        }
        .alert(L10n.invalidURL, isPresented: $isAddressInvalid) {
            Button(L10n.ok, role: .cancel) {}
        } message: {
            Text(L10n.certificatesHTTPSOnly)
        }
    }
}

extension ServerState {

    /// The addresses of this server, for the certificates screen. The active one is first.
    var certificateURLs: [URL] {
        [effectiveServerURL] + serverConnections.map(\.url) + [currentURL]
    }

    var certificateEndpoints: Set<TLSEndpoint> {
        Set(certificateURLs.compactMap(TLSEndpoint.init(url:)))
    }
}
