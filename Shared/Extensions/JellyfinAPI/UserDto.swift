//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import JellyfinAPI

extension UserDto: @retroactive Defaults.Serializable, Storable {}

extension UserDto {

    func profileImageSource(
        client: JellyfinClient,
        maxWidth: CGFloat? = nil
    ) -> ImageSource {
        ImageSource(
            url: client.url(
                with: Paths.getUserImage(
                    parameters: Paths.GetUserImageParameters(
                        userID: id,
                        tag: primaryImageTag
                    )
                )
            )
        )
    }
}
