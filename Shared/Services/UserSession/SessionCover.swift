//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
import UIKit

/// Hides the signed-in user's content while the app is in the background.
///
/// This is a separate window so that it also hides presented sheets, and so that the
/// system snapshot shown when returning to the app contains the cover instead.
@MainActor
final class SessionCover {

    private var window: UIWindow?
    private weak var coveredWindow: UIWindow?

    func show() {
        guard window == nil,
              let keyWindow = UIApplication.shared.keyWindow,
              let windowScene = keyWindow.windowScene
        else { return }

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = keyWindow.overrideUserInterfaceStyle
        window.rootViewController = UIHostingController(rootView: ContentView())
        window.windowLevel = .alert + 1
        window.isHidden = false

        self.window = window
        coveredWindow = keyWindow
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }

    /// Closes presented sheets underneath the cover, as they would otherwise outlast it while animating away.
    func dismissCoveredPresentations() {
        coveredWindow?.rootViewController?.dismiss(animated: false)
    }

    /// Fades out after the signed-in views have been replaced underneath.
    func hideAfterSignOut() {
        guard let window else { return }

        self.window = nil
        window.isUserInteractionEnabled = false

        UIView.animate(withDuration: 0.2, delay: 0.3) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
        }
    }
}

extension SessionCover {

    private struct ContentView: View {

        @ContentBuilder
        var body: some View {
            Image(.jellyfinBlobBlue)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 100)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }
}
