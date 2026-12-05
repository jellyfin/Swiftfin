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

enum DownloadsFilterPill: String, CaseIterable, Displayable, Identifiable {

    case all
    case movies
    case shows
    case lists
    case autoSync
    case queue

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .all:
            L10n.all
        case .movies:
            L10n.movies
        case .shows:
            L10n.shows
        case .lists:
            L10n.collectionsAndLists
        case .autoSync:
            L10n.autoSync
        case .queue:
            L10n.queue
        }
    }
}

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
    private var selectedFilter: DownloadsFilterPill = .all
    @State
    private var sortOption: DownloadSortOption = .dateAdded
    @State
    private var searchQuery: String = ""
    @State
    private var isPresentingNewRuleSheet = false

    private var visiblePills: [DownloadsFilterPill] {
        var pills: [DownloadsFilterPill] = [.all, .movies, .shows, .lists, .autoSync]
        if !downloadManager.activeOrQueuedRecords.isEmpty {
            pills.append(.queue)
        }
        return pills
    }

    private var filteredLibraryRecords: [DownloadRecord] {
        var records = downloadManager.topLevelCompletedRecords()

        switch selectedFilter {
        case .all:
            break
        case .movies:
            records = records.filter { $0.item.type == .movie || $0.item.type == .video || $0.item.type == .musicVideo }
        case .shows:
            records = records.filter { $0.item.type == .series || $0.item.type == .season || $0.item.type == .episode }
        case .lists:
            records = records.filter { $0.item.type == .boxSet || $0.item.type == .playlist }
        case .autoSync, .queue:
            break
        }

        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            let lowered = trimmedQuery.lowercased()
            records = records.filter {
                $0.item.displayTitle.lowercased().contains(lowered) ||
                    ($0.item.seriesName?.lowercased().contains(lowered) == true)
            }
        }

        return records.sorted { lhs, rhs in
            switch sortOption {
            case .dateAdded:
                return (lhs.completedAt ?? lhs.createdAt) > (rhs.completedAt ?? rhs.createdAt)
            case .name:
                return lhs.item.displayTitle.localizedCaseInsensitiveCompare(rhs.item.displayTitle) == .orderedAscending
            case .size:
                return displaySize(for: lhs) > displaySize(for: rhs)
            case .expiringSoon:
                let lhsDays = daysUntilExpiration(for: lhs) ?? Int.max
                let rhsDays = daysUntilExpiration(for: rhs) ?? Int.max
                return lhsDays != rhsDays ? lhsDays < rhsDays : lhs.item.displayTitle < rhs.item.displayTitle
            }
        }
    }

    @ContentBuilder
    var body: some View {
        List {
            statusBannersSection

            filterPillsSection

            if selectedFilter == .autoSync {
                autoRulesInlineSection
            } else if selectedFilter == .queue {
                activeQueueSection
            } else {
                if !downloadManager.activeOrQueuedRecords.isEmpty, selectedFilter == .all {
                    activeQueueSection
                }

                downloadedLibrarySection
            }

            storageFooterSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.downloads)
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
        .sheet(isPresented: $isPresentingNewRuleSheet) {
            AutoDownloadRuleEditorSheet()
        }
        .onAppear {
            downloadManager.refreshDiskUsage()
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

    // MARK: - Spotify-Style Filter Pills

    @ContentBuilder
    private var filterPillsSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(visiblePills) { pill in
                        let isSelected = selectedFilter == pill
                        Button {
                            selectedFilter = pill
                        } label: {
                            HStack(spacing: 5) {
                                Text(pill.displayTitle)
                                    .font(.subheadline.weight(.semibold))

                                if pill == .autoSync, !downloadManager.autoRules.isEmpty {
                                    Text(downloadManager.autoRules.count, format: .number)
                                        .font(.caption2.weight(.bold))
                                } else if pill == .queue, !downloadManager.activeOrQueuedRecords.isEmpty {
                                    Text(downloadManager.activeOrQueuedRecords.count, format: .number)
                                        .font(.caption2.weight(.bold))
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? theme.accentColor : Color.secondary.opacity(0.16),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? theme.accentColor.overlayColor : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Active Queue Section

    @ContentBuilder
    private var activeQueueSection: some View {
        let queueRecords = downloadManager.activeOrQueuedRecords
        if !queueRecords.isEmpty {
            Section {
                ForEach(queueRecords) { record in
                    transferRow(record)
                }
            } header: {
                HStack {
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
                }
            }
        }
    }

    @ContentBuilder
    private func transferRow(_ record: DownloadRecord) -> some View {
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

                transferProgressCaption(for: record)
            }

            Spacer()

            Button {
                handleTransferTap(record)
            } label: {
                DownloadStatusRing(state: record.state, isPinned: record.isPinned, size: 28)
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
    private func transferProgressCaption(for record: DownloadRecord) -> some View {
        switch record.state {
        case let .downloading(progress, bytesWritten, totalBytes):
            VStack(alignment: .leading, spacing: 3) {
                ProgressView(value: progress)
                    .tint(theme.accentColor)
                HStack {
                    let written = ByteCountFormatter.string(fromByteCount: bytesWritten, countStyle: .file)
                    let sizeText: String = if totalBytes > 0 {
                        [written, ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)].joined(separator: " / ")
                    } else {
                        written
                    }
                    Text(sizeText)
                    Spacer()
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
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

    // MARK: - Downloaded Library Section

    @ContentBuilder
    private var downloadedLibrarySection: some View {
        let records = filteredLibraryRecords
        if records.isEmpty, downloadManager.activeOrQueuedRecords.isEmpty {
            Section {
                ContentUnavailableView {
                    Label(L10n.noDownloads, systemImage: "arrow.down.circle")
                } description: {
                    Text(L10n.noDownloadsDescription)
                } actions: {
                    Button(L10n.autoDownloadRules) {
                        isPresentingNewRuleSheet = true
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
                        Text(ByteCountFormatter.string(fromByteCount: displaySize(for: record), countStyle: .file))
                        if record.isMedia {
                            Text(record.options.quality.displayTitle)
                        }
                        if let days = daysUntilExpiration(for: record), days <= 14 {
                            Text(days == 0 ? L10n.expiresToday : L10n.expiresInDays(days))
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if record.isMedia {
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
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if record.isMedia {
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

    // MARK: - Inline Auto-Sync Tab Section

    @ContentBuilder
    private var autoRulesInlineSection: some View {
        Section {
            if downloadManager.autoRules.isEmpty {
                ContentUnavailableView {
                    Label(L10n.noAutoDownloadRules, systemImage: "arrow.triangle.2.circlepath.circle")
                } description: {
                    Text(L10n.noAutoDownloadRulesDescription)
                } actions: {
                    Button(L10n.add) {
                        isPresentingNewRuleSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            } else {
                ForEach(downloadManager.autoRules) { rule in
                    HStack(spacing: 12) {
                        Image(systemName: rule.sourceKind.systemImage)
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.sourceName)
                                .font(.headline)
                                .lineLimit(1)

                            let retention = DownloadRetentionPreset(rawValue: rule.retentionDays ?? 0) ?? defaultRetentionPreset
                            let ruleSubtitle = [rule.sourceKind.displayTitle, retention.displayTitle].joined(separator: " • ")
                            Text(ruleSubtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle(
                            L10n.enabled,
                            isOn: Binding(
                                get: { rule.isEnabled },
                                set: { downloadManager.toggleRule(id: rule.id, enabled: $0) }
                            )
                        )
                        .labelsHidden()
                    }
                }

                Button {
                    router.route(to: .autoDownloadRules)
                } label: {
                    Label(L10n.manageAutoDownloads, systemImage: "slider.horizontal.3")
                }
            }
        } header: {
            HStack {
                Text(L10n.autoDownloadRules)
                Spacer()
                Button(L10n.add) {
                    isPresentingNewRuleSheet = true
                }
                .font(.caption.weight(.semibold))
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
        if record.item.type == .series {
            let count = downloadManager.completedEpisodeCount(forContainerID: record.id)
            return "\(count) \(L10n.episodes)"
        }
        if record.item.type == .episode {
            let parts = [record.item.seriesName, record.item.seasonEpisodeLabel].compactMap(\.self)
            return parts.isEmpty ? nil : parts.joined(separator: " • ")
        }
        if let year = record.item.productionYear {
            return String(year)
        }
        return nil
    }

    private func displaySize(for record: DownloadRecord) -> Int64 {
        if record.isMedia {
            return record.displaySizeBytes
        }
        return downloadManager.totalBytes(forContainerID: record.id)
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
