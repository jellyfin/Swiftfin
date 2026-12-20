//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct Stepper<Value: CustomStringConvertible & Strideable, Label: View>: View {

    @Binding
    private var value: Value

    #if os(tvOS)
    @State
    private var isPresented = false
    #endif

    private let valueText: ((Value) -> Text)?
    private let label: () -> Label
    private let range: ClosedRange<Value>
    private let step: Value.Stride
    private let title: String

    private var currentValue: Text {
        valueText?(value) ?? Text(verbatim: value.description)
    }

    init(
        _ title: String,
        value: Binding<Value>,
        in range: ClosedRange<Value>,
        step: Value.Stride = 1,
        valueText: ((Value) -> Text)? = nil,
        @ContentBuilder label: @escaping () -> Label
    ) {
        self._value = value
        self.valueText = valueText
        self.label = label
        self.range = range
        self.step = step
        self.title = title
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        #if os(tvOS)
        ChevronButton {
            isPresented = true
        } label: {
            label()
        }
        .accessibilityLabel(title, isEnabled: valueText != nil)
        .accessibilityValue(currentValue, isEnabled: valueText != nil)
        .sheet(isPresented: $isPresented) { adjustmentSheet }
        #else
        let control = SwiftUI.Stepper(value: $value, in: range, step: step, label: label)
        if let valueText {
            control.accessibilityRepresentation {
                SwiftUI.Stepper(title, value: $value, in: range, step: step)
                    .accessibilityValue(valueText(value))
            }
        } else {
            control
        }
        #endif
    }

    #if os(tvOS)
    // TODO: respond to swipes
    @ContentBuilder
    private var adjustmentSheet: some View {
        VStack(spacing: 8) {
            Text(title.localizedCapitalized)
                .font(.title3)
                .edgePadding(.bottom)

            HStack(spacing: 24) {
                Button(L10n.decrement, systemImage: "minus") {
                    value = max(range.lowerBound, value.advanced(by: -step))
                }
                .buttonStyle(.bordered)
                .enabled(value > range.lowerBound)
                .accessibilityValue(currentValue)

                currentValue
                    .font(.headline)
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(height: 80)
                    .frame(minWidth: 100)
                    .padding(.horizontal, 24)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.white.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                    )

                Button(L10n.increment, systemImage: "plus") {
                    value = min(range.upperBound, value.advanced(by: step))
                }
                .buttonStyle(.bordered)
                .enabled(value < range.upperBound)
                .accessibilityValue(currentValue)
            }
            .labelStyle(.iconOnly)
            .focusSection()

            Button {
                isPresented = false
            } label: {
                AlternateLayoutView {
                    Color.clear
                        .aspectRatio(3.5, contentMode: .fit)
                        .frame(height: 40)
                } content: {
                    Text(L10n.close)
                }
            }
            .edgePadding(.top)
        }
        .onAppear {
            value = min(max(value, range.lowerBound), range.upperBound)
        }
        .edgePadding()
    }
    #endif
}

extension Stepper where Label == Text {

    init(
        _ title: String,
        value: Binding<Value>,
        in range: ClosedRange<Value>,
        step: Value.Stride = 1
    ) {
        self.init(title, value: value, in: range, step: step) {
            Text(title)
        }
    }
}

extension Stepper where Label == LabeledContent<Text, Text> {

    init(
        _ title: String,
        value: Binding<Value>,
        in range: ClosedRange<Value>,
        step: Value.Stride = 1,
        valueText: @escaping (Value) -> Text
    ) {
        self.init(title, value: value, in: range, step: step, valueText: valueText) {
            LabeledContent(title) {
                valueText(value.wrappedValue).foregroundStyle(.secondary)
            }
        }
    }
}
