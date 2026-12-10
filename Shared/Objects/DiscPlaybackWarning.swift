//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

enum DiscPlaybackWarning: Storable {

    case disabled
    case lastShown(Date)

    @MainActor
    func showAlert(for intent: PlaybackIntent) -> Bool {
        guard (intent.mediaSource?.videoType ?? intent.item.videoType)?.isDisc == true else {
            return false
        }

        switch self {
        case .disabled:
            return false
        case let .lastShown(date):
            // Shows once per week, mirroring web.
            return !Calendar.current.isDate(date, equalTo: .now, toGranularity: .weekOfYear)
        }
    }
}
