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

/// Isolated per-item live progress box so byte-level transfer ticks only invalidate
/// the active row's progress indicator rather than the entire `recordsByID` dictionary.
@MainActor
@Observable
final class DownloadTransferProgress {

    var progress: Double
    var bytesWritten: Int64
    var totalBytes: Int64

    init(progress: Double = 0, bytesWritten: Int64 = 0, totalBytes: Int64 = 0) {
        self.progress = progress
        self.bytesWritten = bytesWritten
        self.totalBytes = totalBytes
    }

    func update(progress: Double, bytesWritten: Int64, totalBytes: Int64) {
        self.progress = progress
        self.bytesWritten = bytesWritten
        self.totalBytes = totalBytes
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
    @ObservationIgnored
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

    @ObservationIgnored
    weak var currentUserSession: UserSession?
    @ObservationIgnored
    var retryTimers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored
    var activeCompanionTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored
    var pendingPauseTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored
    var progressModels: [String: DownloadTransferProgress] = [:]
    @ObservationIgnored
    private var dirtyRecords = false
    @ObservationIgnored
    private var dirtyRules = false
    @ObservationIgnored
    private var dirtyProgressQueue = false
    @ObservationIgnored
    private var persistDebounceTask: Task<Void, Never>?
    @ObservationIgnored
    private var persistWriteTask: Task<Void, Never>?
    @ObservationIgnored
    private var diskScanTask: Task<Void, Never>?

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
        recordsByID.values
            .filter(\.isCompletedMedia)
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }

    var activeOrQueuedRecords: [DownloadRecord] {
        recordsByID.values
            .filter { $0.isMedia && ($0.state.isPendingOrActive || $0.state.isFailed || $0.state == .missing) }
            .sorted { lhs, rhs in
                if lhs.state.isActiveTransfer != rhs.state.isActiveTransfer {
                    return lhs.state.isActiveTransfer
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    var hasQueuedOrActiveTransfers: Bool {
        recordsByID.values.contains { $0.isMedia && ($0.state.isPendingOrActive || $0.state.isFailed || $0.state == .missing) }
    }

    var activeTransferCount: Int {
        recordsByID.values.count(where: { $0.isMedia && $0.state.isActiveTransfer })
    }

    var waitingRecords: [DownloadRecord] {
        recordsByID.values.filter { $0.isMedia && $0.state.isWaiting }
    }

    var primaryWaitReason: DownloadWaitReason? {
        for record in recordsByID.values where record.isMedia {
            if case let .waiting(reason) = record.state {
                return reason
            }
        }
        return nil
    }

    var hasAnyDownloads: Bool {
        recordsByID.values.contains(where: \.isCompletedMedia)
    }

    // MARK: - Isolated Live Progress

    func progressModel(for itemID: String) -> DownloadTransferProgress {
        if let existing = progressModels[itemID] {
            return existing
        }
        let initial: (Double, Int64, Int64) = switch recordsByID[itemID]?.state {
        case let .downloading(progress, written, total):
            (progress, written, total)
        case let .paused(progress, written, total):
            (progress, written, total)
        default:
            (0, 0, recordsByID[itemID]?.expectedFileSize ?? 0)
        }
        let model = DownloadTransferProgress(
            progress: initial.0,
            bytesWritten: initial.1,
            totalBytes: initial.2
        )
        progressModels[itemID] = model
        return model
    }

    func syncProgressIntoRecord(itemID: String) {
        guard let model = progressModels[itemID],
              var record = recordsByID[itemID],
              case .downloading = record.state
        else { return }

        record.state = .downloading(
            progress: model.progress,
            bytesWritten: model.bytesWritten,
            totalBytes: model.totalBytes
        )
        recordsByID[itemID] = record
    }

    func clearProgressModel(for itemID: String) {
        progressModels.removeValue(forKey: itemID)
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

    func refreshDiskUsage(scanFilesystem: Bool = false) {
        let uid = activeUserID ?? "default"
        let capacity = layout.volumeCapacity()
        let trackedBytes = recordsByID.values.reduce(into: Int64(0)) { total, record in
            if record.isCompletedMedia {
                total += record.actualFileSize
            }
        }
        let fastUsage = DownloadDiskUsage(
            downloadedBytes: trackedBytes,
            availableDiskBytes: capacity.available,
            totalDiskBytes: capacity.total
        )
        applyDiskUsageIfChanged(fastUsage)

        guard scanFilesystem else { return }

        diskScanTask?.cancel()
        let layout = self.layout
        diskScanTask = Task.detached(priority: .utility) { [weak self] in
            let scanned = layout.diskUsage(userID: uid)
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard let self, (self.activeUserID ?? "default") == uid else { return }

                self.applyDiskUsageIfChanged(scanned)
            }
        }
    }

    private func applyDiskUsageIfChanged(_ updated: DownloadDiskUsage) {
        if diskUsage != updated {
            diskUsage = updated
        }
        if environment.availableDiskBytes != updated.availableDiskBytes {
            environment.availableDiskBytes = updated.availableDiskBytes
        }
        if environment.currentDownloadsBytes != updated.downloadedBytes {
            environment.currentDownloadsBytes = updated.downloadedBytes
        }
    }

    func persistState(
        records: Bool = true,
        rules: Bool = true,
        progressQueue: Bool = true,
        immediate: Bool = false
    ) {
        guard persistsToCoreStore, let userID = activeUserID else { return }

        if records {
            dirtyRecords = true
        }
        if rules {
            dirtyRules = true
        }
        if progressQueue {
            dirtyProgressQueue = true
        }

        guard dirtyRecords || dirtyRules || dirtyProgressQueue else { return }

        if immediate {
            persistDebounceTask?.cancel()
            persistDebounceTask = nil
            let writeRecords = dirtyRecords ? Array(recordsByID.values) : nil
            let writeRules = dirtyRules ? autoRules : nil
            let writeQueue = dirtyProgressQueue ? offlineProgressQueue : nil
            dirtyRecords = false
            dirtyRules = false
            dirtyProgressQueue = false

            if let writeRecords {
                StoredValues[.Downloads.records(userID: userID)] = writeRecords
            }
            if let writeRules {
                StoredValues[.Downloads.autoRules(userID: userID)] = writeRules
            }
            if let writeQueue {
                StoredValues[.Downloads.offlineProgressQueue(userID: userID)] = writeQueue
            }
            return
        }

        persistDebounceTask?.cancel()
        persistDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }

            self?.flushPendingPersistenceAsync()
        }
    }

    private func flushPendingPersistenceAsync() {
        guard persistsToCoreStore, let userID = activeUserID else { return }

        let writeRecords = dirtyRecords ? Array(recordsByID.values) : nil
        let writeRules = dirtyRules ? autoRules : nil
        let writeQueue = dirtyProgressQueue ? offlineProgressQueue : nil
        dirtyRecords = false
        dirtyRules = false
        dirtyProgressQueue = false

        guard writeRecords != nil || writeRules != nil || writeQueue != nil else { return }

        let previousWrite = persistWriteTask
        persistWriteTask = Task.detached(priority: .utility) {
            await previousWrite?.value
            if let writeRecords {
                StoredValues[.Downloads.records(userID: userID)] = writeRecords
            }
            if let writeRules {
                StoredValues[.Downloads.autoRules(userID: userID)] = writeRules
            }
            if let writeQueue {
                StoredValues[.Downloads.offlineProgressQueue(userID: userID)] = writeQueue
            }
        }
    }

    func loadState(for userID: String) {
        persistDebounceTask?.cancel()
        persistDebounceTask = nil
        diskScanTask?.cancel()
        diskScanTask = nil
        progressModels.removeAll()
        dirtyRecords = false
        dirtyRules = false
        dirtyProgressQueue = false

        activeUserID = userID
        if persistsToCoreStore {
            let storedRecords = StoredValues[.Downloads.records(userID: userID)]
            recordsByID = Dictionary(uniqueKeysWithValues: storedRecords.map { ($0.id, $0) })
            autoRules = StoredValues[.Downloads.autoRules(userID: userID)]
            offlineProgressQueue = StoredValues[.Downloads.offlineProgressQueue(userID: userID)]
            isOfflineMode = Defaults[.Downloads.offlineMode]
            let duplicateIDs = DownloadDeduplicator.duplicateRecordIDs(in: recordsByID)
            if !duplicateIDs.isEmpty {
                for id in duplicateIDs {
                    deleteSingleMediaRecord(itemID: id, excludeFromAutoRules: false, asyncFileRemoval: true)
                }
                cleanupOrphanedContainers(asyncFileRemoval: true)
                persistState(records: true, rules: false, progressQueue: false)
            }
        }
        refreshDiskUsage(scanFilesystem: true)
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
            guard var record = recordsByID[itemID] else {
                transport.cancelDownload(itemID: itemID)
                continue
            }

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

        for task in pendingPauseTasks.values {
            task.cancel()
        }
        pendingPauseTasks.removeAll()

        diskScanTask?.cancel()
        diskScanTask = nil

        for itemID in progressModels.keys {
            syncProgressIntoRecord(itemID: itemID)
        }
        progressModels.removeAll()

        persistState(immediate: true)
        currentUserSession = nil
    }
}
