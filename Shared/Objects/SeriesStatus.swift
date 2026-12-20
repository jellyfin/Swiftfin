//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// TODO: move to SDK

enum SeriesStatus: String, CaseIterable, Displayable {

    case continuing = "Continuing"
    case ended = "Ended"
    case unreleased = "Unreleased"

    var displayText: Text {
        switch self {
        case .continuing:
            L10n.continuing
        case .ended:
            L10n.ended
        case .unreleased:
            L10n.unreleased
        }
    }
}
