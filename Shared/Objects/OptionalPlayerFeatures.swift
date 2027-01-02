//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

enum OptionalPlayerFeatures: String, CaseIterable, Displayable, Storable {

    case dolbyVision
    case hdr
    case trueHD

    var displayTitle: String {
        switch self {
        case .dolbyVision:
            L10n.dolbyVision
        case .hdr:
            L10n.hdr
        case .trueHD:
            L10n.trueHD
        }
    }

    var audioCodecs: [AudioCodec] {
        switch self {
        case .dolbyVision, .hdr:
            []
        case .trueHD:
            [.truehd]
        }
    }
}
