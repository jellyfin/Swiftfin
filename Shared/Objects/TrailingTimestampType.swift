//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum TrailingTimestampType: String, CaseIterable, Displayable, Storable {

    case timeLeft
    case totalTime

    var displayText: Text {
        switch self {
        case .timeLeft:
            L10n.timeLeft
        case .totalTime:
            L10n.totalTime
        }
    }
}
