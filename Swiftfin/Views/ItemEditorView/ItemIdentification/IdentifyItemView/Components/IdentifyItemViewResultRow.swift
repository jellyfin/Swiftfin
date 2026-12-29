//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Engine
import JellyfinAPI
import SwiftUI

extension IdentifyItemView {

    struct ResultRow: View {

        let result: RemoteSearchResult
        let action: () -> Void

        private var resultTitle: Text {
            guard let premiereDate = result.premiereDate else { return result.displayText }

            let year = premiereDate.formatted(.dateTime.year())
            return Text(result.displayText, suffix: Text(verbatim: " (\(year))"))
        }

        @ContentBuilder
        var body: some View {
            Button(action: action) {
                HStack {
                    PosterImage(item: result, type: .portrait)
                        .frame(width: 60)
                        .padding()

                    VStack(alignment: .leading) {
                        resultTitle
                            .font(.headline)
                            .foregroundStyle(Color.primary)

                        if let overview = RichText(result.overview) {
                            Text(overview.plainText)
                                .lineLimit(3)
                                .font(.subheadline)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
        }
    }
}
