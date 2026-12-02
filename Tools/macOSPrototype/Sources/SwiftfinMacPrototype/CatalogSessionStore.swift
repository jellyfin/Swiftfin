//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Security

struct SavedCatalogSession: Codable {

    let address: URL
    let username: String
    let userID: String
    let token: String
}

struct CatalogSessionStore {

    let service: String

    init(service: String = Bundle.main.bundleIdentifier ?? "org.jellyfin.swiftfin.mac-prototype") {
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "JellyfinSession",
        ]
    }

    func load() throws -> SavedCatalogSession? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &value)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = value as? Data else { throw StoreError(status: status) }

        return try JSONDecoder().decode(SavedCatalogSession.self, from: data)
    }

    func save(_ session: SavedCatalogSession) throws {
        let data = try JSONEncoder().encode(session)
        let values = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let attributes = query.merging(values) { _, value in value }
            try check(SecItemAdd(attributes as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound {
            try check(status)
        }
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw StoreError(status: status) }
    }

    private struct StoreError: Error {

        let status: OSStatus
    }
}
