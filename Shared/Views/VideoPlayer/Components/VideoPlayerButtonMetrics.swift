//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer {

    struct ButtonMetrics {

        let font: Font
        let contentSize: CGFloat
        let padding: CGFloat
        let height: CGFloat
        let actionHorizontalPadding: CGFloat

        init(layout: ViewLayout) {
            let uiFont = UIFont.preferredFont(
                forTextStyle: .headline,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: layout.contentSizeCategory)
            )

            self.font = .system(size: uiFont.pointSize, weight: .semibold)
            self.contentSize = ceil(uiFont.lineHeight)
            self.height = max(44, contentSize + 16)
            self.padding = (height - contentSize) / 2
            self.actionHorizontalPadding = uiFont.pointSize
        }
    }
}

extension ViewLayout {

    var playerButtonMetrics: VideoPlayer.ButtonMetrics {
        VideoPlayer.ButtonMetrics(layout: self)
    }
}
