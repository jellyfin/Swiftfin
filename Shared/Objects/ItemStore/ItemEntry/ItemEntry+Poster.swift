//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension ItemEntry: @MainActor Poster {

    typealias Environment = BaseItemDto.Environment

    var displayText: Text {
        snapshot.displayText
    }

    var systemImage: String {
        snapshot.systemImage
    }

    var subtitleText: Text? {
        snapshot.subtitleText
    }

    var preferredPosterDisplayType: PosterDisplayType {
        snapshot.preferredPosterDisplayType
    }

    func posterAccessibility(configuration: PosterConfiguration) -> PosterAccessibility {
        snapshot.posterAccessibility(configuration: configuration)
    }

    func resolveEnvironment(_ environment: EnvironmentValues) -> Environment {
        snapshot.resolveEnvironment(environment)
    }

    func imageSources(for displayType: PosterDisplayType, environment: Environment) -> [ImageSource] {
        snapshot.imageSources(for: displayType, environment: environment)
    }

    @ContentBuilder
    func transform(image: Image, displayType: PosterDisplayType) -> some View {
        snapshot.transform(image: image, displayType: displayType)
    }

    @ContentBuilder
    var posterLabel: some View {
        snapshot.posterLabel
    }

    @ContentBuilder
    var posterContextMenu: some View {
        snapshot.posterContextMenu
    }

    @ContentBuilder
    func posterOverlay(for displayType: PosterDisplayType) -> some View {
        snapshot.posterOverlay(for: displayType)
    }
}
