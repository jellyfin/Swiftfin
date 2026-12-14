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
                let state = entry?.state ?? .notDownloaded

                Menu {
                    ForEach(state.actions, id: \.self) { action in
                        Button(
                            action.displayTitle,
                            systemImage: action.systemImage,
                            role: action == .delete ? .destructive : nil
                        ) {
                            perform(action, itemID: itemID)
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
                        Label(L10n.download, systemImage: state.systemImage)
                    }
                }
                .errorMessage($error)
            }
        }

        private func perform(_ action: DownloadState.Action, itemID: String) {
            do {
                switch action {
                case .download:
                    try manager.enqueue(item)
                case .pause:
                    try manager.pause(itemID)
                case .resume, .retry:
                    try manager.resume(itemID)
                case .delete:
                    try manager.delete(itemID)
                }
            } catch {
                self.error = error
            }
        }
    }
}
