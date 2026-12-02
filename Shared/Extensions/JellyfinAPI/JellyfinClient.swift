//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get
import JellyfinAPI
#if !os(macOS)
import UIKit
#endif

extension JellyfinClient.Configuration {

    static func swiftfinConfiguration(
        url: URL,
        accessToken: String? = nil
    ) -> Self {
        #if os(macOS)
        let client = "Swiftfin macOS"
        let name = Host.current().localizedName ?? "Mac"
        let deviceID = macDeviceID
        #else
        let client = "Swiftfin \(UIDevice.platform)"
        let name = UIDevice.current.name
        let deviceID = "\(UIDevice.platform)_\(UIDevice.vendorUUIDString)"
        #endif

        let deviceName = name
            .folding(options: .diacriticInsensitive, locale: .current)
            .unicodeScalars
            .filter { CharacterSet.urlQueryAllowed.contains($0) }
            .description
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.1"

        return .init(
            url: url,
            accessToken: accessToken,
            client: client,
            deviceName: deviceName,
            deviceID: deviceID,
            version: version
        )
    }

    #if os(macOS)
    private static var macDeviceID: String {
        let key = "JellyfinDeviceID"
        if let existing = UserDefaults.standard.string(forKey: key) {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
    #endif
}
