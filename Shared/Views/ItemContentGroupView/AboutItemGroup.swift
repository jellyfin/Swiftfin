//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Algorithms
import Engine
import JellyfinAPI
import SwiftUI

struct AboutItemGroup: ContentGroup {

    let id: String
    @SharedBaseItem
    var item: BaseItemDto
    let provider: ItemContentGroupProvider

    func body(with viewModel: Empty) -> Body {
        Body(item: item, provider: provider)
    }

    struct Body: View {

        @AdaptiveLayout
        private var viewLayout

        @Router
        private var router

        @StoredValue(.User.itemViewAttributes)
        private var attributes

        @SharedBaseItem
        var item: BaseItemDto
        let provider: ItemContentGroupProvider

        private struct AboutCard<Content: View>: View {

            let title: Text
            let subtitle: Text?
            let action: () -> Void
            let content: Content

            init(
                title: Text,
                subtitle: Text? = nil,
                action: @escaping () -> Void,
                @ContentBuilder content: () -> Content
            ) {
                self.title = title
                self.subtitle = subtitle
                self.action = action
                self.content = content()
            }

            @ContentBuilder
            var body: some View {
                Button(action: action) {
                    VStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 5) {
                            title
                                .font(.title3)
                                .fontWeight(.semibold)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .topLeading)

                            if let subtitle, !subtitle.isEmpty {
                                subtitle
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .topLeading)

                        content
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .backport
                    .glassEffect(
                        in: .rect(
                            cornerRadius: 20,
                            style: .continuous
                        )
                    )
                }
                .foregroundStyle(.primary, .secondary)
                .buttonStyle(.card)
                .buttonBorderShape(.roundedRectangle(radius: 20))
            }
        }

        @ContentBuilder
        private var descriptionCard: some View {
            let tagline = item.firstTagline
            let overview = $item.overview?.plainText

            AboutCard(
                title: item.displayText,
                subtitle: tagline?.displayText ?? item.parentTitle
            ) {
                router.route(to: .itemOverview(item: item))
            } content: {
                if let overview {
                    SeeMoreText(overview)
                        .font(.footnote)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
            }
            .disabled(tagline == nil && overview == nil)
            .aspectRatio(cardAspectRatio, contentMode: .fit)
        }

        @ContentBuilder
        private func mediaSourceCard(for mediaSource: MediaSourceInfo, hasMultipleSources: Bool) -> some View {
            let subtitle = hasMultipleSources ? mediaSource.displayText : nil

            AboutCard(
                title: Text(L10n.media),
                subtitle: subtitle
            ) {
                router.route(to: .mediaSourceInfo(source: mediaSource))
            } content: {
                if let mediaStreams = mediaSource.mediaStreams {
                    Text(separator: Text(verbatim: ", ")) {
                        mediaStreams.compactMap(\.titleText)
                    }
                    .font(.footnote)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                }
            }
            .aspectRatio(cardAspectRatio, contentMode: .fit)
        }

        private var ratings: [ItemRating] {
            attributes
                .compactMap(\.rating)
                .filter { $0.value(for: item, additionalRatings: provider.additionalRatings) != nil }
        }

        @ContentBuilder
        private func ratingsCard(for ratings: [ItemRating]) -> some View {
            let isCompact = viewLayout.isAccessibilitySize || ratings.count > 2

            AboutCard(
                title: Text(L10n.ratings),
                action: {}
            ) {
                RatingsGrid(
                    additionalRatings: provider.additionalRatings,
                    isCompact: isCompact,
                    item: item,
                    ratings: ratings,
                    showsPercentSign: attributes.hasAdditionalRatings
                )
                .frame(minWidth: isCompact ? cardHeight * 0.8 : nil, alignment: .leading)
            }
            .accessibilityRemoveTraits(.isButton)
            // Up to two ratings fit a square, more ratings use the width they need
            .frame(width: isCompact ? nil : cardHeight)
        }

        private var cardHeight: CGFloat {
            viewLayout.value(standard: 200, large: 400)
        }

        private let cardAspectRatio: CGFloat = 1.77

        @ContentBuilder
        var body: some View {
            ContentGroupSection {
                ScrollView(.horizontal) {
                    HStack(spacing: viewLayout.itemSpacing) {
                        descriptionCard

                        if let mediaSources = item.mediaSources {
                            ForEach(mediaSources) { source in
                                mediaSourceCard(for: source, hasMultipleSources: mediaSources.count > 1)
                            }
                        }

                        if ratings.isNotEmpty {
                            ratingsCard(for: ratings)
                        }
                    }
                    .edgePadding(.horizontal)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .if(viewLayout.isLarge) { $0.withViewContext(.isOverComplexContent) }
                .frame(height: cardHeight)
                .frame(maxWidth: .infinity)
            } header: {
                Text(L10n.about)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                    .edgePadding(.horizontal)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.about)
        }
    }
}

extension AboutItemGroup {

    /// Shows up to two ratings as a list of large rows and more ratings as a compact grid.
    ///
    /// The height of the card is fixed while its width is not, so accessibility
    /// text sizes use a single row that grows horizontally.
    private struct RatingsGrid: View {

        @AdaptiveLayout
        private var viewLayout

        @ScaledMetric(relativeTo: .title2)
        private var iconScale = 1.0

        let additionalRatings: AdditionalRatings?
        let isCompact: Bool
        @SharedBaseItem
        var item: BaseItemDto
        let ratings: [ItemRating]
        let showsPercentSign: Bool

        private var columnCount: Int {
            if viewLayout.isAccessibilitySize {
                max(1, ratings.count)
            } else {
                ratings.count > 3 ? 2 : 1
            }
        }

        private var iconHeight: CGFloat {
            let height: CGFloat = isCompact
                ? viewLayout.value(standard: 26, large: 54)
                : viewLayout.value(standard: 38, large: 76)
            return height * iconScale
        }

        private var spacing: CGFloat {
            viewLayout.value(standard: 8, large: 16)
        }

        @ContentBuilder
        var body: some View {
            Grid(
                alignment: .leading,
                horizontalSpacing: spacing * 2,
                verticalSpacing: spacing
            ) {
                ForEach(Array(ratings.chunks(ofCount: columnCount)), id: \.first) { row in
                    GridRow {
                        ForEach(row, id: \.self) { rating in
                            if let value = rating.value(for: item, additionalRatings: additionalRatings) {
                                HStack(spacing: spacing) {
                                    ItemRatingIcon(rating: rating, value: value, height: iconHeight)

                                    Text(value, format: .itemRating(rating, showsPercentSign: showsPercentSign))
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                    }
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
    }
}
