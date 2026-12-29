//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct PlexSignInButton: View {

    private enum Purpose {
        case addServer(onFinish: () -> Void)
        case approve(onApproval: (String) -> Void)
    }

    private static let plexYellow = Color(red: 0.90, green: 0.63, blue: 0.05)

    @State
    private var viewModel = PlexSignInViewModel()

    private let purpose: Purpose

    /// Adds one of the account's servers and signs in to it.
    init(onFinish: @escaping () -> Void) {
        self.purpose = .addServer(onFinish: onFinish)
    }

    /// Signs in to a server that is already saved.
    init(onApproval: @escaping (String) -> Void) {
        self.purpose = .approve(onApproval: onApproval)
    }

    private func start() {
        switch purpose {
        case let .addServer(onFinish):
            viewModel.signIn(onFinish: onFinish)
        case let .approve(onApproval):
            viewModel.approve(onApproval: onApproval)
        }
    }

    private func select(_ server: PlexServer) {
        guard case let .addServer(onFinish) = purpose else { return }
        viewModel.select(server, onFinish: onFinish)
    }

    private var servers: [PlexServer] {
        if case let .choosingServer(servers) = viewModel.state { servers } else { [] }
    }

    private var isPresentingError: Binding<Bool> {
        Binding(
            get: { viewModel.error != nil },
            set: { if !$0 { viewModel.error = nil } }
        )
    }

    private var isChoosingServer: Binding<Bool> {
        Binding(
            get: { servers.isNotEmpty },
            // Choosing a server also dismisses the dialog, so only the cancel button cancels.
            set: { _ in }
        )
    }

    #if os(tvOS)
    private var isPresentingCode: Binding<Bool> {
        Binding(
            get: { if case .waitingForApproval = viewModel.state { true } else { false } },
            set: { isPresented in
                if !isPresented, case .waitingForApproval = viewModel.state {
                    viewModel.cancel()
                }
            }
        )
    }

    @ContentBuilder
    private var codeView: some View {
        VStack(spacing: 60) {
            Text(L10n.signInWithPlex)
                .font(.title2)
                .fontWeight(.semibold)

            BulletedList(spacing: 16) {
                Text(L10n.plexLinkStep1)

                Text(L10n.plexLinkStep2)

                Text(L10n.quickConnectStep3)
            }

            if case let .waitingForApproval(pin) = viewModel.state {
                Text(pin.code.uppercased())
                    .tracking(10)
                    .font(.largeTitle)
                    .monospacedDigit()
            }

            Button(L10n.cancel, role: .cancel) {
                viewModel.cancel()
            }
        }
        .edgePadding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, ignoresSafeAreaEdges: .all)
    }
    #endif

    @ContentBuilder
    var body: some View {
        Button {
            if viewModel.isRunning {
                viewModel.cancel()
            } else {
                start()
            }
        } label: {
            HStack {
                if viewModel.isRunning {
                    ProgressView()
                        .tint(.black)
                    #if os(iOS)
                        // Keeps the button the same height while it is running.
                        .controlSize(.small)
                    #endif
                }

                Text(viewModel.isRunning ? L10n.cancel : L10n.signInWithPlex)
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
        }
        .fontWeight(.semibold)
        .backport
        .buttonStyle(.glassProminent.shadow(false).tint(Self.plexYellow))
        #if os(iOS)
            .controlSize(.large)
        #else
            .fullScreenCover(isPresented: isPresentingCode) {
                codeView
            }
        #endif
            .confirmationDialog(
                L10n.selectServer,
                isPresented: isChoosingServer,
                titleVisibility: .visible
            ) {
                ForEach(servers) { server in
                    Button(server.name) {
                        select(server)
                    }
                }

                Button(L10n.cancel, role: .cancel) {
                    viewModel.cancel()
                }
            }
            .alert(
                L10n.error,
                isPresented: isPresentingError,
                presenting: viewModel.error
            ) { _ in
                Button(L10n.dismiss, role: .cancel) {}
            } message: { error in
                Text(error.localizedDescription)
            }
    }
}
