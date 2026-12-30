//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum SelectorType {

    case single
    case multi
}

struct SelectorView<Element: Displayable & Hashable>: View {

    @Binding
    var selection: [Element]

    let sources: [Element]
    let type: SelectorType

    @ContentBuilder
    var body: some View {
        let selected = Set(selection)

        ForEach(sources, id: \.self) { element in
            let isSelected = selected.contains(element)

            Button {
                switch type {
                case .single:
                    if !isSelected || selection.count != 1 {
                        selection = [element]
                    }

                case .multi:
                    selection.toggle(element)
                }
            } label: {
                HStack {
                    element.displayText
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if isSelected {
                        ListRowCheckbox()
                            .isEditing(true)
                            .isSelected(true)
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(.primary, .secondary)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}
