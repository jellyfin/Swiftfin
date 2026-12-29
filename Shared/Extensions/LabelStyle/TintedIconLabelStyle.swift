//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension LabelStyle {

    static func tintedIcon<Style: ShapeStyle>(_ style: Style) -> Self where Self == TintedIconLabelStyle<Style> {
        Self(iconStyle: style)
    }
}

struct TintedIconLabelStyle<IconStyle: ShapeStyle>: LabelStyle {

    let iconStyle: IconStyle

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
                .foregroundStyle(iconStyle)
                .fontWeight(.bold)

            configuration.title
        }
    }
}
