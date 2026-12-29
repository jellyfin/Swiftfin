//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension ViewLayout {

    var supplementContentSpacing: CGFloat {
        value(standard: edgePadding, large: 30)
    }

    var supplementCardInset: CGFloat {
        value(standard: 12, large: 24)
    }

    var supplementCardContentCornerRadius: CGFloat {
        8
    }

    var supplementCardCornerRadius: CGFloat {
        supplementCardContentCornerRadius + supplementCardInset
    }

    func supplementContentInsets(safeArea: EdgeInsets) -> EdgeInsets {
        EdgeInsets(
            top: 0,
            leading: max(safeArea.leading, edgePadding),
            bottom: max(safeArea.bottom, edgePadding),
            trailing: max(safeArea.trailing, edgePadding)
        )
    }
}
