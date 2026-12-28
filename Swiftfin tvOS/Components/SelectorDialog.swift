//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
@_spi(Advanced) import SwiftUIIntrospect

struct SelectorForm<Rows: View, Action: View>: View {

    @Environment(\.inlineFormPosition)
    private var position

    let title: Text
    let systemImage: String
    let hasOptions: Bool
    let isActionEnabled: Bool
    @ContentBuilder
    let rows: Rows
    @ContentBuilder
    let action: Action

    @ContentBuilder
    var body: some View {
        if position != nil {
            Form(title, systemImage: systemImage) {
                rows
            } toolbar: {
                action.enabled(isActionEnabled)
            }
        } else {
            SelectorDialog(
                title: title,
                rows: hasOptions ? rows : nil,
                action: action,
                isActionEnabled: isActionEnabled
            )
        }
    }
}

private struct SelectorDialog<Rows: View, Action: View>: View {

    private enum FooterButton {

        case close
        case action
    }

    private static var maximumHeight: CGFloat { 640 }

    @Environment(\.dismiss)
    private var dismiss
    @Environment(\.layoutDirection)
    private var layoutDirection

    @FocusState
    private var focusedButton: FooterButton?
    @Namespace
    private var focusScope

    @State
    private var contentHeight = Self.maximumHeight
    @State
    private var sizeObserver = FormSizeObserver()

    let title: Text
    let rows: Rows?
    let action: Action
    let isActionEnabled: Bool

    @ContentBuilder
    var body: some View {
        VStack(spacing: 0) {
            title
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
                .padding(.top, 46)

            if let rows {
                list(rows)
            } else {
                Text(L10n.none)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 18)
                    .padding(.bottom, 36)
            }

            buttons
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 30)
        .frame(width: 586)
        .backport
        .glassEffect(.regular.interactive(false), in: .rect(cornerRadius: 64))
        .focusScope(focusScope)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.45).ignoresSafeArea())
        .presentationBackground(.clear)
        .onExitCommand {
            dismiss()
        }
    }

    @ContentBuilder
    private func list(_ rows: Rows) -> some View {
        Form {
            rows
        }
        .scrollClipDisabled()
        .contentMargins(.vertical, 0, for: .scrollContent)
        .introspect(.form, on: .tvOS(.v26...)) { table in
            table.remembersLastFocusedIndexPath = true

            sizeObserver.observe(table) { [contentHeight = $contentHeight] measured in
                let height = min(measured, Self.maximumHeight)

                if height != contentHeight.wrappedValue {
                    contentHeight.wrappedValue = height
                }
            }
        }
        .frame(height: contentHeight)
        .mask(extendedBy: .init(vertical: 12, horizontal: 32)) {
            Color.white
        }
        .padding(.vertical, contentHeight == Self.maximumHeight ? 16 : 0)
        .prefersDefaultFocus(true, in: focusScope)
        .onMoveCommand { direction in
            guard direction == .left || direction == .right else { return }

            let trailing = layoutDirection == .leftToRight ? direction == .right : direction == .left
            focusedButton = trailing && isActionEnabled ? .action : .close
        }
    }

    @ContentBuilder
    private var buttons: some View {
        HStack(spacing: 24) {
            Button(L10n.close) {
                dismiss()
            }
            .focused($focusedButton, equals: .close)

            if rows != nil || isActionEnabled {
                action
                    .enabled(isActionEnabled)
                    .focused($focusedButton, equals: .action)
            }
        }
        .buttonSizing(.flexible)
        .buttonStyle(.bordered)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .onChange(of: isActionEnabled) { _, enabled in
            if !enabled, focusedButton == .action {
                focusedButton = .close
            }
        }
    }
}

@MainActor
private final class FormSizeObserver {

    private weak var table: UITableView?
    private var observation: NSKeyValueObservation?

    func observe(_ table: UITableView, onChange: @escaping @MainActor (CGFloat) -> Void) {
        guard self.table !== table else { return }

        self.table = table

        observation = table.observe(\.contentSize, options: [.initial, .new]) { [weak self] table, _ in
            DispatchQueue.main.async { [weak self, weak table] in
                guard let table, self?.table === table, table.contentSize.height > 0 else { return }

                let insets = table.adjustedContentInset
                onChange(table.contentSize.height + insets.top + insets.bottom)
            }
        }
    }
}
