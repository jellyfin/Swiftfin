//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct ItemRatingIcon: View {

    let rating: ItemRating
    let value: Float
    let height: CGFloat

    @ContentBuilder
    private var icon: some View {
        switch rating {
        case .critics where value >= 60:
            artwork(.ratingTomato)

        case .critics:
            Image(.tomatoRotten)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.green)

        case .community:
            Image(systemName: "star.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.yellow)

        case .audience:
            artwork(.ratingPopcorn)

        case .imdb:
            artwork(.ratingImdb)

        case .kinopoisk:
            artwork(.ratingKinopoisk)

        case .tmdb:
            artwork(.ratingTmdb)
        }
    }

    @ContentBuilder
    private func artwork(_ resource: ImageResource) -> some View {
        Image(resource)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
    }

    @ContentBuilder
    var body: some View {
        icon
            .frame(height: height)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityHidden(true)
    }
}
