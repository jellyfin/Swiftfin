//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension ItemActionButtons {

    struct Download: View {

        @ObservedObject
        var manager: DownloadManager

        @State
        private var error: Error?

        let item: BaseItemDto

        @ContentBuilder
        var body: some View {
            if let itemID = item.id, manager.isAvailable(for: item) {
                let entry = manager.entry(for: itemID)

                Menu {
                    switch entry?.state {
                    case nil:
                        Button(L10n.download, systemImage: "arrow.down") {
                            perform { try manager.enqueue(item) }
                        }

                    case .queued, .downloading:
                        Button(L10n.pause, systemImage: "pause") {
                            perform { try manager.pause(itemID) }
                        }

                    case .paused:
                        Button(L10n.resume, systemImage: "play") {
                            perform { try manager.resume(itemID) }
                        }

                    case .failed:
                        Button(L10n.retry, systemImage: "arrow.clockwise") {
                            perform { try manager.resume(itemID) }
                        }

                    case .completed:
                        EmptyView()
                    }

                    if let entry, entry.state != .downloading {
                        Button(L10n.delete, systemImage: "trash", role: .destructive) {
                            perform { try manager.delete(itemID) }
                        }
                    }
                } label: {
                    if let entry, entry.state == .downloading {
                        let progress = manager.progress
                        let fraction = progress?.fraction.map { (Double(entry.completedCount) + $0) / Double(entry.mediaIDs.count) }
                        let bytes = entry.completedBytes + (progress?.received ?? 0)
                        ProgressView(value: fraction)
                            .accessibilityLabel(L10n.download)
                            .accessibilityValue(bytes.formatted(.byteCount(style: .file)))
                    } else {
                        Label(L10n.download, systemImage: systemImage(for: entry?.state))
                    }
                }
                .errorMessage($error)
            }
        }

        private func systemImage(for state: DownloadManager.Entry.State?) -> String {
            switch state {
            case .queued:
                "clock"
            case .paused:
                "pause.circle"
            case .failed:
                "exclamationmark.circle"
            case .completed:
                "checkmark.circle"
            case .downloading, nil:
                "arrow.down.circle"
            }
        }

        private func perform(_ action: () throws -> Void) {
            do {
                try action()
            } catch {
                self.error = error
            }
        }
    }
}
