//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension LabeledContent where Label == Text, Content == Text {

    @_disfavoredOverload
    init(_ title: @autoclosure () -> any Displayable, value: any Displayable) {
        let title = title()
        if let title = title as? String {
            self.init(title) {
                value.displayText
            }
            return
        }

        self.init {
            value.displayText
        } label: {
            title.displayText
        }
    }
}
