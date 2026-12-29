//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct SettingsBarButton: View {

    let userSession: UserSession
    let action: () -> Void

    @ContentBuilder
    var body: some View {
        Button(action: action) {
            let profileImage = UserProfileImage(
                userID: userSession.user.id,
                source: userSession.userData.profileImageSource(
                    client: userSession.client
                ),
                pipeline: .Swiftfin.local
            )

            if #available(iOS 27, *) {
                profileImage.frame(width: 40, height: 40)
            } else {
                AlternateLayoutView {
                    Image(systemName: "gearshape.fill")
                } content: {
                    profileImage
                }
            }
        }
        .accessibilityLabel(L10n.settings)
    }
}
