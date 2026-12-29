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

    struct Group: Identifiable {

        let id: PartialKeyPath<ItemFilterCollection>
        let displayText: Text
        let selectorType: SelectorType
        let hasOptions: (ItemFilterCollection) -> Bool
        let isSelected: (ItemFilterCollection) -> Bool
        let reset: (inout ItemFilterCollection) -> Void
        let values: (ItemFilterCollection) -> [AnyItemFilter]
        let setValues: (inout ItemFilterCollection, [AnyItemFilter]) -> Void

        private init<Filter: ItemFilter & Equatable>(
            _ title: String,
            _ field: WritableKeyPath<ItemFilterCollection, [Filter]>,
            _ selectorType: SelectorType
        ) {
            self.id = field
            self.displayText = title.displayText
            self.selectorType = selectorType
            self.hasOptions = { !$0[keyPath: field].isEmpty }
            self.isSelected = { $0[keyPath: field] != ItemFilterCollection.default[keyPath: field] }
            self.reset = { $0[keyPath: field] = ItemFilterCollection.default[keyPath: field] }
            self.values = { $0[keyPath: field].asAnyItemFilter }
            self.setValues = { $0[keyPath: field] = $1.map(Filter.init) }
        }

        static let audioLanguage = Group(L10n.audio, \.audioLanguages, .multi)
        static let category = Group(L10n.category, \.categories, .multi)
        static let genres = Group(L10n.genres, \.genres, .multi)
        static let letter = Group(L10n.letter, \.letter, .single)
        static let officialRatings = Group(L10n.rating, \.officialRatings, .multi)
        static let sortOrder = Group(L10n.order, \.sortOrder, .single)
        static let sortBy = Group(L10n.sort, \.sortBy, .single)
        static let subtitleLanguage = Group(L10n.subtitles, \.subtitleLanguages, .multi)
        static let tags = Group(L10n.tags, \.tags, .multi)
        static let traits = Group(L10n.filters, \.traits, .multi)
        static let years = Group(L10n.years, \.years, .multi)
    }

    private var primaryGroup: Group {
        switch self {
        case .audioLanguage: .audioLanguage
        case .category: .category
        case .genres: .genres
        case .letter: .letter
        case .officialRatings: .officialRatings
        case .sortBy: .sortBy
        case .subtitleLanguage: .subtitleLanguage
        case .tags: .tags
        case .traits: .traits
        case .years: .years
        }
    }

    var displayText: Text {
        primaryGroup.displayText
    }

    var groups: [Group] {
        self == .sortBy ? [.sortOrder, .sortBy] : [primaryGroup]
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
