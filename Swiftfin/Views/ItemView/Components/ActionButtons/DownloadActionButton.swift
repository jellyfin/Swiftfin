//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension ItemActionButtons {

    struct Download: View {

        @AdaptiveLayout
        private var viewLayout

        @ViewContextContains(.isInMenu)
        private var isInMenu

        @ObservedObject
        var manager: DownloadManager

        @ObservedObject
        var provider: ItemContentGroupProvider

        @ContentBuilder
        var body: some View {
            if let itemID = provider.item.id, manager.isAvailable(for: provider.item) {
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
                    if let entry, state == .downloading, !isInMenu {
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
                .if(!isInMenu && viewLayout.isLarge) { menu in
                    menu.menuStyle(.button)
                }
            }
        }

        private func perform(_ action: DownloadState.Action, itemID: String) {
            do {
                switch action {
                case .download:
                    try manager.enqueue(provider.item)
                case .pause:
                    try manager.pause(itemID)
                case .resume, .retry:
                    try manager.resume(itemID)
                case .delete:
                    try manager.delete(itemID)
                }
            } catch {
                provider.actionError = error
            }
        }
    }
}
