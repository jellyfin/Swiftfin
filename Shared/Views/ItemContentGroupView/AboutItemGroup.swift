//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Engine
import JellyfinAPI
import SwiftUI

struct AboutItemGroup: ContentGroup {

    let id: String
    @SharedBaseItem
    var item: BaseItemDto

    func body(with viewModel: Empty) -> Body {
        Body(item: item)
    }

    struct Body: View {

        @AdaptiveLayout
        private var viewLayout

        @Router
        private var router

        @State
        private var letterboxdRating: LetterboxdRating?

        @SharedBaseItem
        var item: BaseItemDto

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

        @ContentBuilder
        private func ratingsCard(
            criticRating: Float,
            communityRating: Float,
            letterboxdRating: LetterboxdRating?
        ) -> some View {
            // Three rows only fit with smaller icons.
            let hasAllRatings = criticRating > -1 && communityRating > -1 && letterboxdRating != nil
            let iconFont: Font = hasAllRatings ? .title2 : .largeTitle

            AboutCard(
                title: Text(L10n.ratings),
                action: {}
            ) {
                if criticRating > -1 {
                    HStack {
                        Group {
                            if criticRating >= 60 {
                                Image(.tomatoFresh)
                                    .symbolRenderingMode(.multicolor)
                                    .foregroundStyle(.green, .red)
                            } else {
                                Image(.tomatoRotten)
                                    .symbolRenderingMode(.monochrome)
                                    .foregroundStyle(.green)
                            }
                        }
                        .font(iconFont)
                        .accessibilityHidden(true)

                        Text(criticRating, format: .criticRating)
                            .fontWeight(.semibold)
                    }
                }

                if communityRating > -1 {
                    HStack {
                        Image(systemName: "star.fill")
                            .symbolRenderingMode(.multicolor)
                            .foregroundStyle(.yellow)
                            .font(iconFont)
                            .accessibilityHidden(true)

                        Text(communityRating, format: .communityRating)
                            .fontWeight(.semibold)
                    }
                }

                if let letterboxdRating {
                    HStack {
                        // Sizes the logo like the star above it.
                        Image(systemName: "star.fill")
                            .font(iconFont)
                            .hidden()
                            .overlay {
                                Image(.letterboxd)
                                    .resizable()
                                    .scaledToFit()
                            }
                            .accessibilityHidden(true)

                        Text(letterboxdRating.stars, format: .number.precision(.fractionLength(1)))
                            .fontWeight(.semibold)

                        Text(verbatim: "Letterboxd")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .aspectRatio(1, contentMode: .fit)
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

                        if item.criticRating != nil || item.communityRating != nil || letterboxdRating != nil {
                            ratingsCard(
                                criticRating: item.criticRating ?? -1,
                                communityRating: item.communityRating ?? -1,
                                letterboxdRating: letterboxdRating
                            )
                        }
                    }
                    .edgePadding(.horizontal)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .if(viewLayout.isLarge) { $0.withViewContext(.isOverComplexContent) }
                .frame(height: cardHeight)
                .frame(maxWidth: .infinity)
                .task(id: item.providerIDs) {
                    let rating = await item.letterboxdRating()
                    guard !Task.isCancelled else { return }
                    letterboxdRating = rating
                }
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
