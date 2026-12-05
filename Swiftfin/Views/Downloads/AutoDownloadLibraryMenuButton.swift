//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import JellyfinAPI
import SwiftUI

/// Menu items allowing any Library, Folder (e.g. Jellyseerr "Requested"), Collection, or Playlist
/// to be auto-downloaded or bulk-downloaded directly from `ItemLibrary` or `UserViewLibrary`.
struct AutoDownloadContainerMenuItems: View {

    @State
    private var downloadManager = Container.shared.downloadManager()

    let container: BaseItemDto

    private var hasRule: Bool {
        guard let id = container.id else { return false }

        return downloadManager.rule(forSourceID: id) != nil
    }

    @ContentBuilder
    var body: some View {
        if let id = container.id,
           !id.isEmpty,
           Container.shared.currentUserSession()?.userData.policy?.enableContentDownloading == true {
            Button {
                downloadManager.toggleAutoDownload(for: container)
            } label: {
                Label(
                    hasRule ? L10n.stopAutoDownload : L10n.autoDownload,
                    systemImage: hasRule ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath.circle"
                )
            }

            Button {
                Task { @MainActor in
                    try? await downloadManager.downloadDirect(item: container)
                }
            } label: {
                Label(L10n.downloadAll, systemImage: "arrow.down.circle")
            }
        }
    }
}
