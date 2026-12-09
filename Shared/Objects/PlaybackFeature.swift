//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

enum PlaybackFeature: String, CaseIterable, Displayable, Storable {

    case dolbyVision
    case hdr
    case trueHD
    case dtsHD

    var displayTitle: String {
        switch self {
        case .dolbyVision:
            L10n.dolbyVision
        case .hdr:
            L10n.hdr
        case .trueHD:
            L10n.trueHD
        case .dtsHD:
            L10n.dtsHD
        }
    }

    var directPlayAudioCodecs: [AudioCodec] {
        switch self {
        case .dolbyVision, .hdr:
            []
        case .trueHD:
            [.truehd]
        case .dtsHD:
            [.dts_hd]
        }
    }

    var transcodingAudioCodecs: [AudioCodec] {
        switch self {
        case .dolbyVision, .hdr:
            []
        case .trueHD:
            [.truehd]
        case .dtsHD:
            [.dts, .dts_hd]
        }
    }

    var restrictingCodecProfile: CodecProfile? {
        switch self {
        case .dolbyVision, .hdr, .trueHD:
            nil
        case .dtsHD:
            CodecProfile(
                codec: AudioCodec.dts.rawValue,
                type: .videoAudio,
                conditions: {
                    for profile in ["DTS-HD MA", "DTS-HD HRA", "DTS-HD MA + DTS:X", "DTS-HD MA + DTS:X IMAX"] {
                        ProfileCondition(
                            condition: .notEquals,
                            isRequired: false,
                            property: .audioProfile,
                            value: profile
                        )
                    }
                }
            )
        }
    }
}
