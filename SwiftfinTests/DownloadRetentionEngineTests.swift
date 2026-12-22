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

@Suite("DownloadRetentionEngine")
struct DownloadRetentionEngineTests {

    private func makeMediaRecord(
        id: String,
        origin: DownloadOrigin,
        completedDaysAgo: Int,
        now: Date,
        size: Int64 = 1_000_000_000,
        isPinned: Bool = false,
        isPlayed: Bool = false,
        watchedHoursAgo: Double? = nil,
        parentIDs: [String] = []
    ) -> DownloadRecord {
        let completedAt = Calendar.current.date(byAdding: .day, value: -completedDaysAgo, to: now)!
        let watchedAt = watchedHoursAgo.map { now.addingTimeInterval(-$0 * 3600) }
        var item = BaseItemDto(id: id, name: "Item \(id)", type: .movie)
        item.userData = UserItemDataDto(isPlayed: isPlayed, key: id)

        return DownloadRecord(
            id: id,
            userID: "user-1",
            serverID: "server-1",
            item: item,
            kind: .media,
            parentIDs: parentIDs,
            state: .completed(completedAt: completedAt),
            origin: origin,
            isPinned: isPinned,
            relativeDirectoryPath: "Downloads/user-1/Movies/\(id)",
            relativeMediaFilePath: "Downloads/user-1/Movies/\(id)/movie.mkv",
            actualFileSize: size,
            createdAt: completedAt,
            completedAt: completedAt,
            watchedAt: watchedAt
        )
    }

    @Test
    func `90-day auto-purge removes expired auto-rule items while sparing recent, manual, and pinned items`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let rule = AutoDownloadRule(
            sourceID: "requested-folder",
            sourceName: "Requested",
            sourceKind: .folder,
            retentionDays: 90
        )

        let expiredAuto = makeMediaRecord(id: "m1", origin: .autoRule(rule.id), completedDaysAgo: 91, now: now)
        let freshAuto = makeMediaRecord(id: "m2", origin: .autoRule(rule.id), completedDaysAgo: 45, now: now)
        let pinnedExpiredAuto = makeMediaRecord(
            id: "m3",
            origin: .autoRule(rule.id),
            completedDaysAgo: 120,
            now: now,
            isPinned: true
        )
        let oldManual = makeMediaRecord(id: "m4", origin: .manual, completedDaysAgo: 120, now: now)

        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: [expiredAuto, freshAuto, pinnedExpiredAuto, oldManual],
            rules: [rule],
            settings: DownloadRetentionSettings(
                defaultRetentionDays: 90,
                applyAgeExpiryToManualDownloads: false
            ),
            availableDiskBytes: 50_000_000_000,
            now: now
        )

        #expect(decisions.map(\.recordID) == ["m1"])
        #expect(decisions.first?.reason == .expiredAge(days: 90))

        // Enabling applyAgeExpiryToManualDownloads expires unpinned manual downloads too, never pinned.
        let decisionsIncludingManual = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: [expiredAuto, freshAuto, pinnedExpiredAuto, oldManual],
            rules: [rule],
            settings: DownloadRetentionSettings(
                defaultRetentionDays: 90,
                applyAgeExpiryToManualDownloads: true
            ),
            availableDiskBytes: 50_000_000_000,
            now: now
        )
        #expect(Set(decisionsIncludingManual.map(\.recordID)) == Set(["m1", "m4"]))
    }

    @Test
    func `Watched auto-purge respects grace period`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let watchedOld = makeMediaRecord(
            id: "w1",
            origin: .manual,
            completedDaysAgo: 5,
            now: now,
            isPlayed: true,
            watchedHoursAgo: 30
        )
        let watchedRecent = makeMediaRecord(
            id: "w2",
            origin: .manual,
            completedDaysAgo: 5,
            now: now,
            isPlayed: true,
            watchedHoursAgo: 6
        )

        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: [watchedOld, watchedRecent],
            rules: [],
            settings: DownloadRetentionSettings(
                defaultRetentionDays: nil,
                watchedPurgePolicy: .after24Hours
            ),
            availableDiskBytes: 50_000_000_000,
            now: now
        )

        #expect(decisions.map(\.recordID) == ["w1"])
        #expect(decisions.first?.reason == .watched)
    }

    @Test
    func `Storage quota evicts auto-rule oldest items first and never evicts pinned items`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ruleID = UUID()

        let autoOld = makeMediaRecord(id: "auto-old", origin: .autoRule(ruleID), completedDaysAgo: 20, now: now, size: 2000)
        let autoNew = makeMediaRecord(id: "auto-new", origin: .autoRule(ruleID), completedDaysAgo: 2, now: now, size: 2000)
        let manualOld = makeMediaRecord(id: "manual-old", origin: .manual, completedDaysAgo: 40, now: now, size: 2000)
        let pinnedOld = makeMediaRecord(id: "pinned", origin: .autoRule(ruleID), completedDaysAgo: 80, now: now, size: 2000, isPinned: true)

        // Total is 8_000; budget is 4_000 -> must evict 2 items: auto-old then auto-new (manual-old & pinned survive!).
        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: [autoOld, autoNew, manualOld, pinnedOld],
            rules: [],
            settings: DownloadRetentionSettings(
                defaultRetentionDays: nil,
                maxStorageBytes: 4000,
                minimumFreeSpaceBytes: 0
            ),
            availableDiskBytes: 100_000,
            now: now
        )

        #expect(decisions.map(\.recordID) == ["auto-old", "auto-new"])
        #expect(decisions.allSatisfy { $0.reason == .storageQuota })
    }

    @Test
    func `Orphaned parent containers are purged once their last media child is removed`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let rule = AutoDownloadRule(sourceID: "series-1", sourceName: "Show", sourceKind: .series, retentionDays: 30)

        let seriesContainer = DownloadRecord(
            id: "series-1",
            userID: "user-1",
            serverID: "server-1",
            item: BaseItemDto(id: "series-1", name: "Show", type: .series),
            kind: .container,
            state: .completed(completedAt: now),
            relativeDirectoryPath: "Downloads/user-1/Series/Show"
        )
        let seasonContainer = DownloadRecord(
            id: "season-1",
            userID: "user-1",
            serverID: "server-1",
            item: BaseItemDto(id: "season-1", name: "Season 1", seriesID: "series-1", type: .season),
            kind: .container,
            parentIDs: ["series-1"],
            state: .completed(completedAt: now),
            relativeDirectoryPath: "Downloads/user-1/Series/Show/Season 01"
        )
        let expiredEpisode = makeMediaRecord(
            id: "ep-1",
            origin: .autoRule(rule.id),
            completedDaysAgo: 35,
            now: now,
            parentIDs: ["season-1", "series-1"]
        )

        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: [seriesContainer, seasonContainer, expiredEpisode],
            rules: [rule],
            settings: DownloadRetentionSettings(defaultRetentionDays: 30),
            availableDiskBytes: 50_000_000_000,
            now: now
        )

        #expect(Set(decisions.map(\.recordID)) == Set(["ep-1", "season-1", "series-1"]))
        #expect(decisions.first(where: { $0.recordID == "series-1" })?.reason == .orphanedContainer)
    }
}
