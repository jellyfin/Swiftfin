//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct WarningLabel<IconStyle: ShapeStyle>: View {

    private let title: Text
    private let iconStyle: IconStyle

    init(_ title: some Displayable, iconStyle: IconStyle = .orange) {
        self.title = title.displayText
        self.iconStyle = iconStyle
    }

    @ContentBuilder
    var body: some View {
        Label(title, systemImage: "exclamationmark.circle.fill")
            .labelStyle(.tintedIcon(iconStyle))
    }
}
