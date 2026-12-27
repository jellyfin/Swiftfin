//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct ContentViewGroupProvider: ContentGroupProvider {

    let configuration: ContentViewConfiguration

    var id: String {
        configuration.id
    }

    var displayText: Text {
        configuration
    }

    func makeGroups(environment: Empty) -> [any ContentGroup] {
        for group in configuration.groups {
            makeGroups(for: group)
        }
    }

    @ContentGroupBuilder
    private func makeGroups(
        for group: ContentGroupConfiguration
    ) -> [any ContentGroup] {
        switch group.source {
        case let .library(configuration):
            PosterGroup(
                id: group.id,
                library: ItemLibrary(
                    parent: configuration.library?.baseItem ?? BaseItemDto(name: group.title.isNilOrEmpty ? L10n.libraries : group.title),
                    filters: configuration.filters,
                    useRememberedFilters: false,
                    useRememberedGrouping: false
                ),
                title: group,
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size
            )

        case let .resume(configuration):
            PosterGroup(
                id: group.id,
                library: ResumeItemsLibrary(
                    mediaTypes: nil,
                    itemTypes: configuration.itemTypes,
                    parent: .init(title: group, id: group.id),
                    parentID: configuration.parent?.id,
                    searchTerm: configuration.searchTerm
                ),
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size,
                environment: .init(viewContext: .isInResume)
            )

        case let .nextUp(configuration):
            PosterGroup(
                id: group.id,
                library: NextUpLibrary(
                    environment: .init(
                        enableRewatching: configuration.enableRewatching,
                        maxNextUp: TimeInterval(configuration.maxDays ?? 0) * 24 * 60 * 60
                    ),
                    parent: .init(title: group, id: group.id),
                    parentID: configuration.library?.id,
                    seriesID: configuration.series?.id
                ),
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size
            )

        case let .liveTV(configuration):
            makeLiveTVGroups(
                group: group,
                configuration: configuration
            )

        case let .genres(configuration):
            GenresContentGroup(
                id: group.id,
                title: group,
                configuration: configuration
            )
        }
    }

    @ContentGroupBuilder
    private func makeLiveTVGroups(
        group: ContentGroupConfiguration,
        configuration: LiveTVGroupConfiguration
    ) -> [any ContentGroup] {
        switch configuration.element {
        case .quickLinks:
            PillGroup(
                title: group.displayText,
                id: group.id,
                elements: [LiveTVGroupProvider.QuickLink.channels, .recordings]
            ) { router, link in
                router.route(to: link.route)
            }

        case .onNow:
            PosterGroup(
                id: group.id,
                library: RecommendedProgramsLibrary(parent: .init(title: group, id: group.id)),
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size
            )

        case .recordings:
            PosterGroup(
                id: group.id,
                library: RecordingsLibrary(parent: .init(title: group, id: group.id)),
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size
            )

        case let .programCategory(section):
            PosterGroup(
                id: group.id,
                library: ProgramsLibrary(
                    section: section,
                    parent: .init(title: group, id: group.id)
                ),
                posterDisplayType: configuration.poster.displayType,
                posterSize: configuration.poster.size
            )
        }
    }
}
