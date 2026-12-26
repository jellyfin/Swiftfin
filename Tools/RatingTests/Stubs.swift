//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

// Minimal stand-ins, so that the rating logic is tested without building the app and its packages.

struct BaseItemDto {

    var communityRating: Float?
    var criticRating: Float?
}

struct Request<Response> {

    let path: String
    let method: String
    let id: String
}

enum Paths {}

protocol Storable: Codable {}

extension String: Displayable {

    var displayText: Text {
        Text(self)
    }
}

func copy<P, Value>(_ p: P, modifying keyPath: WritableKeyPath<P, Value>, to newValue: Value) -> P {
    var copy = p
    copy[keyPath: keyPath] = newValue
    return copy
}
