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

/// Spotify / iOS-style segmented storage breakdown bar used in DownloadsHubView and DownloadStorageView.
struct DownloadStorageBar: View {

    @AppTheme
    private var theme

    let usage: DownloadDiskUsage

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                let downloadWidth = max(usage.downloadedBytes > 0 ? 6 : 0, width * usage.downloadedFraction)
                let otherWidth = min(width - downloadWidth, width * usage.otherUsedFraction)

                HStack(spacing: 2) {
                    if downloadWidth > 0 {
                        Capsule()
                            .fill(theme.accentColor)
                            .frame(width: downloadWidth)
                    }

                    if otherWidth > 0 {
                        Capsule()
                            .fill(Color.secondary.opacity(0.35))
                            .frame(width: otherWidth)
                    }

                    Spacer(minLength: 0)
                }
                .background(Color.secondary.opacity(0.14), in: Capsule())
            }
            .frame(height: 10)

            HStack(spacing: 16) {
                legendDot(
                    color: theme.accentColor,
                    title: L10n.downloads,
                    bytes: usage.downloadedBytes
                )

                legendDot(
                    color: Color.secondary.opacity(0.45),
                    title: L10n.other,
                    bytes: usage.otherUsedBytes
                )

                Spacer()

                legendDot(
                    color: Color.secondary.opacity(0.18),
                    title: L10n.available,
                    bytes: usage.availableDiskBytes
                )
            }
            .font(.caption)
        }
    }

    @ContentBuilder
    private func legendDot(color: Color, title: String, bytes: Int64) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .foregroundStyle(.secondary)
                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
            }
        }
    }
}

struct DownloadStorageView: View {

    @Default(.Downloads.storageBudgetPreset)
    private var storageBudgetPreset

    @State
    private var downloadManager = Container.shared.downloadManager()

    @State
    private var isPresentingDeleteAllConfirmation = false

    private var sortedBySize: [DownloadRecord] {
        downloadManager.completedMediaRecords
            .sorted { $0.displaySizeBytes > $1.displaySizeBytes }
    }

    @ContentBuilder
    var body: some View {
        List {
            Section {
                DownloadStorageBar(usage: downloadManager.diskUsage)
                    .padding(.vertical, 6)

                LabeledContent(L10n.downloadedOnDevice) {
                    Text(ByteCountFormatter.string(fromByteCount: downloadManager.diskUsage.downloadedBytes, countStyle: .file))
                }

                LabeledContent(L10n.downloadStorageBudget) {
                    Text(storageBudgetPreset.displayTitle)
                }
            } header: {
                Text(L10n.downloadStorage)
            }

            Section {
                Button {
                    downloadManager.runRetentionPurge()
                } label: {
                    Label(L10n.autoPurgeNow, systemImage: "clock.arrow.circlepath")
                }

                Button {
                    Task { @MainActor in
                        await downloadManager.verifyAndRecoverStorage()
                    }
                } label: {
                    Label(L10n.verifyAndRepair, systemImage: "checkmark.shield")
                }

                if downloadManager.hasAnyDownloads {
                    Button(role: .destructive) {
                        isPresentingDeleteAllConfirmation = true
                    } label: {
                        Label(L10n.deleteAllDownloads, systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                    .listItemTint(.red)
                }
            }

            if !sortedBySize.isEmpty {
                Section {
                    ForEach(sortedBySize) { record in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(record.item.displayTitle)
                                    .font(.body)
                                    .lineLimit(1)

                                HStack(spacing: 6) {
                                    Text(ByteCountFormatter.string(fromByteCount: record.displaySizeBytes, countStyle: .file))
                                    Text(record.options.quality.displayTitle)
                                    if record.isPinned {
                                        Label(L10n.pinned, systemImage: "pin.fill")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button {
                                downloadManager.setPinned(!record.isPinned, for: record.id)
                            } label: {
                                Image(systemName: record.isPinned ? "pin.fill" : "pin")
                            }
                            .buttonStyle(.borderless)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                downloadManager.delete(itemID: record.id, excludeFromAutoRules: true)
                            } label: {
                                Label(L10n.delete, systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text(L10n.downloads)
                }
            }
        }
        .navigationTitle(L10n.manageStorage)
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
}
