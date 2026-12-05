//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import Foundation
import JellyfinAPI
import Logging
import Observation

extension Container {

    var downloadManager: Factory<DownloadManager> {
        self { MainActor.assumeIsolated { DownloadManager() } }.singleton
    }
}

@MainActor
@Observable
final class DownloadManager {

    static let backgroundRefreshTaskIdentifier = "org.jellyfin.swiftfin.downloads.autosync"

    // MARK: - Published Observable State

    var activeUserID: String?
    var recordsByID: [String: DownloadRecord] = [:]
    var autoRules: [AutoDownloadRule] = []
    var offlineProgressQueue: [OfflineProgressMutation] = []
    var environment: DownloadEnvironmentSnapshot = .defaultOnlineWifi
    var diskUsage: DownloadDiskUsage = .init(downloadedBytes: 0, availableDiskBytes: 0, totalDiskBytes: 0)
    var isSyncingRules: Bool = false
    var isSyncingProgress: Bool = false
    var eventLog: [DownloadEventLogEntry] = []

    var isOfflineMode: Bool {
        didSet {
            guard isOfflineMode != oldValue else { return }

            Defaults[.Downloads.offlineMode] = isOfflineMode
            if !isOfflineMode {
                Task { @MainActor in
                    await syncOfflineProgress()
                    scheduleNextDownloads()
                }
            }
        }
    }

    var isEffectivelyOffline: Bool {
        isOfflineMode || !environment.networkStatus.isConnected
    }

    // MARK: - Internal Dependencies

    let layout: DownloadFileLayout
    let transport: any DownloadSessionTransport
    let networkMonitor: DownloadNetworkMonitor?
    let logger = Logger.swiftfin()
    let persistsToCoreStore: Bool

    weak var currentUserSession: UserSession?
    var retryTimers: [String: Task<Void, Never>] = [:]
    var activeCompanionTasks: [String: Task<Void, Never>] = [:]

    // MARK: - Init

    init(
        layout: DownloadFileLayout = DownloadFileLayout(),
        transport: any DownloadSessionTransport = BackgroundDownloadSession(),
        startNetworkMonitor: Bool = true,
        persistsToCoreStore: Bool = true
    ) {
        self.layout = layout
        self.transport = transport
        self.persistsToCoreStore = persistsToCoreStore
        self.isOfflineMode = persistsToCoreStore ? Defaults[.Downloads.offlineMode] : false
        self.networkMonitor = startNetworkMonitor ? DownloadNetworkMonitor() : nil

        bindTransportCallbacks()

        if let networkMonitor {
            networkMonitor.start { [weak self] status, isExpensive, isConstrained, isLowPower in
                self?.handleEnvironmentUpdate(
                    networkStatus: status,
                    isExpensive: isExpensive,
                    isConstrained: isConstrained,
                    isLowPowerMode: isLowPower
                )
            }
        }
    }

    // MARK: - Computed Queries

    var mediaRecords: [DownloadRecord] {
        recordsByID.values
            .filter(\.isMedia)
            .sorted { $0.createdAt > $1.createdAt }
    }

    var completedMediaRecords: [DownloadRecord] {
        mediaRecords.filter(\.isCompletedMedia)
    }

    var activeOrQueuedRecords: [DownloadRecord] {
        mediaRecords
            .filter { $0.state.isPendingOrActive || $0.state.isFailed || $0.state == .missing }
            .sorted { lhs, rhs in
                if lhs.state.isActiveTransfer != rhs.state.isActiveTransfer {
                    return lhs.state.isActiveTransfer
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    var activeTransferCount: Int {
        recordsByID.values.count(where: { $0.isMedia && $0.state.isActiveTransfer })
    }

    var waitingRecords: [DownloadRecord] {
        mediaRecords.filter(\.state.isWaiting)
    }

    var primaryWaitReason: DownloadWaitReason? {
        for record in waitingRecords {
            if case let .waiting(reason) = record.state {
                return reason
            }
        }
        return nil
    }

    var hasAnyDownloads: Bool {
        !completedMediaRecords.isEmpty
    }

    var pendingOfflineProgressCount: Int {
        offlineProgressQueue.count
    }

    var policySettings: DownloadPolicySettings {
        DownloadPolicySettings(
            wifiOnly: Defaults[.Downloads.wifiOnly],
            respectLowDataMode: Defaults[.Downloads.respectLowDataMode],
            pauseOnLowPowerMode: Defaults[.Downloads.pauseOnLowPowerMode],
            maxConcurrentDownloads: max(1, min(Defaults[.Downloads.maxConcurrentDownloads], 4)),
            maxRetryAttempts: 3,
            maxStorageBytes: Defaults[.Downloads.storageBudgetPreset].bytes,
            minimumFreeSpaceBytes: Defaults[.Downloads.minimumFreeSpaceBytes]
        )
    }

    var retentionSettings: DownloadRetentionSettings {
        DownloadRetentionSettings(
            defaultRetentionDays: Defaults[.Downloads.defaultRetentionPreset].days,
            applyAgeExpiryToManualDownloads: Defaults[.Downloads.applyAgeExpiryToManualDownloads],
            watchedPurgePolicy: Defaults[.Downloads.watchedPurgePolicy],
            maxStorageBytes: Defaults[.Downloads.storageBudgetPreset].bytes,
            minimumFreeSpaceBytes: Defaults[.Downloads.minimumFreeSpaceBytes]
        )
    }

    var defaultDownloadOptions: DownloadOptions {
        DownloadOptions(
            quality: Defaults[.Downloads.defaultQuality],
            includeSubtitles: Defaults[.Downloads.includeSubtitles],
            includeTrickplay: Defaults[.Downloads.includeTrickplay],
            includeChapters: Defaults[.Downloads.includeChapters]
        )
    }

    var shouldPromptCellularGuardrail: Bool {
        DownloadPolicyGate.shouldPromptCellularGuardrail(
            environment: environment,
            settings: policySettings
        )
    }

    func record(for itemID: String) -> DownloadRecord? {
        recordsByID[itemID]
    }

    func isDownloaded(itemID: String) -> Bool {
        recordsByID[itemID]?.isCompletedMedia == true
    }

    func hasDownloadedDescendants(containerID: String) -> Bool {
        recordsByID.values.contains { record in
            record.isCompletedMedia &&
                (record.parentIDs.contains(containerID) ||
                    record.item.seriesID == containerID ||
                    record.item.seasonID == containerID)
        }
    }

    func downloadedItems(forParentID parentID: String) -> [BaseItemDto] {
        recordsByID.values
            .filter { record in
                record.isCompletedMedia &&
                    (record.parentIDs.contains(parentID) ||
                        record.item.seriesID == parentID ||
                        record.item.seasonID == parentID)
            }
            .map(\.item)
            .sorted { lhs, rhs in
                if lhs.type == .episode, rhs.type == .episode {
                    let s1 = lhs.parentIndexNumber ?? 0
                    let s2 = rhs.parentIndexNumber ?? 0
                    if s1 != s2 {
                        return s1 < s2
                    }
                    return (lhs.indexNumber ?? 0) < (rhs.indexNumber ?? 0)
                }
                return (lhs.sortName ?? lhs.name ?? "") < (rhs.sortName ?? rhs.name ?? "")
            }
    }

    func downloadedSeasons(forSeriesID seriesID: String) -> [BaseItemDto] {
        let episodes = downloadedItems(forParentID: seriesID).filter { $0.type == .episode }
        let seasonIDs = Set(episodes.compactMap(\.seasonID))

        var seasons: [BaseItemDto] = seasonIDs.compactMap { seasonID in
            if let container = recordsByID[seasonID]?.item {
                return container
            }
            guard let sample = episodes.first(where: { $0.seasonID == seasonID }) else { return nil }

            return BaseItemDto(
                id: seasonID,
                indexNumber: sample.parentIndexNumber,
                name: sample.seasonName,
                seriesID: seriesID,
                seriesName: sample.seriesName,
                type: .season
            )
        }

        seasons.sort { ($0.indexNumber ?? 0) < ($1.indexNumber ?? 0) }
        return seasons
    }

    /// Top-level browseable items for the Downloads Hub (Movies, Series, Collections, Standalone Episodes/Videos).
    func topLevelCompletedRecords() -> [DownloadRecord] {
        let completed = completedMediaRecords
        var seriesIDsSeen = Set<String>()
        var result: [DownloadRecord] = []

        for record in completed {
            if record.item.type == .episode, let seriesID = record.item.seriesID {
                if !seriesIDsSeen.contains(seriesID) {
                    seriesIDsSeen.insert(seriesID)
                    if let seriesRecord = recordsByID[seriesID] {
                        result.append(seriesRecord)
                    } else {
                        let syntheticSeries = BaseItemDto(
                            id: seriesID,
                            name: record.item.seriesName ?? record.item.name,
                            type: .series
                        )
                        result.append(
                            DownloadRecord(
                                id: seriesID,
                                userID: record.userID,
                                serverID: record.serverID,
                                item: syntheticSeries,
                                kind: .container,
                                state: .completed(completedAt: record.completedAt ?? record.createdAt),
                                relativeDirectoryPath: record.relativeDirectoryPath,
                                actualFileSize: totalBytes(forContainerID: seriesID),
                                createdAt: record.createdAt,
                                completedAt: record.completedAt
                            )
                        )
                    }
                }
            } else {
                result.append(record)
            }
        }

        return result
    }

    func totalBytes(forContainerID containerID: String) -> Int64 {
        recordsByID.values
            .filter { record in
                record.isCompletedMedia &&
                    (record.parentIDs.contains(containerID) ||
                        record.item.seriesID == containerID ||
                        record.item.seasonID == containerID)
            }
            .reduce(0) { $0 + $1.displaySizeBytes }
    }

    func completedEpisodeCount(forContainerID containerID: String) -> Int {
        recordsByID.values.count { record in
            record.isCompletedMedia &&
                (record.parentIDs.contains(containerID) ||
                    record.item.seriesID == containerID ||
                    record.item.seasonID == containerID)
        }
    }

    // MARK: - Environment & Persistence

    func updateEnvironmentSnapshot(_ snapshot: DownloadEnvironmentSnapshot) {
        environment = snapshot
        reevaluatePolicyForQueue()
    }

    private func handleEnvironmentUpdate(
        networkStatus: DownloadNetworkStatus,
        isExpensive: Bool,
        isConstrained: Bool,
        isLowPowerMode: Bool
    ) {
        let previousConnected = environment.networkStatus.isConnected
        let previousWifi = environment.networkStatus.isUnmeteredPreferred
        refreshDiskUsage()

        environment = DownloadEnvironmentSnapshot(
            networkStatus: networkStatus,
            isExpensive: isExpensive,
            isConstrained: isConstrained,
            isLowPowerMode: isLowPowerMode,
            availableDiskBytes: diskUsage.availableDiskBytes,
            currentDownloadsBytes: diskUsage.downloadedBytes
        )

        reevaluatePolicyForQueue()

        if !previousConnected, networkStatus.isConnected, !isOfflineMode {
            Task { @MainActor in
                await syncOfflineProgress()
            }
        }

        if !previousWifi, networkStatus.isUnmeteredPreferred, !isOfflineMode, Defaults[.Downloads.autoSyncOnWifi] {
            Task { @MainActor in
                await syncAllAutoDownloadRules()
            }
        }
    }

    func refreshDiskUsage() {
        let uid = activeUserID ?? "default"
        diskUsage = layout.diskUsage(userID: uid)
        environment.availableDiskBytes = diskUsage.availableDiskBytes
        environment.currentDownloadsBytes = diskUsage.downloadedBytes
    }

    func persistState() {
        guard persistsToCoreStore, let userID = activeUserID else { return }

        StoredValues[.Downloads.records(userID: userID)] = Array(recordsByID.values)
        StoredValues[.Downloads.autoRules(userID: userID)] = autoRules
        StoredValues[.Downloads.offlineProgressQueue(userID: userID)] = offlineProgressQueue
    }

    func loadState(for userID: String) {
        activeUserID = userID
        if persistsToCoreStore {
            let storedRecords = StoredValues[.Downloads.records(userID: userID)]
            recordsByID = Dictionary(uniqueKeysWithValues: storedRecords.map { ($0.id, $0) })
            autoRules = StoredValues[.Downloads.autoRules(userID: userID)]
            offlineProgressQueue = StoredValues[.Downloads.offlineProgressQueue(userID: userID)]
            isOfflineMode = Defaults[.Downloads.offlineMode]
        }
        refreshDiskUsage()
    }

    func logEvent(itemID: String, itemName: String, status: String, detail: String? = nil) {
        let entry = DownloadEventLogEntry(
            itemID: itemID,
            itemName: itemName,
            status: status,
            detail: detail
        )
        eventLog.insert(entry, at: 0)
        if eventLog.count > 200 {
            eventLog.removeLast(eventLog.count - 200)
        }

        if let detail {
            logger.info("[Downloads] item=\(itemID) (\(itemName)) status=\(status) detail=\(detail)")
        } else {
            logger.info("[Downloads] item=\(itemID) (\(itemName)) status=\(status)")
        }
    }

    // MARK: - Transport Binding

    private func bindTransportCallbacks() {
        transport.onProgress = { [weak self] itemID, bytesWritten, totalBytes in
            self?.handleTransferProgress(itemID: itemID, bytesWritten: bytesWritten, totalBytes: totalBytes)
        }

        transport.onFinished = { [weak self] itemID, stagedURL, response in
            self?.handleTransferFinished(itemID: itemID, stagedURL: stagedURL, response: response)
        }

        transport.onFailed = { [weak self] itemID, error, resumeData in
            self?.handleTransferFailed(itemID: itemID, error: error, resumeData: resumeData)
        }
    }
}

// MARK: - UserSessionService

extension DownloadManager: UserSessionService {

    func willStart(userSession: UserSession) async {
        currentUserSession = userSession
        loadState(for: userSession.user.id)

        // Reattach any active background URLSession tasks from before app restart.
        let pendingTasks = await transport.reattachPendingTasks()
        let pendingIDs = Set(pendingTasks.map(\.itemID))

        for (itemID, bytesWritten, totalBytes) in pendingTasks {
            guard var record = recordsByID[itemID] else { continue }

            if let next = DownloadStateMachine.transition(
                from: record.state,
                event: .updateProgress(bytesWritten: bytesWritten, totalBytes: totalBytes)
            ) {
                record.state = next
                recordsByID[itemID] = record
            }
        }

        // Any task previously marked `.downloading` or `.processing` that is no longer running gets re-queued.
        for (id, var record) in recordsByID where record.isMedia {
            if record.state.isActiveTransfer, !pendingIDs.contains(id) {
                record.state = .queued
                recordsByID[id] = record
            }
        }

        persistState()
    }

    func didStart(userSession: UserSession) {
        currentUserSession = userSession

        Task { @MainActor in
            await verifyAndRecoverStorage()
            runRetentionPurge()

            if !isEffectivelyOffline {
                await syncOfflineProgress()
                if Defaults[.Downloads.autoSyncOnWifi], environment.networkStatus.isUnmeteredPreferred {
                    await syncAllAutoDownloadRules()
                }
            }

            scheduleNextDownloads()
        }
    }

    func willStop(userSession: UserSession) {
        for task in retryTimers.values {
            task.cancel()
        }
        retryTimers.removeAll()

        for task in activeCompanionTasks.values {
            task.cancel()
        }
        activeCompanionTasks.removeAll()

        persistState()
        currentUserSession = nil
    }
}
