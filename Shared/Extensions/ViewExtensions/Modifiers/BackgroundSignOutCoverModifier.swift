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

/// Covers the app while the signed-in content is in the background and may be signed out on return.
///
/// Uses a separate window to also cover presented sheets.
struct BackgroundSignOutCoverModifier: ViewModifier {

    @Injected(\.userSessionManager)
    private var userSessionManager

    @State
    private var window: UIWindow?

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .onNotification(.applicationDidEnterBackground) {
                show()
            }
            .onNotification(.applicationWillEnterForeground) {
                // Runs after the session manager has started any sign out
                Task { @MainActor in
                    if Defaults[.lastSignedInUserID] == .signedOut {
                        // Sheets would otherwise outlast the cover while animating away
                        UIApplication.shared.keyWindow?.rootViewController?.dismiss(animated: false)
                    } else {
                        hide()
                    }
                }
            }
            .onDisappear {
                hideAfterSignOut()
            }
    }

    private func show() {
        guard window == nil,
              Defaults[.signOutOnBackground],
              !userSessionManager.hasActivePlayback,
              let keyWindow = UIApplication.shared.keyWindow,
              let windowScene = keyWindow.windowScene
        else { return }

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = keyWindow.overrideUserInterfaceStyle
        window.rootViewController = UIHostingController(rootView: CoverView())
        window.windowLevel = .alert + 1
        window.isHidden = false

        self.window = window
    }

    private func hide() {
        window?.isHidden = true
        window = nil
    }

    private func hideAfterSignOut() {
        guard let window else { return }

        self.window = nil
        window.isUserInteractionEnabled = false

        UIView.animate(withDuration: 0.2) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
        }
    }
}

extension BackgroundSignOutCoverModifier {

    private struct CoverView: View {

        @ContentBuilder
        var body: some View {
            Image(.jellyfinBlobBlue)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: UIDevice.isTV ? 200 : 100)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }
}
