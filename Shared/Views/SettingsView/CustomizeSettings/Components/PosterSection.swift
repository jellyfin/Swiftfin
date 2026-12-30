//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

extension CustomizeSettingsView {

    struct PosterSection: View {

        enum PreviewItemState: CaseIterable, Displayable {

            case inProgress
            case rewatching
            case played
            case unplayed
            case recording

            var displayText: Text {
                switch self {
                case .inProgress:
                    L10n.inProgress
                case .rewatching:
                    L10n.rewatching
                case .played:
                    L10n.played
                case .unplayed:
                    L10n.unplayed
                case .recording:
                    L10n.recording
                }
            }
        }

        @Default(.Customization.Poster.configuration)
        private var posterConfiguration

        @Router
        private var router

        @AdaptiveLayout
        private var viewLayout

        @State
        private var previewItemState: PreviewItemState = .inProgress

        private let sampleItem: BaseItemDto = .init(
            runTimeTicks: Duration.seconds(1800).ticks,
            type: .movie,
            userData: .init(
                isFavorite: true,
                isPlayed: true,
                key: "",
                playbackPositionTicks: Duration.seconds(600).ticks,
                unplayedItemCount: 3
            )
        )

        private func previewItem(for type: PosterDisplayType) -> BaseItemDto {
            var item = sampleItem
            item.name = viewLayout.isLarge ? type.displayTitle : L10n.preview
            item.productionYear = 2024
            item.officialRating = "PG-13"
            item.communityRating = 8.2
            item.criticRating = 92
            item.genres = [L10n.genre]
            item.studios = [.init(name: L10n.preview)]
            item.mediaStreams = [.init(height: 2160, type: .video, videoRangeType: .hdr10, width: 3840)]

            let isInProgress = previewItemState == .inProgress || previewItemState == .rewatching
            item.userData?.isPlayed = previewItemState == .played || previewItemState == .rewatching
            item.userData?.playbackPositionTicks = isInProgress ? Duration.seconds(600).ticks : 0
            item.userData?.playedPercentage = isInProgress ? 100 / 3 : 0

            if previewItemState == .recording {
                item.type = .program
                item.startDate = .now.addingTimeInterval(-600)
                item.endDate = .now.addingTimeInterval(1200)
                item.timerID = "preview-recording"
                item.status = RecordingStatus.inProgress.rawValue
            }

            return item
        }

        @ContentBuilder
        private func posterPreview(type: PosterDisplayType) -> some View {
            let previewItem = previewItem(for: type)

            VStack(alignment: .leading) {
                PosterImage(
                    item: previewItem,
                    type: type,
                    contentMode: .fit
                )
                .overlay {
                    PosterIndicatorsOverlay(
                        item: previewItem,
                        posterDisplayType: type
                    )
                }
                .posterCornerRadius(type)
                .frame(height: viewLayout.value(standard: 150, large: 200))

                previewItem.posterLabel
                    .environment(\.posterDisplayType, type)
            }
            .fixedSize(horizontal: true, vertical: false)
            .posterAccessibility(for: previewItem)
            .animation(.linear(duration: 0.1), value: posterConfiguration)
            .animation(.linear(duration: 0.1), value: previewItemState)
        }

        @ContentBuilder
        var body: some View {
            Form(L10n.posters, imageStyle: .preview) {
                Section(L10n.preview) {
                    if !viewLayout.isLarge {
                        ScrollView(.horizontal) {
                            HStack(alignment: .bottom) {
                                ForEach([PosterDisplayType.portrait, .landscape, .square]) { type in
                                    posterPreview(type: type)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical)
                        }
                        .scrollIndicators(.hidden)
                    }

                    PlatformPicker(L10n.status, selection: $previewItemState)
                }

                Section(L10n.labels) {
                    Toggle(L10n.showTitle, isOn: $posterConfiguration.isTitlePresented)

                    ChevronButton(L10n.subtitle) {
                        router.route(
                            to: .posterSubtitlesSelector(selection: $posterConfiguration.subtitleFields)
                        )
                    }
                }

                Section(L10n.indicators) {
                    Toggle(L10n.favorited, isOn: $posterConfiguration.indicators.contains(.favorited))

                    Toggle(L10n.progress, isOn: $posterConfiguration.indicators.contains(.progress))

                    Toggle(L10n.played, isOn: $posterConfiguration.indicators.contains(.played))

                    PlatformPicker(
                        L10n.unplayed,
                        selection: Binding {
                            posterConfiguration.indicators.contains(.unplayed) ? posterConfiguration.unplayedStyle : .none
                        } set: { newValue in
                            switch newValue {
                            case .none:
                                posterConfiguration.indicators.remove(.unplayed)
                            case .indicator, .count:
                                posterConfiguration.indicators.insert(.unplayed)
                                posterConfiguration.unplayedStyle = newValue
                            }
                        }
                    )
                }

                Section {
                    Toggle(L10n.useSeriesThumb, isOn: $posterConfiguration.useSeriesLandscapeBackdrop)
                } header: {
                    Text(L10n.episode)
                }
            } image: {
                HStack(alignment: .bottom, spacing: 24) {
                    ForEach([PosterDisplayType.portrait, .square, .landscape]) { type in
                        posterPreview(type: type)
                    }
                }
            }
            .environment(\.posterConfiguration, posterConfiguration)
        }
    }
}
