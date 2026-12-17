import Foundation
import MiaoYanCore

enum AIWebProvider: String, CaseIterable, Hashable, Identifiable, Sendable {
    case chatGPT
    case claude
    case gemini
    case deepSeek

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .deepSeek: return "DeepSeek"
        }
    }

    var url: URL {
        switch self {
        case .chatGPT: return URL(string: "https://chatgpt.com/")!
        case .claude: return URL(string: "https://claude.ai/new")!
        case .gemini: return URL(string: "https://gemini.google.com/app")!
        case .deepSeek: return URL(string: "https://chat.deepseek.com/")!
        }
    }

    func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        let allowed: Set<String>
        switch self {
        case .chatGPT: allowed = ["chatgpt.com", "chat.openai.com", "auth.openai.com", "auth0.openai.com"]
        case .claude: allowed = ["claude.ai", "accounts.anthropic.com"]
        case .gemini: allowed = ["gemini.google.com", "accounts.google.com", "consent.google.com"]
        case .deepSeek: allowed = ["chat.deepseek.com", "deepseek.com", "platform.deepseek.com"]
        }
        return allowed.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

enum LocalAIAction: String, CaseIterable, Hashable, Identifiable, Sendable {
    case summarize
    case cleanFormatting
    case extractTasks
    case copyContext

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .summarize: return "text.quote"
        case .cleanFormatting: return "wand.and.stars"
        case .extractTasks: return "checklist"
        case .copyContext: return "doc.on.doc"
        }
    }

    var titleKey: String {
        switch self {
        case .summarize: return "Summarize"
        case .cleanFormatting: return "Clean Formatting"
        case .extractTasks: return "Extract Tasks"
        case .copyContext: return "Copy Context"
        }
    }
}

struct LocalAIInput: Equatable, Sendable {
    let noteURL: URL
    let title: String
    let markdown: String
}

struct LocalAIContextDocument: Equatable, Sendable {
    let title: String
    let markdown: String
}

struct LocalAISummary: Equatable, Sendable {
    let points: [String]

    var markdown: String {
        points.map { "- \($0)" }.joined(separator: "\n")
    }
}

struct LocalAITask: Equatable, Identifiable, Sendable {
    let line: Int
    let bodyLine: Int
    let text: String

    var id: Int { line }
    var markdown: String { text.isEmpty ? "- [ ]" : "- [ ] \(text)" }
}

enum LocalAIActionResult: Equatable, Sendable {
    case summary(LocalAISummary)
    case cleaned(text: String, changed: Bool)
    case tasks([LocalAITask])
    case context(String)

    var copyText: String {
        switch self {
        case .summary(let summary): return summary.markdown
        case .cleaned(let text, _): return text
        case .tasks(let tasks): return tasks.map(\.markdown).joined(separator: "\n")
        case .context(let context): return context
        }
    }
}

enum LocalAIActionService {
    static func perform(_ action: LocalAIAction, input: LocalAIInput) -> LocalAIActionResult {
        switch action {
        case .summarize:
            return .summary(summarize(input.markdown))
        case .cleanFormatting:
            let cleaned = TypographyCleaner.clean(input.markdown)
            return .cleaned(text: cleaned, changed: cleaned != input.markdown)
        case .extractTasks:
            return .tasks(extractTasks(from: input.markdown))
        case .copyContext:
            return .context(context(title: input.title, markdown: input.markdown))
        }
    }

    static func summarize(_ markdown: String, maxPoints: Int = 6) -> LocalAISummary {
        guard maxPoints > 0 else { return LocalAISummary(points: []) }

        let body = String(Frontmatter.body(of: markdown))
        var points: [String] = []
        var paragraphLines: [String] = []
        var fence: (marker: Character, length: Int)?

        func finishParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let text = paragraphLines.joined(separator: " ")
            paragraphLines.removeAll(keepingCapacity: true)
            if let readable = readableSentence(from: text), !readable.isEmpty {
                points.append(readable)
            }
        }

        for rawLine in body.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            let unquoted = unquote(trimmed)

            if let activeFence = fence {
                if isClosingFence(unquoted, marker: activeFence.marker, length: activeFence.length) {
                    fence = nil
                }
                continue
            }

            if let opening = openingFence(unquoted) {
                finishParagraph()
                fence = opening
                continue
            }

            if rawLine.hasPrefix("    ") || rawLine.hasPrefix("\t") {
                finishParagraph()
                continue
            }

            if trimmed.isEmpty {
                finishParagraph()
                continue
            }

            if let heading = headingTitle(from: unquoted) {
                finishParagraph()
                points.append(heading)
                continue
            }

            if isHorizontalRule(unquoted) {
                finishParagraph()
                continue
            }

            paragraphLines.append(trimmed)
        }
        finishParagraph()

        let candidates = points
        points.removeAll(keepingCapacity: true)
        for point in candidates where !point.isEmpty {
            let key = point.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            guard !points.contains(where: { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == key }) else {
                continue
            }
            points.append(point)
            if points.count == maxPoints { break }
        }
        return LocalAISummary(points: points)
    }

    static func extractTasks(from markdown: String) -> [LocalAITask] {
        NoteMetadataIndex.extractOpenTasks(from: markdown).map {
            LocalAITask(line: $0.line, bodyLine: $0.bodyLine, text: $0.text)
        }
    }

    static func context(title: String, markdown: String) -> String {
        let noteTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let heading = noteTitle.isEmpty ? "Untitled Note" : noteTitle
        let body = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? "# \(heading)" : "# \(heading)\n\n\(body)"
    }

    static func context(documents: [LocalAIContextDocument], maxCharacters: Int = 200_000) -> String {
        var output = ""
        for (index, document) in documents.enumerated() {
            let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let heading = title.isEmpty ? "Untitled Note" : title
            let body = document.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            let entry = "--- file: \(heading) ---\n\(body)\n--- end file ---"
            let separator = index == 0 ? "" : "\n\n"
            guard output.count + separator.count + entry.count <= maxCharacters else {
                output += "\n\n--- context truncated ---"
                break
            }
            output += separator + entry
        }
        return output
    }

    static func approximateTokenCount(_ text: String) -> Int {
        max(1, (text.unicodeScalars.count + 3) / 4)
    }

    private static func openingFence(_ line: String) -> (marker: Character, length: Int)? {
        let characters = Array(line)
        guard let marker = characters.first, marker == "`" || marker == "~" else { return nil }
        var length = 0
        while length < characters.count, characters[length] == marker { length += 1 }
        guard length >= 3 else { return nil }
        return (marker, length)
    }

    private static func isClosingFence(_ line: String, marker: Character, length: Int) -> Bool {
        let characters = Array(line)
        guard characters.first == marker else { return false }
        var run = 0
        while run < characters.count, characters[run] == marker { run += 1 }
        guard run >= length else { return false }
        return characters.dropFirst(run).allSatisfy(\.isWhitespace)
    }

    private static func unquote(_ line: String) -> String {
        var value = line
        while value.first == ">" {
            value.removeFirst()
            value = value.trimmingCharacters(in: .whitespaces)
        }
        return value
    }

    private static func headingTitle(from line: String) -> String? {
        let characters = Array(line)
        guard characters.first == "#" else { return nil }
        var end = 0
        while end < characters.count, characters[end] == "#" { end += 1 }
        guard (1...6).contains(end), end < characters.count, characters[end].isWhitespace else { return nil }

        var title = String(characters.dropFirst(end)).trimmingCharacters(in: .whitespacesAndNewlines)
        while title.last == "#" {
            title.removeLast()
            title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return title.isEmpty ? nil : readableSentence(from: title)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let characters = Array(line.replacingOccurrences(of: " ", with: ""))
        guard characters.count >= 3, let first = characters.first, first == "-" || first == "*" || first == "_" else {
            return false
        }
        return characters.allSatisfy { $0 == first }
    }

    private static func readableSentence(from raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        value = removeListMarker(from: value)
        value = value.replacingOccurrences(of: "`", with: "")
        value = value.replacingOccurrences(of: "**", with: "")
        value = value.replacingOccurrences(of: "__", with: "")
        value = value.replacingOccurrences(of: "~~", with: "")
        value = value.replacingOccurrences(of: "  ", with: " ")
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("![") else { return nil }

        let terminators: Set<Character> = ["\u{002E}", "\u{0021}", "\u{003F}", "。", "\u{FF01}", "\u{FF1F}"]
        var sentence = ""
        for character in value {
            sentence.append(character)
            if sentence.count >= 24, terminators.contains(character) { break }
            if sentence.count >= 180 { break }
        }
        return sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removeListMarker(from value: String) -> String {
        let characters = Array(value)
        guard let first = characters.first else { return value }
        if ["-", "*", "+"].contains(first), characters.dropFirst().first?.isWhitespace == true {
            return String(characters.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        var index = 0
        while index < characters.count, characters[index].isNumber { index += 1 }
        if index > 0, index < characters.count, [".", ")"].contains(characters[index]),
            index + 1 < characters.count, characters[index + 1].isWhitespace
        {
            return String(characters.dropFirst(index + 1)).trimmingCharacters(in: .whitespaces)
        }
        return value
    }
}
