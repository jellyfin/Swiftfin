//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

extension Measurement.FormatStyle: AccessibleFormatStyle {

    var accessibilityFormat: Self {
        copy(self, modifying: \.width, to: .wide)
    }
}

extension FormatStyle where Self == Measurement<UnitFrequency>.FormatStyle {

    static var sampleRate: Self {
        .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.grouping(.never))
    }
}

struct RawSampleRateFormatStyle: AccessibleFormatStyle {

    private var locale = Locale.autoupdatingCurrent
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ hertz: Int) -> String {
        guard isSpoken else { return hertz.description }

        let frequency = Measurement(value: Double(hertz), unit: UnitFrequency.hertz)
        return frequency.formatted(.sampleRate.accessibilityFormat.locale(locale))
    }
}

extension FormatStyle where Self == RawSampleRateFormatStyle {

    static var rawSampleRate: Self {
        .init()
    }
}
