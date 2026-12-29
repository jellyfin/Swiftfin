//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Engine
import JellyfinAPI
import SwiftUI

extension ServerTaskDetailsView {

    struct TriggerRow: View {

        @State
        private var isPresentingDeleteConfirmation = false

        let taskTriggerInfo: TaskTriggerInfo
        let onDelete: () -> Void

        private var buttonLabel: Text {
            guard let triggerType = taskTriggerInfo.type else { return Text(L10n.unknown) }

            switch triggerType {
            case .dailyTrigger:
                if let timeOfDayTicks = taskTriggerInfo.timeOfDayTicks {
                    let time = Duration.ticks(timeOfDayTicks).timeOfDayDate.formatted(date: .omitted, time: .shortened)
                    return Text(L10n.itemAtItem(triggerType.displayTitle, time))
                }

            case .weeklyTrigger:
                if let dayOfWeek = taskTriggerInfo.dayOfWeek,
                   let timeOfDayTicks = taskTriggerInfo.timeOfDayTicks {
                    let time = Duration.ticks(timeOfDayTicks).timeOfDayDate.formatted(date: .omitted, time: .shortened)
                    return Text(L10n.itemAtItem(dayOfWeek.rawValue.capitalized, time))
                }

            case .intervalTrigger:
                if let intervalTicks = taskTriggerInfo.intervalTicks {
                    return Text(Duration.ticks(intervalTicks), format: TaskDurationFormatStyle(.interval))
                }

            case .startupTrigger:
                return triggerType.displayText
            }

            return Text(L10n.unknown)
        }

        @ContentBuilder
        private var contentView: some View {
            HStack {
                VStack(alignment: .leading) {
                    buttonLabel
                        .fontWeight(.semibold)

                    Group {
                        if let maxRuntimeTicks = taskTriggerInfo.maxRuntimeTicks {
                            Text(Duration.ticks(maxRuntimeTicks), format: TaskDurationFormatStyle(.timeLimit))
                        } else {
                            Text(L10n.noRuntimeLimit)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: (taskTriggerInfo.type ?? .startupTrigger).systemImage)
                    .fontWeight(.bold)
                    .foregroundStyle(.secondary)
            }
        }

        @ContentBuilder
        var body: some View {
            contentView
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(L10n.delete, systemImage: "trash") {
                        isPresentingDeleteConfirmation = true
                    }
                    .tint(.red)
                }
                .confirmationDialog(
                    L10n.delete,
                    isPresented: $isPresentingDeleteConfirmation,
                    titleVisibility: .visible
                ) {
                    Button(L10n.cancel, role: .cancel) {}

                    Button(L10n.delete, role: .destructive, action: onDelete)
                } message: {
                    Text(L10n.deleteSelectedConfirmation)
                }
        }
    }
}

private struct TaskDurationFormatStyle: AccessibleFormatStyle {

    enum Phrase: Codable {

        case interval
        case timeLimit
    }

    private let phrase: Phrase
    private var durationFormat: Duration.UnitsFormatStyle = .hourMinuteAbbreviated

    init(_ phrase: Phrase) {
        self.phrase = phrase
    }

    var accessibilityFormat: Self {
        copy(self, modifying: \.durationFormat, to: durationFormat.accessibilityFormat)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.durationFormat, to: durationFormat.locale(locale))
    }

    func format(_ duration: Duration) -> String {
        let value = durationFormat.format(duration)
        switch phrase {
        case .interval: return L10n.everyInterval(value)
        case .timeLimit: return L10n.timeLimitLabelWithValue(value)
        }
    }
}
