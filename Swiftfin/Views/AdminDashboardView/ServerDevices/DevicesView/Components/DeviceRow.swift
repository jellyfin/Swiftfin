//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import JellyfinAPI
import SwiftUI

extension DevicesView {

    struct DeviceRow: View {

        // MARK: - Environment Variables

        @Environment(\.colorScheme)
        private var colorScheme
        @Environment(\.isEditing)
        private var isEditing
        @Environment(\.isSelected)
        private var isSelected

        @CurrentDate
        private var currentDate: Date

        // MARK: - Properties

        let device: DeviceInfoDto
        let action: () -> Void
        var onDelete: (() -> Void)?

        // MARK: - Label Styling

        private var labelForegroundStyle: some ShapeStyle {
            guard isEditing else { return .primary }

            return isSelected ? .primary : .secondary
        }

        // MARK: - Device Image View

        @ContentBuilder
        private var deviceImage: some View {
            ZStack {
                device.type.clientColor

                Image(device.type.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40)

                if isEditing {
                    Color.black
                        .opacity(isSelected ? 0 : 0.5)
                }
            }
            .posterStyle(.square)
            .subtleShadow()
            .frame(width: 60, height: 60)
        }

        // MARK: - Row Content

        @ContentBuilder
        private var rowContent: some View {
            HStack {
                VStack(alignment: .leading) {
                    Text(device.customName ?? device.name ?? L10n.unknown)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    LabeledContent(
                        L10n.user,
                        value: device.lastUserName ?? L10n.unknown
                    )
                    .lineLimit(1)

                    LabeledContent(
                        L10n.client,
                        value: device.appName ?? L10n.unknown
                    )
                    .lineLimit(1)

                    LabeledContent(L10n.lastSeen) {
                        Text(device.dateLastActivity, format: .lastSeen)
                            .id(currentDate)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                }
                .font(.subheadline)
                .foregroundStyle(labelForegroundStyle, .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

                ListRowCheckbox()
            }
        }

        // MARK: - Body

        @ContentBuilder
        var body: some View {
            ListRow {
                deviceImage
            } content: {
                rowContent
            } action: {
                action()
            }
            .swipeActions {
                if let onDelete {
                    Button(
                        L10n.delete,
                        systemImage: "trash",
                        action: onDelete
                    )
                    .tint(.red)
                }
            }
        }
    }
}
