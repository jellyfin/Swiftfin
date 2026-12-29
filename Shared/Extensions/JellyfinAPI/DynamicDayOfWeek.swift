//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension DynamicDayOfWeek: Displayable {

    var displayText: Text {
        switch self {
        case .sunday:
            DayOfWeek.sunday.displayText
        case .monday:
            DayOfWeek.monday.displayText
        case .tuesday:
            DayOfWeek.tuesday.displayText
        case .wednesday:
            DayOfWeek.wednesday.displayText
        case .thursday:
            DayOfWeek.thursday.displayText
        case .friday:
            DayOfWeek.friday.displayText
        case .saturday:
            DayOfWeek.saturday.displayText
        case .everyday:
            L10n.everyday
        case .weekday:
            L10n.weekday
        case .weekend:
            L10n.weekend
        }
    }
}
