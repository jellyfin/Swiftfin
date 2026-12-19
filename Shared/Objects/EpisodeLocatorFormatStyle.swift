//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import SwiftUI

struct EpisodeLocator: Displayable, Equatable {

    let season: Int?
    let episode: Int?
    let end: Int?

    var displayText: Text {
        Text(self, format: .episodeLocator)
    }

    var displayTitle: String {
        EpisodeLocatorFormatStyle().format(self)
    }
}

struct EpisodeLocatorFormatStyle: AccessibleFormatStyle {

    private var locale: Locale = .autoupdatingCurrent
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ locator: EpisodeLocator) -> String {
        if !isSpoken, let episode = locator.episode {
            if let season = locator.season {
                return L10n.seasonAndEpisode(String(season), String(episode))
            }
            return L10n.episodeNumber(episode)
        }
        return accessibilityComponents(locator).joined(separator: ", ")
    }

    func accessibilityComponents(_ locator: EpisodeLocator) -> [String] {
        let number = IntegerFormatStyle<Int>.number.locale(locale)
        var components: [String] = []
        if let season = locator.season {
            components.append(L10n.posterAccessibilitySeason(season.formatted(number)))
        }
        if let episode = locator.episode {
            if let end = locator.end, end > episode {
                components.append(L10n.posterAccessibilityEpisodeRange(episode.formatted(number), end.formatted(number)))
            } else {
                components.append(L10n.episodeNumber(episode.formatted(number)))
            }
        }
        return components
    }
}

extension FormatStyle where Self == EpisodeLocatorFormatStyle {

    static var episodeLocator: Self {
        .init()
    }
}
