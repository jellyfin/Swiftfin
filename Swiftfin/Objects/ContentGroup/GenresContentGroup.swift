//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct GenresContentGroup: ContentGroup {

    let id: String
    let title: Text
    let viewModel: GenresContentGroupViewModel

    var _shouldBeResolved: Bool {
        viewModel.genres.isNotEmpty
    }

    init(id: String, title: some Displayable, configuration: GenresGroupConfiguration) {
        self.id = id
        self.title = title.displayText
        self.viewModel = .init(configuration: configuration)
    }

    @ContentBuilder
    func body(with viewModel: GenresContentGroupViewModel) -> some View {
        let parent = viewModel.configuration.parent
        let itemTypes = viewModel.itemTypes

        PillGroup(
            title: title,
            id: id,
            elements: viewModel.genres
        ) { router, genre in
            router.route(
                to: .library(
                    library: ItemLibrary(
                        parent: parent?.baseItem ?? BaseItemDto(name: genre),
                        filters: .init(
                            genres: [ItemGenre(stringLiteral: genre)],
                            itemTypes: itemTypes
                        ),
                        useRememberedFilters: false,
                        useRememberedGrouping: false
                    ),
                    title: genre.displayText
                )
            )
        }
        .body(with: .init())
    }
}

@Observable
@StatefulObservable(conformances: [WithRefresh.self])
final class GenresContentGroupViewModel: ViewModel, WithRefresh {

    typealias Background = _BackgroundActions

    @CasePathable
    enum Action {

        case refresh

        var transition: Transition {
            .background(.refreshing)
        }
    }

    enum BackgroundState {

        case refreshing
    }

    let configuration: GenresGroupConfiguration
    let itemTypes: [BaseItemKind]

    private(set) var genres: [String] = []

    init(configuration: GenresGroupConfiguration) {
        self.configuration = configuration
        self.itemTypes = configuration.itemTypes.isEmpty ? BaseItemKind.supportedCases : configuration.itemTypes
        super.init()
    }

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        let userSession = try requireUserSession()
        var parameters = Paths.GetGenresParameters()
        parameters.includeItemTypes = itemTypes
        parameters.parentID = configuration.parent?.id
        parameters.searchTerm = configuration.searchTerm
        parameters.userID = userSession.user.id

        try userSession.items.validate()
        let response = try await userSession.client.send(Paths.getGenres(parameters: parameters))
        try Task.checkCancellation()
        try userSession.items.validate()

        genres = (response.value.items ?? [])
            .compactMap(\.name)
            .uniqued { $0 }
    }
}
