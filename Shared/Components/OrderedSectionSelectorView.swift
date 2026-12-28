//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct OrderedSectionSelectorView<Element: Displayable & Hashable>: View {

    @State
    private var editMode: EditMode = .inactive
    @State
    private var selection: [Element]

    private let selectionBinding: Binding<[Element]>
    private let sources: [Element]
    private let removable: Set<Element>
    private let title: String

    init(
        _ title: String,
        selection: Binding<[Element]>,
        sources: [Element],
        removable: [Element]? = nil
    ) {
        self._selection = State(initialValue: selection.wrappedValue)
        self.selectionBinding = selection
        self.sources = sources
        self.removable = Set(removable ?? sources)
        self.title = title
    }

    @ContentBuilder
    private var editButton: some View {
        Button(editMode.isEditing ? L10n.done : L10n.edit) {
            editMode = editMode.isEditing ? .inactive : .active
        }
        #if os(iOS)
        .backport
            .buttonStyle(.glass)
            .controlSize(.small)
        #endif
    }

    @ContentBuilder
    private func label(for element: Element) -> some View {
        if let imageable = element as? SystemImageable {
            #if os(tvOS)
            HStack(spacing: 18) {
                Image(systemName: imageable.systemImage)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 48)
                    .accessibilityHidden(true)

                element.displayText
            }
            #else
            Label(element, systemImage: imageable.systemImage)
                .symbolRenderingMode(.monochrome)
            #endif
        } else {
            element.displayText
        }
    }

    @ContentBuilder
    private func row(for element: Element, isSelected: Bool) -> some View {
        let canToggle = removable.contains(element)

        if UIDevice.isTV, editMode.isEditing {
            label(for: element)
                .foregroundStyle(.white)
                .colorMultiply(Color(white: 0.5))
        } else {
            Button {
                guard canToggle else { return }

                selection.toggle(element)

                UIDevice.impact(.light)
            } label: {
                LabeledContent {
                    if !editMode.isEditing, canToggle {
                        Image(systemName: isSelected ? "minus.circle.fill" : "plus.circle.fill")
                            .foregroundStyle(isSelected ? Color.red : Color.green)
                    }
                } label: {
                    label(for: element)
                }
            }
            .disabled(editMode.isEditing)
            .foregroundStyle(.primary, .secondary)
        }
    }

    @ContentBuilder
    private func section(
        _ title: String,
        isEmpty: Bool,
        @ContentBuilder rows: () -> some View
    ) -> some View {
        if !isEmpty {
            Section(title) {
                rows()
            }
        } else if !UIDevice.isTV {
            Section(title) {
                Text(L10n.none)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ContentBuilder
    private var sections: some View {
        let selected = Set(selection)
        let disabled = sources.filter { removable.contains($0) && !selected.contains($0) }

        section(L10n.enabled, isEmpty: selection.isEmpty) {
            ForEach(selection, id: \.self) { element in
                row(for: element, isSelected: true)
            }
            .onMove {
                selection.move(fromOffsets: $0, toOffset: $1)
            }
        }

        section(L10n.disabled, isEmpty: disabled.isEmpty) {
            ForEach(disabled, id: \.self) { element in
                row(for: element, isSelected: false)
            }
        }
    }

    @ContentBuilder
    var body: some View {
        Group {
            #if os(tvOS)
            SelectorForm(
                title: title.displayText,
                systemImage: "list.bullet",
                hasOptions: selection.isNotEmpty || !removable.isEmpty,
                isActionEnabled: selection.count > 1
            ) {
                sections
            } action: {
                editButton
            }
            #else
            Form {
                sections
            }
            .toolbarTitleDisplayMode(.inline)
            .navigationTitle(title)
            .toolbar {
                editButton
            }
            #endif
        }
        .environment(\.editMode, $editMode)
        .onChange(of: selection) {
            selectionBinding.wrappedValue = selection
        }
        .animation(.linear(duration: 0.2), value: selection)
        .animation(.linear(duration: 0.2), value: editMode)
    }
}
