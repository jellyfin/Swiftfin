//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import AuthenticationServices
import UIKit

/// Shows Plex's sign-in page over the app. It shares Safari's sign-ins, so many people only have to approve.
@MainActor
final class PlexWebSession: NSObject, ASWebAuthenticationPresentationContextProviding {

    private var session: ASWebAuthenticationSession?

    /// - Parameter onClose: Called when the person closes the page, but not after `close()`.
    func open(_ url: URL, onClose: @escaping @MainActor () -> Void) throws {
        close()

        // Plex reports approval through the pin, so nothing ever calls this scheme.
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme("samazonprime")) { @Sendable [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.session != nil else { return }
                self.session = nil
                onClose()
            }
        }
        session.presentationContextProvider = self
        self.session = session

        guard session.start() else {
            self.session = nil
            throw ErrorMessage(L10n.unknownError)
        }
    }

    func close() {
        let current = session
        session = nil
        current?.cancel()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.keyWindow ?? ASPresentationAnchor()
    }
}
#endif
