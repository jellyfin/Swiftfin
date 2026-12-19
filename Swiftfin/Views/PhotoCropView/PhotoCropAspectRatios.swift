//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

enum AspectRatios: CaseIterable {

    case free
    case oneToOne
    case twoToThree
    case threeToTwo
    case fourToThree
    case sixteenToNine
    case twentyFourToSeven

    var label: AspectRatioFormatStyle.Value {
        guard let dimensions else { return .verbatim(L10n.custom) }

        return .ratio(Decimal(dimensions.width), Decimal(dimensions.height))
    }

    var ratio: Double? {
        guard let dimensions else { return nil }

        return Double(dimensions.width) / Double(dimensions.height)
    }

    private var dimensions: (width: Int, height: Int)? {
        switch self {
        case .free:
            nil
        case .oneToOne:
            (1, 1)
        case .twoToThree:
            (2, 3)
        case .threeToTwo:
            (3, 2)
        case .fourToThree:
            (4, 3)
        case .sixteenToNine:
            (16, 9)
        case .twentyFourToSeven:
            (24, 7)
        }
    }
}
