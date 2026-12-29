//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct SliderInteractionModifier<Value: BinaryFloatingPoint>: ViewModifier {

    let binding: () -> Binding<Value>
    let total: Value
    let isScrollingEnabled: Bool
    let onEditingChanged: (Bool) -> Void
    let onEditingCancelled: () -> Void
    let onFocusChanged: (Bool) -> Void

    @ContentBuilder
    func body(content: Content) -> some View {
        SliderContainerRepresentable(
            binding: binding,
            total: total,
            isScrollingEnabled: isScrollingEnabled,
            onEditingChanged: onEditingChanged,
            onEditingCancelled: onEditingCancelled,
            onFocusChanged: onFocusChanged
        )
        .overlay {
            content
                .allowsHitTesting(false)
        }
    }
}

private struct SliderContainerRepresentable<Value: BinaryFloatingPoint>: PlatformViewRepresentable {

    let binding: () -> Binding<Value>
    let total: Value
    let isScrollingEnabled: Bool
    let onEditingChanged: (Bool) -> Void
    let onEditingCancelled: () -> Void
    let onFocusChanged: (Bool) -> Void

    func makeUIView(context: Context) -> UISliderContainer<Value> {
        UISliderContainer(
            binding: binding,
            total: total,
            isScrollingEnabled: isScrollingEnabled,
            onEditingChanged: onEditingChanged,
            onEditingCancelled: onEditingCancelled,
            onFocusChanged: onFocusChanged
        )
    }

    static func dismantleUIView(_ uiView: UISliderContainer<Value>, coordinator: ()) {
        uiView.stopDecelerating()
    }

    func updateUIView(_ uiView: UISliderContainer<Value>, context: Context) {
        uiView.update(
            binding: binding,
            total: total,
            isScrollingEnabled: isScrollingEnabled,
            onEditingChanged: onEditingChanged,
            onEditingCancelled: onEditingCancelled,
            onFocusChanged: onFocusChanged
        )
    }
}
