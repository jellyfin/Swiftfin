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

@MainActor
struct CatalogSessionStore {

    enum StoreError: Error {

        case authorizationRequired
        case status(OSStatus)
    }

    private let service: String
    init(service: String = Bundle.main.bundleIdentifier ?? "org.jellyfin.swiftfin.macos") {
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "JellyfinSession",
        ]
    }

    func load(allowInteraction: Bool = false) throws -> SavedCatalogSession? {
        if allowInteraction {
            return try read()
        }

        // File-based Keychain items use the process interaction setting.
        var wasAllowed = DarwinBoolean(false)
        try check(SecKeychainGetUserInteractionAllowed(&wasAllowed))
        if !wasAllowed.boolValue {
            return try read()
        }

        try check(SecKeychainSetUserInteractionAllowed(false))
        defer { _ = SecKeychainSetUserInteractionAllowed(true) }
        return try read()
    }

    private func read() throws -> SavedCatalogSession? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &value)
        if status == errSecItemNotFound {
            return nil
        }
        try check(status)
        guard let data = value as? Data else { throw StoreError.status(errSecDecode) }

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
        switch status {
        case errSecSuccess: break
        case errSecInteractionNotAllowed, errSecInteractionRequired, errSecAuthFailed, errSecUserCanceled:
            throw StoreError.authorizationRequired
        default: throw StoreError.status(status)
        }
    }
}
