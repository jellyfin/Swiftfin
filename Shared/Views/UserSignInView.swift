//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CollectionVGrid
import FactoryKit
import JellyfinAPI
import SwiftUI

struct UserSignInView: View {

    private enum Field: Hashable {

        case username
        case password
    }

    @AdaptiveLayout
    private var viewLayout

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @FocusState
    private var focusedTextField: Field?

    @Injected(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    @State
    private var accessPolicy: LocalUserAccessPolicy = .none
    @State
    private var existingUser: UserSignInViewModel.UserStateDataPair? = nil
    @State
    private var isPresentingExistingUser: Bool = false
    @State
    private var password: String = ""
    @State
    private var pinHint: String = ""
    @State
    private var username: String
    @State
    private var viewModel: UserSignInViewModel

    private let user: UserState?

    init(server: ServerState, user: UserState? = nil) {
        self.user = user
        self.username = user?.username ?? ""
        self.viewModel = UserSignInViewModel(server: server)
    }

    private func handleEvent(_ event: UserSignInViewModel._Event) {
        switch event {
        case let .connected(user):
            guard let authenticationAction else { return }

            viewModel.save(
                user: user,
                authenticationAction: (
                    authenticationAction,
                    accessPolicy,
                    accessPolicy.createReason(
                        user: user.state.state
                    )
                ),
                evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
            )

        case .error:
            break

        case let .existingUser(existingUser):
            if existingUser.state.state == user, let authenticationAction {
                let userState = existingUser.state.state
                let policy = userState.accessPolicy
                viewModel.saveExisting(
                    user: existingUser,
                    replaceForAccessToken: true,
                    authenticationAction: (authenticationAction, policy, policy.authenticateReason(user: userState)),
                    evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                )
            } else {
                self.existingUser = existingUser
                self.isPresentingExistingUser = true
            }

        case let .saved(user):
            Task { @MainActor in
                do {
                    try await userSessionManager.signIn(userID: user.id)
                    UIDevice.feedback(.success)
                    router.dismiss()
                } catch {
                    await viewModel.error(error)
                }
            }
        }
    }

    private func processEvaluatedPolicy(
        _ evaluatedPolicy: any EvaluatedLocalUserAccessPolicy
    ) -> any EvaluatedLocalUserAccessPolicy {
        if let pinPolicy = evaluatedPolicy as? PinEvaluatedUserAccessPolicy {
            return PinEvaluatedUserAccessPolicy(
                pin: pinPolicy.pin,
                pinHint: pinHint
            )
        }

        return evaluatedPolicy
    }

    // MARK: - Sign In Section

    private var isPlex: Bool {
        PlexBridge.isPlex(viewModel.server.currentURL)
    }

    @ContentBuilder
    private var accessPolicyFooter: some View {
        switch accessPolicy {
        case .requireDeviceAuthentication:
            Label(L10n.userDeviceAuthRequiredDescription, systemImage: "exclamationmark.circle.fill")
                .labelStyle(.sectionFooterWithImage(imageStyle: .orange))

        case .requirePin:
            Label(L10n.userPinRequiredDescription, systemImage: "exclamationmark.circle.fill")
                .labelStyle(.sectionFooterWithImage(imageStyle: .orange))

        case .none:
            EmptyView()
        }
    }

    @ContentBuilder
    private var plexSignInSection: some View {
        Section {
            PlexSignInButton(onApproval: { secret in
                viewModel.signInQuickConnect(secret: secret)
            })
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
                .listRowSeparator(.hidden)
            #endif
                .frame(maxHeight: 75)
                .disabled(viewModel.state == .signingIn)
        } header: {
            Text(L10n.signInToServer(viewModel.server.name))
        } footer: {
            accessPolicyFooter
        }
    }

    @ContentBuilder
    private var signInSection: some View {
        Section {
            TextField(L10n.username, text: $username)
                .disabled(user != nil)
                .autocorrectionDisabled()
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .focused($focusedTextField, equals: .username)
                .onSubmit {
                    focusedTextField = .password
                }

            SecureField(
                L10n.password,
                text: $password,
                maskToggle: .enabled
            ) {
                focusedTextField = nil

                viewModel.signIn(
                    username: username,
                    password: password
                )
            }
            .autocorrectionDisabled()
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .focused($focusedTextField, equals: .password)
        } header: {
            Text(L10n.signInToServer(viewModel.server.name))
        } footer: {
            accessPolicyFooter
        }

        if case .signingIn = viewModel.state {
            Button(role: .cancel) {
                viewModel.cancel()
            } label: {
                Text(L10n.cancel)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            #if os(iOS)
            .controlSize(.large)
            #endif
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .frame(maxHeight: 75)
        } else {
            Button {
                viewModel.signIn(
                    username: username,
                    password: password
                )
            } label: {
                Text(L10n.signIn)
                    .frame(maxWidth: .infinity)
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(.jellyfinPurple)
            #if os(iOS)
            .controlSize(.large)
            .listRowSeparator(.hidden)
            #endif
            .frame(maxHeight: 75)
            .disabled(username.isEmpty)
        }

        if user == nil, viewModel.isQuickConnectEnabled {
            Section {
                Button {
                    router.route(
                        to: .quickConnect(
                            client: viewModel.server.client
                        ) { secret in
                            await viewModel.signInQuickConnect(secret: secret)
                        }
                    )
                } label: {
                    Text(L10n.quickConnect)
                        .frame(maxWidth: .infinity)
                }
                .listRowInsets(.zero)
                .listRowBackground(Color.clear)
                .fontWeight(.semibold)
                .backport
                .buttonStyle(.glassProminent.shadow(false))
                .tint(.jellyfinPurple)
                #if os(iOS)
                .controlSize(.large)
                #endif
                #if os(iOS)
                .listRowSeparator(.hidden)
                #endif
                .disabled(viewModel.state == .signingIn)
            }
        }

        if let disclaimer = viewModel.serverDisclaimer {
            Section(L10n.disclaimer) {
                Text(disclaimer)
                    .font(.callout)
            }
        }
    }

    // MARK: - Public Users Section

    @ContentBuilder
    private var publicUsersSection: some View {
        Section(L10n.publicUsers) {
            if viewModel.publicUsers.isEmpty {
                Text(L10n.noPublicUsers)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                if !viewLayout.isLarge {
                    ForEach(viewModel.publicUsers) { user in
                        ChevronButton {
                            username = user.name ?? ""
                            password = ""
                            focusedTextField = .password
                        } label: {
                            HStack {
                                UserProfileImage(
                                    userID: user.id,
                                    source: user.profileImageSource(
                                        client: viewModel.server.client,
                                        maxWidth: 50
                                    )
                                )
                                .frame(width: 50, height: 50)

                                Text(user.name ?? .emptyDash)
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                            }
                        }
                    }
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 200), spacing: viewLayout.itemSpacing)],
                        spacing: viewLayout.itemSpacing
                    ) {
                        ForEach(viewModel.publicUsers) { user in
                            UserButton(
                                user: user,
                                client: viewModel.server.client
                            ) {
                                username = user.name ?? ""
                                password = ""
                                focusedTextField = .password
                            }
                            .withViewContext(.isOverComplexContent)
                        }
                    }
                }
            }
        }
        .disabled(viewModel.state == .signingIn)
    }

    @ContentBuilder
    private var contentView: some View {
        #if os(iOS)
        List {
            if isPlex {
                plexSignInSection
            } else {
                signInSection
                publicUsersSection.disabled(user != nil)
            }
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton(disabled: viewModel.state == .signingIn) {
            router.dismiss()
        }
        .topBarTrailing {
            if viewModel.state == .signingIn || viewModel.background.is(.gettingPublicData) {
                ProgressView()
            }

            Button(L10n.security, systemImage: "gearshape.fill") {
                router.route(
                    to: .userSecurity(
                        pinHint: $pinHint,
                        accessPolicy: $accessPolicy
                    )
                )
            }
        }
        #else
        SplitLoginWindowView(
            isLoading: viewModel.state == .signingIn,
            backgroundImageSource: viewModel.server.splashScreenImageSource
        ) {
            if isPlex {
                plexSignInSection
            } else {
                signInSection
            }
        } trailingContentView: {
            publicUsersSection.disabled(user != nil)
        }
        #endif
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        contentView
            .navigationTitle(L10n.signIn.localizedCapitalized)
            .interactiveDismissDisabled(viewModel.state == .signingIn)
            .onReceive(viewModel.events, perform: handleEvent)
            .onFirstAppear {
                focusedTextField = user == nil ? .username : .password
                viewModel.getPublicData()
            }
            .alert(
                L10n.duplicateUser,
                isPresented: $isPresentingExistingUser,
                presenting: existingUser
            ) { existingUser in
                let userState = existingUser.state.state
                let existingUserAccessPolicy = userState.accessPolicy

                Button(L10n.signIn) {
                    viewModel.saveExisting(
                        user: existingUser,
                        replaceForAccessToken: false,
                        authenticationAction: (
                            authenticationAction!,
                            existingUserAccessPolicy,
                            existingUserAccessPolicy.authenticateReason(
                                user: userState
                            )
                        ),
                        evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                    )
                }

                Button(L10n.replace) {
                    viewModel.saveExisting(
                        user: existingUser,
                        replaceForAccessToken: true,
                        authenticationAction: (
                            authenticationAction!,
                            existingUserAccessPolicy,
                            existingUserAccessPolicy.authenticateReason(
                                user: userState
                            )
                        ),
                        evaluatedPolicyMap: .init(action: processEvaluatedPolicy)
                    )
                }

                Button(L10n.dismiss, role: .cancel) {}
            } message: { existingUser in
                Text(L10n.duplicateUserSaved(existingUser.state.state.username))
            }
            .errorAlert(viewModel.events)
    }
}
