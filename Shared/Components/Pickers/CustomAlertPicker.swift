//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct CustomAlertPicker<Value: CaseIterable & Displayable & Hashable & RawRepresentable & Storable, CustomContent: View>: View
where Value.RawValue: Equatable {

    @State
    private var customValue: Value
    @State
    private var isPresentingCustomValue: Bool = false

    private let title: Text
    private let selection: Binding<Value>
    private let customTitle: Text
    private let customDescription: Text
    private let customContent: (Binding<Value>) -> CustomContent

    init(
        title: some Displayable,
        selection: Binding<Value>,
        customTitle: some Displayable,
        customDescription: some Displayable,
        @ContentBuilder customContent: @escaping (Binding<Value>) -> CustomContent
    ) {
        self._customValue = State(initialValue: selection.wrappedValue)
        self.title = title.displayText
        self.selection = selection
        self.customTitle = customTitle.displayText
        self.customDescription = customDescription.displayText
        self.customContent = customContent
    }

    private func matchingPreset(for value: Value) -> Value? {
        Value.allCases.first { $0.rawValue == value.rawValue }
    }

    private var pickerSelection: Binding<Value?> {
        Binding(
            get: { matchingPreset(for: selection.wrappedValue) ?? selection.wrappedValue },
            set: { value in
                if let value {
                    selection.wrappedValue = value
                } else {
                    customValue = selection.wrappedValue
                    isPresentingCustomValue = true
                }
            }
        )
    }

    @ContentBuilder
    private var picker: some View {
        Picker(selection: pickerSelection) {
            ForEach(Value.allCases.asArray, id: \.self) { value in
                value.displayText
                    .tag(value as Value?)
            }

            if matchingPreset(for: selection.wrappedValue) == nil {
                selection.wrappedValue
                    .displayText
                    .tag(selection.wrappedValue as Value?)
            }

            Divider()

            Text(L10n.custom)
                .tag(nil as Value?)
        } label: {
            title
        } currentValueLabel: {
            selection.wrappedValue.displayText
        }
    }

    @ContentBuilder
    private var content: some View {
        #if os(tvOS)
        ListRowMenu(title, subtitle: selection.wrappedValue) {
            picker
        }
        #else
        picker
        #endif
    }

    @ContentBuilder
    var body: some View {
        content
            .alert(customTitle, isPresented: $isPresentingCustomValue) {
                customContent($customValue)

                Button(L10n.cancel, role: .cancel) {}

                Button(L10n.ok) {
                    selection.wrappedValue = matchingPreset(for: customValue) ?? customValue
                }
            } message: {
                customDescription
            }
    }
}
