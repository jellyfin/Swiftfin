//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import JellyfinAPI
import UIKit

extension DownloadManager {

    // MARK: - Local Asset Resolution

    func localMediaURL(for itemID: String) -> URL? {
        guard let record = recordsByID[itemID],
              record.isCompletedMedia,
              let relativeMediaPath = record.relativeMediaFilePath,
              layout.fileExistsAndNonEmpty(relativePath: relativeMediaPath)
        else {
            return nil
        }

        return layout.absoluteURL(forRelativePath: relativeMediaPath)
    }

    func localImageURL(for itemID: String, type: ImageType) -> URL? {
        guard let record = recordsByID[itemID],
              let relativePath = record.downloadedImages[type.rawValue],
              layout.fileExistsAndNonEmpty(relativePath: relativePath)
        else {
            return nil
        }

        return layout.absoluteURL(forRelativePath: relativePath)
    }

    func localSubtitles(for itemID: String) -> [DownloadedSubtitle] {
        guard let record = recordsByID[itemID] else { return [] }

        return record.downloadedSubtitles.filter {
            layout.fileExistsAndNonEmpty(relativePath: $0.relativePath)
        }
    }

    func shouldPlayLocally(itemID: String) -> Bool {
        guard localMediaURL(for: itemID) != nil else { return false }

        return isEffectivelyOffline || Defaults[.Downloads.preferLocalPlayback]
    }

    // MARK: - Offline MediaPlayerItem Construction

    func resolveOfflineMediaPlayerItem(
        intent: PlaybackIntent,
        profile: PlaybackProfile,
        userSession: UserSession
    ) -> MediaPlayerItem? {
        guard let itemID = intent.entry.value?.id,
              let record = recordsByID[itemID],
              let mediaURL = localMediaURL(for: itemID)
        else {
            return nil
        }

        var item = record.item
        var localSource = selectedMediaSource(for: item, options: record.options)
            ?? MediaSourceInfo(id: itemID, path: mediaURL.path)

        // Rewrite external subtitle streams to point to local `file://` URLs for MPVMediaPlayer.
        let savedSubtitles = localSubtitles(for: itemID)
        let savedByIndex = Dictionary(uniqueKeysWithValues: savedSubtitles.map { ($0.streamIndex, $0) })

        var updatedStreams: [MediaStream] = []
        var existingSubtitleIndices = Set<Int>()

        for var stream in localSource.mediaStreams ?? [] {
            if stream.type == .subtitle, let idx = stream.index {
                if let localSub = savedByIndex[idx] {
                    let subURL = layout.absoluteURL(forRelativePath: localSub.relativePath)
                    stream.deliveryMethod = .external
                    stream.deliveryURL = subURL.absoluteString
                    stream.isExternal = true
                    stream.isTextSubtitleStream = true
                    existingSubtitleIndices.insert(idx)
                    updatedStreams.append(stream)
                } else if stream.isExternal != true {
                    // Embedded subtitle inside local container file.
                    stream.deliveryMethod = .embed
                    existingSubtitleIndices.insert(idx)
                    updatedStreams.append(stream)
                }
            } else {
                updatedStreams.append(stream)
            }
        }

        // Append any downloaded sidecar subtitles that were not already present in mediaStreams.
        for localSub in savedSubtitles where !existingSubtitleIndices.contains(localSub.streamIndex) {
            let subURL = layout.absoluteURL(forRelativePath: localSub.relativePath)
            var stream = MediaStream()
            stream.index = localSub.streamIndex
            stream.type = .subtitle
            stream.codec = localSub.codec ?? "srt"
            stream.language = localSub.language
            stream.displayTitle = localSub.displayTitle
            stream.isForced = localSub.isForced
            stream.isDefault = localSub.isDefault
            stream.isExternal = true
            stream.isTextSubtitleStream = true
            stream.deliveryMethod = .external
            stream.deliveryURL = subURL.absoluteString
            updatedStreams.append(stream)
        }

        localSource.mediaStreams = updatedStreams
        localSource.transcodingURL = nil
        localSource.isSupportsDirectPlay = true
        localSource.isSupportsDirectStream = true
        localSource.isSupportsTranscoding = false

        item.mediaSources = [localSource]

        var configuration = intent.configuration
        configuration.prepare(for: item, source: localSource, profile: profile)
        configuration.finish(source: localSource, initialSource: localSource)

        let deviceProfile = profile.deviceProfile(
            configuration: configuration,
            maxBitrate: PlaybackBitrate.max.rawValue,
            mediaSource: localSource
        )
        let temporaryFiles = PlaybackTemporaryFiles(accessToken: userSession.client.accessToken)
        let thumbnailURL = localImageURL(for: itemID, type: .primary) ?? localImageURL(for: itemID, type: .backdrop)

        // Update lastPlayedAt timestamp for LRU storage retention ordering.
        if var latest = recordsByID[itemID] {
            latest.lastPlayedAt = Date()
            recordsByID[itemID] = latest
            persistState()
        }

        return MediaPlayerItem(
            baseItem: item,
            mediaSource: localSource,
            playSessionID: "offline-\(UUID().uuidString)",
            url: mediaURL,
            configuration: configuration,
            deviceProfile: deviceProfile,
            chapters: [],
            temporaryFiles: temporaryFiles,
            previewImageProvider: nil,
            thumbnailProvider: {
                guard let thumbnailURL, let data = try? Data(contentsOf: thumbnailURL) else { return nil }

                return UIImage(data: data)
            }
        )
    }

    // MARK: - Local Watch Progress & Two-Way Sync Queue

    func recordLocalPlaybackProgress(itemID: String, positionTicks: Int64, runtimeTicks: Int64?) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        let now = Date()
        let transitionedToWatched = OfflineProgressSyncEngine.applyPlaybackPosition(
            ticks: positionTicks,
            runtimeTicks: runtimeTicks ?? record.item.runTimeTicks.map(Int64.init),
            to: &record.item,
            now: now
        )

        record.lastPlayedAt = now
        if transitionedToWatched {
            record.watchedAt = now
        }
        recordsByID[itemID] = record

        if isEffectivelyOffline {
            enqueueProgressMutation(
                OfflineProgressMutation(
                    userID: record.userID,
                    itemID: itemID,
                    kind: .playbackPosition(ticks: positionTicks, played: transitionedToWatched),
                    timestamp: now
                )
            )
        }

        persistState()
    }

    func recordLocalPlaybackStopped(itemID: String, positionTicks: Int64, runtimeTicks: Int64?) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        let now = Date()
        let isCompleted = OfflineProgressSyncEngine.applyPlaybackPosition(
            ticks: positionTicks,
            runtimeTicks: runtimeTicks ?? record.item.runTimeTicks.map(Int64.init),
            to: &record.item,
            now: now
        )

        record.lastPlayedAt = now
        if isCompleted {
            record.watchedAt = now
        }
        recordsByID[itemID] = record

        if isEffectivelyOffline {
            enqueueProgressMutation(
                OfflineProgressMutation(
                    userID: record.userID,
                    itemID: itemID,
                    kind: .playbackPosition(ticks: positionTicks, played: isCompleted),
                    timestamp: now
                )
            )
        }

        persistState()

        if isCompleted {
            runRetentionPurge(now: now)
        }
    }

    func setLocalPlayed(_ isPlayed: Bool, for itemID: String) {
        guard var record = recordsByID[itemID], record.isMedia else { return }

        let now = Date()
        OfflineProgressSyncEngine.applyPlayed(isPlayed, to: &record.item, now: now)
        record.watchedAt = isPlayed ? now : nil
        recordsByID[itemID] = record

        enqueueProgressMutation(
            OfflineProgressMutation(
                userID: record.userID,
                itemID: itemID,
                kind: .markPlayed(isPlayed),
                timestamp: now
            )
        )
        persistState()

        if !isEffectivelyOffline {
            Task { @MainActor in
                await syncOfflineProgress()
            }
        }

        if isPlayed {
            runRetentionPurge(now: now)
        }
    }

    func setLocalFavorite(_ isFavorite: Bool, for itemID: String) {
        guard var record = recordsByID[itemID] else { return }

        OfflineProgressSyncEngine.applyFavorite(isFavorite, to: &record.item)
        recordsByID[itemID] = record

        enqueueProgressMutation(
            OfflineProgressMutation(
                userID: record.userID,
                itemID: itemID,
                kind: .markFavorite(isFavorite),
                timestamp: Date()
            )
        )
        persistState()

        if !isEffectivelyOffline {
            Task { @MainActor in
                await syncOfflineProgress()
            }
        }
    }

    private func enqueueProgressMutation(_ mutation: OfflineProgressMutation) {
        offlineProgressQueue = OfflineProgressSyncEngine.enqueue(mutation, into: offlineProgressQueue)
    }

    func syncOfflineProgress() async {
        guard !isSyncingProgress, !isEffectivelyOffline, let userSession = currentUserSession else { return }

        let userID = userSession.user.id
        let pendingForUser = offlineProgressQueue.filter { $0.userID == userID }
        guard !pendingForUser.isEmpty else { return }

        isSyncingProgress = true
        defer { isSyncingProgress = false }

        var succeededIDs = Set<UUID>()
        let client = userSession.client

        for mutation in pendingForUser {
            do {
                switch mutation.kind {
                case let .playbackPosition(ticks, played):
                    var stopInfo = PlaybackStopInfo()
                    stopInfo.itemID = mutation.itemID
                    stopInfo.positionTicks = Int(ticks)
                    stopInfo.isFailed = false
                    _ = try await client.send(Paths.reportPlaybackStopped(stopInfo))
                    if played {
                        _ = try await client.send(Paths.markPlayedItem(itemID: mutation.itemID, userID: userID))
                    }

                case let .markPlayed(isPlayed):
                    if isPlayed {
                        _ = try await client.send(Paths.markPlayedItem(itemID: mutation.itemID, userID: userID))
                    } else {
                        _ = try await client.send(Paths.markUnplayedItem(itemID: mutation.itemID, userID: userID))
                    }

                case let .markFavorite(isFavorite):
                    if isFavorite {
                        _ = try await client.send(Paths.markFavoriteItem(itemID: mutation.itemID, userID: userID))
                    } else {
                        _ = try await client.send(Paths.unmarkFavoriteItem(itemID: mutation.itemID, userID: userID))
                    }
                }

                succeededIDs.insert(mutation.id)
                logEvent(
                    itemID: mutation.itemID,
                    itemName: recordsByID[mutation.itemID]?.item.displayTitle ?? mutation.itemID,
                    status: "ProgressSynced"
                )
            } catch {
                logger.warning("[Downloads] Failed syncing offline progress for \(mutation.itemID): \(error.localizedDescription)")
            }
        }

        if !succeededIDs.isEmpty {
            offlineProgressQueue.removeAll { succeededIDs.contains($0.id) }
            persistState()
        }
    }
}
