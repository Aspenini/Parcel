import Foundation

/// A small Markdown renderer for installer pages.
///
/// Apple's Installer renders welcome, read-me, licence and conclusion pages as
/// text, RTF or HTML. Markdown is far pleasanter to keep in a repository, so
/// Parcel converts it to HTML on the way in. The subset covered here is the one
/// that actually appears in installer copy: headings, paragraphs, emphasis,
/// code, links, lists, block quotes and rules.
public enum Markdown {
    public static func render(_ source: String, title: String) -> String {
        let body = renderBody(source)
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <title>\(escape(title))</title>
        <style>
        body {
            font: -apple-system-body;
            font-family: -apple-system, "Helvetica Neue", sans-serif;
            font-size: 13px;
            line-height: 1.5;
            color: #1d1d1f;
            margin: 0;
            padding: 4px 2px;
        }
        h1 { font-size: 18px; margin: 0 0 8px; }
        h2 { font-size: 15px; margin: 16px 0 6px; }
        h3, h4, h5, h6 { font-size: 13px; margin: 14px 0 4px; }
        p { margin: 0 0 10px; }
        ul, ol { margin: 0 0 10px; padding-left: 22px; }
        li { margin: 2px 0; }
        code {
            font-family: ui-monospace, "SF Mono", Menlo, monospace;
            font-size: 12px;
            background: rgba(0, 0, 0, 0.05);
            padding: 1px 4px;
            border-radius: 3px;
        }
        pre {
            background: rgba(0, 0, 0, 0.05);
            padding: 8px 10px;
            border-radius: 5px;
            overflow-x: auto;
            margin: 0 0 10px;
        }
        pre code { background: none; padding: 0; }
        blockquote {
            margin: 0 0 10px;
            padding-left: 12px;
            border-left: 3px solid rgba(0, 0, 0, 0.15);
            color: #4a4a4f;
        }
        hr { border: none; border-top: 1px solid rgba(0, 0, 0, 0.15); margin: 14px 0; }
        a { color: #0066cc; }
        @media (prefers-color-scheme: dark) {
            body { color: #f5f5f7; }
            code, pre { background: rgba(255, 255, 255, 0.09); }
            blockquote { border-left-color: rgba(255, 255, 255, 0.2); color: #c7c7cc; }
            hr { border-top-color: rgba(255, 255, 255, 0.2); }
            a { color: #6cb2ff; }
        }
        </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: Block level

    static func renderBody(_ source: String) -> String {
        var output: [String] = []
        var paragraph: [String] = []
        var listItems: [String] = []
        var listIsOrdered = false
        var quote: [String] = []
        var codeLines: [String] = []
        var inCodeBlock = false

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            output.append("<p>" + renderInline(paragraph.joined(separator: " ")) + "</p>")
            paragraph.removeAll()
        }
        func flushList() {
            guard !listItems.isEmpty else { return }
            let tag = listIsOrdered ? "ol" : "ul"
            let items = listItems.map { "<li>" + renderInline($0) + "</li>" }.joined(separator: "\n")
            output.append("<\(tag)>\n\(items)\n</\(tag)>")
            listItems.removeAll()
        }
        func flushQuote() {
            guard !quote.isEmpty else { return }
            output.append("<blockquote>" + renderInline(quote.joined(separator: " ")) + "</blockquote>")
            quote.removeAll()
        }
        func flushAll() {
            flushParagraph()
            flushList()
            flushQuote()
        }

        for rawLine in source.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if inCodeBlock {
                    output.append("<pre><code>" + codeLines.map(escape).joined(separator: "\n") + "</code></pre>")
                    codeLines.removeAll()
                    inCodeBlock = false
                } else {
                    flushAll()
                    inCodeBlock = true
                }
                continue
            }
            if inCodeBlock {
                codeLines.append(rawLine)
                continue
            }

            if line.isEmpty {
                flushAll()
                continue
            }

            if line.allSatisfy({ $0 == "-" }) && line.count >= 3
                || line.allSatisfy({ $0 == "*" }) && line.count >= 3
                || line.allSatisfy({ $0 == "_" }) && line.count >= 3 {
                flushAll()
                output.append("<hr>")
                continue
            }

            if line.hasPrefix("#") {
                flushAll()
                let level = min(line.prefix(while: { $0 == "#" }).count, 6)
                let text = line.dropFirst(level).trimmingCharacters(in: .whitespaces)
                output.append("<h\(level)>" + renderInline(text) + "</h\(level)>")
                continue
            }

            if line.hasPrefix(">") {
                flushParagraph()
                flushList()
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }

            if let item = unorderedItem(line) {
                flushParagraph()
                flushQuote()
                if listIsOrdered { flushList() }
                listIsOrdered = false
                listItems.append(item)
                continue
            }
            if let item = orderedItem(line) {
                flushParagraph()
                flushQuote()
                if !listIsOrdered { flushList() }
                listIsOrdered = true
                listItems.append(item)
                continue
            }

            flushList()
            flushQuote()
            paragraph.append(line)
        }

        if inCodeBlock, !codeLines.isEmpty {
            output.append("<pre><code>" + codeLines.map(escape).joined(separator: "\n") + "</code></pre>")
        }
        flushAll()
        return output.joined(separator: "\n")
    }

    private static func unorderedItem(_ line: String) -> String? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count))
        }
        return nil
    }

    private static func orderedItem(_ line: String) -> String? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return String(rest.dropFirst(2))
    }

    // MARK: Inline

    /// Handles code spans, links, bold and italic. Code spans are extracted
    /// first so their contents are never treated as markup.
    static func renderInline(_ text: String) -> String {
        var placeholders: [String] = []
        var working = ""
        var index = text.startIndex

        while index < text.endIndex {
            if text[index] == "`" {
                let after = text.index(after: index)
                if let close = text[after...].firstIndex(of: "`") {
                    let code = String(text[after..<close])
                    working += "\u{0}\(placeholders.count)\u{0}"
                    placeholders.append("<code>" + escape(code) + "</code>")
                    index = text.index(after: close)
                    continue
                }
            }
            working.append(text[index])
            index = text.index(after: index)
        }

        working = escape(working)
        working = renderLinks(working)
        working = renderEmphasis(working, marker: "**", tag: "strong")
        working = renderEmphasis(working, marker: "__", tag: "strong")
        working = renderEmphasis(working, marker: "*", tag: "em")
        working = renderEmphasis(working, marker: "_", tag: "em")

        for (offset, replacement) in placeholders.enumerated() {
            working = working.replacingOccurrences(of: "\u{0}\(offset)\u{0}", with: replacement)
        }
        return working
    }

    private static func renderLinks(_ text: String) -> String {
        guard text.contains("[") else { return text }
        var output = ""
        var index = text.startIndex

        while index < text.endIndex {
            guard text[index] == "[",
                  let labelEnd = text[index...].firstIndex(of: "]"),
                  text.index(after: labelEnd) < text.endIndex,
                  text[text.index(after: labelEnd)] == "(",
                  let urlEnd = text[labelEnd...].firstIndex(of: ")")
            else {
                output.append(text[index])
                index = text.index(after: index)
                continue
            }

            let label = String(text[text.index(after: index)..<labelEnd])
            let url = String(text[text.index(labelEnd, offsetBy: 2)..<urlEnd])
            output += "<a href=\"\(url)\">\(label)</a>"
            index = text.index(after: urlEnd)
        }
        return output
    }

    private static func renderEmphasis(_ text: String, marker: String, tag: String) -> String {
        let parts = text.components(separatedBy: marker)
        guard parts.count >= 3 else { return text }

        var output = parts[0]
        var index = 1
        while index < parts.count {
            if index + 1 < parts.count, !parts[index].isEmpty {
                output += "<\(tag)>" + parts[index] + "</\(tag)>" + parts[index + 1]
                index += 2
            } else {
                output += marker + parts[index]
                index += 1
            }
        }
        return output
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
