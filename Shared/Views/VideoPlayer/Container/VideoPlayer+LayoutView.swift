//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import UIKit

extension VideoPlayer {

    final class LayoutView: UIView {

        /// The active division regions crossing this view (half open).
        private var divisions: [VideoPlayerFoldLayout.Division] = [] {
            didSet {
                if divisions != oldValue {
                    setNeedsLayout()
                }
            }
        }

        var foldLayout: VideoPlayerFoldLayout {
            VideoPlayerFoldLayout.make(bounds: bounds, divisions: divisions)
        }

        private func readDivisions() {
            #if os(iOS)
            if #available(iOS 27.1, *) {
                // Without `.includeInactive` iOS returns only active regions:
                // fully open, the list empties and the player spans the view.
                divisions = reservedRegions(kind: .division)
                    .map { VideoPlayerFoldLayout.Division(frame: $0.frame, isActive: true) }
            }
            #endif
        }

        override func updateConstraints() {
            readDivisions()
            super.updateConstraints()
        }

        override func layoutSubviews() {
            readDivisions()
            super.layoutSubviews()
        }
    }
}
