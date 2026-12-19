//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import SwiftUI

extension CultureDto: Displayable {

    var displayText: Text {
        if let twoLetterISOLanguageName,
           let name = Locale.current.localizedString(forLanguageCode: twoLetterISOLanguageName) {
            name
        } else if let threeLetterISOLanguageNames,
                  let name = threeLetterISOLanguageNames
                    .compactMap({ Locale.current.localizedString(forLanguageCode: $0) })
                    .first {
            name
        } else {
            displayName ?? L10n.unknown
        }
    }
}

extension CultureDto: @retroactive Identifiable {

    public var id: Int {
        hashValue
    }
}
