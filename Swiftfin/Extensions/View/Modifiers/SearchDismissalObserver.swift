//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// SwiftUI on iOS 27.2 isn't told when the search field's cancel button closes search,
/// so it keeps the query and, if the keyboard was up, opens search again right away.
/// This watches the underlying search controller and reports when it closes.
struct SearchDismissalObserver: UIViewControllerRepresentable {

    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> UISearchDismissalObserverController {
        UISearchDismissalObserverController()
    }

    func updateUIViewController(_ uiViewController: UISearchDismissalObserverController, context: Context) {
        uiViewController.onDismiss = onDismiss
    }
}

class UISearchDismissalObserverController: UIViewController {

    var onDismiss: () -> Void = {}

    private var observation: NSKeyValueObservation?
    private weak var observedSearchController: UISearchController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        observeSearchController()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        observeSearchController()
    }

    private func observeSearchController() {
        let ancestors = sequence(first: self as UIViewController, next: \.parent)

        guard let searchController = ancestors.lazy.compactMap(\.navigationItem.searchController).first,
              searchController !== observedSearchController else { return }

        observedSearchController = searchController
        observation = searchController.observe(\.isActive, options: [.old, .new]) { [weak self] _, change in
            guard change.oldValue == true, change.newValue == false else { return }

            MainActor.assumeIsolated {
                self?.onDismiss()
            }
        }
    }
}
