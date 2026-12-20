//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct LocalUserAccessPolicyView: View {

    @Binding
    private var pinHint: String
    @Binding
    private var accessPolicy: LocalUserAccessPolicy

    @Router
    private var router

    @State
    private var listSize: CGSize = .zero
    @State
    private var updatePinHint: String
    @State
    private var updateSignInPolicy: LocalUserAccessPolicy

    init(
        pinHint: Binding<String>,
        accessPolicy: Binding<LocalUserAccessPolicy>
    ) {
        self._pinHint = pinHint
        self._accessPolicy = accessPolicy
        self._updatePinHint = State(initialValue: pinHint.wrappedValue)
        self._updateSignInPolicy = State(initialValue: accessPolicy.wrappedValue)
    }

    @ContentBuilder
    var body: some View {
        List {
            Section {
                Picker(L10n.security, selection: $updateSignInPolicy)
            } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        L10n.additionalSecurityAccessDescription
                    )

                    // frame necessary with bug within BulletedList
                    BulletedList {
                        VStack(alignment: .leading, spacing: 5) {
                            LocalUserAccessPolicy.requireDeviceAuthentication
                                .displayText
                                .fontWeight(.semibold)

                            Text(L10n.requireDeviceAuthDescription)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            LocalUserAccessPolicy.requirePin
                                .displayText
                                .fontWeight(.semibold)

                            Text(L10n.requirePinDescription)
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            LocalUserAccessPolicy.none
                                .displayText
                                .fontWeight(.semibold)

                            Text(L10n.saveUserWithoutAuthDescription)
                        }
                    }
                    .frame(width: max(10, listSize.width - 50))
                }
            }

            if accessPolicy == .requirePin {
                Section {
                    TextField(L10n.hint, text: $updatePinHint)
                } header: {
                    Text(L10n.hint)
                } footer: {
                    Text(L10n.setPinHintDescription)
                }
            }
        }
        .animation(.linear, value: accessPolicy)
        .navigationTitle(L10n.security)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton {
            router.dismiss()
        }
        .onChange(of: updatePinHint) {
            let truncated = String(updatePinHint.prefix(120))
            updatePinHint = truncated
            pinHint = truncated
        }
        .onChange(of: updatePinHint) {
            pinHint = updatePinHint
        }
        .onChange(of: updateSignInPolicy) {
            accessPolicy = updateSignInPolicy
        }
        .trackingSize($listSize)
    }
}
