//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if XCODE26_SDK_COMPAT
import SwiftUI
#if os(iOS)
import UIKit

enum _Xcode26ReservedRegionKind {

    case division
}

struct _Xcode26ReservedRegion {

    let frame: CGRect
}

extension UIView {

    func reservedRegions(kind: _Xcode26ReservedRegionKind) -> [_Xcode26ReservedRegion] {
        []
    }
}
#endif

public typealias ContentBuilder = ViewBuilder
#endif
