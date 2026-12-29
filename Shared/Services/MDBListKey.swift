//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import KeychainSwift

/// The MDBList key: the one built into the app, or else the person's own, kept in the keychain.
enum MDBListKey {

    private static let keychainKey = "mdblist-apiKey"

    /// Set by `MDBLIST_API_KEY` in the git-ignored `XcodeConfig/DevelopmentTeam.xcconfig`.
    static let builtIn = (Bundle.main.object(forInfoDictionaryKey: "MDBListAPIKey") as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .nilIfBlank

    static var current: String? {
        builtIn ?? Container.shared.keychainService().get(keychainKey)
    }

    static func store(_ key: String) -> Bool {
        Container.shared.keychainService().set(key, forKey: keychainKey)
    }

    static func remove() {
        Container.shared.keychainService().delete(keychainKey)
    }
}
