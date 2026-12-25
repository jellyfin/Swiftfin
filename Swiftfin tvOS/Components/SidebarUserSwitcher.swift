//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import SwiftUI

struct SidebarUserSwitcher: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @FocusState
    private var isFocused: Bool

    @State
    private var error: Error?

    private func switchUser(to user: UserState) {
        guard let authenticationAction else { return }

        Task { @MainActor in
            do {
                try await userSessionManager.switchUser(
                    to: user,
                    authenticationAction: authenticationAction
                )
                UIDevice.feedback(.success)
            } catch is CancellationError {
                return
            } catch {
                self.error = error
            }
        }
    }

    @ContentBuilder
    var body: some View {
        if let userSession = userSessionManager.currentSession {
            let servers = StoredValues[.Server.servers]
            let users = StoredValues[.User.users]
                .filter { $0.id != userSession.user.id }
                .sorted(using: \.username)

            Menu {
                Section(L10n.switchUser) {
                    ForEach(users) { user in
                        Button {
                            switchUser(to: user)
                        } label: {
                            let server = servers.first(where: { $0.id == user.serverID })

                            Label {
                                Text(user.username)

                                if servers.count > 1, let server {
                                    Text(server.name)
                                }
                            } icon: {
                                if let server {
                                    UserProfileImage(
                                        userID: user.id,
                                        source: user.profileImageSource(client: server.client),
                                        pipeline: .Swiftfin.local
                                    )
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 16) {
                    UserProfileImage(
                        userID: userSession.user.id,
                        source: userSession.user.profileImageSource(client: userSession.server.client),
                        pipeline: .Swiftfin.local
                    )
                    .frame(width: 44, height: 44)

                    Text(userSession.user.username)
                        .lineLimit(1)
                }
                .foregroundStyle(isFocused ? .black : .white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 64)
                .background {
                    Color.clear
                        .glassEffect(isFocused ? .regular.tint(.white) : .regular, in: .capsule)
                        .frame(height: isFocused ? 74 : 64)
                        .padding(.horizontal, isFocused ? -4 : 0)
                }
                .animation(.easeInOut(duration: 0.125), value: isFocused)
            }
            .menuStyle(.borderlessButton)
            .focused($isFocused)
            .disabled(users.isEmpty)
            .accessibilityIdentifier("sidebarUserSwitcher")
            .errorMessage($error)
        }
    }
}
