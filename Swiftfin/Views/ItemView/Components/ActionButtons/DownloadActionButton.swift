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
                let showsProgress = state == .downloading && !isInMenu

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
                    Label {
                        Text(L10n.download)
                    } icon: {
                        Image(systemName: state.systemImage)
                            .opacity(showsProgress ? 0 : 1)
                    }
                }
                .overlay {
                    if showsProgress, let entry {
                        progressIndicator(for: entry)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityValue(accessibilityProgress(for: entry))
                .if(!isInMenu && viewLayout.isLarge) { menu in
                    menu.menuStyle(.button)
                }
            }
        }

        private func accessibilityProgress(for entry: DownloadManager.Entry?) -> String {
            guard let entry, entry.state == .downloading else { return "" }

            let bytes = entry.completedBytes + (manager.progress(for: entry.id)?.received ?? 0)
            return bytes.formatted(.byteCount(style: .file))
        }

        @ContentBuilder
        private func progressIndicator(for entry: DownloadManager.Entry) -> some View {
            if let fraction = manager.progress(for: entry.id)?.fraction, entry.mediaIDs.isNotEmpty {
                let progress = (Double(entry.completedCount) + fraction) / Double(entry.mediaIDs.count)
                let size: CGFloat = viewLayout.value(standard: 20, large: 30)

                Circle()
                    .strokeBorder(.secondary.opacity(0.25), lineWidth: 2)
                    .overlay {
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(1)
                    }
                    .frame(width: size, height: size)
                    .animation(.linear(duration: 0.15), value: progress)
            } else {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.small)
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
