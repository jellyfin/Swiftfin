//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Engine
import Foundation
import SwiftUI

struct PosterAccessibility {

    let labelComponents: [Text]
    let value: Text

    @ContentBuilder
    var label: some View {
        ForEach(labelComponents.indices, id: \.self) { index in
            labelComponents[index]
        }
    }

    init(label: some Displayable, value: some Displayable = "") {
        self.init(labels: [label], values: [value])
    }

    init(labels: [any Displayable?], values: [any Displayable?] = []) {
        let labels = Self.normalized(labels)
        self.labelComponents = labels.isEmpty ? [Text(L10n.unknown)] : labels
        self.value = Self.normalized(values).joined(separator: Text(verbatim: ", ")) ?? Text(verbatim: "")
    }

    private static func normalized(_ components: [any Displayable?]) -> [Text] {
        var labels: [Text] = []
        for case let component? in components {
            let text = component.displayText
            let label: Text
            if let verbatim = text.verbatim, text == Text(verbatim: verbatim) {
                let title = verbatim.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }

                label = Text(verbatim: title)
            } else {
                label = text
            }
            if !labels.contains(label) {
                labels.append(label)
            }
        }
        return labels
    }
}

private struct PosterAccessibilityModifier<Item: Poster>: ViewModifier {

    @Environment(\.posterConfiguration)
    private var posterConfiguration

    @Environment(\.isSelected)
    private var isSelected

    let item: Item

    @ContentBuilder
    func body(content: Content) -> some View {
        let description = item.posterAccessibility(configuration: posterConfiguration)

        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel { _ in
                description.label
            }
            .accessibilityValue(description.value)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {

    /// For buttons, apply to the label to preserve native button actions and traits.
    @ContentBuilder
    func posterAccessibility(for item: some Poster) -> some View {
        modifier(PosterAccessibilityModifier(item: item))
    }
}
