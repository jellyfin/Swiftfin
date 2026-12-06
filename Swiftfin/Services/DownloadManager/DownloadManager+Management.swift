//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

extension DownloadManager {

    // MARK: - Single Task Controls

    func pause(itemID: String) {
        guard pauseSingleRecord(itemID: itemID) else { return }

        persistState(records: true, rules: false, progressQueue: false)
        scheduleNextDownloads()
    }

    @discardableResult
    private func pauseSingleRecord(itemID: String) -> Bool {
        syncProgressIntoRecord(itemID: itemID)
        guard var record = recordsByID[itemID], record.isMedia else { return false }

        retryTimers[itemID]?.cancel()
        retryTimers.removeValue(forKey: itemID)

        let wasDownloading: Bool = if case .downloading = record.state {
            true
        } else {
            false
        }
        guard let next = DownloadStateMachine.transition(from: record.state, event: .pause) else {
            return false
        }

        // Flip UI state optimistically before awaiting nsurlsessiond resume-data XPC.
        record.state = next
        recordsByID[itemID] = record
        logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Paused")

        if wasDownloading {
            pendingPauseTasks[itemID]?.cancel()
            pendingPauseTasks[itemID] = Task { @MainActor [weak self] in
                guard let self else { return }

                defer { self.pendingPauseTasks.removeValue(forKey: itemID) }

                let resumeData = await self.transport.pauseDownload(itemID: itemID)
                guard let resumeData,
                      var latest = self.recordsByID[itemID],
                      latest.state.isPaused
                else { return }

                self.saveResumeData(resumeData, for: &latest)
                self.recordsByID[itemID] = latest
                self.persistState(records: true, rules: false, progressQueue: false)
            }
        }

        return true
    }

    func resume(itemID: String) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        if let next = DownloadStateMachine.transition(from: record.state, event: .resume) {
            record.state = next
            recordsByID[itemID] = record
            logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Resumed")
            persistState(records: true, rules: false, progressQueue: false)
            scheduleNextDownloads()
        }
    }

    func retry(itemID: String) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        retryTimers[itemID]?.cancel()
        retryTimers.removeValue(forKey: itemID)

        if let next = DownloadStateMachine.transition(from: record.state, event: .retry) {
            record.state = next
            recordsByID[itemID] = record
            logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Retry")
            persistState(records: true, rules: false, progressQueue: false)
            scheduleNextDownloads()
        }
    }

    func allowCellularOnce(itemID: String) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        record.options.allowCellularOverride = true
        if record.state.isWaiting {
            record.state = .queued
        }
        recordsByID[itemID] = record
        logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "CellularOverride")
        persistState(records: true, rules: false, progressQueue: false)
        scheduleNextDownloads()
    }

    func cancel(itemID: String) {
        delete(itemID: itemID, excludeFromAutoRules: false)
    }

    func delete(itemID: String, excludeFromAutoRules: Bool = true, asyncFileRemoval: Bool = true) {
        guard let record = recordsByID[itemID] else { return }

        // If deleting a container (Series/Season/BoxSet/Playlist), remove its downloaded children too.
        if !record.isMedia {
            let childIDs = recordsByID.values
                .filter { $0.isMedia && ($0.parentIDs.contains(itemID) || $0.item.seriesID == itemID || $0.item.seasonID == itemID) }
                .map(\.id)
            var mutatedRules = false
            for childID in childIDs {
                if deleteSingleMediaRecord(
                    itemID: childID,
                    excludeFromAutoRules: excludeFromAutoRules,
                    asyncFileRemoval: asyncFileRemoval
                ) {
                    mutatedRules = true
                }
            }
            cleanupOrphanedContainers(asyncFileRemoval: asyncFileRemoval)
            refreshDiskUsage(scanFilesystem: true)
            persistState(records: true, rules: mutatedRules, progressQueue: false)
            return
        }

        let mutatedRules = deleteSingleMediaRecord(
            itemID: itemID,
            excludeFromAutoRules: excludeFromAutoRules,
            asyncFileRemoval: asyncFileRemoval
        )
        cleanupOrphanedContainers(asyncFileRemoval: asyncFileRemoval)
        refreshDiskUsage(scanFilesystem: true)
        persistState(records: true, rules: mutatedRules, progressQueue: false)
        scheduleNextDownloads()
    }

    @discardableResult
    func deleteSingleMediaRecord(
        itemID: String,
        excludeFromAutoRules: Bool,
        asyncFileRemoval: Bool = false
    ) -> Bool {
        guard let record = recordsByID.removeValue(forKey: itemID) else { return false }

        clearProgressModel(for: itemID)
        retryTimers[itemID]?.cancel()
        retryTimers.removeValue(forKey: itemID)
        activeCompanionTasks[itemID]?.cancel()
        activeCompanionTasks.removeValue(forKey: itemID)
        pendingPauseTasks[itemID]?.cancel()
        pendingPauseTasks.removeValue(forKey: itemID)

        transport.cancelDownload(itemID: itemID)

        if let playSessionID = record.playSessionID, let userSession = currentUserSession {
            Task {
                await reportTranscodeSessionStopped(itemID: itemID, playSessionID: playSessionID, userSession: userSession)
            }
        }

        removeDirectory(relativePath: record.relativeDirectoryPath, userID: record.userID, async: asyncFileRemoval)

        // Prevent auto-download rules from re-downloading an item the user manually deleted.
        var mutatedRules = false
        if excludeFromAutoRules,
           let ruleID = record.origin.ruleID,
           let idx = autoRules.firstIndex(where: { $0.id == ruleID }) {
            autoRules[idx].excludedItemIDs.insert(itemID)
            mutatedRules = true
        }

        logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Deleted")
        return mutatedRules
    }

    private func removeDirectory(relativePath: String, userID: String, async: Bool) {
        if async {
            let layout = self.layout
            Task.detached(priority: .utility) {
                layout.removeDirectoryAndPruneEmptyParents(relativePath: relativePath, userID: userID)
            }
        } else {
            layout.removeDirectoryAndPruneEmptyParents(relativePath: relativePath, userID: userID)
        }
    }

    func redownload(itemID: String, options: DownloadOptions) async throws {
        guard let existing = recordsByID[itemID] else { return }

        let item = existing.item
        let origin = existing.origin
        let isPinned = existing.isPinned
        let retentionDays = existing.customRetentionDays

        delete(itemID: itemID, excludeFromAutoRules: false, asyncFileRemoval: false)
        try await download(item: item, options: options, origin: origin, customRetentionDays: retentionDays)

        if isPinned, var newRecord = recordsByID[itemID] {
            newRecord.isPinned = true
            recordsByID[itemID] = newRecord
            persistState(records: true, rules: false, progressQueue: false)
        }
    }

    func setPinned(_ pinned: Bool, for itemID: String) {
        guard var record = recordsByID[itemID] else { return }

        record.isPinned = pinned
        recordsByID[itemID] = record
        logEvent(
            itemID: itemID,
            itemName: record.item.displayTitle,
            status: pinned ? "Pinned" : "Unpinned"
        )
        persistState(records: true, rules: false, progressQueue: false)
    }

    // MARK: - Bulk Queue Controls (Issue #1788)

    func pauseAll() {
        let targetIDs = recordsByID.values
            .filter { $0.isMedia && ($0.state == .queued || $0.state.isActiveTransfer || $0.state.isWaiting) }
            .map(\.id)
        var didChange = false
        for id in targetIDs where pauseSingleRecord(itemID: id) {
            didChange = true
        }
        if didChange {
            persistState(records: true, rules: false, progressQueue: false)
        }
    }

    func resumeAll() {
        var didChange = false
        for (id, var record) in recordsByID where record.isMedia && (record.state.isPaused || record.state.isWaiting) {
            if let next = DownloadStateMachine.transition(from: record.state, event: .resume) {
                record.state = next
                recordsByID[id] = record
                logEvent(itemID: id, itemName: record.item.displayTitle, status: "Resumed")
                didChange = true
            }
        }
        if didChange {
            persistState(records: true, rules: false, progressQueue: false)
            scheduleNextDownloads()
        }
    }

    /// Cancels and removes every non-completed transfer (active, queued, waiting, paused, failed, missing),
    /// leaving completed downloads untouched.
    func purgeQueue() {
        cancelAllPending()
    }

    /// Cancels and removes all non-completed transfers queued by a specific auto-download rule,
    /// keeping completed files intact and without adding cancelled items to `excludedItemIDs`.
    @discardableResult
    func purgeQueue(forRuleID ruleID: UUID) -> Bool {
        let matchingIDs = recordsByID.values
            .filter {
                $0.isMedia &&
                    $0.origin.ruleID == ruleID &&
                    ($0.state.isPendingOrActive || $0.state.isFailed || $0.state == .missing)
            }
            .map(\.id)
        guard !matchingIDs.isEmpty else { return false }

        for id in matchingIDs {
            deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false, asyncFileRemoval: true)
        }
        cleanupOrphanedContainers(asyncFileRemoval: true)
        refreshDiskUsage(scanFilesystem: true)
        scheduleNextDownloads()
        return true
    }

    func cancelAllPending() {
        let pendingIDs = recordsByID.values
            .filter { $0.isMedia && ($0.state.isPendingOrActive || $0.state.isFailed || $0.state == .missing) }
            .map(\.id)
        guard !pendingIDs.isEmpty else { return }

        for id in pendingIDs {
            deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false, asyncFileRemoval: true)
        }
        cleanupOrphanedContainers(asyncFileRemoval: true)
        refreshDiskUsage(scanFilesystem: true)
        persistState(records: true, rules: false, progressQueue: false)
    }

    func deleteAllDownloads() {
        let allMediaIDs = recordsByID.values.filter(\.isMedia).map(\.id)
        for id in allMediaIDs {
            deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false, asyncFileRemoval: true)
        }
        let allContainerIDs = recordsByID.values.filter { !$0.isMedia }.map(\.id)
        for id in allContainerIDs {
            if let container = recordsByID.removeValue(forKey: id) {
                removeDirectory(relativePath: container.relativeDirectoryPath, userID: container.userID, async: true)
            }
        }
        refreshDiskUsage(scanFilesystem: true)
        persistState(records: true, rules: false, progressQueue: false)
    }

    // MARK: - Storage Verification & Recovery (Issue #1788)

    @discardableResult
    func verifyAndRecoverStorage() async -> Int {
        var repairedOrFlagged = 0

        for (id, var record) in recordsByID where record.isMedia && record.state.isCompleted {
            guard let mediaPath = record.relativeMediaFilePath,
                  layout.fileExistsAndNonEmpty(relativePath: mediaPath)
            else {
                repairedOrFlagged += 1

                if !isEffectivelyOffline, let userSession = currentUserSession {
                    // Verify item still exists on server; if removed, delete locally; otherwise re-queue.
                    do {
                        _ = try await userSession.client.send(Paths.getItem(itemID: id, userID: userSession.user.id))
                        record.state = .queued
                        record.relativeMediaFilePath = nil
                        record.actualFileSize = 0
                        recordsByID[id] = record
                        logEvent(itemID: id, itemName: record.item.displayTitle, status: "MissingRequeued")
                    } catch {
                        let nsError = error as NSError
                        if nsError.code == 404 {
                            deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false)
                            logEvent(itemID: id, itemName: record.item.displayTitle, status: "ServerDeletedCleaned")
                        } else if let missingState = DownloadStateMachine.transition(from: record.state, event: .markMissing) {
                            record.state = missingState
                            recordsByID[id] = record
                            logEvent(itemID: id, itemName: record.item.displayTitle, status: "Missing")
                        }
                    }
                } else if let missingState = DownloadStateMachine.transition(from: record.state, event: .markMissing) {
                    record.state = missingState
                    recordsByID[id] = record
                    logEvent(itemID: id, itemName: record.item.displayTitle, status: "MissingOffline")
                }
                continue
            }

            let actual = layout.directorySize(relativePath: record.relativeDirectoryPath)
            if actual != record.actualFileSize {
                record.actualFileSize = actual
                recordsByID[id] = record
            }
        }

        cleanupOrphanedContainers()
        refreshDiskUsage()
        persistState()
        scheduleNextDownloads()

        return repairedOrFlagged
    }

    // MARK: - Retention & Auto-Purge (90-Day Age / Watched / Storage Quota)

    @discardableResult
    func runRetentionPurge(now: Date = .now) -> [PurgeDecision] {
        refreshDiskUsage()

        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: Array(recordsByID.values),
            rules: autoRules,
            settings: retentionSettings,
            availableDiskBytes: diskUsage.availableDiskBytes,
            now: now
        )

        guard !decisions.isEmpty else { return [] }

        for decision in decisions {
            if let record = recordsByID[decision.recordID] {
                if record.isMedia {
                    // Auto-purged items should NOT be added to manual exclusion lists so explicit re-sync works if wanted,
                    // except expired auto-rule items which we mark excluded so the next sync does not immediately re-download them!
                    let shouldExclude: Bool = switch decision.reason {
                    case .expiredAge, .watched:
                        true
                    case .storageQuota, .lowDiskSpace, .orphanedContainer:
                        false
                    }
                    deleteSingleMediaRecord(itemID: decision.recordID, excludeFromAutoRules: shouldExclude)
                } else {
                    recordsByID.removeValue(forKey: decision.recordID)
                    layout.removeDirectoryAndPruneEmptyParents(
                        relativePath: record.relativeDirectoryPath,
                        userID: record.userID
                    )
                }

                logEvent(
                    itemID: decision.recordID,
                    itemName: record.item.displayTitle,
                    status: "AutoPurged",
                    detail: "\(decision.reason)"
                )
            }
        }

        refreshDiskUsage()
        persistState()
        return decisions
    }

    func cleanupOrphanedContainers(asyncFileRemoval: Bool = false) {
        let decisions = DownloadRetentionEngine.evaluatePurgeCandidates(
            records: Array(recordsByID.values),
            rules: autoRules,
            settings: DownloadRetentionSettings(
                defaultRetentionDays: nil,
                applyAgeExpiryToManualDownloads: false,
                watchedPurgePolicy: .never,
                maxStorageBytes: nil,
                minimumFreeSpaceBytes: 0
            ),
            availableDiskBytes: Int64.max
        )

        for decision in decisions where decision.reason == .orphanedContainer {
            if let container = recordsByID.removeValue(forKey: decision.recordID) {
                removeDirectory(
                    relativePath: container.relativeDirectoryPath,
                    userID: container.userID,
                    async: asyncFileRemoval
                )
            }
        }
    }
}
