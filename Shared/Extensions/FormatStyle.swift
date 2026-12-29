//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// TODO: break into separate files

extension Duration.UnitsFormatStyle: AccessibleFormatStyle {

    var accessibilityFormat: Self {
        copy(self, modifying: \.unitWidth, to: .wide)
    }
}

extension FormatStyle where Self == Duration.UnitsFormatStyle {

    static var hourMinuteAbbreviated: Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [.hours, .minutes],
            width: .abbreviated
        )
    }

    static var hourMinuteNarrow: Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [.hours, .minutes],
            width: .narrow,
            fractionalPart: .hide(rounded: .towardZero)
        )
    }

    static var minuteSecondsAbbreviated: Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [.minutes, .seconds],
            width: .abbreviated
        )
    }

    static var minuteSecondsNarrow: Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [.minutes, .seconds],
            width: .narrow
        )
    }

    static var playbackOffset: Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [.seconds],
            width: .abbreviated,
            fractionalPart: .show(length: 2)
        )
    }
}

struct RuntimeFormatStyle: AccessibleFormatStyle {

    private let minimumMinuteDigits: Int
    private var locale: Locale = .autoupdatingCurrent

    init(minimumMinuteDigits: Int = 1) {
        self.minimumMinuteDigits = minimumMinuteDigits
    }

    var accessibilityFormat: Duration.UnitsFormatStyle {
        .units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ value: Duration) -> String {
        let formatStyle: Duration.TimeFormatStyle = if value.components.seconds.magnitude >= 3600 {
            Duration.TimeFormatStyle(pattern: .hourMinuteSecond)
        } else {
            Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: minimumMinuteDigits))
        }

        return formatStyle.locale(locale).format(value)
    }
}

extension FormatStyle where Self == RuntimeFormatStyle {

    static var runtime: RuntimeFormatStyle {
        RuntimeFormatStyle()
    }

    static var paddedRuntime: RuntimeFormatStyle {
        RuntimeFormatStyle(minimumMinuteDigits: 2)
    }
}

struct MinuteSecondsFormatStyle: FormatStyle {

    func format(_ value: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.minute, .second]

        return formatter.string(from: value) ?? .emptyDash
    }
}

@available(*, deprecated, message: "Use `Duration` instead.")
extension FormatStyle where Self == MinuteSecondsFormatStyle {

    static var minuteSeconds: MinuteSecondsFormatStyle {
        MinuteSecondsFormatStyle()
    }
}

struct AgeFormatStyle: FormatStyle {

    private var death: Date?

    func death(_ date: Date?) -> AgeFormatStyle {
        copy(self, modifying: \.death, to: date)
    }

    func format(_ value: Date) -> String {
        let age = Calendar.current.dateComponents([.year], from: value, to: death ?? .now).year ?? 0

        return L10n.yearsOld(age)
    }
}

extension FormatStyle where Self == AgeFormatStyle {

    static var age: AgeFormatStyle {
        AgeFormatStyle()
    }
}

struct LastSeenFormatStyle: AccessibleFormatStyle {

    private var relativeFormat = Date.RelativeFormatStyle(presentation: .numeric, unitsStyle: .narrow)

    var accessibilityFormat: Self {
        copy(self, modifying: \.relativeFormat.unitsStyle, to: .wide)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.relativeFormat.locale, to: locale)
    }

    func format(_ value: Date?) -> String {
        guard let value else {
            return L10n.never
        }

        let timeInterval = Date.now.timeIntervalSince(value)
        let twentyFourHours: TimeInterval = 24 * 60 * 60

        if timeInterval <= twentyFourHours {
            return relativeFormat.format(value)
        } else {
            let month: Date.FormatStyle.Symbol.Month = relativeFormat.unitsStyle == .wide ? .wide : .abbreviated
            return value.formatted(.dateTime.year().month(month).day().locale(relativeFormat.locale))
        }
    }
}

extension FormatStyle where Self == LastSeenFormatStyle {

    static var lastSeen: LastSeenFormatStyle {
        LastSeenFormatStyle()
    }
}

struct PlaybackRateStyle: AccessibleFormatStyle {

    private var locale: Locale = .autoupdatingCurrent
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ value: Double) -> String {
        let numberStyle = FloatingPointFormatStyle<Double>(locale: locale)
            .precision(.fractionLength(0 ... 2))
        let rate = numberStyle.format(value)

        guard isSpoken else { return rate.appending(.multiply) }

        return rate == numberStyle.format(1) ? L10n.normalPlaybackSpeed : L10n.playbackSpeedMultiplier(rate)
    }
}

extension FormatStyle where Self == PlaybackRateStyle {

    static var playbackRate: PlaybackRateStyle {
        PlaybackRateStyle()
    }
}

struct IntBitRateFormatStyle: AccessibleFormatStyle {

    private let showsRawValue: Bool
    private var locale: Locale = .autoupdatingCurrent
    private var isSpoken = false

    init(showsRawValue: Bool = false) {
        self.showsRawValue = showsRawValue
    }

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ value: Int) -> String {
        if showsRawValue, !isSpoken {
            return value.description
        }

        let units: [(abbreviation: String, unit: UnitInformationStorage)] = [
            (L10n.bitsPerSecond, .bits),
            (L10n.kilobitsPerSecond, .kilobits),
            (L10n.megabitsPerSecond, .megabits),
            (L10n.gigabitsPerSecond, .gigabits),
            (L10n.terabitsPerSecond, .terabits),
        ]

        var adjustedValue = Double(value)
        var unitIndex = 0

        while !showsRawValue, adjustedValue >= 1000, unitIndex < units.count - 1 {
            adjustedValue /= 1000
            unitIndex += 1
        }

        let unit = units[unitIndex]
        if isSpoken {
            let measurement = Measurement(value: adjustedValue, unit: unit.unit)
            let precision: NumberFormatStyleConfiguration.Precision = showsRawValue ? .fractionLength(0) : .fractionLength(0 ... 1)
            let style = Measurement<UnitInformationStorage>.FormatStyle(
                width: .wide,
                usage: .asProvided,
                numberFormatStyle: .number.precision(precision)
            )
            return L10n.measurementPerSecond(measurement.formatted(style.locale(locale)))
        }

        let number = adjustedValue.formatted(.number.precision(.fractionLength(1)).grouping(.never).locale(locale))
        return "\(number) \(unit.abbreviation)"
    }
}

extension FormatStyle where Self == IntBitRateFormatStyle {

    static var bitRate: IntBitRateFormatStyle {
        IntBitRateFormatStyle()
    }

    static var rawBitRate: IntBitRateFormatStyle {
        IntBitRateFormatStyle(showsRawValue: true)
    }
}

/// Represent intervals as 24 hour, 60 minute, 60 second days
struct DayIntervalParseableFormatStyle: ParseableFormatStyle {

    let range: ClosedRange<Int>
    var parseStrategy: DayIntervalParseStrategy = .init()

    func format(_ value: TimeInterval) -> String {
        "\(clamp(Int(value / 86400), min: range.lowerBound, max: range.upperBound))"
    }
}

struct DayIntervalParseStrategy: ParseStrategy {

    func parse(_ value: String) throws -> TimeInterval {
        (TimeInterval(value) ?? 0) * 86400
    }
}

extension ParseableFormatStyle where Self == DayIntervalParseableFormatStyle {

    static func dayInterval(range: ClosedRange<Int>) -> DayIntervalParseableFormatStyle {
        .init(range: range)
    }
}

struct NilIfEmptyStringFormatStyle: ParseableFormatStyle {

    var parseStrategy: NilIfEmptyStringParseStrategy = .init()

    func format(_ value: String?) -> String {
        value ?? ""
    }
}

struct NilIfEmptyStringParseStrategy: ParseStrategy {

    func parse(_ value: String) -> String? {
        value.isEmpty ? nil : value
    }
}

extension ParseableFormatStyle where Self == NilIfEmptyStringFormatStyle {

    static var nilIfEmptyString: NilIfEmptyStringFormatStyle {
        .init()
    }
}
