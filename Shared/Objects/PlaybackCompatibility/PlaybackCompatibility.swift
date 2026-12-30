//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum PlaybackCompatibility: String, CaseIterable, Displayable, RawValueStorable {

    case auto
    case mostCompatible
    case directPlay
    case custom

    var displayText: Text {
        switch self {
        case .auto:
            L10n.auto
        case .mostCompatible:
            L10n.compatible
        case .directPlay:
            L10n.directPlay
        case .custom:
            L10n.custom
        }
    }
}
