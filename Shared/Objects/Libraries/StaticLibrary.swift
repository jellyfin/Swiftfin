//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

struct StaticLibrary<Element: LibraryElement>: PagingLibrary {

    let elements: [Element]
    let hasNextPage: Bool = false
    let parent: TitledLibraryParent

    init(
        title: some Displayable,
        id: String,
        elements: [Element]
    ) {
        self.elements = elements
        self.parent = .init(title: title, id: id)
    }

    func retrievePage(
        environment: Empty,
        pageState: LibraryPageState
    ) async throws -> [Element] {
        elements
    }
}
