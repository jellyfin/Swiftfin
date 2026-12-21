//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension MediaStreamType: Displayable {

    var displayText: Text {
        displayTitle
    }

    var displayTitle: String {
        switch self {
        case .audio:
            L10n.audio
        case .video:
            L10n.video
        case .subtitle:
            L10n.subtitle
        case .lyric:
            L10n.lyrics
        case .embeddedImage:
            L10n.image
        case .data:
            L10n.other
        }
    }
}
