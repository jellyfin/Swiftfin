//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct HTMLTextParser {

    private struct OpenTag {

        let name: String
        let tag: HTMLTag
        var attributes: AttributeContainer
        var intent: InlinePresentationIntent
        let isHidden: Bool
        var listIndex: Int?

        init(name: String, fields: [String: String]) {
            self.name = name
            self.tag = HTMLTag(rawValue: name) ?? .span
            self.attributes = tag.attributes
            self.intent = tag.intent
            self.listIndex = fields[tag == .li ? "value" : "start"].flatMap(Int32.init).map(Int.init)

            if tag == .a, let href = fields["href"] {
                let decoded = href.replacing(HTMLTextParser.entityPattern) { String(String($0.output).markdown.characters) }
                attributes.link = URL(string: decoded)
            }

            // Only map inline styles that affect displayed text
            var styles: [String: String] = [:]

            for declaration in (fields["style"] ?? "").lowercased().split(separator: ";") {
                let pair = declaration.split(separator: ":", maxSplits: 1)
                guard pair.count == 2 else { continue }

                let property = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
                styles[property] = pair[1].split(separator: "!").first?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            self.isHidden = tag.isHidden || fields["hidden"] != nil || styles["display"] == "none"

            if let weight = styles["font-weight"], weight == "bold" || weight == "bolder" || (Int(weight) ?? 0) >= 600 {
                intent.insert(.stronglyEmphasized)
            }

            if styles["font-style"] == "italic" || styles["font-style"] == "oblique" {
                intent.insert(.emphasized)
            }
        }
    }

    private static let entityPattern = #/&(?:[a-zA-Z][a-zA-Z0-9]*|#[0-9]+|#[xX][0-9a-fA-F]+);/#
    private static let markdownCharacterPattern = #/(?<tag><\/?[a-zA-Z](?:[^"'<>]|"[^"]*"|'[^']*')*>)|[\\`*_\[\]~]/#
    private static let tagPattern = #/<!--[\s\S]*?-->|<(?<closing>/?)(?<name>[a-zA-Z][\w:.-]*)(?<attributes>(?:[^"'<>]|"[^"]*"|'[^']*')*)>/#
    private static let attributePattern = #/([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+)))?/#
    private static let ignoredVoidTags: Set<String> = [
        "area",
        "base",
        "col",
        "embed",
        "img",
        "input",
        "link",
        "meta",
        "param",
        "source",
        "track",
        "wbr"
    ]
    private static let whitespacePattern = #/[ \t\r\n\f]+/#

    /// Escape Markdown punctuation inside HTML code and between numeric factors, leaving Markdown code spans, tags and URLs intact.
    private static let literalPattern = #/
        \\[\\`<]
        | (?<ticks>`+)(?!`)[\s\S]*?[^`]\k<ticks>(?!`)
        | `+
        | <!--[\s\S]*?-->
        | (?<literal>
            <(?<name>code|kbd|pre|samp|script|style|title|tt)
            (?:\s+[^\s"'<>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'<>]+))?)*\s*>
            [\s\S]*?(?:</\k<name>\s*>|\z)
          )
        | <(?:[a-zA-Z/!](?:[^"'<>]|"[^"]*"|'[^']*')*)>
        | (?:https?://|mailto:|www\.)[^\s<>]+
        | (?<factor>[0-9])\*(?=[0-9])
    /#.ignoresCase()

    private let source: AttributedString

    private var result = AttributedString()
    private var openTags: [OpenTag] = []
    private var pendingLineBreaks = 0
    private var preservesTrailingWhitespace = false

    static func parse(_ source: String) -> AttributedString {
        let text = protectingLiterals(in: source).markdown

        guard text.runs.contains(where: { $0.inlinePresentationIntent?.contains(.inlineHTML) == true }) else {
            // Preserve the original line endings when Markdown only normalized carriage returns.
            if source.utf8.contains(UInt8(ascii: "\r")),
               text == AttributedString(source.replacing("\r\n", with: "\n").replacing("\r", with: "\n")) {
                return AttributedString(source)
            }

            return text
        }

        var parser = Self(source: text)
        return parser.render()
    }

    private static func protectingLiterals(in source: String) -> String {
        guard source.contains("<") || source.contains("*") else { return source }

        return source.replacing(literalPattern) { match in
            if let literal = match.output.literal, let name = match.output.name {
                if HTMLTag(rawValue: name.lowercased())?.isHidden == true {
                    return ""
                }

                return String(literal).replacing(Self.markdownCharacterPattern) { part in
                    part.output.tag.map(String.init) ?? "\\" + part.output.0
                }
            }

            return match.output.factor.map { String($0) + "\\*" } ?? String(match.output.0)
        }
    }

    private mutating func render() -> AttributedString {
        for run in source.runs {
            if run.inlinePresentationIntent?.contains(.inlineHTML) == true {
                resolveTags(in: run.range)
            } else {
                appendRun(run)
            }
        }

        while !preservesTrailingWhitespace, result.characters.last == " " || result.characters.last == "\n" {
            result.characters.removeLast()
        }

        return result
    }

    private func isOpen(_ tag: HTMLTag) -> Bool {
        openTags.contains { $0.tag == tag }
    }

    private mutating func resolveTags(in range: Range<AttributedString.Index>) {
        let html = String(source[range].characters)

        for match in html.matches(of: Self.tagPattern) {
            guard let name = match.output.name?.lowercased(),
                  !Self.ignoredVoidTags.contains(name),
                  let attributes = match.output.attributes else { continue }

            if let raw = openTags.last, raw.tag.isRawText, match.output.closing != "/" || name != raw.name {
                continue
            }

            if match.output.closing == "/" {
                guard let index = openTags.lastIndex(where: { $0.name == name }) else { continue }

                let tag = openTags[index]
                openTags.removeSubrange(index...)

                if !tag.isHidden, !openTags.contains(where: \.isHidden) {
                    requestBreak(for: tag.tag)
                }
            } else {
                let matches = attributes.matches(of: Self.attributePattern)
                let fields = matches.reduce(into: [String: String]()) { fields, match in
                    fields[match.1.lowercased()] = String(match.2 ?? match.3 ?? match.4 ?? "")
                }
                let element = OpenTag(name: name, fields: fields)

                // In href=https://example.org/ the final slash belongs to the unquoted value.
                let isSelfClosing = attributes.hasSuffix("/") && matches.last?.range.upperBound != attributes.endIndex
                if element.tag.isVoid || !isSelfClosing {
                    open(element)
                }
            }
        }
    }

    private mutating func open(_ element: OpenTag) {
        let list = element.tag == .li ? openTags.lastIndex { $0.tag.isList } : nil

        if let list,
           let previous = openTags[list...].firstIndex(where: { $0.tag == .li }),
           !openTags.dropFirst(previous + 1).contains(where: \.isHidden) {
            // An omitted </li> closes at the next sibling in the same visible subtree.
            openTags.removeSubrange(previous...)
        }

        if !element.isHidden, !openTags.contains(where: \.isHidden) {
            requestBreak(for: element.tag)
            if let list {
                let depth = openTags[..<list].count { $0.tag.isList }
                let index = element.listIndex ?? openTags[list].listIndex ?? 1
                openTags[list].listIndex = index + 1
                let marker = openTags[list].tag == .ol ? "\(index)." : .bullet
                let indent = String(repeating: "    ", count: depth)
                append(AttributedString(indent + marker + .space), preservingWhitespace: true)
            }
        }

        if !element.tag.isVoid {
            openTags.append(element)
        }
    }

    private mutating func requestBreak(for tag: HTMLTag) {
        guard let lineBreak = tag.lineBreak else { return }

        if tag == .br {
            pendingLineBreaks += 1
        } else {
            pendingLineBreaks = max(pendingLineBreaks, isOpen(.li) ? 1 : lineBreak.rawValue)
        }
    }

    private mutating func appendRun(_ run: AttributedString.Runs.Run) {
        guard !openTags.contains(where: \.isHidden) else { return }

        var text = AttributedString(source[run.range])
        let preservesWhitespace = isOpen(.pre)

        if !preservesWhitespace {
            let collapsed = String(text.characters).replacing(Self.whitespacePattern) { match in
                match.output.filter(\.isNewline).count > 1 ? "\n\n" : .space
            }

            text = AttributedString(collapsed, attributes: run.attributes)
        }

        let intent = openTags.reduce(run.inlinePresentationIntent ?? []) { $0.union($1.intent) }
        text.inlinePresentationIntent = intent.isEmpty ? nil : intent

        for openTag in openTags {
            text.mergeAttributes(openTag.attributes)
        }

        append(text, preservingWhitespace: preservesWhitespace)
    }

    private mutating func append(_ text: AttributedString, preservingWhitespace: Bool) {
        var text = text
        let startsBlock = pendingLineBreaks > 0 || result.characters.isEmpty

        if preservingWhitespace {
            if startsBlock, text.characters.first == "\n" {
                text.characters.removeFirst()
            }
        } else if startsBlock || result.characters.last == "\n" {
            text.characters.trimPrefix { $0 == " " || $0 == "\n" }
        } else if result.characters.last == " " {
            text.characters.trimPrefix { $0 == " " }
        }

        guard text.characters.isNotEmpty else { return }

        if pendingLineBreaks > 0, result.characters.isNotEmpty {
            while !preservesTrailingWhitespace, result.characters.last == " " {
                result.characters.removeLast()
            }

            let existing = result.characters.reversed().prefix(pendingLineBreaks).prefix { $0 == "\n" }.count
            result.append(AttributedString(String(repeating: "\n", count: pendingLineBreaks - existing)))
        }

        pendingLineBreaks = 0
        result.append(text)
        preservesTrailingWhitespace = preservingWhitespace
    }
}
