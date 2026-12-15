//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Pulse

extension URLSessionProxyDelegate {

    /// A session delegate with Swiftfin network logging that answers
    /// TLS challenges with the certificates of the server.
    static func swiftfin() -> URLSessionProxyDelegate {
        URLSessionProxyDelegate(
            logger: NetworkLogger.swiftfin(),
            delegate: CertificateSessionDelegate.shared
        )
    }
}
