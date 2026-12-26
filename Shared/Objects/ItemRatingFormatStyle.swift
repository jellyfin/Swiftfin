//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct ItemRatingFormatStyle: AccessibleFormatStyle {

    private enum Presentation: Codable {

        case number
        case percentSign
        case poster
        case spoken
    }

    private let rating: ItemRating
    private var presentation: Presentation
    private var locale: Locale = .autoupdatingCurrent
    private var precision: NumberFormatStyleConfiguration.Precision

    fileprivate init(_ rating: ItemRating, showsPercentSign: Bool = false) {
        self.rating = rating
        self.presentation = showsPercentSign ? .percentSign : .number
        self.precision = .fractionLength(rating.scale == .percent ? 0 : 1)
    }

    var poster: Self {
        var style = copy(self, modifying: \.presentation, to: .poster)
        if rating.scale == .ten {
            style.precision = .fractionLength(0 ... 1)
        }
        return style
    }

    var accessibilityFormat: Self {
        copy(self, modifying: \.presentation, to: .spoken)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func precision(_ precision: NumberFormatStyleConfiguration.Precision) -> Self {
        copy(self, modifying: \.precision, to: precision)
    }

    func format(_ value: Float) -> String {
        let number = value.formatted(.number.precision(precision).locale(locale))
        var percent: String {
            (value / 100).formatted(.percent.precision(precision).locale(locale))
        }

        switch (presentation, rating.scale) {
        case (.number, _), (.percentSign, .ten):
            return number

        case (.percentSign, .percent):
            return percent

        case (.poster, .ten):
            return "★ \(number)"

        case (.poster, .percent):
            return L10n.posterCriticScore(number)

        case (.spoken, .ten):
            if rating == .community {
                return L10n.posterAccessibilityCommunityRating(number)
            }
            let label = rating.displayTitle
            return L10n.ratingAccessibilityOutOfTen(label, number)

        case (.spoken, .percent):
            let label = rating.displayTitle
            return L10n.posterAccessibilityDetail(label, percent)
        }
    }
}

extension FormatStyle where Self == ItemRatingFormatStyle {

    static var communityRating: Self {
        .init(.community)
    }

    static var criticRating: Self {
        .init(.critics)
    }

    /// - Parameter showsPercentSign: Tells ratings out of 100 apart from ratings out of 10 when both are shown.
    static func itemRating(_ rating: ItemRating, showsPercentSign: Bool) -> Self {
        .init(rating, showsPercentSign: showsPercentSign)
    }
}
