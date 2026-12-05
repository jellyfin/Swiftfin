//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import JellyfinAPI
import SwiftUI

struct PosterIndicatorsOverlay: View {

    @AdaptiveLayout
    private var viewLayout

    @AppTheme
    private var theme

    @Environment(\.isSelected)
    private var isSelected

    @Environment(\.posterConfiguration)
    private var posterConfiguration

    @ViewContextContains(.isInResume)
    private var isInResume

    @SharedBaseItem
    var item: BaseItemDto
    let posterDisplayType: PosterDisplayType

    private var indicators: PosterIndicator {
        posterConfiguration.indicators
    }

    private var indicatorSize: CGFloat {
        viewLayout.indicatorSize
    }

    private var showsUnplayedIndicator: Bool {
        indicators.contains(.unplayed) &&
            item.canBePlayed &&
            !item.isLiveStream &&
            item.userData?.isPlayed == false &&
            (item.userData?.playbackPositionTicks ?? 0) == 0
    }

    private var showsProgressIndicator: Bool {
        indicators.contains(.progress) &&
            item.progressLabel != nil
    }

    private var showsFavoriteIndicator: Bool {
        indicators.contains(.favorited) && item.userData?.isFavorite == true
    }

    private var showsPlayedIndicator: Bool {
        indicators.contains(.played) &&
            item.canBePlayed &&
            !item.isLiveStream &&
            item.userData?.isPlayed == true &&
            !isInResume &&
            (item.userData?.playbackPositionTicks ?? 0) == 0
    }

    private var showsDownloadedIndicator: Bool {
        #if os(iOS)
        guard let id = item.id else { return false }

        let manager = Container.shared.downloadManager()
        return manager.isDownloaded(itemID: id) || manager.hasDownloadedDescendants(containerID: id)
        #else
        return false
        #endif
    }

    @ArrayBuilder<QuadrantItem>
    private var bottomIndicators: [QuadrantItem] {
        if showsDownloadedIndicator {
            QuadrantItem(color: theme.accentColor) {
                Text(Image(systemName: "arrow.down.circle.fill"))
                    .accessibilityLabel(L10n.downloadCompleted)
            }
        }

        if item.isRecording {
            QuadrantItem(color: .red) {
                Text(Image(systemName: "record.circle"))
                    .accessibilityLabel(L10n.recording)
            }
        }

        if showsFavoriteIndicator {
            QuadrantItem(color: .pink) {
                Text(Image(systemName: "heart.fill"))
                    .accessibilityLabel(L10n.favorited)
            }
        }

        if showsPlayedIndicator {
            QuadrantItem(color: theme.accentColor) {
                Text(Image(systemName: "checkmark"))
                    .fontWeight(.bold)
                    .accessibilityLabel(L10n.played)
            }
        }
    }

    @ContentBuilder
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if showsUnplayedIndicator {
                    UnplayedIndicator(
                        count: posterConfiguration.unplayedStyle == .count ? item.userData?.unplayedItemCount : nil
                    )
                    .frame(height: indicatorSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }

                if !showsProgressIndicator {
                    Quadrant(.bottomTrailing) {
                        bottomIndicators
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showsProgressIndicator {
                ProgressIndicator(
                    title: item.progressLabel ?? "",
                    progress: item.progressPercentage ?? 0,
                    posterDisplayType: posterDisplayType
                ) {
                    bottomIndicators
                }
            }
        }
        .opacity(isSelected ? 0.85 : 1)
        .posterCornerRadius(posterDisplayType)
    }
}

struct PosterSelectionOverlay: View {

    @AdaptiveLayout
    private var viewLayout

    @AppTheme
    private var theme

    @Environment(\.isSelected)
    private var isSelected

    @ContentBuilder
    var body: some View {
        if isSelected {
            ContainerRelativeShape()
                .stroke(theme.accentColor, lineWidth: viewLayout.selectionBorderWidth)
                .clipped()
                .accessibilityHidden(true)
        }
    }
}
