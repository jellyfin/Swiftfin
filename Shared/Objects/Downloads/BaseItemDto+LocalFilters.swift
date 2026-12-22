//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import SwiftUI
import JellyfinAPI

enum DownloadSortOption: String, CaseIterable, Displayable, Hashable, Identifiable, Sendable {

    case dateAdded
    case name
    case size
    case expiringSoon

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .dateAdded:
            L10n.downloadSortDateAdded
        case .name:
            L10n.name
        case .size:
            L10n.size
        case .expiringSoon:
            L10n.downloadSortExpiringSoon
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }
}

extension [BaseItemDto] {

    /// Pure local filtering and sorting mirroring Jellyfin's server-side `ItemFilterCollection`.
    func locallyFiltered(using filters: ItemFilterCollection) -> [BaseItemDto] {
        var items = self

        if !filters.itemTypes.isEmpty {
            let allowed = Set(filters.itemTypes)
            items = items.filter { item in
                guard let type = item.type else { return false }

                return allowed.contains(type)
            }
        }

        if let query = filters.query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            let lowered = query.lowercased()
            items = items.filter { item in
                let haystacks = [
                    item.name,
                    item.originalTitle,
                    item.seriesName,
                    item.seasonName,
                    item.overview,
                ].compactMap { $0?.lowercased() }
                return haystacks.contains { $0.contains(lowered) }
            }
        }

        if !filters.genres.isEmpty {
            let genreNames = Set(filters.genres.map { $0.value.lowercased() })
            items = items.filter { item in
                let itemGenres = (item.genres ?? []).map { $0.lowercased() }
                return !genreNames.isDisjoint(with: itemGenres)
            }
        }

        if !filters.officialRatings.isEmpty {
            let ratings = Set(filters.officialRatings.map { $0.value.lowercased() })
            items = items.filter { item in
                guard let rating = item.officialRating?.lowercased() else { return false }

                return ratings.contains(rating)
            }
        }

        if !filters.tags.isEmpty {
            let tags = Set(filters.tags.map { $0.value.lowercased() })
            items = items.filter { item in
                let itemTags = (item.tags ?? []).map { $0.lowercased() }
                return !tags.isDisjoint(with: itemTags)
            }
        }

        if !filters.years.isEmpty {
            let years = Set(filters.years.compactMap { Int($0.value) })
            items = items.filter { item in
                guard let year = item.productionYear else { return false }

                return years.contains(year)
            }
        }

        if !filters.letter.isEmpty {
            let letters = Set(filters.letter.map(\.value))
            items = items.filter { item in
                guard let first = (item.sortName ?? item.name)?.trimmingCharacters(in: .whitespaces).first else {
                    return false
                }

                let upper = String(first).uppercased()
                if letters.contains(upper) {
                    return true
                }
                return letters.contains("#") && !first.isLetter
            }
        }

        if !filters.traits.isEmpty {
            for trait in filters.traits {
                switch trait {
                case .isPlayed:
                    items = items.filter { $0.userData?.isPlayed == true }
                case .isUnplayed:
                    items = items.filter { $0.userData?.isPlayed != true }
                case .isFavorite:
                    items = items.filter { $0.userData?.isFavorite == true }
                default:
                    break
                }
            }
        }

        return items.locallySorted(by: filters.sortBy.first, order: filters.sortOrder.first)
    }

    private func locallySorted(by sortBy: ItemSortBy?, order: ItemSortOrder?) -> [BaseItemDto] {
        let ascending = (order ?? .ascending) == .ascending

        if sortBy == .random {
            return shuffled()
        }

        return sorted { lhs, rhs in
            let comparison: ComparisonResult = switch sortBy {
            case .dateCreated:
                compareOptional(lhs.dateCreated, rhs.dateCreated)
            case .premiereDate:
                compareOptional(lhs.premiereDate, rhs.premiereDate)
            case .communityRating:
                compareOptional(lhs.communityRating, rhs.communityRating)
            case .criticRating:
                compareOptional(lhs.criticRating, rhs.criticRating)
            case .runtime:
                compareOptional(lhs.runTimeTicks, rhs.runTimeTicks)
            case .datePlayed:
                compareOptional(lhs.userData?.lastPlayedDate, rhs.userData?.lastPlayedDate)
            default:
                (lhs.sortName ?? lhs.name ?? "").localizedCaseInsensitiveCompare(rhs.sortName ?? rhs.name ?? "")
            }

            if comparison == .orderedSame {
                return (lhs.id ?? "") < (rhs.id ?? "")
            }

            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }
}

private func compareOptional<T: Comparable>(_ lhs: T?, _ rhs: T?) -> ComparisonResult {
    switch (lhs, rhs) {
    case let (l?, r?):
        if l < r {
            return .orderedAscending
        }
        if l > r {
            return .orderedDescending
        }
        return .orderedSame

    case (nil, nil):
        return .orderedSame

    case (nil, _?):
        return .orderedAscending

    case (_?, nil):
        return .orderedDescending
    }
}
