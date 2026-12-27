//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import SwiftUI

extension ChapterInfo: Displayable {

    var displayText: Text {
        name ?? .emptyDash
    }
}

extension ChapterInfo {

    var startSeconds: Duration? {
        guard let startPositionTicks else { return nil }

        return Duration.ticks(startPositionTicks)
    }
}

extension ChapterInfo {

    // TODO: possibly remove
    //       - have ChapterInfo: Poster
    //       - build info, ImageSource pairs where required
    struct FullInfo: Poster {

        let chapterInfo: ChapterInfo
        let id: Int
        let imageSource: ImageSource?
        let preferredPosterDisplayType: PosterDisplayType = .landscape
        let systemImage: String = "film"

        var displayText: Text {
            chapterInfo
        }

        var startSeconds: Duration {
            chapterInfo.startSeconds ?? .zero
        }

        init(
            chapterInfo: ChapterInfo,
            imageSource: ImageSource? = nil
        ) {
            self.chapterInfo = chapterInfo
            self.id = chapterInfo.hashValue
            self.imageSource = imageSource
        }

        func imageSources(
            for displayType: PosterDisplayType,
            environment: Empty
        ) -> [ImageSource] {
            if displayType == .landscape {
                imageSource
            }
        }

        @ContentBuilder
        var posterLabel: some View {
            ChapterPosterLabel(chapter: self)
        }

        func posterAccessibility(configuration: PosterConfiguration) -> PosterAccessibility {
            let startTime = startSeconds.formatted(.runtime.accessibilityFormat)

            return PosterAccessibility(
                label: displayText,
                value: L10n.posterAccessibilityStartTime(startTime)
            )
        }

        @ContentBuilder
        func posterOverlay(for displayType: PosterDisplayType) -> some View {
            PosterSelectionOverlay()
        }

        @ContentBuilder
        func transform(image: Image, displayType: PosterDisplayType) -> some View {
            ZStack {
                Color.black

                image
                    .aspectRatio(contentMode: .fit)
            }
        }
    }
}

// TODO: have label match what BaseItemDto does in PosterCollectionView
//       - different height, causes clipping

private struct ChapterPosterLabel: View {

    @AdaptiveLayout
    private var viewLayout

    let chapter: ChapterInfo.FullInfo

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            chapter.chapterInfo
                .displayText
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(chapter.startSeconds, format: .runtime)
                .font(viewLayout.value(standard: .subheadline.weight(.semibold), large: .caption))
                .foregroundStyle(Color(UIColor.systemBlue))
                .padding(.horizontal, 4)
                .background {
                    Color(.darkGray)
                        .opacity(0.2)
                        .cornerRadius(4)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
