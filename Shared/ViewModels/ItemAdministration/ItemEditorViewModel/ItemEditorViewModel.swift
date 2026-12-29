//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import OrderedCollections

@MainActor
@Observable
@StatefulObservable
class ItemEditorViewModel: ViewModel {

    @CasePathable
    enum Action {

        case delete
        case refreshItem
        case refreshMetadata(
            metadataRefreshMode: MetadataRefreshMode,
            imageRefreshMode: MetadataRefreshMode,
            replaceMetadata: Bool,
            replaceImages: Bool,
            regenerateTrickplay: Bool
        )
        case update(BaseItemDto)

        var transition: Transition {
            switch self {
            case .delete, .update, .refreshItem, .refreshMetadata:
                .background(.updating)
            }
        }
    }

    enum BackgroundState {

        case updating
    }

    enum Event {

        case deleted
        case error
        case metadataRefreshStarted
        case updated
    }

    enum State {

        case initial
        case error
    }

    private var sharedItem: SharedBaseItem

    var isItemUnavailable: Bool {
        sharedItem.entry.value == nil
    }

    var item: BaseItemDto {
        get { sharedItem.wrappedValue }
        set { sharedItem.wrappedValue = newValue }
    }

    init(item: BaseItemDto) {
        self.sharedItem = .init(wrappedValue: item)
        super.init()
    }

    @Function(\Action.Cases.delete)
    private func _delete() async throws {
        guard let itemID = item.id else { return }

        let request = Paths.deleteItem(itemID: itemID)
        _ = try await send(request)

        userSession?.items.delete(id: itemID)
        events.send(.deleted)
    }

    @Function(\Action.Cases.refreshMetadata)
    private func _refreshMetadata(
        _ metadataRefreshMode: MetadataRefreshMode,
        _ imageRefreshMode: MetadataRefreshMode,
        _ replaceMetadata: Bool,
        _ replaceImages: Bool,
        _ regenerateTrickplay: Bool
    ) async throws {
        guard let itemId = item.id else { return }

        var parameters = Paths.RefreshItemParameters()
        parameters.metadataRefreshMode = metadataRefreshMode
        parameters.imageRefreshMode = imageRefreshMode
        parameters.isReplaceAllMetadata = replaceMetadata
        parameters.isReplaceAllImages = replaceImages
        parameters.isRegenerateTrickplay = regenerateTrickplay

        let request = Paths.refreshItem(
            itemID: itemId,
            parameters: parameters
        )
        _ = try await send(request)

        events.send(.metadataRefreshStarted)

        // Fall back to one refresh if the server doesn't report the library change over its socket
        try await Task.sleep(for: .seconds(5))
        await refreshItem()
    }

    @Function(\Action.Cases.update)
    private func _update(_ newItem: BaseItemDto) async throws {
        try await updateItem(newItem)
    }

    @Function(\Action.Cases.refreshItem)
    private func _refreshItem() async throws {
        sharedItem.projectedValue = try await requireUserSession().getFullItem(item)
        events.send(.updated)
    }

    // TODO: call update(_:) instead

    func updateItem(_ newItem: BaseItemDto) async throws {
        guard let itemId = item.id else { return }

        let session = try requireUserSession()
        var updateItem = newItem
        updateItem.trickplay = nil

        let request = Paths.updateItem(itemID: itemId, updateItem)
        _ = try await send(request)
        try session.items.acceptMetadataDraft(newItem)

        await refreshItem()
    }
}
