//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct PlaybackPositionFormatStyle: AccessibleFormatStyle {

    private let total: Duration?
    private var runtimeFormat: RuntimeFormatStyle = .runtime
    private var isSpoken = false

    init(total: Duration?) {
        self.total = total
    }

    var accessibilityFormat: Self {
        copy(self, modifying: \.isSpoken, to: true)
    }

    func locale(_ locale: Locale) -> Self {
        copy(self, modifying: \.runtimeFormat, to: runtimeFormat.locale(locale))
    }

    func format(_ position: Duration) -> String {
        let formatTime = isSpoken ? runtimeFormat.accessibilityFormat.format : runtimeFormat.format
        let elapsed = formatTime(position)
        guard let total, total > .zero else { return elapsed }

        let runtime = formatTime(total)
        return isSpoken ? L10n.playbackPositionOfTotal(elapsed, runtime) : "\(elapsed) / \(runtime)"
    }
}

extension FormatStyle where Self == PlaybackPositionFormatStyle {

    static func playbackPosition(total: Duration?) -> Self {
        .init(total: total)
    }
}
