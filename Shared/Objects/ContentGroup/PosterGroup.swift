//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct PosterGroup<Library: PagingLibrary>: ContentGroup where Library.Element: LibraryElement, Library.Element: Poster {

    struct Environment: WithDefaultValue, WithViewContext {

        var isHeaderButtonEnabled: Bool = true
        var viewContext: ViewContext = .init()

        static var `default`: Self {
            .init()
        }
    }

    let displayText: Text
    let environment: Environment
    let id: String
    let library: Library
    let libraryStyleKey: StoredValues.Key<LibraryStyle>?
    let posterDisplayType: PosterDisplayType
    let posterSize: PosterDisplayType.Size
    let viewModel: PagingLibraryViewModel<Library>

    var _shouldBeResolved: Bool {
        viewModel.elements.isNotEmpty
    }

    init(
        id: String = UUID().uuidString,
        library: Library,
        title: any Displayable? = nil,
        posterDisplayType: PosterDisplayType = .portrait,
        posterSize: PosterDisplayType.Size = .small,
        libraryStyleKey: StoredValues.Key<LibraryStyle>? = nil,
        environment: Environment = .default
    ) {
        self.displayText = title?.displayText ?? library.parent.displayText
        self.environment = environment
        self.id = id
        self.library = library
        self.libraryStyleKey = libraryStyleKey
        self.posterDisplayType = posterDisplayType
        self.posterSize = posterSize
        self.viewModel = .init(library: library, pageSize: 20)
    }

    @ContentBuilder
    func body(with viewModel: PagingLibraryViewModel<Library>) -> some View {
        PosterHStackLibrarySection(
            group: self,
            viewModel: viewModel
        )
        .withViewContext(environment.viewContext)
    }
}
