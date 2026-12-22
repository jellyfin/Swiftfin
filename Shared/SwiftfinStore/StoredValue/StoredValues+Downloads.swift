//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

extension StoredValues.Keys {

    enum Downloads {

        static func records(userID: String) -> Key<[DownloadRecord]> {
            UserKey(
                ownerID: userID,
                field: "downloadRecords",
                default: []
            )
        }

        static func autoRules(userID: String) -> Key<[AutoDownloadRule]> {
            UserKey(
                ownerID: userID,
                field: "downloadAutoRules",
                default: []
            )
        }

        static func offlineProgressQueue(userID: String) -> Key<[OfflineProgressMutation]> {
            UserKey(
                ownerID: userID,
                field: "downloadOfflineProgressQueue",
                default: []
            )
        }
    }
}
