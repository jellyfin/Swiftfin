//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI

struct ItemCollectionsLibrary: BaseItemKindLibrary {

    let hasNextPage = false

    let itemID: String
    let libraryItemTypes: [BaseItemKind] = [.boxSet]
    let parent: TitledLibraryParent = .init(displayTitle: L10n.collections, id: "item-collections")

    func retrievePage(
        environment: Empty,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = Paths.GetItemCollectionsParameters()
        parameters.fields = PosterSubtitleField.itemFields
        parameters.userID = pageState.userSession.user.id

        let request = Paths.getItemCollections(
            itemID: itemID,
            parameters: parameters
        )
        let response = try await pageState.userSession.client.send(request)

        return try pageState.items(from: response)
    }
}
