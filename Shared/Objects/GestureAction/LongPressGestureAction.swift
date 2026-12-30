//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum LongPressGestureAction: String, GestureAction {

    case none
    case gestureLock
    case playbackSpeed

    var displayText: Text {
        switch self {
        case .none:
            L10n.none
        case .gestureLock:
            L10n.gestureLock
        case .playbackSpeed:
            L10n.playbackSpeed
        }
    }
}
