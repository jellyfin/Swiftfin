//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension SeriesEpisodeContentGroup {

    struct EpisodeCard: View {

        @Namespace
        private var namespace

        @Router
        private var router

        @PlayMedia
        private var playMedia

        @SharedBaseItem
        var episode: BaseItemDto

        private var episodeContent: String {
            if episode.isUnaired {
                episode.airDateLabel ?? L10n.noOverviewAvailable
            } else {
                $episode.overview?.plainText ?? L10n.noOverviewAvailable
            }
        }

        @ContentBuilder
        var body: some View {
            EpisodeCardLayout(
                header: episode.displayText,
                subHeader: episode.episodeLocator?.displayText ?? Text(verbatim: .emptyDash),
                content: episodeContent,
                artworkAction: {
                    guard let intent = episode.getPlaybackIntent(userSession: nil) else {
                        return
                    }

                    playMedia(intent: intent)
                },
                contentAction: {
                    router.route(to: .item(item: episode), in: namespace)
                },
                contextMenuItem: episode
            ) {
                PosterImage(
                    item: episode,
                    type: .landscape,
                    size: .medium
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    PosterIndicatorsOverlay(
                        item: episode,
                        posterDisplayType: .landscape
                    )
                }
                .contentShape(.contextMenuPreview, Rectangle())
                .subtleShadow()
                .matchedTransitionSource(id: "item", in: namespace)
            }
        }
    }

    struct EpisodeStateCard: View {

        @AdaptiveLayout
        private var viewLayout

        let title: Text
        let subHeader: Text
        let content: String
        let systemImage: String?
        let action: () -> Void

        @ContentBuilder
        var body: some View {
            EpisodeCardLayout(
                header: title,
                subHeader: subHeader,
                content: content,
                artworkAction: action,
                contentAction: action
            ) {
                Rectangle()
                    .fill(.complexSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        if let systemImage {
                            RelativeSystemImageView(systemName: systemImage)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .posterStyle(.landscape)
                    .if(viewLayout.isLarge) { $0.posterCornerRadius(.landscape) }
                    .subtleShadow()
            }
        }
    }

    private struct EpisodeCardLayout<Artwork: View>: View {

        @AdaptiveLayout
        private var viewLayout

        private enum FocusedElement: Hashable {

            case artwork
            case content
        }

        @Environment(\.posterConfiguration)
        private var posterConfiguration

        @Environment(\.viewContext)
        private var viewContext

        @FocusState
        private var focusedElement: FocusedElement?

        @State
        private var artworkSize: CGSize = .zero

        let header: Text
        let subHeader: Text
        let content: String
        let artworkAction: () -> Void
        let contentAction: () -> Void
        @OptionalSharedBaseItem
        var contextMenuItem: BaseItemDto?
        let artwork: Artwork

        private var contentAccessibilityLabel: some View {
            let labels = contextMenuItem?.posterAccessibility(configuration: posterConfiguration).labelComponents ?? [header, subHeader]

            return PosterAccessibility(labels: labels + [content.displayText]).label
        }

        init(
            header: Text,
            subHeader: Text,
            content: String,
            artworkAction: @escaping () -> Void,
            contentAction: @escaping () -> Void,
            contextMenuItem: BaseItemDto? = nil,
            @ContentBuilder artwork: () -> Artwork
        ) {
            self.header = header
            self.subHeader = subHeader
            self.content = content
            self.artworkAction = artworkAction
            self.contentAction = contentAction
            self.contextMenuItem = contextMenuItem
            self.artwork = artwork()
        }

        @ContentBuilder
        private func contextMenuPreview(for item: BaseItemDto) -> some View {
            VStack(alignment: .leading) {
                PosterImage(
                    item: item,
                    type: .landscape,
                    size: .medium,
                    contentMode: .fit
                )
                .subtleShadow()

                item.posterLabel
                    .allowsHitTesting(false)
            }
            .environment(\.posterDisplayType, .landscape)
            .foregroundStyle(.primary, .secondary)
            .posterAccessibility(for: item)
            .frame(width: artworkSize.width)
            .padding(20)
            .backport
            .glassEffect(in: .rect(cornerRadius: 10))
        }

        @ContentBuilder
        private var artworkButton: some View {
            let button = Button(action: artworkAction) {
                if let contextMenuItem {
                    artwork
                        .posterAccessibility(for: contextMenuItem)
                        .accessibilityHint(L10n.posterAccessibilityPlayHint)
                } else {
                    artwork
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel { _ in
                            PosterAccessibility(labels: [header, subHeader]).label
                        }
                }
            }
            .foregroundStyle(.primary, .secondary)
            .buttonStyle(.card)
            .focused($focusedElement, equals: .artwork)

            if let contextMenuItem {
                button
                    .trackingSize($artworkSize)
                    .posterContextMenu(for: contextMenuItem) {
                        contextMenuPreview(for: contextMenuItem)
                            .withViewContext(viewContext)
                    }
            } else {
                button
            }
        }

        @ContentBuilder
        var body: some View {
            VStack(alignment: .leading) {
                artworkButton
                    .posterAspectRatio(.landscape, contentMode: .fit)

                Button(action: contentAction) {
                    EpisodeMetadataView(
                        header: header,
                        subHeader: subHeader,
                        content: content
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel { _ in
                        contentAccessibilityLabel
                    }
                    .accessibilityHint(contextMenuItem == nil ? "" : L10n.posterAccessibilityDetailsHint)
                }
                .foregroundStyle(.primary, .secondary)
                .if(viewLayout.isLarge) { button in
                    button.buttonStyle(
                        EpisodeContentButtonStyle(
                            showsMaterial: focusedElement != nil,
                            isFocused: focusedElement == .content
                        )
                    )
                }
                .focused($focusedElement, equals: .content)
                .layoutPriority(1)
            }
            .focusSection()
            .defaultFocus(
                $focusedElement,
                .artwork,
                priority: .userInitiated
            )
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private struct EpisodeMetadataView: View {

        let header: Text
        let subHeader: Text
        let content: String

        @ContentBuilder
        var body: some View {
            AlternateLayoutView(alignment: .topLeading) {
                let sizingText = Text(verbatim: "0")

                metadataLayout(header: sizingText, subHeader: sizingText, overview: sizingText)
            } content: {
                metadataLayout(header: header, subHeader: subHeader, overview: SeeMoreText(content))
            }
        }

        @ContentBuilder
        private func metadataLayout(header: Text, subHeader: Text, overview: some View) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                subHeader
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1, reservesSpace: true)

                header
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1, reservesSpace: true)

                overview
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3, reservesSpace: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private struct EpisodeContentButtonStyle: ButtonStyle {

        let showsMaterial: Bool
        let isFocused: Bool

        private let cornerRadius: CGFloat = 20

        @ContentBuilder
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(minHeight: 200)
                .background {
                    RoundedRectangle(
                        cornerRadius: cornerRadius,
                        style: .continuous
                    )
                    .fill(.regularMaterial)
                    .opacity(showsMaterial ? 1 : 0)
                }
                .scaleEffect(isFocused ? 1.05 : 1)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .brightness(isFocused ? 0.04 : 0)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .shadow(
                    color: .black.opacity(isFocused ? 0.3 : 0),
                    radius: isFocused ? 18 : 0,
                    y: isFocused ? 10 : 0
                )
                .animation(.easeInOut(duration: 0.2), value: showsMaterial)
                .animation(.easeOut(duration: 0.15), value: isFocused)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }
}
