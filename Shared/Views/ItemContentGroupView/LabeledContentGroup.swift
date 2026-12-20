//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct LabeledContentGroup: ContentGroup {

    let id: String
    let title: Text
    let value: Text

    init(
        _ title: some Displayable,
        value: some Displayable
    ) {
        self.id = UUID().uuidString
        self.title = title.displayText
        self.value = value.displayText
    }

    @ContentBuilder
    func body(with viewModel: Empty) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            title
                .font(.headline)
                .foregroundStyle(.primary)

            value
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .edgePadding(.horizontal)
    }
}
