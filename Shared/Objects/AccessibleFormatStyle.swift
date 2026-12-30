//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

protocol AccessibleFormatStyle: FormatStyle where FormatOutput == String {

    associatedtype AccessibilityFormat: FormatStyle<FormatInput, String>

    var accessibilityFormat: AccessibilityFormat { get }
}

extension Text {

    init<Style: AccessibleFormatStyle>(_ input: Style.FormatInput, format style: Style) where Style.FormatInput: Equatable {
        self = Text(input, nativeFormat: style)
            .accessibilityLabel(Text(input, nativeFormat: style.accessibilityFormat))
    }

    private init<Input: Equatable>(_ input: Input, nativeFormat style: some FormatStyle<Input, String>) {
        self.init(input, format: style)
    }
}
