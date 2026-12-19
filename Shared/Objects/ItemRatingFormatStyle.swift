//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct ItemRatingFormatStyle: AccessibleFormatStyle {

    fileprivate enum Kind: Codable {

        case community
        case critic
    }

    private enum Presentation: Codable {

        case number
        case poster
        case spoken
    }

    private let kind: Kind
    private var presentation: Presentation = .number
    private var locale: Locale = .autoupdatingCurrent
    private var precision: NumberFormatStyleConfiguration.Precision

    fileprivate init(_ kind: Kind) {
        self.kind = kind
        self.precision = .fractionLength(kind == .critic ? 0 : 1)
    }

    var poster: Self {
        var style = copy(self, modifying: \.presentation, to: .poster)
        if kind == .community {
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

    func format(_ rating: Float) -> String {
        let number = rating.formatted(.number.precision(precision).locale(locale))
        switch (presentation, kind) {
        case (.number, _):
            return number
        case (.poster, .community):
            return "★ \(number)"
        case (.poster, .critic):
            return L10n.posterCriticScore(number)
        case (.spoken, .community):
            return L10n.posterAccessibilityCommunityRating(number)
        case (.spoken, .critic):
            let label = L10n.criticRating
            let percent = (rating / 100).formatted(.percent.precision(precision).locale(locale))
            return L10n.posterAccessibilityDetail(label, percent)
        }
    }
}

extension FormatStyle where Self == ItemRatingFormatStyle {

    static var communityRating: Self {
        .init(.community)
    }

    static var criticRating: Self {
        .init(.critic)
    }
}
