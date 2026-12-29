//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import JellyfinAPI
import SwiftUI

extension BaseItemPerson: Poster {

    typealias Environment = BaseItemDto.Environment

    var preferredPosterDisplayType: PosterDisplayType {
        .portrait
    }

    var subtitleText: Text? {
        displayRole?.displayText
    }

    var systemImage: String {
        "person.fill"
    }

    // Photos come in any shape, so crop them to the frame instead of stretching them.
    @ContentBuilder
    func transform(image: Image, displayType: PosterDisplayType) -> some View {
        BaseItemDto(person: self).transform(image: image, displayType: displayType)
    }

    @ContentBuilder
    var posterLabel: some View {
        BaseItemDto(person: self).posterLabel
    }

    @ContentBuilder
    var posterContextMenu: some View {
        BaseItemDto(person: self).posterContextMenu
    }

    func imageSources(
        for displayType: PosterDisplayType,
        environment: Environment
    ) -> [ImageSource] {
        BaseItemDto(person: self)
            .imageSources(
                for: displayType,
                environment: environment
            )
    }
}
