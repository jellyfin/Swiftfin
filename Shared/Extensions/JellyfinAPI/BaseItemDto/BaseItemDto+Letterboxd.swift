//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

extension BaseItemDto {

    /// The Letterboxd rating, or `nil` when no MDBList key is saved.
    ///
    /// Letterboxd only covers films.
    func letterboxdRating() async -> LetterboxdRating? {
        guard type == .movie, let key = MDBListKey.current else { return nil }
        return await LetterboxdRatings.shared.rating(providerIDs: providerIDs, key: key)
    }
}
