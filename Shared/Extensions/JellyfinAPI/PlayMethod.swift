//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension PlayMethod: Displayable {

    var displayText: Text {
        displayTitle
    }

    var displayTitle: String {
        switch self {
        case .transcode:
            L10n.transcode
        case .directStream:
            L10n.directStream
        case .directPlay:
            L10n.directPlay
        }
    }
}
