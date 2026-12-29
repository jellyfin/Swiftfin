//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension FilterTrack {

    struct FilterTrackLabelStyle: LabelStyle {

        @AdaptiveLayout
        private var viewLayout

        @Environment(\.isFocused)
        private var isFocused

        let showsTitle: Bool
        let iconEdge: HorizontalEdge

        private var metrics: CapsuleButtonStyle.CapsuleControlMetrics {
            FilterTrack.metrics(for: viewLayout)
        }

        private var collapsedLabelWidth: CGFloat {
            metrics.minimumHeight - 2 * metrics.horizontalPadding
        }

        @ContentBuilder
        private func icon(_ image: some View) -> some View {
            image
                #if os(tvOS)
                    .frame(width: showsTitle || isFocused ? nil : collapsedLabelWidth)
                #endif
        }

        @ContentBuilder
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: viewLayout.value(standard: 4, large: metrics.labelSpacing)) {
                if iconEdge == .leading {
                    icon(configuration.icon)
                }

                configuration.title
                    .isVisible(showsTitle || isFocused)

                if iconEdge == .trailing {
                    icon(configuration.icon)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .frame(
                width: showsTitle || isFocused ? nil : viewLayout.value(standard: 32, large: collapsedLabelWidth),
                alignment: iconEdge == .leading ? .leading : .trailing
            )
        }
    }
}
