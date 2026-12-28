//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
import UIKit

/// Starting with iOS 27 the external scene only connects while a view controller registers for it.
/// Earlier versions connect it by themselves. Both are received by `ExternalDisplay`.
@available(iOS 27.0, *)
struct ExternalDisplaySceneAccessory: UIViewControllerRepresentable {

    /// Scene accessories require a delegate class.
    private final class SceneDelegate: UIResponder, UIWindowSceneDelegate {}

    final class Coordinator {

        var registration: UISceneAccessoryRegistration?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear

        let configuration = UISceneConfiguration(name: nil, sessionRole: .windowExternalDisplayNonInteractive)
        configuration.delegateClass = SceneDelegate.self

        context.coordinator.registration = controller.registerSceneAccessory(
            .externalNonInteractive(sceneConfiguration: configuration)
        )

        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) {
        if let registration = coordinator.registration {
            controller.unregisterSceneAccessory(registration)
        }
    }
}
