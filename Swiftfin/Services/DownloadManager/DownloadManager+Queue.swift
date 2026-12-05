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

    // MARK: - Public Download Initializers / Entrypoints

    /// Direct (original file, non-transcoded) download entrypoint.
    func downloadDirect(
        item: BaseItemDto,
        mediaSourceID: String? = nil,
        allowCellularOverride: Bool = false,
        origin: DownloadOrigin = .manual
    ) async throws {
        var options = defaultDownloadOptions
        options.quality = .original
        options.mediaSourceID = mediaSourceID
        options.allowCellularOverride = allowCellularOverride
        try await download(item: item, options: options, origin: origin)
    }

    /// Transcoded download entrypoint with explicit `DownloadOptions`.
    func downloadTranscoded(
        item: BaseItemDto,
        options: DownloadOptions,
        origin: DownloadOrigin = .manual
    ) async throws {
        try await download(item: item, options: options, origin: origin)
    }

    /// Queues a single playable item or recursively expands container items (Series, Season, BoxSet, Playlist, Folder, Library).
    func download(
        item: BaseItemDto,
        options: DownloadOptions? = nil,
        origin: DownloadOrigin = .manual,
        customRetentionDays: Int? = nil
    ) async throws {
        guard let userSession = currentUserSession, userSession.userData.policy?.enableContentDownloading == true else {
            throw DownloadError.permissionDenied
        }

        let resolvedOptions = options ?? defaultDownloadOptions

        if Self.isContainerItem(item) {
            try await enqueueContainer(
                item,
                options: resolvedOptions,
                origin: origin,
                customRetentionDays: customRetentionDays,
                userSession: userSession
            )
            return
        }

        let fullItem = await fetchFullItemIfPossible(item, userSession: userSession)
        guard fullItem.canDownload != false else {
            throw DownloadError.permissionDenied
        }

        await cacheParentContainers(for: fullItem, userSession: userSession)
        try enqueueSingleMediaItem(
            fullItem,
            parentIDs: inferredParentIDs(for: fullItem),
            options: resolvedOptions,
            origin: origin,
            customRetentionDays: customRetentionDays,
            userSession: userSession
        )

        persistState()
        scheduleNextDownloads()
    }

    // MARK: - Container Expansion (Jellyfin Web DOWNLOAD_ALL_TYPES + Folders/Playlists)

    static func isContainerItem(_ item: BaseItemDto) -> Bool {
        switch item.type {
        case .series, .season, .boxSet, .playlist, .folder, .collectionFolder, .userView, .aggregateFolder:
            true
        default:
            false
        }
    }

    func resolvePlayableChildren(
        of container: BaseItemDto,
        userSession: UserSession
    ) async throws -> [BaseItemDto] {
        guard let containerID = container.id else { return [] }

        let fields: [ItemFields] = [
            .canDownload,
            .chapters,
            .dateCreated,
            .genres,
            .mediaSources,
            .overview,
            .path,
            .people,
            .tags,
            .trickplay,
        ]

        var params = Paths.GetItemsParameters()
        params.userID = userSession.user.id
        params.parentID = containerID
        params.isRecursive = true
        params.includeItemTypes = [.movie, .episode, .video, .musicVideo]
        params.fields = fields
        params.enableUserData = true

        let response = try await userSession.client.send(Paths.getItems(parameters: params))
        return response.value.items ?? []
    }

    private func enqueueContainer(
        _ container: BaseItemDto,
        options: DownloadOptions,
        origin: DownloadOrigin,
        customRetentionDays: Int?,
        userSession: UserSession
    ) async throws {
        let fullContainer = await fetchFullItemIfPossible(container, userSession: userSession)
        cacheContainerRecord(fullContainer, parentIDs: inferredParentIDs(for: fullContainer), userSession: userSession)

        // When downloading a Season, also capture its parent Series metadata & images.
        if fullContainer.type == .season, let seriesID = fullContainer.seriesID {
            await fetchAndCacheContainer(id: seriesID, userSession: userSession)
        }

        let children = try await resolvePlayableChildren(of: fullContainer, userSession: userSession)
        var batchOptions = options
        // Per #1785: for items with children, always use the default/first media source per child.
        batchOptions.mediaSourceID = nil

        var cachedSeasonIDs = Set<String>()
        for child in children where child.canDownload != false {
            if let seasonID = child.seasonID, !cachedSeasonIDs.contains(seasonID) {
                cachedSeasonIDs.insert(seasonID)
                await fetchAndCacheContainer(id: seasonID, userSession: userSession)
            }
            if let seriesID = child.seriesID, recordsByID[seriesID] == nil {
                await fetchAndCacheContainer(id: seriesID, userSession: userSession)
            }

            var parents = inferredParentIDs(for: child)
            if let containerID = fullContainer.id, !parents.contains(containerID) {
                parents.append(containerID)
            }

            try? enqueueSingleMediaItem(
                child,
                parentIDs: parents,
                options: batchOptions,
                origin: origin,
                customRetentionDays: customRetentionDays,
                userSession: userSession
            )
        }

        persistState()
        scheduleNextDownloads()
    }

    func enqueueSingleMediaItem(
        _ item: BaseItemDto,
        parentIDs: [String],
        options: DownloadOptions,
        origin: DownloadOrigin,
        customRetentionDays: Int? = nil,
        userSession: UserSession
    ) throws {
        guard let itemID = item.id, !itemID.isEmpty else {
            throw DownloadError.missingMediaSource
        }

        let userID = userSession.user.id
        let serverID = userSession.server.id

        // If user explicitly re-downloads an item that was previously excluded by an auto-rule, un-exclude it.
        if origin == .manual {
            for idx in autoRules.indices {
                autoRules[idx].excludedItemIDs.remove(itemID)
            }
        }

        if var existing = recordsByID[itemID], existing.isMedia {
            // Merge any newly linked parent IDs.
            let mergedParents = Array(Set(existing.parentIDs + parentIDs))
            existing.parentIDs = mergedParents
            existing.item = item

            // If already completed with the same quality, keep it; if failed/missing, re-queue.
            if existing.state.isCompleted,
               existing.options.quality == options.quality,
               existing.options.mediaSourceID == options.mediaSourceID {
                recordsByID[itemID] = existing
                return
            }

            if existing.state.isFailed || existing.state == .missing {
                existing.options = options
                existing.state = .queued
                recordsByID[itemID] = existing
                logEvent(itemID: itemID, itemName: item.displayTitle, status: "Re-queued")
                return
            }

            if existing.state.isPendingOrActive {
                if options.allowCellularOverride {
                    existing.options.allowCellularOverride = true
                }
                recordsByID[itemID] = existing
                return
            }
        }

        let directoryPath = layout.relativeDirectoryPath(for: item, userID: userID)
        let preferredSource = selectedMediaSource(for: item, options: options)
        let estimatedSize = options.quality.estimatedBytes(
            forRunTimeTicks: preferredSource?.runTimeTicks ?? item.runTimeTicks,
            originalSize: preferredSource?.size.map(Int64.init)
        )

        let record = DownloadRecord(
            id: itemID,
            userID: userID,
            serverID: serverID,
            item: item,
            kind: .media,
            parentIDs: parentIDs,
            options: options,
            state: .queued,
            origin: origin,
            isPinned: false,
            relativeDirectoryPath: directoryPath,
            expectedFileSize: estimatedSize,
            customRetentionDays: customRetentionDays
        )

        recordsByID[itemID] = record
        logEvent(
            itemID: itemID,
            itemName: item.displayTitle,
            status: "Added",
            detail: "quality=\(options.quality.rawValue)"
        )
    }

    // MARK: - Queue Scheduling

    func scheduleNextDownloads() {
        refreshDiskUsage()
        let settings = policySettings
        let currentEnv = environment

        // First, update waiting/queued tasks against current policy.
        let orderedCandidates = recordsByID.values
            .filter { $0.isMedia && ($0.state == .queued || $0.state.isWaiting) }
            .sorted { $0.createdAt < $1.createdAt }

        var availableSlots = max(0, settings.maxConcurrentDownloads - activeTransferCount)

        for record in orderedCandidates {
            let decision = DownloadPolicyGate.evaluate(
                environment: currentEnv,
                settings: settings,
                allowCellularOverride: record.options.allowCellularOverride,
                expectedFileSize: record.expectedFileSize
            )

            switch decision {
            case let .wait(reason):
                if record.state != .waiting(reason) {
                    var updated = record
                    if let next = DownloadStateMachine.transition(from: updated.state, event: .wait(reason)) {
                        updated.state = next
                        recordsByID[record.id] = updated
                        logEvent(
                            itemID: record.id,
                            itemName: record.item.displayTitle,
                            status: "Waiting",
                            detail: reason.rawValue
                        )
                    }
                }

            case .allow:
                guard availableSlots > 0 else {
                    // Move back from `.waiting` to `.queued` while awaiting a concurrency slot.
                    if record.state.isWaiting {
                        var updated = record
                        updated.state = .queued
                        recordsByID[record.id] = updated
                    }
                    continue
                }

                availableSlots -= 1
                startTransfer(for: record.id)
            }
        }

        persistState()
    }

    func reevaluatePolicyForQueue() {
        let settings = policySettings
        let currentEnv = environment

        // Pause active downloads if network/power policy now blocks them.
        for record in recordsByID.values where record.isMedia {
            if case .downloading = record.state {
                let decision = DownloadPolicyGate.evaluate(
                    environment: currentEnv,
                    settings: settings,
                    allowCellularOverride: record.options.allowCellularOverride,
                    expectedFileSize: nil
                )
                if case let .wait(reason) = decision {
                    let id = record.id
                    Task { @MainActor in
                        await suspendForPolicy(itemID: id, reason: reason)
                    }
                }
            }
        }

        scheduleNextDownloads()
    }

    private func suspendForPolicy(itemID: String, reason: DownloadWaitReason) async {
        guard var record = recordsByID[itemID] else { return }

        if let resumeData = await transport.pauseDownload(itemID: itemID) {
            saveResumeData(resumeData, for: &record)
        }
        if let next = DownloadStateMachine.transition(from: record.state, event: .wait(reason)) {
            record.state = next
            recordsByID[itemID] = record
            logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Waiting", detail: reason.rawValue)
            persistState()
        }
    }

    private func startTransfer(for itemID: String) {
        guard var record = recordsByID[itemID], let userSession = currentUserSession, let nextState = DownloadStateMachine.transition(
            from: record.state,
            event: .start
        ) else { return }

        record.state = nextState
        recordsByID[itemID] = record
        logEvent(itemID: itemID, itemName: record.item.displayTitle, status: "Started")

        Task { @MainActor in
            do {
                let transfer = try await resolveTransfer(for: record, userSession: userSession)
                guard var currentRecord = recordsByID[itemID], currentRecord.state.isActiveTransfer else {
                    // Cancelled or paused while resolving playback info.
                    if transfer.isTranscoded, let sessionID = transfer.playSessionID {
                        await reportTranscodeSessionStopped(itemID: itemID, playSessionID: sessionID, userSession: userSession)
                    }
                    return
                }

                _ = try layout.ensureDirectory(relativePath: currentRecord.relativeDirectoryPath)
                let relativeMediaPath = layout.relativeMediaFilePath(
                    for: currentRecord.item,
                    directoryRelativePath: currentRecord.relativeDirectoryPath,
                    fileExtension: transfer.fileExtension
                )
                let stagingURL = layout.absoluteURL(forRelativePath: relativeMediaPath)

                currentRecord.relativeMediaFilePath = relativeMediaPath
                currentRecord.playSessionID = transfer.playSessionID
                if let expectedSize = transfer.expectedSize {
                    currentRecord.expectedFileSize = expectedSize
                }

                let resumeData = loadAndClearResumeData(for: &currentRecord)
                recordsByID[itemID] = currentRecord
                persistState()

                let allowCellular = !policySettings.wifiOnly || currentRecord.options.allowCellularOverride
                transport.startDownload(
                    itemID: itemID,
                    url: transfer.url,
                    allowCellular: allowCellular,
                    resumeData: resumeData,
                    stagingURL: stagingURL
                )
            } catch {
                let downloadError = (error as? DownloadError) ?? .transferFailed(error.localizedDescription)
                handleFailure(itemID: itemID, error: downloadError, resumeData: nil)
            }
        }
    }

    private func resolveTransfer(
        for record: DownloadRecord,
        userSession: UserSession
    ) async throws -> ResolvedDownloadTransfer {
        let client = userSession.client
        let preferredSource = selectedMediaSource(for: record.item, options: record.options)

        if !record.options.quality.isTranscoded {
            guard let direct = DownloadURLBuilder.directDownloadURL(
                itemID: record.id,
                mediaSource: preferredSource,
                mediaType: record.item.mediaType,
                client: client
            ) else {
                throw DownloadError.invalidDownloadURL
            }

            return direct
        }

        // Request progressive non-HLS transcoded stream from Jellyfin.
        var playbackInfo = PlaybackInfoDto()
        playbackInfo.deviceProfile = DownloadProfileBuilder.buildDeviceProfile(for: record.options)
        playbackInfo.maxStreamingBitrate = record.options.quality.maxBitrate
        playbackInfo.userID = userSession.user.id
        playbackInfo.mediaSourceID = preferredSource?.id ?? record.options.mediaSourceID
        playbackInfo.audioStreamIndex = record.options.audioStreamIndex
        playbackInfo.subtitleStreamIndex = record.options.subtitleStreamIndex
        playbackInfo.enableDirectPlay = false
        playbackInfo.enableDirectStream = false
        playbackInfo.enableTranscoding = true

        let response = try await client.send(Paths.getPostedPlaybackInfo(itemID: record.id, playbackInfo))
        guard let transfer = DownloadURLBuilder.transcodedTransfer(
            from: response.value,
            item: record.item,
            options: record.options,
            client: client
        ) else {
            throw DownloadError.missingMediaSource
        }

        return transfer
    }

    // MARK: - Transfer Callbacks

    func handleTransferProgress(itemID: String, bytesWritten: Int64, totalBytes: Int64) {
        guard var record = recordsByID[itemID] else { return }

        let resolvedTotal = totalBytes > 0 ? totalBytes : (record.expectedFileSize ?? 0)
        guard let next = DownloadStateMachine.transition(
            from: record.state,
            event: .updateProgress(bytesWritten: bytesWritten, totalBytes: resolvedTotal)
        ) else { return }

        record.state = next
        recordsByID[itemID] = record
    }

    func handleTransferFinished(itemID: String, stagedURL: URL, response: URLResponse?) {
        guard var record = recordsByID[itemID] else { return }

        if let httpResponse = response as? HTTPURLResponse {
            if httpResponse.statusCode == 404 {
                try? FileManager.default.removeItem(at: stagedURL)
                handleFailure(itemID: itemID, error: .serverItemDeleted, resumeData: nil)
                return
            }
            if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                try? FileManager.default.removeItem(at: stagedURL)
                handleFailure(itemID: itemID, error: .permissionDenied, resumeData: nil)
                return
            }
            if !(200 ... 299).contains(httpResponse.statusCode) {
                try? FileManager.default.removeItem(at: stagedURL)
                handleFailure(
                    itemID: itemID,
                    error: .transferFailed("HTTP \(httpResponse.statusCode)"),
                    resumeData: nil
                )
                return
            }
        }

        // Verify downloaded file is non-empty.
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: stagedURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            try? FileManager.default.removeItem(at: stagedURL)
            handleFailure(itemID: itemID, error: .corruptMediaFile, resumeData: nil)
            return
        }

        if let processingState = DownloadStateMachine.transition(from: record.state, event: .beginProcessing) {
            record.state = processingState
        }
        record.actualFileSize = fileSize
        recordsByID[itemID] = record

        let playSessionID = record.playSessionID
        let userSession = currentUserSession

        activeCompanionTasks[itemID]?.cancel()
        activeCompanionTasks[itemID] = Task { @MainActor in
            defer { activeCompanionTasks.removeValue(forKey: itemID) }

            if let userSession {
                await downloadCompanionAssets(for: itemID, userSession: userSession)
                if let playSessionID {
                    await reportTranscodeSessionStopped(
                        itemID: itemID,
                        playSessionID: playSessionID,
                        userSession: userSession
                    )
                }
            }

            guard var completedRecord = recordsByID[itemID] else { return }

            let completedAt = Date()
            if let next = DownloadStateMachine.transition(from: completedRecord.state, event: .complete(at: completedAt)) {
                completedRecord.state = next
            } else {
                completedRecord.state = .completed(completedAt: completedAt)
            }
            completedRecord.completedAt = completedAt
            completedRecord.actualFileSize = layout.directorySize(relativePath: completedRecord.relativeDirectoryPath)
            completedRecord.playSessionID = nil
            recordsByID[itemID] = completedRecord

            logEvent(
                itemID: itemID,
                itemName: completedRecord.item.displayTitle,
                status: "Completed",
                detail: ByteCountFormatter.string(fromByteCount: completedRecord.actualFileSize, countStyle: .file)
            )
            refreshDiskUsage()
            persistState()
            scheduleNextDownloads()
        }
    }

    func handleTransferFailed(itemID: String, error: Error, resumeData: Data?) {
        let nsError = error as NSError
        let downloadError: DownloadError = if nsError.domain == NSURLErrorDomain,
                                              nsError.code == NSURLErrorNotConnectedToInternet ||
                                              nsError.code == NSURLErrorNetworkConnectionLost ||
                                              nsError.code == NSURLErrorTimedOut {
            .networkUnavailable
        } else if let existing = error as? DownloadError {
            existing
        } else {
            .transferFailed(error.localizedDescription)
        }

        handleFailure(itemID: itemID, error: downloadError, resumeData: resumeData)
    }

    private func handleFailure(itemID: String, error: DownloadError, resumeData: Data?) {
        guard var record = recordsByID[itemID] else { return }

        if let resumeData {
            saveResumeData(resumeData, for: &record)
        }

        if let playSessionID = record.playSessionID, let userSession = currentUserSession {
            Task {
                await reportTranscodeSessionStopped(itemID: itemID, playSessionID: playSessionID, userSession: userSession)
            }
            record.playSessionID = nil
        }

        let currentRetries: Int = if case let .failed(_, retryCount, _) = record.state {
            retryCount
        } else {
            0
        }

        let maxRetries = policySettings.maxRetryAttempts
        let willAutoRetry = DownloadRetryPolicy.shouldRetry(
            error: error,
            currentRetryCount: currentRetries,
            maxRetries: maxRetries
        )
        let delay = willAutoRetry ? DownloadRetryPolicy.nextRetryDelay(forAttempt: currentRetries + 1) : nil
        let nextRetryAt = delay.map { Date().addingTimeInterval($0) }

        if let nextState = DownloadStateMachine.transition(from: record.state, event: .fail(error, nextRetryAt: nextRetryAt)) {
            record.state = nextState
        } else {
            record.state = .failed(error, retryCount: currentRetries + 1, nextRetryAt: nextRetryAt)
        }

        recordsByID[itemID] = record
        logEvent(
            itemID: itemID,
            itemName: record.item.displayTitle,
            status: "Failed",
            detail: error.displayTitle
        )
        persistState()

        if let delay {
            retryTimers[itemID]?.cancel()
            retryTimers[itemID] = Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }

                retryTimers.removeValue(forKey: itemID)
                retry(itemID: itemID)
            }
        }

        scheduleNextDownloads()
    }

    // MARK: - Companion Assets (Images, Sidecar Subtitles, Parent Metadata)

    private func downloadCompanionAssets(for itemID: String, userSession: UserSession) async {
        guard let record = recordsByID[itemID] else { return }

        let downloadedImages = await fetchImages(
            for: record.item,
            directoryRelativePath: record.relativeDirectoryPath,
            client: userSession.client
        )

        var downloadedSubtitles: [DownloadedSubtitle] = []
        if record.options.includeSubtitles {
            downloadedSubtitles = await fetchExternalSubtitles(
                for: record.item,
                preferredSourceID: record.options.mediaSourceID,
                directoryRelativePath: record.relativeDirectoryPath,
                client: userSession.client
            )
        }

        guard var updated = recordsByID[itemID] else { return }

        updated.downloadedImages.merge(downloadedImages) { _, new in new }
        updated.downloadedSubtitles = downloadedSubtitles
        recordsByID[itemID] = updated
    }

    private func fetchImages(
        for item: BaseItemDto,
        directoryRelativePath: String,
        client: JellyfinClient
    ) async -> [String: String] {
        guard let itemID = item.id else { return [:] }

        var saved: [String: String] = [:]

        let targets: [(ImageType, String?, Int, String)] = [
            (.primary, item.imageTags?["Primary"], 600, "jpg"),
            (.backdrop, item.backdropImageTags?.first, 1280, "jpg"),
            (.logo, item.imageTags?["Logo"], 600, "png"),
            (.thumb, item.imageTags?["Thumb"], 800, "jpg"),
        ]

        for (type, tag, maxWidth, ext) in targets {
            guard let tag, !tag.isEmpty else { continue }

            let params = Paths.GetItemImageParameters(
                maxWidth: maxWidth,
                quality: 90,
                tag: tag,
                format: type == .logo ? .png : nil
            )
            let request = Paths.getItemImage(itemID: itemID, imageType: type.rawValue, parameters: params)
            guard let url = client.url(with: request) else { continue }

            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode), !data.isEmpty else {
                    continue
                }

                let relativePath = layout.relativeImageFilePath(
                    directoryRelativePath: directoryRelativePath,
                    imageKey: type.rawValue,
                    fileExtension: ext
                )
                let destination = layout.absoluteURL(forRelativePath: relativePath)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: destination, options: .atomic)
                saved[type.rawValue] = relativePath
            } catch {
                logger.warning("[Downloads] Failed downloading \(type.rawValue) image for \(itemID): \(error.localizedDescription)")
            }
        }

        return saved
    }

    private func fetchExternalSubtitles(
        for item: BaseItemDto,
        preferredSourceID: String?,
        directoryRelativePath: String,
        client: JellyfinClient
    ) async -> [DownloadedSubtitle] {
        guard let source = selectedMediaSource(for: item, options: DownloadOptions(mediaSourceID: preferredSourceID)),
              let streams = source.mediaStreams
        else { return [] }

        let externalSubtitles = streams.filter { stream in
            stream.type == .subtitle &&
                stream.isTextSubtitleStream == true &&
                (stream.isExternal == true || stream.deliveryMethod == .external) &&
                stream.index != nil
        }

        var results: [DownloadedSubtitle] = []
        for stream in externalSubtitles {
            guard let index = stream.index else { continue }

            let subtitleURL: URL? = if let url = stream.url(with: client) {
                url
            } else if let itemID = item.id, let sourceID = source.id {
                client.url(
                    with: Paths.getSubtitle(
                        routeItemID: itemID,
                        routeMediaSourceID: sourceID,
                        routeIndex: index,
                        routeFormat: stream.codec ?? "srt"
                    ),
                    queryAPIKey: true
                )
            } else {
                nil
            }

            guard let subtitleURL else { continue }

            do {
                let (data, response) = try await URLSession.shared.data(from: subtitleURL)
                guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode), !data.isEmpty else {
                    continue
                }

                let ext = subtitleExtension(for: stream.codec)
                let relativePath = layout.relativeSubtitleFilePath(
                    directoryRelativePath: directoryRelativePath,
                    streamIndex: index,
                    language: stream.language,
                    fileExtension: ext
                )
                let destination = layout.absoluteURL(forRelativePath: relativePath)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: destination, options: .atomic)

                results.append(
                    DownloadedSubtitle(
                        streamIndex: index,
                        language: stream.language,
                        displayTitle: stream.displayTitle ?? stream.language ?? L10n.subtitles,
                        codec: stream.codec,
                        isForced: stream.isForced == true,
                        isDefault: stream.isDefault == true,
                        relativePath: relativePath
                    )
                )
            } catch {
                logger.warning("[Downloads] Failed downloading subtitle \(index) for \(item.id ?? ""): \(error.localizedDescription)")
            }
        }

        return results
    }

    private func subtitleExtension(for codec: String?) -> String {
        switch codec?.lowercased() {
        case "subrip", "srt":
            "srt"
        case "vtt", "webvtt":
            "vtt"
        case "ass":
            "ass"
        case "ssa":
            "ssa"
        default:
            "srt"
        }
    }

    // MARK: - Parent Container Caching

    func cacheParentContainers(for item: BaseItemDto, userSession: UserSession) async {
        if let seriesID = item.seriesID, recordsByID[seriesID] == nil {
            await fetchAndCacheContainer(id: seriesID, userSession: userSession)
        }
        if let seasonID = item.seasonID, recordsByID[seasonID] == nil {
            await fetchAndCacheContainer(id: seasonID, userSession: userSession)
        }
    }

    func fetchAndCacheContainer(id: String, userSession: UserSession) async {
        if recordsByID[id] != nil {
            return
        }
        do {
            let response = try await userSession.client.send(Paths.getItem(itemID: id, userID: userSession.user.id))
            let container = response.value
            cacheContainerRecord(container, parentIDs: inferredParentIDs(for: container), userSession: userSession)
        } catch {
            logger.warning("[Downloads] Failed caching parent container \(id): \(error.localizedDescription)")
        }
    }

    func cacheContainerRecord(
        _ container: BaseItemDto,
        parentIDs: [String],
        userSession: UserSession
    ) {
        guard let containerID = container.id, !containerID.isEmpty else { return }

        let dirPath = layout.relativeDirectoryPath(for: container, userID: userSession.user.id)
        let existing = recordsByID[containerID]
        var record = existing ?? DownloadRecord(
            id: containerID,
            userID: userSession.user.id,
            serverID: userSession.server.id,
            item: container,
            kind: .container,
            parentIDs: parentIDs,
            state: .completed(completedAt: .now),
            relativeDirectoryPath: dirPath,
            completedAt: .now
        )
        record.item = container
        record.parentIDs = Array(Set(record.parentIDs + parentIDs))
        recordsByID[containerID] = record

        Task { @MainActor in
            let images = await fetchImages(
                for: container,
                directoryRelativePath: dirPath,
                client: userSession.client
            )
            if var latest = recordsByID[containerID] {
                latest.downloadedImages.merge(images) { _, new in new }
                recordsByID[containerID] = latest
                persistState()
            }
        }
    }

    // MARK: - Helpers

    func fetchFullItemIfPossible(_ item: BaseItemDto, userSession: UserSession) async -> BaseItemDto {
        guard let itemID = item.id else { return item }

        if item.mediaSources?.isEmpty == false, item.canDownload != nil {
            return item
        }

        if let response = try? await userSession.client.send(Paths.getItem(itemID: itemID, userID: userSession.user.id)) {
            return response.value
        }

        return item
    }

    func selectedMediaSource(for item: BaseItemDto, options: DownloadOptions) -> MediaSourceInfo? {
        guard let sources = item.mediaSources, !sources.isEmpty else { return nil }

        if let mediaSourceID = options.mediaSourceID,
           let match = sources.first(where: { $0.id == mediaSourceID }) {
            return match
        }
        return sources[0]
    }

    func inferredParentIDs(for item: BaseItemDto) -> [String] {
        var ids: [String] = []
        if let seasonID = item.seasonID {
            ids.append(seasonID)
        }
        if let seriesID = item.seriesID {
            ids.append(seriesID)
        }
        if let parentID = item.parentID {
            ids.append(parentID)
        }
        return ids
    }

    func saveResumeData(_ data: Data, for record: inout DownloadRecord) {
        let relPath = layout.relativeResumeDataPath(directoryRelativePath: record.relativeDirectoryPath)
        let url = layout.absoluteURL(forRelativePath: relPath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? data.write(to: url, options: .atomic)) != nil {
            record.resumeDataRelativePath = relPath
        }
    }

    func loadAndClearResumeData(for record: inout DownloadRecord) -> Data? {
        guard let relPath = record.resumeDataRelativePath else { return nil }

        let url = layout.absoluteURL(forRelativePath: relPath)
        let data = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        record.resumeDataRelativePath = nil
        return data
    }

    func reportTranscodeSessionStopped(itemID: String, playSessionID: String, userSession: UserSession) async {
        var stopInfo = PlaybackStopInfo()
        stopInfo.itemID = itemID
        stopInfo.playSessionID = playSessionID
        stopInfo.sessionID = playSessionID
        stopInfo.positionTicks = 0
        _ = try? await userSession.client.send(Paths.reportPlaybackStopped(stopInfo))
    }
}
