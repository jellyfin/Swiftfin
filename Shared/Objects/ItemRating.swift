//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

/// A rating that can be shown for an item.
///
/// `critics` and `community` are Jellyfin's own fields and are never replaced by the value
/// of a specific service. The other ratings come from the optional Additional Ratings
/// server plugin, see `Documentation/ratings.md`.
enum ItemRating: String, CaseIterable, Codable {

    case critics
    case community
    case audience
    case imdb
    case kinopoisk
    case tmdb

    enum Scale {

        case percent
        case ten
    }

    var displayTitle: String {
        switch self {
        case .critics: L10n.criticRating
        case .community: L10n.communityRating
        case .audience: L10n.audienceRating
        case .imdb: L10n.imdbRating
        case .kinopoisk: L10n.kinopoiskRating
        case .tmdb: L10n.tmdbRating
        }
    }

    /// Whether the rating has to be requested from the server plugin.
    var isAdditional: Bool {
        switch self {
        case .critics, .community: false
        case .audience, .imdb, .kinopoisk, .tmdb: true
        }
    }

    var scale: Scale {
        switch self {
        case .critics, .audience: .percent
        case .community, .imdb, .kinopoisk, .tmdb: .ten
        }
    }

    func value(for item: BaseItemDto, additionalRatings: AdditionalRatings?) -> Float? {
        switch self {
        case .critics: item.criticRating
        case .community: item.communityRating
        case .audience: validated(additionalRatings?.rottenTomatoesAudience)
        case .imdb: validated(additionalRatings?.imdb)
        case .kinopoisk: validated(additionalRatings?.kinopoisk)
        case .tmdb: validated(additionalRatings?.tmdb)
        }
    }

    /// Services report `0` out of 10 for titles without votes, while `0%` is a valid audience score.
    private func validated(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }

        return switch scale {
        case .percent: (0 ... 100).contains(value) ? value : nil
        case .ten: value > 0 && value <= 10 ? value : nil
        }
    }
}
