//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Engine
import JellyfinAPI
import SwiftUI

struct PillGroup<Element: Displayable>: ContentGroup {

    private let action: (Router.Wrapper, Element) -> Void
    private let elements: [Element]
    private let title: Text?
    let id: String

    var _shouldBeResolved: Bool {
        elements.isNotEmpty
    }

    init(
        title: Text? = nil,
        id: String,
        elements: [Element],
        action: @escaping (Router.Wrapper, Element) -> Void
    ) {
        self.action = action
        self.id = id
        self.elements = elements
        self.title = title
    }

    func body(with viewModel: Empty) -> Body {
        Body(
            action: action,
            elements: elements,
            title: title
        )
    }

    struct Body: View {

        @AdaptiveLayout
        private var viewLayout

        @Router
        private var router

        let action: (Router.Wrapper, Element) -> Void
        let elements: [Element]
        let title: Text?

        @ContentBuilder
        var body: some View {
            ContentGroupSection {
                ScrollView(.horizontal) {
                    HStack(spacing: viewLayout.itemSpacing) {
                        ForEach(elements) { element in
                            Button {
                                action(router, element)
                            } label: {
                                if let imageable = element as? SystemImageable {
                                    Label(element, systemImage: imageable.systemImage)
                                } else {
                                    element.displayText
                                }
                            }
                            .foregroundStyle(.primary, .secondary)
                        }
                    }
                    .labelStyle(.leadingIcon)
                    .buttonStyle(.capsule)
                    .edgePadding(.horizontal)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            } header: {
                if let title, !title.isEmpty {
                    title
                        .font(.title2)
                        .fontWeight(.semibold)
                        .accessibility(addTraits: [.isHeader])
                        .edgePadding(.horizontal)
                }
            }
            .focusSection()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title ?? Text(verbatim: ""))
        }
    }
}
