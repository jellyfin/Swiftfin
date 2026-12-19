//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

struct LatestInLibrary: BaseItemKindLibrary {

    let hasNextPage = false

    let libraryItemTypes: [BaseItemKind]
    let parent: TitledLibraryParent

    private let parentID: String?

    init(library: BaseItemDto) {
        let title = L10n.latestWithString(library.displayTitle)

        self.parent = .init(title: title, id: library.id ?? title)
        self.libraryItemTypes = library.supportedItemTypes
        self.parentID = library.id
    }

    func retrievePage(
        environment: Empty,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = Paths.GetLatestMediaParameters()
        parameters.enableUserData = true
        parameters.fields = PosterSubtitleField.itemFields
        parameters.limit = pageState.pageSize
        parameters.parentID = parentID
        parameters.userID = pageState.userSession.user.id

        let request = Paths.getLatestMedia(parameters: parameters)
        let response = try await pageState.userSession.client.send(request)

        return try pageState.items(from: response)
    }
}
