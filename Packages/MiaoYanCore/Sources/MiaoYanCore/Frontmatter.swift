import Foundation

/// Leading YAML frontmatter, the one rule every surface that shows a note's
/// body follows: the Mac preview and export, the iPhone reader, card
/// previews and search snippets.
public enum Frontmatter {
    public struct Property: Equatable, Sendable {
        public let key: String
        public let value: String
        public let displayValue: String
        public let line: Int
        public let isScalar: Bool

        public init(key: String, value: String, displayValue: String, line: Int, isScalar: Bool) {
            self.key = key
            self.value = value
            self.displayValue = displayValue
            self.line = line
            self.isScalar = isScalar
        }
    }

    public struct Presentation: Equatable, Sendable {
        public let body: String
        public let raw: String
        public let lineCount: Int
        public let properties: [Property]

        public init(body: String, raw: String, lineCount: Int, properties: [Property]) {
            self.body = body
            self.raw = raw
            self.lineCount = lineCount
            self.properties = properties
        }
    }

    /// The note body after a leading `---` block, or the whole text when it
    /// does not open with one, the block is never closed on its own line, or
    /// the block is not YAML. A slide deck opens with `---` too, and stripping
    /// its first slide as frontmatter lost that slide in PPT and the preview.
    public static func body(of markdown: String) -> Substring {
        guard let block = block(in: markdown) else { return Substring(markdown) }
        return markdown[block.bodyStart..<markdown.endIndex]
    }

    /// The leading YAML-like block and the small set of properties the Mac
    /// preview can present. The raw block stays intact so unknown YAML is
    /// always available in the expanded view.
    public static func presentation(of markdown: String) -> Presentation? {
        guard let block = block(in: markdown) else { return nil }
        let raw = String(markdown[block.contentRange])
        return Presentation(
            body: String(markdown[block.bodyStart..<markdown.endIndex]),
            raw: raw,
            lineCount: block.lineCount,
            properties: properties(in: raw))
    }

    /// How many lines the frontmatter takes, so a body line number the
    /// preview reports maps back to the full text.
    public static func lineCount(of markdown: String) -> Int {
        block(in: markdown)?.lineCount ?? 0
    }

    /// True when the text opens with `---` and no later line closes it, as
    /// happens when a card reads only the first bytes of a long note.
    public static func opensUnclosedBlock(_ markdown: String) -> Bool {
        guard markdown.hasPrefix("---\n") || markdown.hasPrefix("---\r\n") else { return false }
        let afterOpening = markdown.index(markdown.startIndex, offsetBy: 4)
        return closingFenceRange(in: markdown, from: afterOpening) == nil
    }

    private struct Block {
        let contentRange: Range<String.Index>
        let bodyStart: String.Index
        let lineCount: Int
    }

    private static func block(in markdown: String) -> Block? {
        guard markdown.hasPrefix("---\n") || markdown.hasPrefix("---\r\n") else { return nil }
        // "---\n" and "---\r\n" are both 4 Characters: \r\n is a single grapheme.
        let afterOpening = markdown.index(markdown.startIndex, offsetBy: 4)
        guard let closingRange = closingFenceRange(in: markdown, from: afterOpening),
            looksLikeYAML(markdown[afterOpening..<closingRange.lowerBound])
        else { return nil }

        let afterClose = closingRange.upperBound
        let bodyStart = afterClose == markdown.endIndex ? markdown.endIndex : markdown.index(after: afterClose)
        let prefix = markdown[..<bodyStart]
        let newlines = prefix.reduce(0) { $1 == "\n" || $1 == "\r\n" ? $0 + 1 : $0 }
        let lineCount =
            bodyStart == markdown.endIndex && !(prefix.last == "\n" || prefix.last == "\r\n")
            ? newlines + 1
            : newlines
        return Block(
            contentRange: afterOpening..<closingRange.lowerBound,
            bodyStart: bodyStart,
            lineCount: lineCount)
    }

    private static func properties(in raw: String) -> [Property] {
        let lines = raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var result: [Property] = []
        var index = 0

        while index < lines.count {
            let line = String(lines[index])
            guard let parsed = topLevelProperty(in: line) else {
                index += 1
                continue
            }

            let documentLine = index + 2
            if parsed.value.isEmpty, parsed.key.lowercased() == "tags" {
                var values: [String] = []
                var next = index + 1
                while next < lines.count {
                    let continuation = String(lines[next])
                    let trimmed = continuation.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard continuation.first == " " || continuation.first == "\t",
                        trimmed.hasPrefix("- ")
                    else { break }
                    let value = displayScalar(String(trimmed.dropFirst(2)))
                    if !value.isEmpty { values.append(value) }
                    next += 1
                }
                result.append(
                    Property(
                        key: parsed.key,
                        value: "",
                        displayValue: values.joined(separator: ", "),
                        line: documentLine,
                        isScalar: false))
                index = max(next, index + 1)
                continue
            }

            guard !parsed.value.isEmpty else {
                result.append(
                    Property(
                        key: parsed.key,
                        value: "",
                        displayValue: "",
                        line: documentLine,
                        isScalar: true))
                index += 1
                continue
            }

            let flowList = parsed.value.first == "[" && parsed.value.last == "]"
            let blockScalar = parsed.value.first == "|" || parsed.value.first == ">"
            let displayValue = flowList ? displayFlowList(parsed.value) : displayScalar(parsed.value)
            guard !displayValue.isEmpty else {
                index += 1
                continue
            }
            result.append(
                Property(
                    key: parsed.key,
                    value: parsed.value,
                    displayValue: displayValue,
                    line: documentLine,
                    isScalar: !flowList && !blockScalar))
            index += 1
        }
        return result
    }

    private static func topLevelProperty(in line: String) -> (key: String, value: String)? {
        guard !line.isEmpty, line.first != " " && line.first != "\t",
            let colon = line.firstIndex(of: ":")
        else { return nil }
        let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        guard isPropertyKey(key) else { return nil }
        let valueStart = line.index(after: colon)
        return (key, String(line[valueStart...]).trimmingCharacters(in: .whitespaces))
    }

    private static func isPropertyKey(_ key: String) -> Bool {
        !key.isEmpty && key.unicodeScalars.allSatisfy { !$0.properties.isWhitespace && $0 != ":" }
    }

    private static func displayFlowList(_ value: String) -> String {
        let inner = value.dropFirst().dropLast()
        return
            inner
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { displayScalar(String($0)) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private static func displayScalar(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return trimmed }
        if (trimmed.first == "\"" && trimmed.last == "\"") || (trimmed.first == "'" && trimmed.last == "'") {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    /// Finds the earliest `---` on its own line after `start`, handling LF,
    /// CRLF, and mixed-newline documents without skipping an earlier CRLF
    /// fence when a later LF line starts with `---`.
    private static func closingFenceRange(in markdown: String, from start: String.Index) -> Range<String.Index>? {
        var searchStart = start
        while searchStart < markdown.endIndex {
            let lf = markdown.range(of: "\n---", range: searchStart..<markdown.endIndex)
            let crlf = markdown.range(of: "\r\n---", range: searchStart..<markdown.endIndex)
            let candidate: Range<String.Index>?
            switch (lf, crlf) {
            case (let a?, let b?): candidate = a.lowerBound <= b.lowerBound ? a : b
            case (let a?, nil): candidate = a
            case (nil, let b?): candidate = b
            case (nil, nil): candidate = nil
            }
            guard let range = candidate else { return nil }
            let afterClose = range.upperBound
            if afterClose == markdown.endIndex {
                return range
            }
            let next = markdown[afterClose]
            if next == "\n" || next == "\r" || next == "\r\n" {
                return range
            }
            searchStart = afterClose
        }
        return nil
    }

    /// At least one `key: value` line, and every other non-blank line a
    /// continuation (indented or a `- ` list item) or a `#` comment. A
    /// Markdown heading alone never qualifies.
    static func looksLikeYAML(_ block: Substring) -> Bool {
        var keys = 0
        for line in block.split(whereSeparator: \.isNewline) {
            guard let first = line.first, !line.allSatisfy(\.isWhitespace) else { continue }
            if first == " " || first == "\t" || line == "-" || line.hasPrefix("- ") { continue }
            if first == "#" { continue }
            guard let colon = line.firstIndex(of: ":") else { return false }
            let after = line.index(after: colon)
            guard after == line.endIndex || line[after] == " " || line[after] == "\t" else { return false }
            keys += 1
        }
        return keys > 0
    }
}
