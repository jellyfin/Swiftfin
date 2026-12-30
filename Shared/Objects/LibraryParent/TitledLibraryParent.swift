//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct TitledLibraryParent: LibraryParent {

    let displayText: Text
    let libraryType: BaseItemKind? = nil
    let pagingLibraryID: String

    var id: String? {
        pagingLibraryID
    }

    init(title: some Displayable, id: String) {
        self.displayText = title.displayText
        self.pagingLibraryID = id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(pagingLibraryID)
    }
}
