//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct PixelDimensionsFormatStyle: AccessibleFormatStyle {

    struct Dimensions: Equatable {

        let width: Int
        let height: Int
    }

    private var locale = Locale.autoupdatingCurrent
    private var isSpoken = false

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.locale, to: locale)
    }

    func format(_ size: Dimensions) -> String {
        if isSpoken {
            let number = IntegerFormatStyle<Int>.number.locale(locale)
            return L10n.pixelDimensions(size.width.formatted(number), size.height.formatted(number))
        }

        return size.width.description.multiply(by: size.height.description)
    }
}

extension FormatStyle where Self == PixelDimensionsFormatStyle {

    static var pixelDimensions: Self {
        .init()
    }
}
