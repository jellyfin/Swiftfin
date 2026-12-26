//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum ItemViewAttribute: String, CaseIterable, Displayable, Storable {

    case ratingCritics
    case ratingCommunity
    case ratingAudience
    case ratingIMDb
    case ratingKinopoisk
    case ratingTMDb
    case ratingOfficial
    case videoQuality
    case audioChannels
    case subtitles

    /// Ratings that need the server plugin are opt-in, nothing is requested for them by default.
    static let defaultAttributes: [ItemViewAttribute] = allCases.filter { $0.rating?.isAdditional != true }

    var rating: ItemRating? {
        switch self {
        case .ratingCritics: .critics
        case .ratingCommunity: .community
        case .ratingAudience: .audience
        case .ratingIMDb: .imdb
        case .ratingKinopoisk: .kinopoisk
        case .ratingTMDb: .tmdb
        case .ratingOfficial, .videoQuality, .audioChannels, .subtitles: nil
        }
    }

    var displayText: Text {
        switch self {
        case .ratingCritics:
            L10n.criticRating
        case .ratingCommunity:
            L10n.communityRating
        case .ratingAudience:
            L10n.audienceRating
        case .ratingIMDb:
            L10n.imdbRating
        case .ratingKinopoisk:
            L10n.kinopoiskRating
        case .ratingTMDb:
            L10n.tmdbRating
        case .ratingOfficial:
            L10n.parentalRating
        case .videoQuality:
            L10n.video
        case .audioChannels:
            L10n.audio
        case .subtitles:
            L10n.subtitles
        }
    }
}

extension Collection<ItemViewAttribute> {

    /// Whether a rating of the server plugin is selected.
    var hasAdditionalRatings: Bool {
        contains { $0.rating?.isAdditional == true }
    }
}
