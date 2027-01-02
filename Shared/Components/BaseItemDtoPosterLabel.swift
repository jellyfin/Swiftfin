//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct BaseItemDtoPosterLabel: View {

    @Environment(\.posterConfiguration)
    private var posterConfiguration
    @Environment(\.posterDisplayType)
    private var posterDisplayType

    @SharedBaseItem
    var item: BaseItemDto

    private var isTitlePresented: Bool {
        switch item.type {
        case .audio, .audioBook, .book, .boxSet, .episode, .liveTvProgram, .movie, .musicAlbum, .musicVideo,
             .photo, .photoAlbum, .playlist, .program, .recording, .season, .series, .trailer, .tvProgram, .video:
            posterConfiguration.isTitlePresented
        default:
            true
        }
    }

    private var episodeLocator: EpisodeLocator? {
        guard item.type == .episode else { return nil }

        return item.seasonEpisodeLocator ?? item.episodeLocator
    }

    private var subtitles: [String?] {
        if item.type == .person {
            if let posterRole = item.posterRole {
                return [posterRole]
            }
            return []
        }
        return posterConfiguration.subtitleFields.map { field in
            guard let subtitle = item.posterSubtitle(using: field),
                  subtitle != item.displayTitle else { return nil }

            return subtitle
        }
    }

    private var isProgram: Bool {
        item.type == .program || item.type == .liveTvProgram || item.type == .tvProgram
    }

    private var hasSubtitles: Bool {
        isProgram || episodeLocator != nil || subtitles.isNotEmpty || item.extraType != nil
    }

    @ContentBuilder
    private var programSchedule: some View {
        if let startDate = item.startDate {
            ViewThatFits {
                SeparatorHStack {
                    Text(String.hyphen)
                } content: {
                    programStartDate(startDate)

                    if let endDate = item.endDate {
                        Text(endDate, style: .time)
                    }
                }

                programStartDate(startDate)
            }
        } else {
            Text(String.emptyRuntime)
        }
    }

    @ContentBuilder
    private func programStartDate(_ date: Date) -> some View {
        if Calendar.current.isDateInToday(date) {
            Text(date, style: .time)
        } else {
            Text(date, format: .dateTime.weekday(.abbreviated).hour().minute())
        }
    }

    @ContentBuilder
    private var subtitleView: some View {
        if isProgram {
            DotHStack {
                programSchedule
                    .layoutPriority(1)

                if posterDisplayType == .landscape, let channelName = item.channelName {
                    Text(channelName)
                }
            }
        } else if hasSubtitles {
            VStack(alignment: .leading, spacing: 2) {
                DotHStack {
                    if let episodeLocator {
                        episodeLocator.displayText
                            .fixedSize()
                            .layoutPriority(1)
                    }

                    if let extraType = item.extraType {
                        extraType.displayText
                            .layoutPriority(1)
                    }

                    if let first = subtitles.first {
                        if let subtitle = first {
                            Text(subtitle)
                        } else {
                            Text(String.emptyDash)
                        }
                    }
                }
                ForEach(subtitles.indices.dropFirst(), id: \.self) { index in
                    Text(subtitles[index] ?? String.emptyDash)
                }
            }
        }
    }

    @ContentBuilder
    var body: some View {
        AlternateLayoutView(alignment: .topLeading) {
            VStack(spacing: 2) {
                Text(String.space)
                Text(String.space)
                ForEach(subtitles.indices.dropFirst(), id: \.self) { _ in
                    Text(String.space)
                        .font(.caption)
                        .fontWeight(.medium)
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity)
        } content: {
            if isTitlePresented || hasSubtitles {
                VStack(alignment: .leading, spacing: 2) {
                    if isTitlePresented {
                        item.displayText
                            .font(.footnote)
                            .multilineTextAlignment(.leading)
                            .lineLimit(hasSubtitles ? 1 : 2, reservesSpace: true)
                    }

                    subtitleView
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
