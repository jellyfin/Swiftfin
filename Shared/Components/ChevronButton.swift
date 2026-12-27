//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// TODO: possibly consolidate with ListRow

struct ChevronButton<Label: View>: View {

    @Environment(\.isEditing)
    private var isEditing

    private let action: () -> Void
    private let isExternal: Bool
    private let label: Label

    @ContentBuilder
    var body: some View {
        Button(action: action) {
            HStack {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isEditing {
                    ListRowCheckbox()
                } else {
                    Image(systemName: isExternal ? "arrow.up.forward" : "chevron.right")
                        .font(.body)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary, .secondary)
    }
}

extension ChevronButton {

    init(
        external: Bool = false,
        action: @escaping () -> Void,
        @ContentBuilder label: () -> Label
    ) {
        self.action = action
        self.isExternal = external
        self.label = label()
    }
}

extension ChevronButton where Label == Text {

    init(
        _ title: some Displayable,
        external: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            external: external,
            action: action
        ) {
            title.displayText
        }
    }
}

extension ChevronButton where Label == ChevronButtonValueContent<Text, Text> {

    init(
        _ title: some Displayable,
        content: some Displayable,
        external: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            external: external,
            action: action
        ) {
            ChevronButtonValueContent {
                title.displayText
            } value: {
                content.displayText
            }
        }
    }
}

extension ChevronButton {

    init<Value: View>(
        _ title: some Displayable,
        external: Bool = false,
        action: @escaping () -> Void,
        @ContentBuilder content: @escaping () -> Value
    ) where Label == ChevronButtonValueContent<Text, Value> {
        self.init(
            external: external,
            action: action
        ) {
            ChevronButtonValueContent {
                title.displayText
            } value: {
                content()
            }
        }
    }
}

extension ChevronButton where Label == ChevronButtonLabelContent<SwiftUI.Label<Text, Image>> {

    init(
        _ title: some Displayable,
        systemName: String,
        external: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            external: external,
            action: action
        ) {
            ChevronButtonLabelContent {
                SwiftUI.Label(title, systemImage: systemName)
            }
        }
    }

    init(
        _ title: some Displayable,
        image: ImageResource,
        external: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            external: external,
            action: action
        ) {
            ChevronButtonLabelContent {
                SwiftUI.Label { title.displayText } icon: { Image(image) }
            }
        }
    }
}

extension ChevronButton where Label == ChevronButtonValueContent<SwiftUI.Label<Text, Image>, Text> {

    init(
        _ title: some Displayable,
        content: some Displayable,
        systemName: String,
        external: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            external: external,
            action: action
        ) {
            ChevronButtonValueContent {
                SwiftUI.Label(title, systemImage: systemName)
            } value: {
                content.displayText
            }
        }
    }
}

struct ChevronButtonValueContent<Label: View, Value: View>: View {

    private let label: Label
    private let value: Value

    init(
        @ContentBuilder label: @escaping () -> Label,
        @ContentBuilder value: @escaping () -> Value
    ) {
        self.label = label()
        self.value = value()
    }

    @ContentBuilder
    var body: some View {
        HStack {
            label
                .labelStyle(.listRow)
                .frame(maxWidth: .infinity, alignment: .leading)

            value
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ChevronButtonLabelContent<Label: View>: View {

    private let label: Label

    init(@ContentBuilder label: @escaping () -> Label) {
        self.label = label()
    }

    @ContentBuilder
    var body: some View {
        label
            .labelStyle(.listRow)
    }
}

extension LabelStyle where Self == ListRowLabelStyle {

    static var listRow: Self {
        ListRowLabelStyle()
    }
}

struct ListRowLabelStyle: LabelStyle {

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .fontWeight(.bold)
                .foregroundStyle(.primary)
        }
    }
}
