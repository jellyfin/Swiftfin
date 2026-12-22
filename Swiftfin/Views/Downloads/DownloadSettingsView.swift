//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import SwiftUI

struct DownloadSettingsView: View {

    @Default(.Downloads.wifiOnly)
    private var wifiOnly
    @Default(.Downloads.respectLowDataMode)
    private var respectLowDataMode
    @Default(.Downloads.pauseOnLowPowerMode)
    private var pauseOnLowPowerMode
    @Default(.Downloads.defaultQuality)
    private var defaultQuality
    @Default(.Downloads.maxConcurrentDownloads)
    private var maxConcurrentDownloads
    @Default(.Downloads.includeSubtitles)
    private var includeSubtitles
    @Default(.Downloads.includeTrickplay)
    private var includeTrickplay
    @Default(.Downloads.includeChapters)
    private var includeChapters
    @Default(.Downloads.defaultRetentionPreset)
    private var defaultRetentionPreset
    @Default(.Downloads.applyAgeExpiryToManualDownloads)
    private var applyAgeExpiryToManualDownloads
    @Default(.Downloads.watchedPurgePolicy)
    private var watchedPurgePolicy
    @Default(.Downloads.storageBudgetPreset)
    private var storageBudgetPreset
    @Default(.Downloads.minimumFreeSpaceBytes)
    private var minimumFreeSpaceBytes
    @Default(.Downloads.preferLocalPlayback)
    private var preferLocalPlayback
    @Default(.Downloads.autoSyncOnWifi)
    private var autoSyncOnWifi

    @Router
    private var router

    @State
    private var downloadManager = Container.shared.downloadManager()

    @State
    private var isPresentingDeleteAllConfirmation = false

    private static let freeSpacePresets: [Int64] = [
        1_073_741_824, // 1 GB
        2_147_483_648, // 2 GB
        5_368_709_120, // 5 GB
        10_737_418_240, // 10 GB
    ]

    @ContentBuilder
    var body: some View {
        Form(image: .jellyfinBlobBlue) {
            offlineSection
            networkSection
            qualitySection
            autoDownloadSection
            retentionSection
            storageSection
        }
        .navigationTitle(L10n.downloadSettings)
        .toolbarTitleDisplayMode(.inline)
        .onAppear {
            downloadManager.refreshDiskUsage(scanFilesystem: true)
        }
        .confirmationDialog(
            L10n.deleteAllDownloads,
            isPresented: $isPresentingDeleteAllConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.deleteAllDownloads, role: .destructive) {
                downloadManager.deleteAllDownloads()
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: {
            Text(L10n.deleteAllDownloadsConfirmation)
        }
    }

    @ContentBuilder
    private var offlineSection: some View {
        Section {
            Toggle(
                L10n.offlineMode,
                isOn: Binding(
                    get: { downloadManager.isOfflineMode },
                    set: { downloadManager.isOfflineMode = $0 }
                )
            )

            Toggle(L10n.preferLocalPlayback, isOn: $preferLocalPlayback)
        } header: {
            Text(L10n.offlineMode)
        } footer: {
            Text(L10n.preferLocalPlaybackDescription)
        }
    }

    @ContentBuilder
    private var networkSection: some View {
        Section {
            Toggle(L10n.wifiOnly, isOn: $wifiOnly)
            Toggle(L10n.respectLowDataMode, isOn: $respectLowDataMode)
            Toggle(L10n.pauseOnLowPowerMode, isOn: $pauseOnLowPowerMode)

            Stepper(
                L10n.concurrentDownloads,
                value: $maxConcurrentDownloads,
                in: 1 ... 4
            ) {
                LabeledContent(L10n.concurrentDownloads) {
                    Text(maxConcurrentDownloads, format: .number)
                }
            }
        } header: {
            Text(L10n.network)
        } footer: {
            Text(L10n.wifiOnlyDescription)
        }
        .onChange(of: wifiOnly) {
            downloadManager.reevaluatePolicyForQueue()
        }
        .onChange(of: respectLowDataMode) {
            downloadManager.reevaluatePolicyForQueue()
        }
        .onChange(of: pauseOnLowPowerMode) {
            downloadManager.reevaluatePolicyForQueue()
        }
        .onChange(of: maxConcurrentDownloads) {
            downloadManager.scheduleNextDownloads()
        }
    }

    @ContentBuilder
    private var qualitySection: some View {
        Section {
            Picker(L10n.downloadQuality, selection: $defaultQuality) {
                ForEach(DownloadQuality.allCases) { quality in
                    Text(quality.displayTitle)
                        .tag(quality)
                }
            }

            Toggle(L10n.subtitles, isOn: $includeSubtitles)
            Toggle(L10n.trickplay, isOn: $includeTrickplay)
            Toggle(L10n.chapters, isOn: $includeChapters)
        } header: {
            Text(L10n.downloadAssets)
        }
    }

    @ContentBuilder
    private var autoDownloadSection: some View {
        Section {
            Toggle(L10n.autoSyncOnWifi, isOn: $autoSyncOnWifi)

            ChevronButton(
                L10n.autoDownloadRules,
                action: {
                    router.route(to: .autoDownloadRules)
                }
            ) {
                Text(downloadManager.autoRules.count, format: .number)
            }

            if !downloadManager.autoRules.isEmpty, !downloadManager.isEffectivelyOffline {
                Button {
                    Task { @MainActor in
                        await downloadManager.syncAllAutoDownloadRules()
                    }
                } label: {
                    HStack {
                        Text(L10n.syncNow)
                        Spacer()
                        if downloadManager.isSyncingRules {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(downloadManager.isSyncingRules)
            }
        } header: {
            Text(L10n.autoDownload)
        } footer: {
            Text(L10n.autoDownloadDescription)
        }
    }

    @ContentBuilder
    private var retentionSection: some View {
        Section {
            Picker(L10n.autoPurgeAge, selection: $defaultRetentionPreset) {
                ForEach(DownloadRetentionPreset.allCases) { preset in
                    Text(preset.displayTitle)
                        .tag(preset)
                }
            }

            Toggle(L10n.autoPurgeManualDownloads, isOn: $applyAgeExpiryToManualDownloads)

            Picker(L10n.deleteAfterWatched, selection: $watchedPurgePolicy) {
                ForEach(WatchedPurgePolicy.allCases) { policy in
                    Text(policy.displayTitle)
                        .tag(policy)
                }
            }

            Picker(L10n.downloadStorageBudget, selection: $storageBudgetPreset) {
                ForEach(DownloadStorageBudgetPreset.allCases) { preset in
                    Text(preset.displayTitle)
                        .tag(preset)
                }
            }

            Picker(L10n.minimumFreeSpace, selection: $minimumFreeSpaceBytes) {
                ForEach(Self.freeSpacePresets, id: \.self) { bytes in
                    Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                        .tag(bytes)
                }
            }
        } header: {
            Text(L10n.autoPurge)
        } footer: {
            Text(L10n.autoPurgeDescription)
        }
    }

    @ContentBuilder
    private var storageSection: some View {
        Section {
            ChevronButton(
                L10n.manageStorage,
                action: {
                    router.route(to: .downloadStorage)
                }
            ) {
                Text(ByteCountFormatter.string(fromByteCount: downloadManager.diskUsage.downloadedBytes, countStyle: .file))
            }

            if downloadManager.pendingOfflineProgressCount > 0 {
                Button {
                    Task { @MainActor in
                        await downloadManager.syncOfflineProgress()
                    }
                } label: {
                    LabeledContent(L10n.offlineProgressSync) {
                        Text(downloadManager.pendingOfflineProgressCount, format: .number)
                    }
                }
            }

            Button(L10n.autoPurgeNow) {
                downloadManager.runRetentionPurge()
            }

            Button(L10n.verifyAndRepair) {
                Task { @MainActor in
                    await downloadManager.verifyAndRecoverStorage()
                }
            }

            if downloadManager.hasAnyDownloads {
                Button(L10n.deleteAllDownloads, role: .destructive) {
                    isPresentingDeleteAllConfirmation = true
                }
            }
        } header: {
            Text(L10n.downloadStorage)
        }
    }
}
