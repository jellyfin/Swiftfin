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
        guard var record = recordsByID[itemID], record.isMedia else { return }

        retryTimers[itemID]?.cancel()
        retryTimers.removeValue(forKey: itemID)

        if case .downloading = record.state {
            Task { @MainActor in
                let resumeData = await transport.pauseDownload(itemID: itemID)
                guard var latest = recordsByID[itemID] else { return }

                if let resumeData {
                    saveResumeData(resumeData, for: &latest)
                }
                if let next = DownloadStateMachine.transition(from: latest.state, event: .pause) {
                    latest.state = next
                    recordsByID[itemID] = latest
                    logEvent(itemID: itemID, itemName: latest.item.displayTitle, status: "Paused")
                    persistState()
                    scheduleNextDownloads()
                }
            }
            return
        }

        if let next = DownloadStateMachine.transition(from: record.state, event: .pause) {
            record.state = next
            recordsByID[itemID] = record
            logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Paused")
            persistState()
        }
    }

    func resume(itemID: String) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        if let next = DownloadStateMachine.transition(from: record.state, event: .resume) {
            record.state = next
            recordsByID[itemID] = record
            logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Resumed")
            persistState()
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
            persistState()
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
        persistState()
        scheduleNextDownloads()
    }

    func cancel(itemID: String) {
        delete(itemID: itemID, excludeFromAutoRules: false)
    }

    func delete(itemID: String, excludeFromAutoRules: Bool = true) {
        guard let record = recordsByID[itemID] else { return }

        // If deleting a container (Series/Season/BoxSet/Playlist), remove its downloaded children too.
        if !record.isMedia {
            let childIDs = recordsByID.values
                .filter { $0.isMedia && ($0.parentIDs.contains(itemID) || $0.item.seriesID == itemID || $0.item.seasonID == itemID) }
                .map(\.id)
            for childID in childIDs {
                deleteSingleMediaRecord(itemID: childID, excludeFromAutoRules: excludeFromAutoRules)
            }
            cleanupOrphanedContainers()
            refreshDiskUsage()
            persistState()
            return
        }

        deleteSingleMediaRecord(itemID: itemID, excludeFromAutoRules: excludeFromAutoRules)
        cleanupOrphanedContainers()
        refreshDiskUsage()
        persistState()
        scheduleNextDownloads()
    }

    private func deleteSingleMediaRecord(itemID: String, excludeFromAutoRules: Bool) {
        guard let record = recordsByID.removeValue(forKey: itemID) else { return }

        retryTimers[itemID]?.cancel()
        retryTimers.removeValue(forKey: itemID)
        activeCompanionTasks[itemID]?.cancel()
        activeCompanionTasks.removeValue(forKey: itemID)

        transport.cancelDownload(itemID: itemID)

        if let playSessionID = record.playSessionID, let userSession = currentUserSession {
            Task {
                await reportTranscodeSessionStopped(itemID: itemID, playSessionID: playSessionID, userSession: userSession)
            }
        }

        layout.removeDirectoryAndPruneEmptyParents(
            relativePath: record.relativeDirectoryPath,
            userID: record.userID
        )

        // Prevent auto-download rules from re-downloading an item the user manually deleted.
        if excludeFromAutoRules,
           let ruleID = record.origin.ruleID,
           let idx = autoRules.firstIndex(where: { $0.id == ruleID }) {
            autoRules[idx].excludedItemIDs.insert(itemID)
        }

        logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Deleted")
    }

    func redownload(itemID: String, options: DownloadOptions) async throws {
        guard let existing = recordsByID[itemID] else { return }

        let item = existing.item
        let origin = existing.origin
        let isPinned = existing.isPinned
        let retentionDays = existing.customRetentionDays

        delete(itemID: itemID, excludeFromAutoRules: false)
        try await download(item: item, options: options, origin: origin, customRetentionDays: retentionDays)

        if isPinned, var newRecord = recordsByID[itemID] {
            newRecord.isPinned = true
            recordsByID[itemID] = newRecord
            persistState()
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
        persistState()
    }

    // MARK: - Bulk Queue Controls (Issue #1788)

    func pauseAll() {
        for record in activeOrQueuedRecords where record.state == .queued || record.state.isActiveTransfer || record.state.isWaiting {
            pause(itemID: record.id)
        }
    }

    func resumeAll() {
        for record in mediaRecords where record.state.isPaused || record.state.isWaiting {
            resume(itemID: record.id)
        }
    }

    func cancelAllPending() {
        let pendingIDs = activeOrQueuedRecords.map(\.id)
        for id in pendingIDs {
            cancel(itemID: id)
        }
    }

    func deleteAllDownloads() {
        let allMediaIDs = mediaRecords.map(\.id)
        for id in allMediaIDs {
            deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false)
        }
        let allContainerIDs = recordsByID.values.filter { !$0.isMedia }.map(\.id)
        for id in allContainerIDs {
            if let container = recordsByID.removeValue(forKey: id) {
                layout.removeDirectoryAndPruneEmptyParents(
                    relativePath: container.relativeDirectoryPath,
                    userID: container.userID
                )
            }
        }
        refreshDiskUsage()
        persistState()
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

    func cleanupOrphanedContainers() {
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
                layout.removeDirectoryAndPruneEmptyParents(
                    relativePath: container.relativeDirectoryPath,
                    userID: container.userID
                )
            }
        }
    }
}
