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

    @Test
    func `Duplicate items across overlapping mounts with different IDs are deduplicated and excluded together`() {
        let ep1MountA = BaseItemDto(
            canDownload: true,
            id: "032899961f7348baea8cd165638605cf",
            indexNumber: 1,
            mediaSources: [
                MediaSourceInfo(
                    eTag: "dd6dc6fb57a51b9cd46c58740c278435",
                    id: "032899961f7348baea8cd165638605cf",
                    path: "/mount-a/Show/Season 2026/s2026e01 - Cave.mp4",
                    runTimeTicks: 9_650_677_550,
                    size: 1_621_955_498
                ),
            ],
            mediaType: .video,
            name: "Cave",
            parentIndexNumber: 2026,
            path: "/mount-a/Show/Season 2026/s2026e01 - Cave.mp4",
            runTimeTicks: 9_650_677_550,
            type: .episode,
            userData: UserItemDataDto(isPlayed: false, key: "k1")
        )
        let ep1MountB = BaseItemDto(
            canDownload: true,
            id: "c96d5ac409db9490eaa2c52aed6960f0",
            indexNumber: 1,
            mediaSources: [
                MediaSourceInfo(
                    eTag: "dd6dc6fb57a51b9cd46c58740c278435",
                    id: "c96d5ac409db9490eaa2c52aed6960f0",
                    path: "/mount-b/Show/Season 2026/s2026e01 - Cave.mp4",
                    runTimeTicks: 9_650_677_550,
                    size: 1_621_955_498
                ),
            ],
            mediaType: .video,
            name: "Cave",
            parentIndexNumber: 2026,
            path: "/mount-b/Show/Season 2026/s2026e01 - Cave.mp4",
            runTimeTicks: 9_650_677_550,
            type: .episode,
            userData: UserItemDataDto(isPlayed: false, key: "k2")
        )
        // Second pair has distinct ETags (e.g. different mtime copies) but identical filename + byte size + runtime.
        let ep2MountA = BaseItemDto(
            canDownload: true,
            id: "aaaa1111",
            indexNumber: 2,
            mediaSources: [
                MediaSourceInfo(
                    eTag: "etag-copy-a",
                    id: "aaaa1111",
                    path: "/mount-a/Show/Season 2026/s2026e02 - Sinkhole.mp4",
                    runTimeTicks: 5_000_000_000,
                    size: 900_123_456
                ),
            ],
            mediaType: .video,
            name: "Sinkhole",
            parentIndexNumber: 2026,
            path: "/mount-a/Show/Season 2026/s2026e02 - Sinkhole.mp4",
            runTimeTicks: 5_000_000_000,
            type: .episode,
            userData: UserItemDataDto(isPlayed: false, key: "k3")
        )
        let ep2MountB = BaseItemDto(
            canDownload: true,
            id: "bbbb2222",
            indexNumber: 2,
            mediaSources: [
                MediaSourceInfo(
                    eTag: "etag-copy-b",
                    id: "bbbb2222",
                    path: "/mount-b/Show/Season 2026/s2026e02 - Sinkhole.mp4",
                    runTimeTicks: 5_000_000_000,
                    size: 900_123_456
                ),
            ],
            mediaType: .video,
            name: "Sinkhole",
            parentIndexNumber: 2026,
            path: "/mount-b/Show/Season 2026/s2026e02 - Sinkhole.mp4",
            runTimeTicks: 5_000_000_000,
            type: .episode,
            userData: UserItemDataDto(isPlayed: false, key: "k4")
        )

        var rule = AutoDownloadRule(
            sourceID: "subs-lib",
            sourceName: "Subscriptions",
            sourceKind: .library,
            scope: .latestUnwatched(2)
        )
        let plan = AutoDownloadPlanner.plan(
            rule: rule,
            remoteItems: [ep1MountB, ep1MountA, ep2MountB, ep2MountA],
            existingRecords: [:]
        )
        #expect(plan.matchedItemCount == 2)
        #expect(plan.itemsToQueue.compactMap(\.id) == ["032899961f7348baea8cd165638605cf", "aaaa1111"])

        // Excluding one twin excludes the entire duplicate group on subsequent syncs.
        rule.excludedItemIDs.insert("032899961f7348baea8cd165638605cf")
        let afterExclude = AutoDownloadPlanner.plan(
            rule: rule,
            remoteItems: [ep1MountB, ep1MountA, ep2MountB, ep2MountA],
            existingRecords: [:]
        )
        #expect(afterExclude.matchedItemCount == 1)
        #expect(afterExclude.itemsToQueue.compactMap(\.id) == ["aaaa1111"])
    }
}
