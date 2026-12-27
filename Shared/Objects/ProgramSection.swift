//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum ProgramSection: String, CaseIterable, Codable, Displayable {

    case kids
    case movies
    case news
    case series
    case sports

    var displayText: Text {
        switch self {
        case .kids:
            L10n.kids
        case .movies:
            L10n.movies
        case .news:
            L10n.news
        case .series:
            L10n.series
        case .sports:
            L10n.sports
        }
    }
}
