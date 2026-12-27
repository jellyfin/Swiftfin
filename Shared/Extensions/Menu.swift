//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension Menu where Label == SwiftUI.Label<Text, Image> {

    @_disfavoredOverload
    init(
        _ title: @autoclosure () -> any Displayable,
        systemImage: String,
        @ContentBuilder content: () -> Content
    ) {
        self.init(content: content) {
            SwiftUI.Label(title(), systemImage: systemImage)
        }
    }

    init(
        _ item: some Displayable & SystemImageable,
        @ContentBuilder content: () -> Content
    ) {
        self.init(item, systemImage: item.systemImage, content: content)
    }
}
