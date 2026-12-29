//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct InlineFormNavigation<Root: View>: View {

    private struct Page: Identifiable {

        let id = UUID()
        let route: NavigationRoute
    }

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Environment(\.router)
    private var router

    @State
    private var path: [Page] = []
    @State
    private var departing: Page?
    @State
    private var visibleID: Page.ID?
    @State
    private var settledID: Page.ID?

    @ContentBuilder
    let root: () -> Root

    private var isTransitioning: Bool {
        visibleID != settledID || departing != nil
    }

    private var pages: [Page] {
        guard let departing else { return path }

        return path + [departing]
    }

    @ContentBuilder
    var body: some View {
        ZStack {
            page(id: nil, content: root)

            ForEach(pages) { entry in
                page(id: entry.id) {
                    entry.route
                        .destination
                        .trackingFrame(for: .layoutContainer)
                        .removingViewContext(.isTabRoot)
                }
                .onAppear {
                    guard path.last?.id == entry.id else { return }

                    visibleID = entry.id
                }
            }
        }
        .onExitCommand(perform: path.isEmpty ? nil : pop)
        .task(id: visibleID) {
            guard isTransitioning else { return }

            let duration = InlineFormPosition.duration(reduceMotion: reduceMotion)
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }

            settledID = visibleID
            departing = nil
        }
    }

    private func pop() {
        guard let page = path.popLast() else { return }

        departing = visibleID == page.id ? page : nil
        visibleID = path.last?.id
    }

    private func pageRouter(id: Page.ID?) -> NavigationCoordinator.Router {
        .init(
            navigationCoordinator: router.navigationCoordinator,
            isRootOfPath: id == nil,
            push: { route in
                guard path.last?.id == id else { return }
                guard case .push = route.transitionStyle else {
                    router.route(to: route, in: route.namespace)
                    return
                }

                departing = nil
                path.append(Page(route: route))
            },
            dismiss: id == nil ? nil : {
                guard path.last?.id == id else { return }

                pop()
            }
        )
    }

    @ContentBuilder
    private func page(
        id: Page.ID?,
        @ContentBuilder content: () -> some View
    ) -> some View {
        let isActive = visibleID == id
        let isPresented = isActive || settledID == id || (departing != nil && departing?.id == id)
        let topID = departing?.id ?? path.last?.id
        let position: InlineFormPosition = isActive ? .current : (topID == id ? .next : .previous)

        content()
            .environment(\.router, pageRouter(id: id))
            .environment(\.inlineFormPosition, position)
            .environment(\.inlineFormTransitioning, isPresented && isTransitioning)
            .disabled(!isActive)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .opacity(isPresented ? 1 : 0)
            .transition(.identity)
    }
}

enum InlineFormPosition: CGFloat {

    case previous = -1
    case current = 0
    case next = 1

    static func duration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0.2 : 0.6
    }
}

extension EnvironmentValues {

    @Entry
    var inlineFormPosition: InlineFormPosition?

    @Entry
    var inlineFormTransitioning = false
}
