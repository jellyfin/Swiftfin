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

@Suite("AutoDownloadPlanner")
struct AutoDownloadPlannerTests {

    private func makeMovie(id: String, canDownload: Bool? = true, isPlayed: Bool = false) -> BaseItemDto {
        var item = BaseItemDto(id: id, name: "Movie \(id)", type: .movie)
        item.canDownload = canDownload
        item.userData = UserItemDataDto(isPlayed: isPlayed, key: id)
        return item
    }

    private func makeEpisode(id: String, season: Int, episode: Int, isPlayed: Bool = false) -> BaseItemDto {
        var item = BaseItemDto(
            id: id,
            indexNumber: episode,
            name: "Ep \(episode)",
            parentIndexNumber: season,
            type: .episode
        )
        item.canDownload = true
        item.userData = UserItemDataDto(isPlayed: isPlayed, key: id)
        return item
    }

    @Test
    func `Requested folder rule queues new movies and skips excluded, already downloaded, and non-downloadable items`() {
        let rule = AutoDownloadRule(
            sourceID: "seerr-requested",
            sourceName: "Requested",
            sourceKind: .folder,
            scope: .allItems,
            retentionDays: 90,
            excludedItemIDs: ["deleted-by-user"]
        )

        let existingCompleted = DownloadRecord(
            id: "already-here",
            userID: "u1",
            serverID: "s1",
            item: makeMovie(id: "already-here"),
            kind: .media,
            state: .completed(completedAt: Date()),
            relativeDirectoryPath: "Downloads/u1/Movies/already-here",
            relativeMediaFilePath: "Downloads/u1/Movies/already-here/m.mkv"
        )
        let existingMissing = DownloadRecord(
            id: "missing-file",
            userID: "u1",
            serverID: "s1",
            item: makeMovie(id: "missing-file"),
            kind: .media,
            state: .missing,
            relativeDirectoryPath: "Downloads/u1/Movies/missing-file"
        )

        let remoteItems = [
            makeMovie(id: "new-request-1"),
            makeMovie(id: "already-here"),
            makeMovie(id: "missing-file"),
            makeMovie(id: "deleted-by-user"),
            makeMovie(id: "forbidden", canDownload: false),
        ]

        let plan = AutoDownloadPlanner.plan(
            rule: rule,
            remoteItems: remoteItems,
            existingRecords: [
                existingCompleted.id: existingCompleted,
                existingMissing.id: existingMissing,
            ]
        )

        #expect(plan.matchedItemCount == 3)
        #expect(plan.itemsToQueue.compactMap(\.id) == ["new-request-1", "missing-file"])
    }

    @Test
    func `Series rule with latestUnwatched(2) picks the next 2 unwatched episodes in S/E order`() {
        let rule = AutoDownloadRule(
            sourceID: "show-1",
            sourceName: "Andor",
            sourceKind: .series,
            scope: .latestUnwatched(2)
        )

        let remoteEpisodes = [
            makeEpisode(id: "s1e4", season: 1, episode: 4, isPlayed: false),
            makeEpisode(id: "s1e1", season: 1, episode: 1, isPlayed: true),
            makeEpisode(id: "s1e3", season: 1, episode: 3, isPlayed: false),
            makeEpisode(id: "s1e2", season: 1, episode: 2, isPlayed: false),
            makeEpisode(id: "s2e1", season: 2, episode: 1, isPlayed: false),
        ]

        let plan = AutoDownloadPlanner.plan(rule: rule, remoteItems: remoteEpisodes, existingRecords: [:])
        #expect(plan.itemsToQueue.compactMap(\.id) == ["s1e2", "s1e3"])
    }

    @Test
    func `Disabled rule produces empty plan`() {
        let rule = AutoDownloadRule(
            sourceID: "folder-1",
            sourceName: "Folder",
            sourceKind: .folder,
            isEnabled: false
        )

        let plan = AutoDownloadPlanner.plan(
            rule: rule,
            remoteItems: [makeMovie(id: "m1")],
            existingRecords: [:]
        )
        #expect(plan.itemsToQueue.isEmpty)
        #expect(plan.matchedItemCount == 0)
    }
}
