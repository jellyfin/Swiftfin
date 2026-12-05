//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct DownloadRetentionSettings: Equatable, Sendable {

    /// Default age-based retention in days (90 days by default; `nil` = never expire).
    var defaultRetentionDays: Int? = DownloadRetentionPreset.days90.rawValue
    /// When false, manually downloaded items are exempt from age-based expiration unless explicitly configured.
    var applyAgeExpiryToManualDownloads: Bool = false
    var watchedPurgePolicy: WatchedPurgePolicy = .never
    var maxStorageBytes: Int64?
    var minimumFreeSpaceBytes: Int64 = 1_073_741_824 // 1 GB
}

enum PurgeReason: Equatable, Sendable {

    case expiredAge(days: Int)
    case watched
    case storageQuota
    case lowDiskSpace
    case orphanedContainer
}

struct PurgeDecision: Equatable, Sendable {

    let recordID: String
    let reason: PurgeReason
    let reclaimedBytes: Int64
}

/// Pure, deterministic retention & storage cleanup engine.
/// Evaluates 90-day (configurable) age expiry, watched-item purging, storage quotas,
/// low-disk-space protection, pin exemptions, and orphaned parent container cleanup.
enum DownloadRetentionEngine {

    static func evaluatePurgeCandidates(
        records: [DownloadRecord],
        rules: [AutoDownloadRule],
        settings: DownloadRetentionSettings,
        availableDiskBytes: Int64,
        now: Date = .now
    ) -> [PurgeDecision] {
        let rulesByID = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        var decisions: [PurgeDecision] = []
        var purgedIDs = Set<String>()

        let completedMedia = records.filter(\.isCompletedMedia)

        // 1. Age-based expiration (e.g. 90 days after download completion).
        for record in completedMedia where !record.isPinned {
            let rule = record.origin.ruleID.flatMap { rulesByID[$0] }
            guard let expiry = record.expirationDate(
                ruleRetentionDays: rule?.retentionDays,
                globalDefaultDays: settings.defaultRetentionDays,
                applyToManualDownloads: settings.applyAgeExpiryToManualDownloads
            ) else {
                continue
            }

            if now >= expiry {
                let effectiveDays = record.customRetentionDays
                    ?? rule?.retentionDays
                    ?? settings.defaultRetentionDays
                    ?? 0
                decisions.append(
                    PurgeDecision(
                        recordID: record.id,
                        reason: .expiredAge(days: effectiveDays),
                        reclaimedBytes: record.actualFileSize
                    )
                )
                purgedIDs.insert(record.id)
            }
        }

        // 2. Watched auto-purge.
        for record in completedMedia where !record.isPinned && !purgedIDs.contains(record.id) {
            let rule = record.origin.ruleID.flatMap { rulesByID[$0] }
            let policy = rule?.watchedPurgeOverride ?? settings.watchedPurgePolicy
            guard let graceInterval = policy.graceInterval,
                  let watchedAt = record.watchedAt,
                  record.item.userData?.isPlayed == true
            else {
                continue
            }

            if now.timeIntervalSince(watchedAt) >= graceInterval {
                decisions.append(
                    PurgeDecision(
                        recordID: record.id,
                        reason: .watched,
                        reclaimedBytes: record.actualFileSize
                    )
                )
                purgedIDs.insert(record.id)
            }
        }

        // 3. Storage quota & low-disk LRU eviction (prefer auto-rule downloads before manual downloads, never evict pinned).
        let remainingAfterPolicy = completedMedia.filter { !purgedIDs.contains($0.id) }
        let reclaimedSoFar = decisions.reduce(Int64(0)) { $0 + $1.reclaimedBytes }
        var currentTotalBytes = remainingAfterPolicy.reduce(Int64(0)) { $0 + $1.actualFileSize }
        var projectedAvailableBytes = availableDiskBytes + reclaimedSoFar

        let evictable = remainingAfterPolicy
            .filter { !$0.isPinned }
            .sorted { lhs, rhs in
                // Auto-downloaded items are evicted before manual downloads.
                if lhs.origin.isAutoRule != rhs.origin.isAutoRule {
                    return lhs.origin.isAutoRule
                }

                // Least recently played / oldest completed first.
                let lhsDate = lhs.lastPlayedAt ?? lhs.completedAt ?? lhs.createdAt
                let rhsDate = rhs.lastPlayedAt ?? rhs.completedAt ?? rhs.createdAt
                return lhsDate < rhsDate
            }

        for record in evictable {
            let overQuota = settings.maxStorageBytes.map { currentTotalBytes > $0 } ?? false
            let lowDisk = projectedAvailableBytes < settings.minimumFreeSpaceBytes

            guard overQuota || lowDisk else { break }

            decisions.append(
                PurgeDecision(
                    recordID: record.id,
                    reason: overQuota ? .storageQuota : .lowDiskSpace,
                    reclaimedBytes: record.actualFileSize
                )
            )
            purgedIDs.insert(record.id)
            currentTotalBytes = max(0, currentTotalBytes - record.actualFileSize)
            projectedAvailableBytes += record.actualFileSize
        }

        // 4. Orphaned container metadata records (Series, Season, BoxSet, Playlist with zero remaining media descendants).
        let survivingMedia = records.filter { $0.isMedia && !purgedIDs.contains($0.id) }
        var referencedContainerIDs = Set<String>()
        for media in survivingMedia {
            referencedContainerIDs.formUnion(media.parentIDs)
            if let seriesID = media.item.seriesID {
                referencedContainerIDs.insert(seriesID)
            }
            if let seasonID = media.item.seasonID {
                referencedContainerIDs.insert(seasonID)
            }
        }

        // Propagate container-to-container parent links (e.g., Season -> Series).
        let containersByID = Dictionary(uniqueKeysWithValues: records.filter { !$0.isMedia }.map { ($0.id, $0) })
        var expanded = true
        while expanded {
            expanded = false
            for id in Array(referencedContainerIDs) {
                if let container = containersByID[id] {
                    for parentID in container.parentIDs where !referencedContainerIDs.contains(parentID) {
                        referencedContainerIDs.insert(parentID)
                        expanded = true
                    }
                    if let seriesID = container.item.seriesID, !referencedContainerIDs.contains(seriesID) {
                        referencedContainerIDs.insert(seriesID)
                        expanded = true
                    }
                }
            }
        }

        for record in records where !record.isMedia && !referencedContainerIDs.contains(record.id) {
            decisions.append(
                PurgeDecision(
                    recordID: record.id,
                    reason: .orphanedContainer,
                    reclaimedBytes: record.actualFileSize
                )
            )
        }

        return decisions
    }
}
