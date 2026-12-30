//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Foundation
import JellyfinAPI

@MainActor
@Observable
@StatefulObservable
class ItemComponentEditorViewModel<Editor: ItemComponentEditor>: ViewModel {

    typealias Element = Editor.Element

    @CasePathable
    enum Action {

        case actuallySearch(String)
        case add([Element])
        case remove([Element])
        case reorder([Element])
        case search(String)

        var transition: Transition {
            switch self {
            case .add, .remove, .reorder:
                .background(.updating)
            case .search:
                .to(.initial)
            case .actuallySearch:
                .background(.searching)
            }
        }
    }

    enum BackgroundState {

        case updating
        case searching
    }

    enum Event {

        case error
        case updated
    }

    enum State {

        case initial
        case error
    }

    let editor: Editor
    private let searchQuery: CurrentValueSubject<String, Never> = .init("")

    private(set) var matches: [Element] = []
    private var sharedItem: SharedBaseItem

    var item: BaseItemDto {
        sharedItem.wrappedValue
    }

    init(editor: Editor, item: BaseItemDto) {
        self.editor = editor
        self.sharedItem = .init(wrappedValue: item)

        super.init()

        searchQuery
            .debounce(for: 0.5, scheduler: RunLoop.main)
            .sink { [weak self] query in
                guard let self else { return }

                if query.isNotEmpty {
                    actuallySearch(query)
                } else {
                    matches = []
                }
            }
            .store(in: &cancellables)
    }

    @Function(\Action.Cases.search)
    private func _search(_ searchTerm: String) async throws {
        searchQuery.value = searchTerm

        await cancel()
    }

    @Function(\Action.Cases.actuallySearch)
    private func _actuallySearch(_ searchTerm: String) async throws {
        matches = try await editor.search(searchTerm, userSession: requireUserSession())
    }

    @Function(\Action.Cases.add)
    private func _add(_ elements: [Element]) async throws {
        try await updateItem(editor.adding(elements, to: item))
        editor.didAdd(elements)
    }

    @Function(\Action.Cases.remove)
    private func _remove(_ elements: [Element]) async throws {
        try await updateItem(editor.removing(elements, from: item))
    }

    @Function(\Action.Cases.reorder)
    private func _reorder(_ elements: [Element]) async throws {
        try await updateItem(editor.reordering(elements, in: item))
    }

    private func updateItem(_ newItem: BaseItemDto) async throws {
        guard let itemID = item.id else { return }

        let session = try requireUserSession()
        var updateItem = newItem
        updateItem.trickplay = nil

        let request = Paths.updateItem(itemID: itemID, updateItem)
        _ = try await send(request)
        try session.items.acceptMetadataDraft(newItem)

        sharedItem.projectedValue = try await session.getFullItem(item)
        events.send(.updated)
    }
}
