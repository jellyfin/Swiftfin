//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import SwiftUI

struct UserSessionRootView: View {

    @Environment(\.localUserAuthenticationAction)
    private var authenticationAction

    @InjectedObject(\.userSessionManager)
    private var userSessionManager

    @ContentBuilder
    var body: some View {
        ZStack {
            switch userSessionManager.state {
            case .initial:
                ProgressView()

            case .signedOut:
                NavigationInjectionView(coordinator: .init()) {
                    SelectUserView()
                }

            case .signedIn:
                PosterPreferencesEnvironment {
                    MainTabView()
                }
                .id(userSessionManager.currentSession.map(ObjectIdentifier.init))
            }

            if userSessionManager.isObscured {
                Image(.jellyfinBlobBlue)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: UIDevice.isTV ? 200 : 100)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                    .zIndex(1)
                    // Stay until the signed-out view has replaced the signed-in view underneath
                    .transition(.asymmetric(
                        insertion: .identity,
                        removal: .opacity.animation(.linear(duration: 0.1).delay(0.1))
                    ))
            }
        }
        .animation(.linear(duration: 0.1), value: userSessionManager.state)
        .task {
            await userSessionManager.start()
        }
        .onOpenURL { url in
            guard let authenticationAction else { return }

            Task {
                await userSessionManager.handleOpenURL(
                    url,
                    authenticationAction: authenticationAction
                )
            }
        }
    }
}

private struct PosterPreferencesEnvironment<Content: View>: View {

    @Default(.Customization.Poster.configuration)
    private var posterConfiguration

    let content: Content

    init(@ContentBuilder content: () -> Content) {
        self.content = content()
    }

    @ContentBuilder
    var body: some View {
        content
            .environment(\.posterConfiguration, posterConfiguration)
    }
}
