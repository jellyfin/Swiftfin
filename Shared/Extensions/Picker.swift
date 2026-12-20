//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct _OptionalCaseIterablePickerContent<Element: CaseIterable & Displayable & Hashable>: View {

    let noneStyle: NoneStyle

    @ContentBuilder
    var body: some View {
        noneStyle.displayText
            .tag(nil as Element?)

        ForEach(Element.allCases.asArray, id: \.hashValue) {
            $0.displayText
                .tag($0 as Element?)
        }
    }
}

struct _CaseIterablePickerContent<Element: CaseIterable & Displayable & Hashable>: View {

    @ContentBuilder
    var body: some View {
        ForEach(Element.allCases.asArray, id: \.self) {
            $0.displayText
                .tag($0)
        }
    }
}

struct _OptionalSourcesPickerContent<Element: Identifiable & Displayable & Hashable, Data: RandomAccessCollection>: View
where Data.Element == Element {

    let sources: Data
    let noneStyle: NoneStyle?

    @ContentBuilder
    var body: some View {
        if let noneStyle {
            noneStyle.displayText
                .tag(nil as Element?)
        }

        ForEach(sources) { element in
            element.displayText
                .tag(element as Element?)
        }
    }
}

@MainActor
extension Picker where Label == Text {

    init<E: CaseIterable & Displayable & Hashable>(
        _ title: some Displayable,
        selection: Binding<E?>,
        noneStyle: NoneStyle = .text
    ) where SelectionValue == E?, Content == _OptionalCaseIterablePickerContent<E> {
        self.init(selection: selection) {
            _OptionalCaseIterablePickerContent<E>(noneStyle: noneStyle)
        } label: {
            title.displayText
        }
    }

    init(
        _ title: some Displayable,
        selection: Binding<SelectionValue>
    ) where SelectionValue: CaseIterable & Displayable & Hashable, Content == _CaseIterablePickerContent<SelectionValue> {
        self.init(selection: selection) {
            _CaseIterablePickerContent<SelectionValue>()
        } label: {
            title.displayText
        }
    }

    init<E: Displayable & Hashable & Identifiable, Data: RandomAccessCollection>(
        _ title: some Displayable,
        sources: Data,
        selection: Binding<E?>,
        noneStyle: NoneStyle? = .text
    ) where SelectionValue == E?, Content == _OptionalSourcesPickerContent<E, Data>, Data.Element == E {
        self.init(selection: selection) {
            _OptionalSourcesPickerContent(sources: sources, noneStyle: noneStyle)
        } label: {
            title.displayText
        }
    }
}
