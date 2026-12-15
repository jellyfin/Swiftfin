//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension View {

    /// Explains why a connection failed because of a certificate, and offers to import one when that can help.
    @ContentBuilder
    func certificateFailureAlert(_ failure: Binding<TLSProblemError?>) -> some View {
        modifier(CertificateFailureAlert(failure: failure))
    }
}

private struct CertificateFailureAlert: ViewModifier {

    @Router
    private var router

    @Binding
    var failure: TLSProblemError?

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .alert(
                L10n.connectionFailed,
                isPresented: Binding(
                    get: { failure != nil },
                    set: { if !$0 { failure = nil } }
                ),
                presenting: failure
            ) { failure in
                if failure.problem.needsCA || failure.problem.needsClientCertificate {
                    Button(L10n.importCertificate) {
                        router.route(to: .endpointCertificates(endpoint: failure.endpoint, testURL: failure.url))
                    }
                }

                Button(L10n.ok, role: .cancel) {}
            } message: { failure in
                Text(failure.localizedDescription)
            }
    }
}
