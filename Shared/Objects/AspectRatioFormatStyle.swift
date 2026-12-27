//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct AspectRatioFormatStyle: AccessibleFormatStyle {

    enum Value: Equatable {

        case ratio(Decimal, Decimal, display: String? = nil)
        case verbatim(String)

        init(_ rawValue: String) {
            let scanner = Scanner(string: rawValue)
            scanner.locale = Locale(identifier: "en_US_POSIX")
            guard let width = scanner.scanDecimal(),
                  scanner.scanString(":") != nil,
                  let height = scanner.scanDecimal(),
                  scanner.isAtEnd,
                  width > 0,
                  height > 0
            else {
                self = .verbatim(rawValue)
                return
            }

            self = .ratio(width, height, display: rawValue)
        }
    }

    private var locale: Locale = .autoupdatingCurrent
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ value: Value) -> String {
        switch value {
        case let .verbatim(text):
            return text
        case let .ratio(width, height, display):
            if isSpoken {
                let number = Decimal.FormatStyle.number.locale(locale)
                return L10n.spokenAspectRatio(number.format(width), number.format(height))
            }
            return display ?? "\(width):\(height)"
        }
    }
}

extension FormatStyle where Self == AspectRatioFormatStyle {

    static var aspectRatio: Self {
        .init()
    }
}
