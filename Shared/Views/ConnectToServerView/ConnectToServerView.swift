//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import SwiftUI

struct ConnectToServerView: View {

    @AppTheme
    private var theme

    @FocusState
    private var isURLFocused: Bool

    @Router
    private var router

    @State
    private var duplicateServer: ServerState? = nil
    @State
    private var url: String = ""
    @State
    private var viewModel = ConnectToServerViewModel()

    private let timer = Timer.publish(every: 12, on: .main, in: .common).autoconnect()

    private func onEvent(_ event: ConnectToServerViewModel._Event) {
        switch event {
        case let .connected(server):
            UIDevice.feedback(.success)
            Notifications[.didConnectToServer].post(server)
            router.dismiss()

        case let .duplicateServer(server):
            UIDevice.feedback(.warning)
            duplicateServer = server

        case .error:
            isURLFocused = true
        }
    }

    @ContentBuilder
    private var plexSection: some View {
        Section {
            PlexSignInButton(onFinish: {
                UIDevice.feedback(.success)
                router.dismiss()
            })
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
                .listRowSeparator(.hidden)
            #endif
                .frame(maxHeight: 75)
        }
        .disabled(viewModel.state == .connecting)
    }

    @ContentBuilder
    private var connectSection: some View {
        Section(L10n.connectToServer) {
            TextField(L10n.url, text: $url)
                .disableAutocorrection(true)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .focused($isURLFocused)
        }

        if viewModel.state == .connecting {
            Button(role: .cancel) {
                viewModel.cancel()
            } label: {
                Text(L10n.cancel)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            #if os(iOS)
            .controlSize(.large)
            #endif
            .frame(maxHeight: 75)
        } else {
            Button {
                isURLFocused = false
                viewModel.connect(url: url)
            } label: {
                Text(L10n.connect)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(theme.accentColor)
            #if os(iOS)
            .controlSize(.large)
            #endif
            .frame(maxHeight: 75)
            .disabled(url.isEmpty)
        }
    }

    // MARK: - Local Servers Section

    @ContentBuilder
    private var localServersSection: some View {
        Section(L10n.localServers) {
            if viewModel.localServers.isEmpty {
                Text(L10n.noLocalServersFound)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach(viewModel.localServers) { server in
                    LocalServerButton(server: server) {
                        url = server.currentURL.absoluteString
                        viewModel.connect(url: server.currentURL.absoluteString)
                    }
                }
            }
        }
    }

    @ContentBuilder
    private var contentView: some View {
        #if os(iOS)
        List {
            plexSection

            connectSection

            localServersSection
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: viewModel.state == .connecting) {
            router.dismiss()
        }
        #else
        SplitLoginWindowView(
            isLoading: viewModel.state == .connecting
        ) {
            plexSection

            connectSection
        } trailingContentView: {
            localServersSection
        }
        #endif
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        contentView
            .navigationTitle(L10n.connect)
            .interactiveDismissDisabled(viewModel.state == .connecting)
            .onFirstAppear {
                viewModel.searchForServers()
            }
            .onReceive(timer) { _ in
                guard viewModel.state != .connecting else { return }

                viewModel.searchForServers()
            }
            .onDisappear {
                viewModel.cancel()
            }
            .onReceive(viewModel.events, perform: onEvent)
            .topBarTrailing {
                if viewModel.state == .connecting {
                    ProgressView()
                }
            }
            .sheet(item: $duplicateServer) { server in
                DuplicateServerConnectionView(server: server) {
                    viewModel.addConnection(serverState: server)
                    duplicateServer = nil
                    router.dismiss()
                }
            }
            .errorAlert(viewModel.events)
    }
}
