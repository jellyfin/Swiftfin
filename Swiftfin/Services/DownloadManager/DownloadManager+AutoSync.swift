//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import BackgroundTasks
import Defaults
import FactoryKit
import Foundation
import JellyfinAPI

struct AutoDownloadCandidateSection: Identifiable, Sendable {

    let id: String
    let title: String
    let kind: AutoDownloadSourceKind
    let items: [BaseItemDto]
}

extension DownloadManager {

    // MARK: - Rule CRUD

    func rule(forSourceID sourceID: String) -> AutoDownloadRule? {
        autoRules.first { $0.sourceID == sourceID }
    }

    func addOrUpdateRule(_ rule: AutoDownloadRule, syncImmediately: Bool = true) {
        var didPurgeQueue = false
        if let idx = autoRules.firstIndex(where: { $0.id == rule.id || $0.sourceID == rule.sourceID }) {
            let previousID = autoRules[idx].id
            autoRules[idx] = rule
            if !rule.isEnabled {
                didPurgeQueue = purgeQueue(forRuleID: previousID) || didPurgeQueue
                if previousID != rule.id {
                    didPurgeQueue = purgeQueue(forRuleID: rule.id) || didPurgeQueue
                }
            }
        } else {
            autoRules.append(rule)
        }

        logEvent(
            itemID: rule.sourceID,
            itemName: rule.sourceName,
            status: "RuleSaved",
            detail: "kind=\(rule.sourceKind.rawValue) retentionDays=\(rule.retentionDays ?? -1)"
        )
        persistState(records: didPurgeQueue, rules: true, progressQueue: false)
        scheduleBackgroundAutoSync()

        if syncImmediately, rule.isEnabled, !isEffectivelyOffline {
            let ruleID = rule.id
            Task { @MainActor in
                await syncRule(id: ruleID)
            }
        }
    }

    func removeRule(id: UUID, deleteDownloadedItems: Bool = false) {
        guard let idx = autoRules.firstIndex(where: { $0.id == id }) else { return }

        let removed = autoRules.remove(at: idx)
        var mutatedRecords = false

        if deleteDownloadedItems {
            let matchingIDs = recordsByID.values
                .filter { $0.isMedia && $0.origin.ruleID == id && !$0.isPinned }
                .map(\.id)
            for itemID in matchingIDs {
                deleteSingleMediaRecord(itemID: itemID, excludeFromAutoRules: false, asyncFileRemoval: true)
            }
            if !matchingIDs.isEmpty {
                mutatedRecords = true
                cleanupOrphanedContainers(asyncFileRemoval: true)
                refreshDiskUsage(scanFilesystem: true)
                scheduleNextDownloads()
            }
        } else {
            mutatedRecords = purgeQueue(forRuleID: id)
        }

        logEvent(itemID: removed.sourceID, itemName: removed.sourceName, status: "RuleRemoved")
        persistState(records: mutatedRecords, rules: true, progressQueue: false)
    }

    func toggleRule(id: UUID, enabled: Bool) {
        guard let idx = autoRules.firstIndex(where: { $0.id == id }) else { return }

        autoRules[idx].isEnabled = enabled
        let didPurgeQueue = !enabled ? purgeQueue(forRuleID: id) : false
        persistState(records: didPurgeQueue, rules: true, progressQueue: false)

        if enabled, !isEffectivelyOffline {
            Task { @MainActor in
                await syncRule(id: id)
            }
        }
    }

    func toggleAutoDownload(
        for container: BaseItemDto,
        kind: AutoDownloadSourceKind? = nil,
        scope: AutoDownloadScope = .allItems,
        retentionDays: Int? = nil
    ) {
        guard let sourceID = container.id, !sourceID.isEmpty else { return }

        if let existing = rule(forSourceID: sourceID) {
            removeRule(id: existing.id, deleteDownloadedItems: false)
            return
        }

        let resolvedKind = kind ?? AutoDownloadSourceKind.infer(from: container) ?? .folder
        let defaultRetention = retentionDays ?? Defaults[.Downloads.defaultRetentionPreset].days
        let newRule = AutoDownloadRule(
            sourceID: sourceID,
            sourceName: container.displayTitle,
            sourceKind: resolvedKind,
            scope: scope,
            quality: Defaults[.Downloads.defaultQuality],
            retentionDays: defaultRetention,
            isEnabled: true
        )
        addOrUpdateRule(newRule, syncImmediately: true)
    }

    // MARK: - Sync Execution

    func syncAllAutoDownloadRules() async {
        guard !isSyncingRules,
              !isEffectivelyOffline,
              let userSession = currentUserSession,
              userSession.userData.policy?.enableContentDownloading == true else { return }

        isSyncingRules = true
        defer { isSyncingRules = false }

        runRetentionPurge()

        let enabledRuleIDs = autoRules.filter(\.isEnabled).map(\.id)
        for ruleID in enabledRuleIDs {
            await syncRuleInternal(id: ruleID, userSession: userSession)
        }

        persistState()
        scheduleNextDownloads()
    }

    func syncRule(id: UUID) async {
        guard !isEffectivelyOffline,
              let userSession = currentUserSession,
              userSession.userData.policy?.enableContentDownloading == true else { return }

        isSyncingRules = true
        defer { isSyncingRules = false }

        await syncRuleInternal(id: id, userSession: userSession)
        persistState()
        scheduleNextDownloads()
    }

    private func syncRuleInternal(id: UUID, userSession: UserSession) async {
        guard let idx = autoRules.firstIndex(where: { $0.id == id }) else { return }

        let rule = autoRules[idx]
        guard rule.isEnabled else { return }

        do {
            let sourceContainer = BaseItemDto(id: rule.sourceID, name: rule.sourceName)
            let remoteItems = try await resolvePlayableChildren(of: sourceContainer, userSession: userSession)

            // Re-check in case the user unchecked or removed the rule while the remote query was in flight.
            guard let latestRule = autoRules.first(where: { $0.id == id }), latestRule.isEnabled else {
                return
            }

            let plan = AutoDownloadPlanner.plan(
                rule: latestRule,
                remoteItems: remoteItems,
                existingRecords: recordsByID
            )

            var options = defaultDownloadOptions
            options.quality = rule.quality
            options.mediaSourceID = nil

            var containerIDsToCache: Set<String> = [rule.sourceID]
            for item in plan.itemsToQueue {
                if let seriesID = item.seriesID, recordsByID[seriesID] == nil {
                    containerIDsToCache.insert(seriesID)
                }
                if let seasonID = item.seasonID, recordsByID[seasonID] == nil {
                    containerIDsToCache.insert(seasonID)
                }

                var parentIDs = inferredParentIDs(for: item)
                if !parentIDs.contains(rule.sourceID) {
                    parentIDs.append(rule.sourceID)
                }

                try? enqueueSingleMediaItem(
                    item,
                    parentIDs: parentIDs,
                    options: options,
                    origin: .autoRule(rule.id),
                    customRetentionDays: rule.retentionDays,
                    userSession: userSession
                )
            }

            cacheContainersInBackground(ids: Array(containerIDsToCache), userSession: userSession)

            if let updatedIdx = autoRules.firstIndex(where: { $0.id == id }) {
                autoRules[updatedIdx].lastSyncedAt = Date()
                autoRules[updatedIdx].lastSyncedItemCount = plan.matchedItemCount
            }

            logEvent(
                itemID: rule.sourceID,
                itemName: rule.sourceName,
                status: "RuleSynced",
                detail: "matched=\(plan.matchedItemCount) queued=\(plan.itemsToQueue.count)"
            )
        } catch {
            logEvent(
                itemID: rule.sourceID,
                itemName: rule.sourceName,
                status: "RuleSyncFailed",
                detail: error.localizedDescription
            )
        }
    }

    // MARK: - Discovering Subscribable Jellyfin Sources (Libraries, Folders, Collections, Playlists, Shows)

    func fetchAutoDownloadCandidates() async throws -> [AutoDownloadCandidateSection] {
        guard let userSession = currentUserSession else { return [] }

        let userID = userSession.user.id
        let client = userSession.client

        async let viewsResponse = client.send(
            Paths.getUserViews(parameters: .init(userID: userID))
        )

        var folderParams = Paths.GetItemsParameters()
        folderParams.userID = userID
        folderParams.isRecursive = true
        folderParams.includeItemTypes = [.folder]
        folderParams.sortBy = [.sortName]
        folderParams.limit = 100
        async let foldersResponse = client.send(Paths.getItems(parameters: folderParams))

        var collectionParams = Paths.GetItemsParameters()
        collectionParams.userID = userID
        collectionParams.isRecursive = true
        collectionParams.includeItemTypes = [.boxSet]
        collectionParams.sortBy = [.sortName]
        collectionParams.limit = 100
        async let collectionsResponse = client.send(Paths.getItems(parameters: collectionParams))

        var playlistParams = Paths.GetItemsParameters()
        playlistParams.userID = userID
        playlistParams.isRecursive = true
        playlistParams.includeItemTypes = [.playlist]
        playlistParams.sortBy = [.sortName]
        playlistParams.limit = 100
        async let playlistsResponse = client.send(Paths.getItems(parameters: playlistParams))

        var seriesParams = Paths.GetItemsParameters()
        seriesParams.userID = userID
        seriesParams.isRecursive = true
        seriesParams.includeItemTypes = [.series]
        seriesParams.sortBy = [.sortName]
        seriesParams.limit = 100
        async let seriesResponse = client.send(Paths.getItems(parameters: seriesParams))

        var sections: [AutoDownloadCandidateSection] = []

        if let libraries = await (try? viewsResponse)?.value.items, !libraries.isEmpty {
            sections.append(
                AutoDownloadCandidateSection(
                    id: "libraries",
                    title: L10n.libraries,
                    kind: .library,
                    items: libraries
                )
            )
        }

        if let folders = await (try? foldersResponse)?.value.items, !folders.isEmpty {
            sections.append(
                AutoDownloadCandidateSection(
                    id: "folders",
                    title: L10n.folders,
                    kind: .folder,
                    items: folders
                )
            )
        }

        if let playlists = await (try? playlistsResponse)?.value.items, !playlists.isEmpty {
            sections.append(
                AutoDownloadCandidateSection(
                    id: "playlists",
                    title: L10n.playlists,
                    kind: .playlist,
                    items: playlists
                )
            )
        }

        if let collections = await (try? collectionsResponse)?.value.items, !collections.isEmpty {
            sections.append(
                AutoDownloadCandidateSection(
                    id: "collections",
                    title: L10n.collections,
                    kind: .collection,
                    items: collections
                )
            )
        }

        if let series = await (try? seriesResponse)?.value.items, !series.isEmpty {
            sections.append(
                AutoDownloadCandidateSection(
                    id: "series",
                    title: L10n.tvShowsCapitalized,
                    kind: .series,
                    items: series
                )
            )
        }

        return sections
    }

    // MARK: - Background App Refresh (BGAppRefreshTask)

    nonisolated static func registerBackgroundRefreshTask() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backgroundRefreshTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }

            Task { @MainActor in
                let manager = Container.shared.downloadManager()
                manager.scheduleBackgroundAutoSync()

                let workTask = Task { @MainActor in
                    manager.runRetentionPurge()
                    if !manager.isEffectivelyOffline {
                        await manager.syncOfflineProgress()
                        if Defaults[.Downloads.autoSyncOnWifi], manager.environment.networkStatus.isUnmeteredPreferred {
                            await manager.syncAllAutoDownloadRules()
                        }
                    }
                    refreshTask.setTaskCompleted(success: true)
                }

                refreshTask.expirationHandler = {
                    workTask.cancel()
                    refreshTask.setTaskCompleted(success: false)
                }
            }
        }
    }

    func scheduleBackgroundAutoSync() {
        guard !autoRules.filter(\.isEnabled).isEmpty else { return }

        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundRefreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60) // 1 hour
        try? BGTaskScheduler.shared.submit(request)
    }
}
