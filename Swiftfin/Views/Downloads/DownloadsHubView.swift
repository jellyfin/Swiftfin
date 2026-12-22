//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct DownloadsHubView: View {

    @AppTheme
    private var theme

    @Default(.Downloads.defaultRetentionPreset)
    private var defaultRetentionPreset
    @Default(.Downloads.applyAgeExpiryToManualDownloads)
    private var applyAgeExpiryToManualDownloads

    @PlayMedia
    private var playMedia

    @Router
    private var router

    @State
    private var downloadManager = Container.shared.downloadManager()

    @State
    private var sortOption: DownloadSortOption = .dateAdded
    @State
    private var searchQuery: String = ""
    @State
    private var isPresentingPurgeQueueConfirmation = false

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesSearch(_ record: DownloadRecord, loweredQuery: String) -> Bool {
        if record.item.displayTitle.lowercased().contains(loweredQuery) {
            return true
        }
        if record.item.seriesName?.lowercased().contains(loweredQuery) == true {
            return true
        }
        if record.item.seasonEpisodeLocator?.displayTitle.lowercased().contains(loweredQuery) == true {
            return true
        }
        if let filePath = record.relativeMediaFilePath,
           (filePath as NSString).lastPathComponent.lowercased().contains(loweredQuery) {
            return true
        }
        return false
    }

    private var filteredQueueRecords: [DownloadRecord] {
        let queue = downloadManager.activeOrQueuedRecords
        let query = trimmedQuery
        guard !query.isEmpty else { return queue }

        let lowered = query.lowercased()
        return queue.filter { matchesSearch($0, loweredQuery: lowered) }
    }

    private var filteredDownloadedRecords: [DownloadRecord] {
        var records = downloadManager.completedMediaRecords

        let query = trimmedQuery
        if !query.isEmpty {
            let lowered = query.lowercased()
            records = records.filter { matchesSearch($0, loweredQuery: lowered) }
        }

        return records.sorted { lhs, rhs in
            switch sortOption {
            case .dateAdded:
                return (lhs.completedAt ?? lhs.createdAt) > (rhs.completedAt ?? rhs.createdAt)
            case .name:
                return lhs.item.displayTitle.localizedCaseInsensitiveCompare(rhs.item.displayTitle) == .orderedAscending
            case .size:
                return lhs.displaySizeBytes > rhs.displaySizeBytes
            case .expiringSoon:
                let lhsDays = daysUntilExpiration(for: lhs) ?? Int.max
                let rhsDays = daysUntilExpiration(for: rhs) ?? Int.max
                return lhsDays != rhsDays ? lhsDays < rhsDays : lhs.item.displayTitle < rhs.item.displayTitle
            }
        }
    }

    @ContentBuilder
    var body: some View {
        let queueRecords = filteredQueueRecords
        let downloadedRecords = filteredDownloadedRecords
        let isSearching = !trimmedQuery.isEmpty
        let hasAnyContent = downloadManager.hasAnyDownloads || downloadManager.hasQueuedOrActiveTransfers

        List {
            statusBannersSection

            if !queueRecords.isEmpty {
                activeQueueSection(queueRecords)
            }

            if isSearching, queueRecords.isEmpty, downloadedRecords.isEmpty, hasAnyContent {
                Section {
                    ContentUnavailableView.search(text: trimmedQuery)
                        .listRowBackground(Color.clear)
                }
            } else {
                downloadedFilesSection(downloadedRecords, queueIsEmpty: queueRecords.isEmpty)
            }

            storageFooterSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.downloads)
        .toolbarTitleDisplayMode(router.isRootOfPath ? .inlineLarge : .inline)
        .searchable(text: $searchQuery, prompt: L10n.search)
        .refreshable {
            downloadManager.runRetentionPurge()
            await downloadManager.verifyAndRecoverStorage()
            if !downloadManager.isEffectivelyOffline {
                await downloadManager.syncOfflineProgress()
                await downloadManager.syncAllAutoDownloadRules()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    downloadManager.isOfflineMode.toggle()
                } label: {
                    Image(systemName: downloadManager.isOfflineMode ? "wifi.slash" : "wifi")
                        .foregroundStyle(downloadManager.isOfflineMode ? theme.accentColor : .primary)
                }
                .accessibilityLabel(L10n.offlineMode)

                Menu {
                    Picker(L10n.sort, selection: $sortOption) {
                        ForEach(DownloadSortOption.allCases) { option in
                            Text(option.displayTitle)
                                .tag(option)
                        }
                    }

                    if downloadManager.hasQueuedOrActiveTransfers {
                        Divider()

                        Button(role: .destructive) {
                            isPresentingPurgeQueueConfirmation = true
                        } label: {
                            Label(L10n.purgeQueue, systemImage: "trash")
                        }
                    }

                    Divider()

                    Button {
                        router.route(to: .autoDownloadRules)
                    } label: {
                        Label(L10n.autoDownloadRules, systemImage: "arrow.triangle.2.circlepath.circle")
                    }

                    Button {
                        router.route(to: .downloadStorage)
                    } label: {
                        Label(L10n.manageStorage, systemImage: "internaldrive")
                    }

                    Button {
                        router.route(to: .downloadSettings)
                    } label: {
                        Label(L10n.downloadSettings, systemImage: "gearshape")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(L10n.settings)
            }
        }
        .confirmationDialog(
            L10n.purgeQueue,
            isPresented: $isPresentingPurgeQueueConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.purgeQueue, role: .destructive) {
                downloadManager.purgeQueue()
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.purgeQueueConfirmation)
        }
        .onAppear {
            downloadManager.refreshDiskUsage(scanFilesystem: true)
        }
    }

    // MARK: - Status Banners

    @ContentBuilder
    private var statusBannersSection: some View {
        if downloadManager.isOfflineMode ||
            downloadManager.primaryWaitReason != nil ||
            downloadManager.pendingOfflineProgressCount > 0 {
            Section {
                if downloadManager.isOfflineMode {
                    HStack(spacing: 12) {
                        Image(systemName: "wifi.slash")
                            .foregroundStyle(theme.accentColor)
                        Text(L10n.offlineModeBanner)
                            .font(.subheadline)
                        Spacer()
                    }
                }

                if let waitReason = downloadManager.primaryWaitReason {
                    HStack(spacing: 12) {
                        Image(systemName: waitReason.systemImage)
                            .foregroundStyle(.orange)
                        Text(waitReason.displayTitle)
                            .font(.subheadline)
                        Spacer()
                        Button(L10n.settings) {
                            router.route(to: .downloadSettings)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }

                if downloadManager.pendingOfflineProgressCount > 0 {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.offlineProgressSync)
                                .font(.subheadline)
                            Text(downloadManager.pendingOfflineProgressCount, format: .number)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !downloadManager.isEffectivelyOffline {
                            Button(L10n.syncNow) {
                                Task { @MainActor in
                                    await downloadManager.syncOfflineProgress()
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Active Queue Section

    @ContentBuilder
    private func activeQueueSection(_ queueRecords: [DownloadRecord]) -> some View {
        Section {
            ForEach(queueRecords) { record in
                transferRow(record)
            }
        } header: {
            HStack(spacing: 12) {
                Text(L10n.queue)
                Spacer()
                if queueRecords.contains(where: { $0.state.isActiveTransfer || $0.state == .queued }) {
                    Button(L10n.pauseAll) {
                        downloadManager.pauseAll()
                    }
                    .font(.caption.weight(.semibold))
                } else if queueRecords.contains(where: { $0.state.isPaused || $0.state.isWaiting }) {
                    Button(L10n.resumeAll) {
                        downloadManager.resumeAll()
                    }
                    .font(.caption.weight(.semibold))
                }

                Button(L10n.purgeQueue, role: .destructive) {
                    isPresentingPurgeQueueConfirmation = true
                }
                .font(.caption.weight(.semibold))
            }
        }
    }

    @ContentBuilder
    private func transferRow(_ record: DownloadRecord) -> some View {
        let isDownloading: Bool = if case .downloading = record.state {
            true
        } else {
            false
        }
        let liveProgress = isDownloading ? downloadManager.progressModel(for: record.id) : nil

        HStack(spacing: 12) {
            itemThumbnail(for: record.item)

            VStack(alignment: .leading, spacing: 4) {
                Text(record.item.displayTitle)
                    .font(.headline)
                    .lineLimit(1)

                if let subtitle = itemSubtitle(for: record) {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                transferProgressCaption(for: record, liveProgress: liveProgress)
            }

            Spacer()

            Button {
                handleTransferTap(record)
            } label: {
                DownloadStatusRing(
                    state: record.state,
                    liveProgress: liveProgress,
                    isPinned: record.isPinned,
                    size: 28
                )
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                downloadManager.cancel(itemID: record.id)
            } label: {
                Label(L10n.cancel, systemImage: "xmark")
            }

            if case .waiting(.wifiRequired) = record.state {
                Button {
                    downloadManager.allowCellularOnce(itemID: record.id)
                } label: {
                    Label(L10n.downloadNowOnCellular, systemImage: "antenna.radiowaves.left.and.right")
                }
                .tint(.orange)
            }
        }
    }

    @ContentBuilder
    private func transferProgressCaption(
        for record: DownloadRecord,
        liveProgress: DownloadTransferProgress?
    ) -> some View {
        switch record.state {
        case .downloading:
            if let liveProgress {
                LiveTransferProgressCaption(progressModel: liveProgress, accentColor: theme.accentColor)
            }

        case let .failed(error, _, _):
            Text(error.displayTitle)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)

        default:
            Text(record.state.statusDisplayTitle)
                .font(.caption)
                .foregroundStyle(record.state.isWaiting ? .orange : .secondary)
        }
    }

    private func handleTransferTap(_ record: DownloadRecord) {
        switch record.state {
        case .downloading, .queued, .waiting:
            downloadManager.pause(itemID: record.id)
        case .paused:
            downloadManager.resume(itemID: record.id)
        case .failed, .missing:
            downloadManager.retry(itemID: record.id)
        default:
            break
        }
    }

    // MARK: - Downloaded Files Section

    @ContentBuilder
    private func downloadedFilesSection(_ records: [DownloadRecord], queueIsEmpty: Bool) -> some View {
        if records.isEmpty, queueIsEmpty {
            Section {
                ContentUnavailableView {
                    Label(L10n.noDownloads, systemImage: "arrow.down.circle")
                } description: {
                    Text(L10n.noDownloadsDescription)
                } actions: {
                    Button(L10n.downloadSettings) {
                        router.route(to: .downloadSettings)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
        } else if !records.isEmpty {
            Section {
                ForEach(records) { record in
                    completedItemRow(record)
                }
            } header: {
                Text(L10n.downloadedOnDevice)
            }
        }
    }

    @ContentBuilder
    private func completedItemRow(_ record: DownloadRecord) -> some View {
        Button {
            router.route(to: .item(item: record.item))
        } label: {
            HStack(spacing: 12) {
                itemThumbnail(for: record.item)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.item.displayTitle)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if record.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(theme.accentColor)
                        }
                    }

                    if let subtitle = itemSubtitle(for: record) {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        Text(ByteCountFormatter.string(fromByteCount: record.displaySizeBytes, countStyle: .file))
                        Text(record.options.quality.displayTitle)
                        if let days = daysUntilExpiration(for: record), days <= 14 {
                            Text(days == 0 ? L10n.expiresToday : L10n.expiresInDays(days))
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    if let userSession = Container.shared.currentUserSession(),
                       let intent = record.item.getPlaybackIntent(userSession: userSession) {
                        playMedia(intent: intent)
                    }
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(theme.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.playDownloaded)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                if let userSession = Container.shared.currentUserSession(),
                   let intent = record.item.getPlaybackIntent(userSession: userSession) {
                    playMedia(intent: intent)
                }
            } label: {
                Label(L10n.playDownloaded, systemImage: "play.fill")
            }

            Button {
                downloadManager.setPinned(!record.isPinned, for: record.id)
            } label: {
                Label(
                    record.isPinned ? L10n.unpinDownload : L10n.pinDownload,
                    systemImage: record.isPinned ? "pin.slash" : "pin"
                )
            }

            Button(role: .destructive) {
                downloadManager.delete(itemID: record.id, excludeFromAutoRules: true)
            } label: {
                Label(L10n.deleteDownload, systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                downloadManager.delete(itemID: record.id, excludeFromAutoRules: true)
            } label: {
                Label(L10n.delete, systemImage: "trash")
            }
        }
    }

    // MARK: - Storage Footer

    @ContentBuilder
    private var storageFooterSection: some View {
        Section {
            Button {
                router.route(to: .downloadStorage)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(L10n.downloadStorage, systemImage: "internaldrive")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }

                    DownloadStorageBar(usage: downloadManager.diskUsage)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Row Helpers

    @ContentBuilder
    private func itemThumbnail(for item: BaseItemDto) -> some View {
        ImageView(
            item.imageSource(.primary, itemID: item.id, environment: ImageSourceOptions(maxWidth: 120))
        )
        .placeholder { _ in
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.18))
                .overlay {
                    Image(systemName: item.systemImage)
                        .foregroundStyle(.secondary)
                }
        }
        .failure {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.secondary.opacity(0.18))
                .overlay {
                    Image(systemName: item.systemImage)
                        .foregroundStyle(.secondary)
                }
        }
        .frame(width: 48, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func itemSubtitle(for record: DownloadRecord) -> String? {
        if record.item.type == .episode {
            let parts = [record.item.seriesName, record.item.seasonEpisodeLocator?.displayTitle].compactMap(\.self)
            return parts.isEmpty ? nil : parts.joined(separator: " • ")
        }
        if let year = record.item.productionYear {
            return String(year)
        }
        return nil
    }

    private func daysUntilExpiration(for record: DownloadRecord) -> Int? {
        guard record.isMedia else { return nil }

        let rule = record.origin.ruleID.flatMap { id in
            downloadManager.autoRules.first(where: { $0.id == id })
        }
        return record.daysUntilExpiration(
            ruleRetentionDays: rule?.retentionDays,
            globalDefaultDays: defaultRetentionPreset.days,
            applyToManualDownloads: applyAgeExpiryToManualDownloads
        )
    }
}

private struct LiveTransferProgressCaption: View {

    let progressModel: DownloadTransferProgress
    let accentColor: Color

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ProgressView(value: progressModel.progress)
                .tint(accentColor)
            HStack {
                let written = ByteCountFormatter.string(fromByteCount: progressModel.bytesWritten, countStyle: .file)
                let sizeText: String = if progressModel.totalBytes > 0 {
                    [written, ByteCountFormatter.string(fromByteCount: progressModel.totalBytes, countStyle: .file)]
                        .joined(separator: " / ")
                } else {
                    written
                }
                Text(sizeText)
                Spacer()
                Text(progressModel.progress, format: .percent.precision(.fractionLength(0)))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}
