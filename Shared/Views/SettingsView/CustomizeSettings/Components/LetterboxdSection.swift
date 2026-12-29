//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension CustomizeSettingsView {

    /// Letterboxd ratings come from MDBList, where everyone needs their own free key.
    struct LetterboxdSection: View {

        @State
        private var enteredKey = ""
        @State
        private var error: Error?
        @State
        private var hasKey = MDBListKey.current != nil
        @State
        private var isChecking = false
        @State
        private var isEnteringKey = false

        private func save() {
            let key = enteredKey.trimmingCharacters(in: .whitespacesAndNewlines)
            enteredKey = ""
            guard !key.isEmpty else { return }

            isChecking = true
            Task { @MainActor in
                defer { isChecking = false }

                do {
                    try await MDBList(key: key).validate()
                    guard MDBListKey.store(key) else { throw ErrorMessage(L10n.unknownError) }
                    hasKey = true
                } catch MDBList.LookupError.invalidKey {
                    error = ErrorMessage(L10n.mdblistKeyRefused)
                } catch {
                    self.error = error
                }
            }
        }

        @ContentBuilder
        var body: some View {
            Section {
                ChevronButton(L10n.mdblistKey, content: hasKey ? L10n.mdblistKeySaved : L10n.none) {
                    isEnteringKey = true
                }
                .disabled(isChecking)
                .alert(L10n.mdblistKey, isPresented: $isEnteringKey) {
                    SecureField(L10n.mdblistKey, text: $enteredKey)

                    Button(L10n.save, action: save)

                    if hasKey {
                        Button(L10n.delete, role: .destructive) {
                            MDBListKey.remove()
                            hasKey = false
                        }
                    }

                    Button(L10n.cancel, role: .cancel) {
                        enteredKey = ""
                    }
                } message: {
                    Text(L10n.mdblistKeyDescription)
                }
            } header: {
                Text(verbatim: "Letterboxd")
            } footer: {
                Text(L10n.mdblistKeyDescription)
            }
            .errorMessage($error)
        }
    }
}
