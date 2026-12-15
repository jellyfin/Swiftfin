//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension ConnectToServerView {

    /// Opens the certificates of an `https` address, so they can be added before the first connection.
    struct ServerCertificatesSection: View {

        @Router
        private var router

        let address: String

        @ContentBuilder
        var body: some View {
            if let url = TLSEndpoint.httpsURL(fromAddress: address), let endpoint = TLSEndpoint(url: url) {
                Section {
                    ChevronButton(L10n.certificates) {
                        router.route(to: .endpointCertificates(endpoint: endpoint, testURL: url))
                    }
                } header: {
                    Text(L10n.advanced)
                } footer: {
                    Text(L10n.certificatesConnectDescription)
                }
            }
        }
    }
}
