//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

struct RichText {

    let attributedString: AttributedString
    let plainText: String

    private static let allowedLinkSchemes: Set<String> = ["http", "https", "mailto"]

    /// Returns nil when the source is missing or its markup renders only whitespace.
    init?(_ source: String?) {
        guard let source, !source.isEmpty else { return nil }

        var text = HTMLTextParser.parse(source)
        guard text.characters.contains(where: { !$0.isWhitespace }) else { return nil }

        #if os(tvOS)
        text.link = nil
        #else
        for (link, range) in text.runs[\.link] {
            if let link, !Self.allowedLinkSchemes.contains(link.scheme?.lowercased() ?? "") {
                text[range].link = nil
            }
        }
        #endif

        self.attributedString = text
        self.plainText = String(text.characters)
    }
}
