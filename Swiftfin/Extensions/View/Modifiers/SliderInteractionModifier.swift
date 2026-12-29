//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// TODO: change "damping" behavior
//       - change to be based on given stride of `Value`
//         to translation diff step

struct SliderInteractionModifier<Value: BinaryFloatingPoint>: ViewModifier {

    let binding: () -> Binding<Value>

    @State
    private var contentSize: CGSize = .zero
    @State
    private var gestureTranslation: CGPoint = .zero

    @State
    private var currentValueDampingStartTranslation: CGPoint = .zero
    @State
    private var currentValueDamping: Double = 1.0
    @State
    private var currentValueDampingStartValue: Value = .zero

    @GestureState
    private var isGestureActive = false
    @State
    private var isDragging = false

    @State
    private var hapticGenerator: UIImpactFeedbackGenerator = .init(style: .light)

    let total: Value
    let isScrollingEnabled: Bool
    let isEditing: Bool
    let translationBinding: Binding<CGPoint>
    let valueDamping: Double
    let gesturePadding: CGFloat
    let minimumDragDistance: CGFloat
    let onEditingChanged: (Bool) -> Void
    let onEditingCancelled: () -> Void

    private var gestureHeight: CGFloat {
        guard contentSize.height.isFinite else { return 0 }

        let height = contentSize.height + gesturePadding
        guard height.isFinite else { return 0 }

        return max(0, height)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isGestureActive) { _, active, _ in active = true }
            .onChanged { newValue in
                guard isScrollingEnabled,
                      contentSize.width.isFinite,
                      contentSize.width > 0,
                      newValue.location.x.isFinite,
                      newValue.location.y.isFinite
                else {
                    return
                }

                // The bound value can keep changing under a resting finger.
                guard isDragging || abs(newValue.translation.width) >= minimumDragDistance else { return }

                let value = binding()
                if !isDragging {
                    isDragging = true
                    onEditingChanged(true)

                    currentValueDamping = valueDamping
                    currentValueDampingStartTranslation = newValue.startLocation
                    currentValueDampingStartValue = value.wrappedValue
                }

                if valueDamping != currentValueDamping {
                    currentValueDamping = valueDamping
                    currentValueDampingStartTranslation = newValue.location
                    currentValueDampingStartValue = value.wrappedValue
                }

                gestureTranslation = CGPoint(
                    x: -newValue.translation.width,
                    y: -newValue.translation.height
                )

                let newTranslation = CGPoint(
                    x: (currentValueDampingStartTranslation.x - newValue.location.x) * currentValueDamping,
                    y: currentValueDampingStartTranslation.y - newValue.location.y
                )

                guard newTranslation.x.isFinite,
                      newTranslation.y.isFinite,
                      currentValueDampingStartValue.isFinite
                else {
                    return
                }

                let newProgress = currentValueDampingStartValue - Value(newTranslation.x / contentSize.width) * total
                guard newProgress.isFinite else { return }

                value.wrappedValue = clamp(newProgress, min: 0, max: total)
            }
            .onEnded { _ in
                guard isDragging else { return }

                isDragging = false
                onEditingChanged(false)
            }
    }

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .overlay {
                Color.clear
                    .allowsHitTesting(isScrollingEnabled)
                    .frame(height: gestureHeight)
                    .contentShape(Rectangle())
                    .highPriorityGesture(dragGesture)
            }
            .onChange(of: isGestureActive) {
                if !isGestureActive {
                    cancelEditing()
                }
            }
            .onDisappear { cancelEditing() }
            .trackingSize($contentSize)
            .onChange(of: isEditing ? binding().wrappedValue : nil) { previous, newValue in
                guard previous != nil, let newValue else { return }

                hapticGenerator.prepare()

                if newValue == 0 || newValue == total {
                    hapticGenerator.impactOccurred()
                }
            }
            .onChange(of: gestureTranslation) {
                if isEditing {
                    translationBinding.wrappedValue = gestureTranslation
                }
            }
            .onChange(of: isEditing) {
                if !isEditing {
                    translationBinding.wrappedValue = .zero
                    gestureTranslation = .zero
                }
            }
    }

    private func cancelEditing() {
        guard isDragging else { return }

        isDragging = false
        onEditingCancelled()
        onEditingChanged(false)
    }
}
