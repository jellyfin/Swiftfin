//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import SwiftUI
import UIKit

/// Shows video full screen on a connected display in place of system mirroring.
///
/// The system mirrors the device until a window is attached to the external scene,
/// so the window only exists while a player has content to present.
@MainActor
@Observable
final class ExternalDisplay {

    static let shared = ExternalDisplay()

    private struct Presentation {

        let owner: ObjectIdentifier
        let content: AnyView
    }

    private var presentation: Presentation?
    private var windowScene: UIWindowScene?

    @ObservationIgnored
    private var window: UIWindow?
    @ObservationIgnored
    private var cancellables: Set<AnyCancellable> = []

    var isPresenting: Bool {
        presentation != nil && windowScene != nil
    }

    /// Scenes are observed instead of relying on a scene delegate, because SwiftUI
    /// installs its own delegate on the external scenes that the system connects.
    private init() {
        windowScene = UIApplication.shared.connectedScenes
            .compactMap(Self.externalWindowScene)
            .first

        NotificationCenter.default.publisher(for: UIScene.willConnectNotification)
            .sink { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let scene = Self.externalWindowScene(notification.object) else { return }

                    self?.windowScene = scene
                    self?.updateWindow()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScene.didDisconnectNotification)
            .sink { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self, let windowScene = self.windowScene, notification.object as? UIScene === windowScene else { return }

                    self.windowScene = nil
                    self.updateWindow()
                }
            }
            .store(in: &cancellables)
    }

    private static func externalWindowScene(_ object: Any?) -> UIWindowScene? {
        guard let scene = object as? UIWindowScene,
              scene.session.role == .windowExternalDisplayNonInteractive
        else { return nil }

        return scene
    }

    // MARK: - Content

    func present(_ content: some View, for owner: AnyObject) {
        presentation = Presentation(owner: ObjectIdentifier(owner), content: AnyView(content))
        updateWindow()
    }

    /// A dismissed player must not remove the content of the player that replaced it.
    func dismiss(for owner: AnyObject) {
        guard presentation?.owner == ObjectIdentifier(owner) else { return }

        presentation = nil
        updateWindow()
    }

    private func updateWindow() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil

        guard let presentation, let windowScene else { return }

        let controller = UIHostingController(rootView: presentation.content)
        controller.safeAreaRegions = []
        controller.view.backgroundColor = .black

        // Never make this window key, the device keeps handling all input.
        let window = UIWindow(windowScene: windowScene)
        // The display can change its resolution while connected.
        window.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.backgroundColor = .black
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }
}
