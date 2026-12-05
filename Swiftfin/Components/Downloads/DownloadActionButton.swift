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

        @ContentBuilder
        private var downloadMenuItems: some View {
            switch effectiveState {
            case nil:
                Button {
                    requestDownload(quality: .original)
                } label: {
                    Label(
                        isContainer ? L10n.downloadAll : L10n.downloadOriginal,
                        systemImage: "arrow.down.circle"
                    )
                }

                Menu {
                    ForEach(DownloadQuality.allCases.filter(\.isTranscoded)) { quality in
                        Button(quality.displayTitle) {
                            requestDownload(quality: quality)
                        }
                    }
                } label: {
                    Label(L10n.downloadQuality, systemImage: "slider.horizontal.3")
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
                    Button {
                        downloadManager.pause(itemID: itemID)
                    } label: {
                        Label(L10n.pause, systemImage: "pause.circle")
                    }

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
        var body: some View {
            Menu {
                downloadMenuItems
            } label: {
                if isInMenu {
                    Label(
                        effectiveState?.statusDisplayTitle ?? L10n.download,
                        systemImage: effectiveState?.isCompleted == true ? "checkmark.circle.fill" : "arrow.down.circle"
                    )
                } else {
                    DownloadStatusRing(
                        state: effectiveState,
                        isPinned: record?.isPinned == true,
                        size: 22
                    )
                }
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
