//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct SleepTimerDeadlineFormatStyle: AccessibleFormatStyle {

    private let includesLabel: Bool
    private var clock = Date.FormatStyle(date: .omitted, time: .shortened)
    private var isSpoken = false

    init(includesLabel: Bool) {
        self.includesLabel = includesLabel
    }

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.clock.locale, to: locale)
    }

    func format(_ deadline: Date) -> String {
        let time = clock.format(deadline)
        if isSpoken, !clock.calendar.isDateInToday(deadline) {
            let weekday = Date.FormatStyle.dateTime.weekday(.wide).locale(clock.locale).format(deadline)
            return L10n.sleepTimerDeadlineOnDay(time, weekday)
        }

        return includesLabel || isSpoken ? L10n.sleepsAtTime(time) : time
    }
}

extension FormatStyle where Self == SleepTimerDeadlineFormatStyle {

    static func sleepTimerDeadline(includesLabel: Bool = false) -> Self {
        .init(includesLabel: includesLabel)
    }
}
