//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension Label where Title == Text, Icon == Image {

    @_disfavoredOverload
    init(_ title: @autoclosure () -> any Displayable, systemImage: String) {
        self.init {
            title().displayText
        } icon: {
            Image(systemName: systemImage)
        }
    }

    init(_ item: some Displayable & SystemImageable) {
        self.init(item, systemImage: item.systemImage)
    }
}
