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

        @State
        private var letterboxdRating: LetterboxdRating?

        let attributes: [ItemViewAttribute]
        @SharedBaseItem
        var item: BaseItemDto
        let selectedMediaSource: MediaSourceInfo?

        var alignment: HorizontalAlignment = .center
        var flowDirection: FlowLayout.Direction = .up

        /// Lists saved before the Letterboxd badge existed lack it, and no
        /// screen edits the list, so add it. The badge itself only appears
        /// once an MDBList key is saved.
        private var shownAttributes: [ItemViewAttribute] {
            guard attributes.isNotEmpty, !attributes.contains(.ratingLetterboxd) else { return attributes }

            var shown = attributes
            let index = shown.firstIndex(of: .ratingCommunity).map { $0 + 1 } ?? 0
            shown.insert(.ratingLetterboxd, at: index)
            return shown
        }

        @ContentBuilder
        var body: some View {
            if attributes.isNotEmpty {
                FlowLayout(
                    alignment: alignment,
                    direction: flowDirection,
                    spacing: viewLayout.value(standard: 8, large: 20)
                ) {
                    ForEach(shownAttributes, id: \.self) { attribute in
                        switch attribute {
                        case .ratingCritics: CriticRating()
                        case .ratingCommunity: CommunityRating()
                        case .ratingLetterboxd: LetterboxdBadge()
                        case .ratingOfficial: OfficialRating()
                        case .videoQuality: VideoQuality()
                        case .audioChannels: AudioChannels()
                        case .subtitles: Subtitles()
                        }
                    }
                }
                .lineLimit(1)
                .task(id: item.providerIDs) {
                    letterboxdRating = nil
                    // Letterboxd only covers films.
                    guard item.type == .movie, let key = MDBListKey.current else { return }

                    let rating = await LetterboxdRatings.shared.rating(providerIDs: item.providerIDs, key: key)
                    guard !Task.isCancelled else { return }
                    letterboxdRating = rating
                }
            }
        }

        @ContentBuilder
        private func LetterboxdBadge() -> some View {
            if let letterboxdRating {
                EmptyLabel("Letterboxd \(letterboxdRating.stars.formatted(.number.precision(.fractionLength(1))))")
                    .labelStyle(.attributeBadgeOutline)
            }
        }

        @ContentBuilder
        private func CriticRating() -> some View {
            if let criticRating = item.criticRating {
                Label {
                    Text(criticRating, format: .criticRating)
                } icon: {
                    if criticRating >= 60 {
                        Image(.tomatoFresh)
                            .symbolRenderingMode(.hierarchical)
                            .accessibilityHidden(true)
                    } else {
                        Image(.tomatoRotten)
                            .accessibilityHidden(true)
                    }
                }
                .labelStyle(.attributeBadgeOutline)
            }
        }

        @ContentBuilder
        private func CommunityRating() -> some View {
            if let communityRating = item.communityRating {
                Label {
                    Text(communityRating, format: .communityRating)
                } icon: {
                    Image(systemName: "star.fill")
                        .accessibilityHidden(true)
                }
                .labelStyle(.attributeBadgeOutline)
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
