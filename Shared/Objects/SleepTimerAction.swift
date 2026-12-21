//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum SleepTimerAction: String, CaseIterable, Displayable, Storable {

    case pause
    case stop

    var displayText: Text {
        switch self {
        case .pause:
            L10n.pause
        case .stop:
            L10n.stop
        }
    }
}
