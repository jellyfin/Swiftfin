//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct GuideDateFormatStyle: AccessibleFormatStyle {

    private let includesMonth: Bool
    private var locale: Locale = .autoupdatingCurrent

    init(includesMonth: Bool) {
        self.includesMonth = includesMonth
    }

    var accessibilityFormat: Date.FormatStyle {
        .dateTime.weekday(.wide).month(.wide).day().year().locale(locale)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().locale(locale)
        return (includesMonth ? style.month(.abbreviated) : style).format(date)
    }
}

extension FormatStyle where Self == GuideDateFormatStyle {

    static func guideDate(includesMonth: Bool = true) -> Self {
        .init(includesMonth: includesMonth)
    }
}

struct ProgramTimeRangeFormatStyle: AccessibleFormatStyle {

    struct Times: Equatable {

        var start: Date?
        var end: Date?
    }

    private var timeFormat = Date.FormatStyle(date: .omitted, time: .shortened)
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.timeFormat.locale, to: locale)
    }

    func format(_ times: Times) -> String {
        guard let start = times.start, let end = times.end else {
            return (times.start ?? times.end).map(timeFormat.format) ?? ""
        }

        let startTime = timeFormat.format(start)
        if isSpoken {
            let endFormat = timeFormat.calendar.isDate(start, inSameDayAs: end) ? timeFormat : timeFormat.weekday(.wide)
            return L10n.spokenProgramTimeRange(startTime, endFormat.format(end))
        }
        return "\(startTime) \(String.bullet) \(timeFormat.format(end))"
    }
}

extension FormatStyle where Self == ProgramTimeRangeFormatStyle {

    static var programTimeRange: Self {
        .init()
    }
}
