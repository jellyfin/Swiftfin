//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum BoxSetDisplayOrder: String, CaseIterable, Displayable, Identifiable {

    case dateModified = "DateModified"
    case sortName = "SortName"
    case premiereDate = "PremiereDate"

    var id: String {
        rawValue
    }

    var displayText: Text {
        switch self {
        case .dateModified:
            L10n.dateModified
        case .sortName:
            L10n.sortName
        case .premiereDate:
            L10n.premiereDate
        }
    }
}
