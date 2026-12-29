//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import KeychainSwift

/// The person's own MDBList key, kept in the keychain.
enum MDBListKey {

    private static let keychainKey = "mdblist-apiKey"

    static var current: String? {
        Container.shared.keychainService().get(keychainKey)
    }

    static func store(_ key: String) -> Bool {
        Container.shared.keychainService().set(key, forKey: keychainKey)
    }

    static func remove() {
        Container.shared.keychainService().delete(keychainKey)
    }
}
