//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import FactoryKit
import Foundation
import IdentifiedCollections
import JellyfinAPI
import SwiftUI

let defaultPagingLibraryPageSize = 50

@Observable
@StatefulObservable(conformances: [WithRefresh.self])
class PagingLibraryViewModel<Library: PagingLibrary>: ViewModel, Identifiable {

    typealias Background = _BackgroundActions
    typealias Element = Library.Element
    typealias PageElement = Library.PageElement
    typealias Environment = Library.Environment

    @CasePathable
    enum Action {

        case refresh
        case getNextPage
        case getRandomItem
        case getNextSearchPage
        case search(query: String)

        case _actuallyGetNextPage

        var transition: Transition {
            switch self {
            case .refresh:
                .to(.refreshing, then: .content)
                    .whenBackground(.refreshing)

            case .getNextPage:
                .none

            case .getRandomItem:
                .background(.gettingRandomItem)

            case .getNextSearchPage:
                .background(.gettingNextSearchPage)

            case .search:
                .background(.searching)
                    .onRepeat(.cancel)

            case ._actuallyGetNextPage:
                .background(.gettingNextPage)
            }
        }
    }

    enum BackgroundState {

        case refreshing
        case gettingNextPage
        case gettingRandomItem
        case gettingNextSearchPage
        case searching
    }

    enum Event {

        case error
        case gotRandomItem(Element)
    }

    enum State {

        case content
        case error
        case initial
        case refreshing
    }

    @ObservationIgnored
    private var storeRefreshTask: AnyCancellable?

    nonisolated let id: String
    let library: Library
    let pageSize: Int
    private let refreshesForStoreChanges: Bool

    /// Retains records held weakly by the session store.
    private(set) var elements: IdentifiedArrayOf<Element>

    var environment: Environment {
        didSet {
            guard environment != oldValue else { return }

            generation += 1
            searchGeneration += 1
            storeRefreshTask?.cancel()
            storeRefreshTask = nil
            hasPendingStoreRefresh = false
            core.cancelAll()
            elements.removeAll()
            searchElements.removeAll()
            nextOffset = 0
            nextSearchOffset = 0
            hasNextPage = library.hasNextPage
            hasNextSearchPage = false
        }
    }

    private var generation = 0
    private var hasNextPage: Bool
    private var hasNextSearchPage: Bool
    private var hasPendingStoreRefresh = false
    private var isInvalidated = false
    private var lastStoreRefresh = Date.distantPast
    private var nextOffset = 0
    private var nextSearchOffset = 0
    private(set) var searchElements: IdentifiedArrayOf<Element>
    private var searchGeneration = 0

    var searchQuery: String = "" {
        didSet {
            guard searchQuery.nilIfBlank != oldValue.nilIfBlank,
                  !isInvalidated
            else { return }

            searchGeneration += 1
            hasNextSearchPage = false
            searchElements.removeAll()
            nextSearchOffset = 0

            core.cancel(action: \.search)
            core.cancel(action: \.getNextSearchPage)
        }
    }

    var displayedElements: IdentifiedArrayOf<Element> {
        isSearchActive ? searchElements : elements
    }

    var isSearchActive: Bool {
        normalizedSearchQuery.isNotEmpty
    }

    var isSearchSupported: Bool {
        searchableLibrary != nil
    }

    private var normalizedSearchQuery: String {
        searchQuery.nilIfBlank ?? ""
    }

    private var searchableLibrary: any SearchablePagingLibrary<Element, Environment, PageElement>? {
        library as? any SearchablePagingLibrary<Element, Environment, PageElement>
    }

    init(
        library: Library,
        pageSize: Int = defaultPagingLibraryPageSize,
        refreshesForStoreChanges: Bool = true,
        userSession: UserSession? = Container.shared.currentUserSession()
    ) {
        self.elements = IdentifiedArray([], uniquingIDsWith: { existing, _ in existing })
        self.environment = library.environment ?? .default
        self.hasNextPage = library.hasNextPage
        self.hasNextSearchPage = false
        self.id = library.parent.pagingLibraryID
        self.library = library
        self.pageSize = pageSize
        self.refreshesForStoreChanges = refreshesForStoreChanges
        self.searchElements = IdentifiedArray([], uniquingIDsWith: { existing, _ in existing })

        super.init()
        self.userSession = userSession

        userSession?.items
            .changes
            .sink { [weak self] change in
                guard let self else { return }

                switch change {
                case let .updated(update):
                    // Confirmed progress can move items into or out of filtered collections
                    if update.userDataChanged,
                       self.library.shouldRefreshForUserDataChange(environment: self.environment) {
                        self.reconcileMembership(withID: update.itemID)
                        self.scheduleRefreshForStoreChange()
                    }

                case .libraryChanged:
                    self.scheduleRefreshForStoreChange()

                case let .deleted(id):
                    let removed = self.removeElements { self.matchesItemID($0.id, id) }

                    // Deleting an unloaded row can still shift server page offsets
                    if removed || self.library.hasNextPage {
                        self.scheduleRefreshForStoreChange()
                    }

                case .invalidated:
                    self.invalidateItems()
                }
            }
            .store(in: &cancellables)

        DebouncedObservation.observe(
            { [weak self] in
                self?.normalizedSearchQuery
            },
            for: .milliseconds(350)
        ) { [weak self] query in
            guard let self, let query, !isInvalidated, query.isNotEmpty else { return }

            core.cancel(action: \.search)
            search(query: query)
        }
        .store(in: &cancellables)
    }

    func refreshForEnvironmentChange() {
        refresh()

        if isSearchActive {
            core.cancel(action: \.search)
            search(query: normalizedSearchQuery)
        }
    }

    private func reconcileMembership(withID id: String) {
        _ = removeElements { element in
            matchesItemID(element.id, id) && !library.includes(element, environment: environment)
        }
    }

    private func removeElements(where shouldRemove: (Element) -> Bool) -> Bool {
        var removed = false

        if elements.contains(where: shouldRemove) {
            elements.removeAll(where: shouldRemove)
            removed = true
        }

        if searchElements.contains(where: shouldRemove) {
            searchElements.removeAll(where: shouldRemove)
            removed = true
        }

        return removed
    }

    private func matchesItemID(_ elementID: Element.ID, _ itemID: String) -> Bool {
        (elementID as? ItemEntry.ID)?.itemID == itemID ||
            (elementID as? String) == itemID || (elementID as? String?) == itemID
    }

    private func invalidateItems() {
        generation += 1
        searchGeneration += 1
        isInvalidated = true
        storeRefreshTask?.cancel()
        storeRefreshTask = nil
        hasPendingStoreRefresh = false
        elements.removeAll()
        searchElements.removeAll()
        nextOffset = 0
        nextSearchOffset = 0
        hasNextPage = false
        hasNextSearchPage = false
        cancel()
    }

    private func materialize(_ response: [PageElement], pageState: LibraryPageState) throws -> [Element] {
        try library.materialize(response, pageState: pageState).filter { library.includes($0, environment: environment) }
    }

    private func scheduleRefreshForStoreChange() {
        guard !isInvalidated, refreshesForStoreChanges else { return }

        hasPendingStoreRefresh = true

        guard storeRefreshTask == nil else { return }

        // Coalesce store changes and space automatic refreshes at least five seconds apart
        let delay = max(0.35, 5 - Date.now.timeIntervalSince(lastStoreRefresh))

        storeRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))

            guard !Task.isCancelled, let self, !self.isInvalidated else { return }

            self.hasPendingStoreRefresh = false

            await self.background.refresh()

            guard !Task.isCancelled else { return }

            if self.isSearchActive {
                self.core.cancel(action: \.search)
                await self.search(query: self.normalizedSearchQuery)
            }

            guard !Task.isCancelled else { return }

            self.lastStoreRefresh = Date.now
            self.storeRefreshTask = nil

            // Changes received during this refresh need another pass
            if self.hasPendingStoreRefresh {
                self.scheduleRefreshForStoreChange()
            }
        }
        .asAnyCancellable()
    }

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        guard !isInvalidated else { return }

        core.cancel(action: \.getNextPage)
        core.cancel(action: \._actuallyGetNextPage)
        generation += 1
        hasNextPage = true
        nextOffset = 0

        if !StateTask.isBackground {
            elements.removeAll()
        }

        try await loadPage(replacing: true)
    }

    @Function(\Action.Cases.getNextPage)
    private func _getNextPage() async throws {
        guard hasNextPage, !isInvalidated, !background.is(.refreshing) else { return }

        await _actuallyGetNextPage()
    }

    @Function(\Action.Cases._actuallyGetNextPage)
    private func __actuallyGetNextPage() async throws {
        guard hasNextPage, !isInvalidated, !background.is(.refreshing) else { return }

        try await loadPage(replacing: false)
    }

    private func loadPage(replacing: Bool) async throws {
        let requestGeneration = generation
        var replacing = replacing

        while !Task.isCancelled, !isInvalidated {
            let offset = replacing ? 0 : nextOffset
            let page = try pageState(offset: offset, pageSize: pageSize)
            let response = try await library.retrievePage(environment: environment, pageState: page)

            // Reject stale pages before their patches can change shared records
            guard !Task.isCancelled,
                  requestGeneration == generation,
                  !isInvalidated,
                  replacing || offset == nextOffset else { return }

            try page.userSession.items.validate()
            let previousCount = replacing ? 0 : elements.count

            let items = try IdentifiedArray(
                materialize(response, pageState: page),
                uniquingIDsWith: { existing, _ in existing }
            )

            let progress = page.progress(returnedCount: response.count)
            nextOffset = progress.nextOffset
            hasNextPage = library.hasNextPage && progress.hasNextPage

            if replacing {
                elements = items
                replacing = false
            } else {
                elements.append(contentsOf: items.filter { elements[id: $0.id] == nil })
            }

            // Continue paging when filtered or duplicate rows add no visible items
            guard elements.count == previousCount, hasNextPage else { return }
        }
    }

    @Function(\Action.Cases.search)
    private func _search(_ query: String) async throws {
        guard !isInvalidated, query == normalizedSearchQuery else { return }

        core.cancel(action: \.getNextSearchPage)
        nextSearchOffset = 0
        searchElements.removeAll()

        guard query.isNotEmpty,
              searchableLibrary != nil
        else {
            hasNextSearchPage = false
            return
        }

        searchGeneration += 1
        hasNextSearchPage = true
        try await retrieveNextSearchPage(query: query)
    }

    @Function(\Action.Cases.getNextSearchPage)
    private func _getNextSearchPage() async throws {
        guard isSearchActive,
              hasNextSearchPage,
              !background.is(.searching)
        else { return }

        try await retrieveNextSearchPage(query: normalizedSearchQuery)
    }

    private func retrieveNextSearchPage(query: String) async throws {
        guard let searchableLibrary,
              hasNextSearchPage
        else { return }

        let requestGeneration = searchGeneration

        while !Task.isCancelled, !isInvalidated {
            let offset = nextSearchOffset
            let page = try pageState(offset: offset, pageSize: pageSize)

            let response = try await searchableLibrary.retrieveSearchPage(
                query: query,
                environment: environment,
                pageState: page
            )

            // A changed query must not publish its previous search results to the store
            guard !Task.isCancelled,
                  query == normalizedSearchQuery,
                  requestGeneration == searchGeneration,
                  offset == nextSearchOffset,
                  !isInvalidated
            else { return }

            try page.userSession.items.validate()
            let previousCount = searchElements.count

            let items = try IdentifiedArray(
                materialize(response, pageState: page),
                uniquingIDsWith: { existing, _ in existing }
            )

            let progress = page.progress(returnedCount: response.count)
            nextSearchOffset = progress.nextOffset
            hasNextSearchPage = progress.hasNextPage
            searchElements.append(contentsOf: items.filter { searchElements[id: $0.id] == nil })

            guard searchElements.count == previousCount, hasNextSearchPage else { return }
        }
    }

    @Function(\Action.Cases.getRandomItem)
    private func _getRandomItem() async throws {
        let requestGeneration = generation
        let randomElement: Element?

        if let randomLibrary = library as? any WithRandomElementLibrary<Element, Environment, PageElement> {
            let page = try pageState(offset: 0, pageSize: 1)
            let value = try await randomLibrary.retrieveRandomElement(environment: environment, pageState: page)
            guard !Task.isCancelled, requestGeneration == generation, !isInvalidated else { return }

            try page.userSession.items.validate()
            randomElement = try value.flatMap { try materialize([$0], pageState: page).first }
        } else {
            randomElement = elements.randomElement()
        }

        guard !Task.isCancelled, let randomElement else { return }

        events.send(.gotRandomItem(randomElement))
    }

    private func pageState(offset: Int, pageSize: Int) throws -> LibraryPageState {
        try .init(
            pageOffset: offset,
            pageSize: pageSize,
            userSession: requireUserSession()
        )
    }
}

extension PagingLibraryViewModel: @MainActor Displayable {

    var displayText: Text {
        library.parent.displayText
    }
}

extension PagingLibraryViewModel where Element: LibraryElement {

    var libraryStyleOptions: LibraryStyleOptions {
        library.resolvedLibraryStyleOptions(
            environment: environment,
            elements: displayedElements
        )
    }
}
