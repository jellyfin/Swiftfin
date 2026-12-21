//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

struct PlayButtonLabelFormatStyle: AccessibleFormatStyle {

    enum State: Equatable {

        case play
        case unaired
        case ended
        case missing
        case progress(Duration)

        init(item: BaseItemDto?) {
            if item?.isUnaired == true {
                self = .unaired
            } else if item?.hasAired == true {
                self = .ended
            } else if item?.isMissing == true {
                self = .missing
            } else if let progress = item?.progressDuration {
                self = .progress(progress)
            } else {
                self = .play
            }
        }
    }

    private var durationFormat: Duration.UnitsFormatStyle = .hourMinuteNarrow

    var accessibilityFormat: Self {
        copy(self, modifying: \.durationFormat, to: durationFormat.accessibilityFormat)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.durationFormat, to: durationFormat.locale(locale))
    }

    func format(_ state: State) -> String {
        switch state {
        case .play: L10n.play
        case .unaired: L10n.unaired
        case .ended: L10n.ended
        case .missing: L10n.missing
        case let .progress(duration): duration.formatted(durationFormat)
        }
    }
}

extension FormatStyle where Self == PlayButtonLabelFormatStyle {

    static var playButtonLabel: Self {
        .init()
    }
}
