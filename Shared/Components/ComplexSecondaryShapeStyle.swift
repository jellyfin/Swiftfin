//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension ShapeStyle where Self == ComplexSecondaryShapeStyle {

    static var complexSecondary: ComplexSecondaryShapeStyle {
        .init()
    }
}

struct ComplexSecondaryShapeStyle: ShapeStyle {

    private func usesMaterial(in environment: EnvironmentValues) -> Bool {
        #if os(tvOS)
        // Materials are not rendered in a view that is lifted by the focus effect, leaving it transparent.
        false
        #else
        environment.viewContext.contains(.isOverComplexContent)
        #endif
    }

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        if usesMaterial(in: environment) {
            AnyShapeStyle(Material.ultraThinMaterial)
        } else {
            // TODO: change to a solid color
            AnyShapeStyle(Color.secondarySystemFill)
        }
    }
}
