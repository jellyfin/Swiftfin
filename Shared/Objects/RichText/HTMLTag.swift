//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

enum HTMLTag: String {

    enum LineBreak: Int {

        case line = 1
        case paragraph
    }

    case a
    case article
    case aside
    case b
    case blockquote
    case br
    case cite
    case code
    case dd
    case del
    case dfn
    case div
    case dl
    case dt
    case em
    case figcaption
    case figure
    case footer
    case h1
    case h2
    case h3
    case h4
    case h5
    case h6
    case head
    case header
    case hr
    case i
    case ins
    case kbd
    case li
    case main
    case nav
    case ol
    case p
    case pre
    case s
    case samp
    case script
    case section
    case span
    case strike
    case strong
    case style
    case sub
    case sup
    case table
    case td
    case template
    case th
    case title
    case tr
    case tt
    case u
    case ul

    var intent: InlinePresentationIntent {
        switch self {
        case .b, .h1, .h2, .h3, .h4, .h5, .h6, .strong, .th:
            .stronglyEmphasized
        case .cite, .dfn, .em, .i:
            .emphasized
        case .del, .s, .strike:
            .strikethrough
        case .code, .kbd, .pre, .samp, .tt:
            .code
        default:
            []
        }
    }

    var lineBreak: LineBreak? {
        switch self {
        case .blockquote, .dl, .h1, .h2, .h3, .h4, .h5, .h6, .hr, .ol, .p, .pre, .table, .tr, .ul:
            .paragraph
        case .article, .aside, .br, .dd, .div, .dt, .figcaption, .figure, .footer, .header, .li, .main, .nav, .section, .td, .th:
            .line
        default:
            nil
        }
    }

    var isHidden: Bool {
        isRawText || self == .head || self == .template
    }

    var isRawText: Bool {
        switch self {
        case .script, .style, .title: true
        default: false
        }
    }

    var isList: Bool {
        self == .ol || self == .ul
    }

    var isVoid: Bool {
        self == .br || self == .hr
    }

    var attributes: AttributeContainer {
        switch self {
        case .h1:
            AttributeContainer().font(Font.title)

        case .h2:
            AttributeContainer().font(Font.title2)

        case .h3:
            AttributeContainer().font(Font.title3)

        case .h4:
            AttributeContainer().font(Font.headline)

        case .h5:
            AttributeContainer().font(Font.subheadline)

        case .h6:
            AttributeContainer().font(Font.footnote)

        case .ins, .u:
            AttributeContainer().underlineStyle(Text.LineStyle.single)

        case .sub:
            AttributeContainer().font(Font.caption2).baselineOffset(CGFloat(-3))

        case .sup:
            AttributeContainer().font(Font.caption2).baselineOffset(CGFloat(5))

        default:
            AttributeContainer()
        }
    }
}
