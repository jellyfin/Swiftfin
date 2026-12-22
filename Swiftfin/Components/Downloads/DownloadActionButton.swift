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

extension ItemActionButtons {

    struct Download: View {

        @AdaptiveLayout
        private var viewLayout

        @EnvironmentObject
        private var provider: ItemContentGroupProvider

        @ViewContextContains(.isInMenu)
        private var isInMenu

        @State
        private var downloadManager = Container.shared.downloadManager()

        @State
        private var pendingCellularOptions: DownloadOptions?
        @State
        private var isPresentingDeleteConfirmation = false
        @State
        private var isPresentingAutoRuleSheet = false

        private var item: BaseItemDto {
            provider.item
        }

        private var itemID: String? {
            item.id
        }

        private var record: DownloadRecord? {
            guard let itemID else { return nil }

            return downloadManager.record(for: itemID)
        }

        private var isContainer: Bool {
            DownloadManager.isContainerItem(item)
        }

        private var activeRule: AutoDownloadRule? {
            guard let itemID else { return nil }

            return downloadManager.rule(forSourceID: itemID)
        }

        private var selectedMediaSourceID: String? {
            isContainer ? nil : provider.playbackIntent?.mediaSource?.id
        }

        private var effectiveState: DownloadTaskState? {
            if let record, record.isMedia {
                return record.state
            }
            if isContainer, let itemID, downloadManager.hasDownloadedDescendants(containerID: itemID) {
                return .completed(completedAt: .now)
            }
            return nil
        }

        private func requestDownload(quality: DownloadQuality) {
            var options = downloadManager.defaultDownloadOptions
            options.quality = quality
            options.mediaSourceID = selectedMediaSourceID

            if downloadManager.shouldPromptCellularGuardrail {
                pendingCellularOptions = options
                return
            }

            startDownload(options: options)
        }

        private func startDownload(options: DownloadOptions) {
            Task { @MainActor in
                do {
                    if options.quality.isTranscoded {
                        try await downloadManager.downloadTranscoded(item: item, options: options)
                    } else {
                        try await downloadManager.downloadDirect(
                            item: item,
                            mediaSourceID: options.mediaSourceID,
                            allowCellularOverride: options.allowCellularOverride
                        )
                    }
                } catch {
                    provider.actionError = error
                }
            }
        }

        private func handlePrimaryAction() {
            switch effectiveState {
            case nil:
                requestDownload(quality: downloadManager.defaultDownloadOptions.quality)

            case .queued, .downloading, .waiting:
                if let itemID {
                    downloadManager.pause(itemID: itemID)
                }

            case .paused:
                if let itemID {
                    downloadManager.resume(itemID: itemID)
                }

            case .failed, .missing:
                if let itemID {
                    downloadManager.retry(itemID: itemID)
                }

            case .processing, .completed:
                break
            }
        }

        private var hasPrimaryTapAction: Bool {
            switch effectiveState {
            case nil, .queued, .downloading, .waiting, .paused, .processing, .failed, .missing:
                true
            case .completed:
                false
            }
        }

        @ContentBuilder
        private func switchQualityMenu(for itemID: String, currentQuality: DownloadQuality?) -> some View {
            Menu {
                ForEach(DownloadQuality.allCases) { quality in
                    Button {
                        var options = downloadManager.defaultDownloadOptions
                        options.quality = quality
                        options.mediaSourceID = selectedMediaSourceID
                        Task { @MainActor in
                            try? await downloadManager.redownload(itemID: itemID, options: options)
                        }
                    } label: {
                        if quality == currentQuality {
                            Label(quality.displayTitle, systemImage: "checkmark")
                        } else {
                            Text(quality.displayTitle)
                        }
                    }
                }
            } label: {
                Label(L10n.downloadQuality, systemImage: "slider.horizontal.3")
            }
        }

        @ContentBuilder
        private func pinMenuButton(for itemID: String, record: DownloadRecord) -> some View {
            Button {
                downloadManager.setPinned(!record.isPinned, for: itemID)
            } label: {
                Label(
                    record.isPinned ? L10n.unpinDownload : L10n.pinDownload,
                    systemImage: record.isPinned ? "pin.slash" : "pin"
                )
            }
        }

        @ContentBuilder
        private var downloadMenuItems: some View {
            switch effectiveState {
            case nil:
                Section(L10n.downloadQuality) {
                    ForEach(DownloadQuality.allCases) { quality in
                        Button {
                            requestDownload(quality: quality)
                        } label: {
                            let title: String = if quality == .original {
                                isContainer ? L10n.downloadAll : L10n.downloadOriginal
                            } else {
                                quality.displayTitle
                            }
                            if quality == downloadManager.defaultDownloadOptions.quality {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                }

                if isContainer {
                    Divider()

                    Button {
                        isPresentingAutoRuleSheet = true
                    } label: {
                        Label(
                            activeRule == nil ? L10n.autoDownload : L10n.manageAutoDownloads,
                            systemImage: activeRule == nil ? "arrow.triangle.2.circlepath.circle" : "checkmark.circle"
                        )
                    }
                }

            case .queued, .downloading, .processing:
                if let itemID {
                    if effectiveState != .processing {
                        Button {
                            downloadManager.pause(itemID: itemID)
                        } label: {
                            Label(L10n.pause, systemImage: "pause.circle")
                        }
                    }

                    if let record, record.isMedia {
                        pinMenuButton(for: itemID, record: record)
                        switchQualityMenu(for: itemID, currentQuality: record.options.quality)
                    }

                    Divider()

                    Button(role: .destructive) {
                        downloadManager.cancel(itemID: itemID)
                    } label: {
                        Label(L10n.cancel, systemImage: "xmark.circle")
                    }
                }

            case let .waiting(reason):
                if let itemID {
                    if reason == .wifiRequired {
                        Button {
                            downloadManager.allowCellularOnce(itemID: itemID)
                        } label: {
                            Label(L10n.downloadNowOnCellular, systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }

                    Button {
                        downloadManager.pause(itemID: itemID)
                    } label: {
                        Label(L10n.pause, systemImage: "pause.circle")
                    }

                    if let record, record.isMedia {
                        pinMenuButton(for: itemID, record: record)
                        switchQualityMenu(for: itemID, currentQuality: record.options.quality)
                    }

                    Divider()

                    Button(role: .destructive) {
                        downloadManager.cancel(itemID: itemID)
                    } label: {
                        Label(L10n.cancel, systemImage: "xmark.circle")
                    }
                }

            case .paused:
                if let itemID {
                    Button {
                        downloadManager.resume(itemID: itemID)
                    } label: {
                        Label(L10n.resume, systemImage: "play.circle")
                    }

                    if let record, record.isMedia {
                        pinMenuButton(for: itemID, record: record)
                        switchQualityMenu(for: itemID, currentQuality: record.options.quality)
                    }

                    Divider()

                    Button(role: .destructive) {
                        downloadManager.cancel(itemID: itemID)
                    } label: {
                        Label(L10n.cancel, systemImage: "xmark.circle")
                    }
                }

            case .failed, .missing:
                if let itemID {
                    Button {
                        downloadManager.retry(itemID: itemID)
                    } label: {
                        Label(L10n.retry, systemImage: "arrow.clockwise")
                    }

                    if let record, record.isMedia {
                        switchQualityMenu(for: itemID, currentQuality: record.options.quality)
                    }

                    Divider()

                    Button(role: .destructive) {
                        downloadManager.delete(itemID: itemID, excludeFromAutoRules: false)
                    } label: {
                        Label(L10n.deleteDownload, systemImage: "trash")
                    }
                }

            case .completed:
                if let itemID, let record, record.isMedia {
                    Button {
                        downloadManager.setPinned(!record.isPinned, for: itemID)
                    } label: {
                        Label(
                            record.isPinned ? L10n.unpinDownload : L10n.pinDownload,
                            systemImage: record.isPinned ? "pin.slash" : "pin"
                        )
                    }

                    Menu {
                        ForEach(DownloadQuality.allCases) { quality in
                            Button(quality.displayTitle) {
                                var options = downloadManager.defaultDownloadOptions
                                options.quality = quality
                                options.mediaSourceID = selectedMediaSourceID
                                Task { @MainActor in
                                    try? await downloadManager.redownload(itemID: itemID, options: options)
                                }
                            }
                        }
                    } label: {
                        Label(L10n.redownload, systemImage: "arrow.clockwise.circle")
                    }
                }

                if isContainer {
                    Button {
                        requestDownload(quality: downloadManager.defaultDownloadOptions.quality)
                    } label: {
                        Label(L10n.downloadAll, systemImage: "arrow.down.circle")
                    }

                    Button {
                        isPresentingAutoRuleSheet = true
                    } label: {
                        Label(
                            activeRule == nil ? L10n.autoDownload : L10n.manageAutoDownloads,
                            systemImage: "arrow.triangle.2.circlepath.circle"
                        )
                    }
                }

                Divider()

                Button(role: .destructive) {
                    isPresentingDeleteConfirmation = true
                } label: {
                    Label(L10n.deleteDownload, systemImage: "trash")
                }
            }
        }

        @ContentBuilder
        private var buttonLabel: some View {
            let title = effectiveState?.statusDisplayTitle ?? L10n.download

            if isInMenu {
                Label(
                    title,
                    systemImage: effectiveState?.isCompleted == true ? "checkmark.circle.fill" : ItemActionButton.download.systemImage
                )
            } else {
                Label {
                    Text(title)
                } icon: {
                    barIcon
                }
            }
        }

        @ContentBuilder
        private var barIcon: some View {
            ZStack {
                switch effectiveState {
                case nil:
                    Image(systemName: ItemActionButton.download.systemImage)

                case .queued, .downloading, .paused:
                    let liveProgress: DownloadTransferProgress? = if let itemID, case .downloading = effectiveState {
                        downloadManager.progressModel(for: itemID)
                    } else {
                        nil
                    }
                    DownloadStatusRing(
                        state: effectiveState,
                        liveProgress: liveProgress,
                        isPinned: record?.isPinned == true,
                        size: 20,
                        animateProgress: false
                    )

                case let .waiting(reason):
                    Image(systemName: reason.systemImage)

                case .processing:
                    ProgressView()
                        .controlSize(.small)

                case .completed:
                    Image(systemName: record?.isPinned == true ? "pin.fill" : ItemActionButton.download.systemImage)

                case .failed, .missing:
                    Image(systemName: "exclamationmark.triangle")
                }
            }
            .contentTransition(.identity)
            .transition(.identity)
            .transaction { $0.animation = nil }
        }

        @ContentBuilder
        private var menuControl: some View {
            Group {
                if !isInMenu, hasPrimaryTapAction {
                    Menu {
                        downloadMenuItems
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(.primary)
                    } label: {
                        buttonLabel
                    } primaryAction: {
                        handlePrimaryAction()
                    }
                } else {
                    Menu {
                        downloadMenuItems
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(.primary)
                    } label: {
                        buttonLabel
                    }
                }
            }
            .transition(.identity)
            .transaction { $0.animation = nil }
        }

        @ContentBuilder
        var body: some View {
            menuControl
                .isSelected(effectiveState?.isCompleted == true)
                .if(!isInMenu && viewLayout.isLarge) { menu in
                    menu.menuStyle(.button)
                }
                .alert(
                    L10n.cellularDownloadPromptTitle,
                    isPresented: Binding(
                        get: { pendingCellularOptions != nil },
                        set: {
                            if !$0 {
                                pendingCellularOptions = nil
                            }
                        }
                    )
                ) {
                    Button(L10n.queueForWifi) {
                        if let options = pendingCellularOptions {
                            pendingCellularOptions = nil
                            startDownload(options: options)
                        }
                    }

                    Button(L10n.downloadNowOnCellular) {
                        if var options = pendingCellularOptions {
                            pendingCellularOptions = nil
                            options.allowCellularOverride = true
                            startDownload(options: options)
                        }
                    }

                    Button(L10n.cancel, role: .cancel) {
                        pendingCellularOptions = nil
                    }
                } message: {
                    Text(L10n.cellularDownloadPromptMessage)
                }
                .confirmationDialog(
                    L10n.deleteDownload,
                    isPresented: $isPresentingDeleteConfirmation,
                    titleVisibility: .visible
                ) {
                    Button(L10n.deleteDownload, role: .destructive) {
                        if let itemID {
                            downloadManager.delete(itemID: itemID, excludeFromAutoRules: true)
                        }
                    }
                    Button(L10n.cancel, role: .cancel) {}
                } message: {
                    Text(L10n.deleteDownloadConfirmation)
                }
                .sheet(isPresented: $isPresentingAutoRuleSheet) {
                    AutoDownloadRuleEditorSheet(
                        existingRule: activeRule,
                        preselectedContainer: item
                    )
                }
        }
    }
}
