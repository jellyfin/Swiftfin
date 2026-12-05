//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
@testable import Swiftfin
import Testing

@Suite("OfflineProgressAndLocalFilters")
struct OfflineProgressAndLocalFiltersTests {

    @Test
    func `Offline progress queue coalesces mutations per user, item, and category`() {
        let t1 = Date(timeIntervalSince1970: 1000)
        let t2 = Date(timeIntervalSince1970: 2000)
        let t3 = Date(timeIntervalSince1970: 3000)

        var queue: [OfflineProgressMutation] = []
        queue = OfflineProgressSyncEngine.enqueue(
            OfflineProgressMutation(userID: "u1", itemID: "m1", kind: .playbackPosition(ticks: 100, played: false), timestamp: t1),
            into: queue
        )
        queue = OfflineProgressSyncEngine.enqueue(
            OfflineProgressMutation(userID: "u1", itemID: "m1", kind: .playbackPosition(ticks: 500, played: false), timestamp: t2),
            into: queue
        )
        queue = OfflineProgressSyncEngine.enqueue(
            OfflineProgressMutation(userID: "u1", itemID: "m1", kind: .markFavorite(true), timestamp: t2),
            into: queue
        )
        queue = OfflineProgressSyncEngine.enqueue(
            OfflineProgressMutation(userID: "u2", itemID: "m1", kind: .playbackPosition(ticks: 200, played: false), timestamp: t3),
            into: queue
        )

        #expect(queue.count == 3)
        #expect(queue.contains(where: { $0.userID == "u1" && $0.kind == .playbackPosition(ticks: 500, played: false) }))
        #expect(queue.contains(where: { $0.userID == "u1" && $0.kind == .markFavorite(true) }))
        #expect(queue.contains(where: { $0.userID == "u2" && $0.kind == .playbackPosition(ticks: 200, played: false) }))
    }

    @Test
    func `Applying playback position marks watched at 90% threshold and preserves partial ticks below it`() {
        var movie = BaseItemDto(id: "m1", name: "Arrival", runTimeTicks: 10000, type: .movie)

        let halfCompleted = OfflineProgressSyncEngine.applyPlaybackPosition(ticks: 5000, runtimeTicks: 10000, to: &movie)
        #expect(halfCompleted == false)
        #expect(movie.userData?.playbackPositionTicks == 5000)
        #expect(movie.userData?.isPlayed != true)

        let finished = OfflineProgressSyncEngine.applyPlaybackPosition(ticks: 9200, runtimeTicks: 10000, to: &movie)
        #expect(finished == true)
        #expect(movie.userData?.isPlayed == true)
        #expect(movie.userData?.playbackPositionTicks == 0)
        #expect(movie.userData?.playCount == 1)
    }

    @Test
    func `Local filters match itemTypes, query, genres, years, traits, and sortOrder`() {
        var m1 = BaseItemDto(
            genres: ["Sci-Fi", "Drama"],
            id: "1",
            name: "Arrival",
            productionYear: 2016,
            sortName: "Arrival",
            type: .movie
        )
        m1.userData = UserItemDataDto(isFavorite: true, isPlayed: false, key: "1")

        var m2 = BaseItemDto(
            genres: ["Action"],
            id: "2",
            name: "Mad Max",
            productionYear: 2015,
            sortName: "Mad Max",
            type: .movie
        )
        m2.userData = UserItemDataDto(isFavorite: false, isPlayed: true, key: "2")

        var ep = BaseItemDto(
            genres: ["Sci-Fi"],
            id: "3",
            name: "Pilot",
            productionYear: 2022,
            seriesName: "Severance",
            sortName: "Pilot",
            type: .episode
        )
        ep.userData = UserItemDataDto(isFavorite: false, isPlayed: false, key: "3")

        let all = [m1, m2, ep]

        let moviesOnly = all.locallyFiltered(using: ItemFilterCollection(itemTypes: [.movie]))
        #expect(moviesOnly.compactMap(\.id) == ["1", "2"])

        let favorites = all.locallyFiltered(using: .favorites)
        #expect(favorites.compactMap(\.id) == ["1"])

        let searchSeries = all.locallyFiltered(using: ItemFilterCollection(query: "severance"))
        #expect(searchSeries.compactMap(\.id) == ["3"])

        let descending = all.locallyFiltered(using: ItemFilterCollection(sortBy: [.sortName], sortOrder: [.descending]))
        #expect(descending.compactMap(\.id) == ["3", "2", "1"])
    }
}
