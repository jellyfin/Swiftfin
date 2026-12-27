//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

enum ItemFilterType: String, CaseIterable, Displayable, Identifiable, Storable, SystemImageable {

    typealias Group = (
        displayText: Text,
        keyPath: KeyPath<ItemFilterCollection, [AnyItemFilter]>,
        setter: @MainActor ([AnyItemFilter], FilterViewModel) -> Void,
        selectorType: SelectorType
    )

    case audioLanguage
    case genres
    case letter
    case officialRatings
    case sortBy
    case subtitleLanguage
    case tags
    case traits
    case years
    case category

    var displayText: Text {
        switch self {
        case .audioLanguage:
            L10n.audio
        case .category:
            L10n.category
        case .genres:
            L10n.genres
        case .letter:
            L10n.letter
        case .officialRatings:
            L10n.rating
        case .sortBy:
            L10n.sort
        case .subtitleLanguage:
            L10n.subtitles
        case .tags:
            L10n.tags
        case .traits:
            L10n.filters
        case .years:
            L10n.years
        }
    }

    @ArrayBuilder<Group>
    var group: [Group] {
        switch self {
        case .audioLanguage:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.audioLanguages.asAnyItemFilter,
                setter: { $1.currentFilters.audioLanguages = $0.map(ItemLanguage.init) },
                selectorType: .multi
            )

        case .category:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.categories.asAnyItemFilter,
                setter: { $1.currentFilters.categories = $0.map(ChannelCategory.init) },
                selectorType: .multi
            )

        case .genres:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.genres.asAnyItemFilter,
                setter: { $1.currentFilters.genres = $0.map(ItemGenre.init) },
                selectorType: .multi
            )

        case .letter:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.letter.asAnyItemFilter,
                setter: { $1.currentFilters.letter = $0.map(ItemLetter.init) },
                selectorType: .single
            )

        case .officialRatings:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.officialRatings.asAnyItemFilter,
                setter: { $1.currentFilters.officialRatings = $0.map(ItemOfficialRating.init) },
                selectorType: .multi
            )

        case .sortBy:
            (
                displayText: Text(L10n.order),
                keyPath: \ItemFilterCollection.sortOrder.asAnyItemFilter,
                setter: { $1.currentFilters.sortOrder = $0.map(ItemSortOrder.init) },
                selectorType: .single
            )
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.sortBy.asAnyItemFilter,
                setter: { $1.currentFilters.sortBy = $0.map(ItemSortBy.init) },
                selectorType: .single
            )

        case .subtitleLanguage:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.subtitleLanguages.asAnyItemFilter,
                setter: { $1.currentFilters.subtitleLanguages = $0.map(ItemLanguage.init) },
                selectorType: .multi
            )

        case .tags:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.tags.asAnyItemFilter,
                setter: { $1.currentFilters.tags = $0.map(ItemTag.init) },
                selectorType: .multi
            )

        case .traits:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.traits.asAnyItemFilter,
                setter: { $1.currentFilters.traits = $0.map(ItemTrait.init) },
                selectorType: .multi
            )

        case .years:
            (
                displayText: displayText,
                keyPath: \ItemFilterCollection.years.asAnyItemFilter,
                setter: { $1.currentFilters.years = $0.map(ItemYear.init) },
                selectorType: .multi
            )
        }
    }

    var id: String {
        rawValue
    }

    var systemImage: String {
        switch self {
        case .audioLanguage:
            "speaker.wave.2"
        case .category:
            "tv"
        case .genres:
            "theatermasks"
        case .letter:
            "character.textbox"
        case .officialRatings:
            "person.badge.shield.checkmark"
        case .sortBy:
            "arrow.up.arrow.down"
        case .subtitleLanguage:
            "captions.bubble"
        case .tags:
            "tag"
        case .traits:
            "heart"
        case .years:
            "calendar"
        }
    }
}
