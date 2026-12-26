//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension ItemView {

    struct AttributesHStack: View {

        @AdaptiveLayout
        private var viewLayout

        @ScaledMetric(relativeTo: .caption)
        private var iconScale = 1.0

        let additionalRatings: AdditionalRatings?
        let attributes: [ItemViewAttribute]
        @SharedBaseItem
        var item: BaseItemDto
        let selectedMediaSource: MediaSourceInfo?

        var alignment: HorizontalAlignment = .center
        var flowDirection: FlowLayout.Direction = .up

        @ContentBuilder
        var body: some View {
            if attributes.isNotEmpty {
                FlowLayout(
                    alignment: alignment,
                    // Filling upwards changes the order of wrapped rows
                    direction: attributes.hasAdditionalRatings ? .down : flowDirection,
                    spacing: viewLayout.value(standard: 8, large: 20)
                ) {
                    ForEach(attributes, id: \.self) { attribute in
                        switch attribute {
                        case .ratingCritics, .ratingCommunity, .ratingAudience, .ratingIMDb, .ratingKinopoisk, .ratingTMDb:
                            Rating(attribute.rating)
                        case .ratingOfficial: OfficialRating()
                        case .videoQuality: VideoQuality()
                        case .audioChannels: AudioChannels()
                        case .subtitles: Subtitles()
                        }
                    }
                }
                .lineLimit(1)
            }
        }

        @ContentBuilder
        private func Rating(_ rating: ItemRating?) -> some View {
            if let rating, let value = rating.value(for: item, additionalRatings: additionalRatings) {
                HStack(spacing: viewLayout.value(standard: 5, large: 10) * iconScale) {
                    ItemRatingIcon(
                        rating: rating,
                        value: value,
                        height: viewLayout.value(standard: 16, large: 32) * iconScale
                    )
                    Text(value, format: .itemRating(rating, showsPercentSign: attributes.hasAdditionalRatings))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }

        @ContentBuilder
        private func OfficialRating() -> some View {
            if let officialRating = item.officialRating {
                EmptyLabel(officialRating)
                    .labelStyle(.attributeBadgeOutline)
            }
        }

        @ContentBuilder
        private func VideoQuality() -> some View {
            if let mediaStreams = selectedMediaSource?.mediaStreams {
                if mediaStreams.has4KVideo {
                    EmptyLabel("4K")
                        .labelStyle(.attributeBadgeFill)
                } else if mediaStreams.hasHDVideo {
                    EmptyLabel("HD")
                        .labelStyle(.attributeBadgeFill)
                }
                if mediaStreams.hasDolbyVision {
                    EmptyLabel("DV")
                        .labelStyle(.attributeBadgeFill)
                }
                if mediaStreams.hasHDRVideo {
                    EmptyLabel("HDR")
                        .labelStyle(.attributeBadgeFill)
                }
            }
        }

        @ContentBuilder
        private func AudioChannels() -> some View {
            if let mediaStreams = selectedMediaSource?.mediaStreams {
                if mediaStreams.has51AudioChannelLayout {
                    EmptyLabel("5.1")
                        .labelStyle(.attributeBadgeFill)
                }
                if mediaStreams.has71AudioChannelLayout {
                    EmptyLabel("7.1")
                        .labelStyle(.attributeBadgeFill)
                }
            }
        }

        @ContentBuilder
        private func Subtitles() -> some View {
            if let mediaStreams = selectedMediaSource?.mediaStreams,
               mediaStreams.hasSubtitles {
                EmptyLabel("CC")
                    .labelStyle(.attributeBadgeOutline)
            }
        }
    }
}
