//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Get
import JellyfinAPI

/// The response of the optional Additional Ratings server plugin.
///
/// Every value is optional, an item without any known rating is an empty object.
struct AdditionalRatings: Decodable, Equatable, Sendable {

    var imdb: Float?
    var kinopoisk: Float?
    var rottenTomatoesAudience: Float?
    var tmdb: Float?
}

extension Paths {

    /// Gets the ratings that Jellyfin itself does not store. Responds with `404` when the plugin is not installed.
    static func getAdditionalRatings(itemID: String) -> Request<AdditionalRatings> {
        Request(path: "/AdditionalRatings/Items/\(itemID)", method: "GET", id: "GetAdditionalRatings")
    }
}
