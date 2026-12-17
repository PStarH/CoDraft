import Cocoa
import MiaoYanCore
import WebKit

struct PreviewEditRequest: Sendable {
    let bodyLine: Int
    let key: String
    let notePath: String
    let generation: Int
    let token: String
    let text: String
    let originalText: String
    let kind: String
    let requestID: String

    init?(body: Any) {
        let key = (body as? [String: Any])?["key"] as? String ?? ""
        guard let body = body as? [String: Any],
            let bodyLine = (body["line"] as? NSNumber)?.intValue,
            let notePath = body["notePath"] as? String,
            let generation = (body["generation"] as? NSNumber)?.intValue,
            let token = body["token"] as? String,
            let text = body["text"] as? String,
            let originalText = body["originalText"] as? String,
            let kind = body["kind"] as? String,
            let requestID = body["requestID"] as? String,
            bodyLine > 0,
            generation >= 0,
            !notePath.isEmpty,
            !token.isEmpty,
            text.utf16.count <= 20_000,
            originalText.utf16.count <= 20_000,
            !requestID.isEmpty,
            requestID.count < 128
        else { return nil }
        self.bodyLine = bodyLine
        self.key = key
        self.notePath = notePath
        self.generation = generation
        self.token = token
        self.text = text
        self.originalText = originalText
        self.kind = kind
        self.requestID = requestID
    }
}

enum PreviewEditLine {
    private struct Pieces {
        let prefix: String
        let rendered: String
        let suffix: String
        let quote: Character?
    }

    private static let paragraphPattern = try! NSRegularExpression(pattern: #"^([ \t]{0,3})(.*)$"#)
    private static let headingPattern = try! NSRegularExpression(pattern: #"^([ \t]{0,3})(#{1,6}[ \t]+)(.*)$"#)
    private static let listPattern = try! NSRegularExpression(pattern: #"^([ \t]*(?:[-*+]|[0-9]{1,9}[.)])[ \t]+)(.*)$"#)
    private static let quotePattern = try! NSRegularExpression(pattern: #"^([ \t]{0,3}>[ \t]+)(.*)$"#)
    private static let closingHeadingPattern = try! NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#)

    static func replacing(
        markdown: String,
        bodyLine: Int,
        key: String = "",
        kind: String,
        originalText: String,
        with newText: String
    ) -> (range: NSRange, replacement: String)? {
        guard bodyLine > 0,
            newText.utf16.count <= 20_000,
            !newText.unicodeScalars.contains(where: isLineBreakOrControl)
        else { return nil }

        let documentLine: Int
        if kind == "frontmatter" {
            guard !key.isEmpty else { return nil }
            documentLine = bodyLine - 1
        } else {
            documentLine = Frontmatter.lineCount(of: markdown) + bodyLine - 1
        }
        let source = markdown as NSString
        guard let range = SourceLines.range(ofLine: documentLine, in: source) else { return nil }
        let sourceLine = source.substring(with: range)
        guard
            let pieces = kind == "frontmatter"
                ? frontmatterPieces(key: key, sourceLine: sourceLine)
                : pieces(for: kind, sourceLine: sourceLine),
            normalized(pieces.rendered) == normalized(originalText)
        else { return nil }

        let cleanText = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        let escapedText: String
        switch pieces.quote {
        case "\"":
            escapedText =
                cleanText
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
        case "'":
            escapedText = cleanText.replacingOccurrences(of: "'", with: "''")
        default:
            escapedText = needsYAMLQuoting(cleanText) ? "\"\(escapeDoubleQuoted(cleanText))\"" : cleanText
        }
        return (range, pieces.prefix + escapedText + pieces.suffix)
    }

    private static func frontmatterPieces(key: String, sourceLine: String) -> Pieces? {
        let ns = sourceLine as NSString
        let pattern = #"^([ \t]*)"# + NSRegularExpression.escapedPattern(for: key) + #"([ \t]*:[ \t]*)(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: sourceLine, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        let prefix = ns.substring(with: NSRange(location: 0, length: match.range(at: 3).location))
        let value = ns.substring(with: match.range(at: 3))
        guard !value.hasPrefix("|") && !value.hasPrefix(">") else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDoubleQuoted = trimmed.first == "\"" && trimmed.last == "\""
        let isSingleQuoted = trimmed.first == "'" && trimmed.last == "'"
        let suffix = isDoubleQuoted || isSingleQuoted ? String(trimmed.suffix(1)) : ""
        let opening = isDoubleQuoted || isSingleQuoted ? String(trimmed.prefix(1)) : ""
        return Pieces(
            prefix: prefix + opening,
            rendered: displayScalar(value),
            suffix: suffix,
            quote: isDoubleQuoted ? "\"" : isSingleQuoted ? "'" : nil)
    }

    private static func displayScalar(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return trimmed }
        if (trimmed.first == "\"" && trimmed.last == "\"") || (trimmed.first == "'" && trimmed.last == "'") {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed
    }

    private static func needsYAMLQuoting(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == value, !trimmed.isEmpty else { return true }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("-") || trimmed.hasPrefix("?")
            || trimmed.hasPrefix(":") || trimmed.hasPrefix("[") || trimmed.hasPrefix("{")
            || trimmed.hasPrefix("!") || trimmed.hasPrefix("&") || trimmed.hasPrefix("*")
            || trimmed.hasPrefix("|") || trimmed.hasPrefix(">") || trimmed.hasPrefix("@")
            || trimmed.hasPrefix("`")
        {
            return true
        }
        return trimmed.contains(": ") || trimmed.contains(" #")
    }

    private static func escapeDoubleQuoted(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func pieces(for kind: String, sourceLine: String) -> Pieces? {
        let sourceLeading = sourceLine.prefix { $0 == " " || $0 == "\t" }
        guard sourceLeading.count <= 3 else { return nil }

        let regex: NSRegularExpression
        switch kind {
        case "p": regex = paragraphPattern
        case "li": regex = listPattern
        case "h1", "h2", "h3", "h4", "h5", "h6": regex = headingPattern
        case "blockquote": regex = quotePattern
        default: return nil
        }

        let matchRange = NSRange(location: 0, length: (sourceLine as NSString).length)
        guard let match = regex.firstMatch(in: sourceLine, options: [], range: matchRange) else { return nil }
        let ns = sourceLine as NSString

        if kind == "p" {
            let prefix = ns.substring(with: match.range(at: 1))
            let content = ns.substring(with: match.range(at: 2))
            guard prefix.count == sourceLeading.count else { return nil }
            return Pieces(prefix: prefix, rendered: content, suffix: "", quote: nil)
        }

        if kind == "li" {
            return Pieces(
                prefix: ns.substring(with: match.range(at: 1)),
                rendered: ns.substring(with: match.range(at: 2)),
                suffix: "", quote: nil)
        }

        if kind == "blockquote" {
            return Pieces(
                prefix: ns.substring(with: match.range(at: 1)),
                rendered: ns.substring(with: match.range(at: 2)),
                suffix: "", quote: nil)
        }

        let marker = ns.substring(with: match.range(at: 2))
        let level = marker.prefix { $0 == "#" }.count
        guard level == Int(kind.dropFirst()) else { return nil }
        let content = ns.substring(with: match.range(at: 3))
        let rendered = closingHeadingPattern.stringByReplacingMatches(
            in: content,
            options: [],
            range: NSRange(location: 0, length: (content as NSString).length),
            withTemplate: "")
        let prefixRange = NSRange(
            location: match.range(at: 1).location,
            length: NSMaxRange(match.range(at: 2)) - match.range(at: 1).location)
        return Pieces(prefix: ns.substring(with: prefixRange), rendered: rendered, suffix: "", quote: nil)
    }

    private static func normalized(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    private static func isLineBreakOrControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F, 0x2028, 0x2029:
            return true
        default:
            return false
        }
    }
}

final class HandlerPreviewEdit: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let preview = message.webView as? MPreviewView,
            let request = PreviewEditRequest(body: message.body)
        else { return }
        Task { @MainActor [weak preview] in
            preview?.handlePreviewEdit(request)
        }
    }
}

/// The TOC badge reached the screen, so it is not offered again.
class HandlerTOCTip: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        UserDefaultsManagement.hasShownTOCTip = true
    }
}
/// A remote image the page measured once it loaded (`data-measure`), kept so
/// the next render reserves its box (`RemoteImageSizes`).
class HandlerImageSize: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let body = message.body as? [String: Any], let url = body["src"] as? String,
            let width = (body["width"] as? NSNumber)?.intValue, let height = (body["height"] as? NSNumber)?.intValue
        else { return }
        RemoteImageSizes.shared.record(url: url, width: width, height: height)
    }
}
/// A remote image the page has no size for yet asks for one here; the size
/// read from the file's header goes back to the page, which gives the image's
/// box its ratio while the file is still downloading (`RemoteImageProbe`).
class HandlerImageProbe: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let src = message.body as? String, !src.isEmpty, src.count < 4096 else { return }
        Task { @MainActor [weak webView = message.webView] in
            guard let size = await RemoteImageProbe.shared.size(of: src), let webView else { return }
            let script = "window.MiaoYanCommon && MiaoYanCommon.applyImageSize(\(HtmlManager.jsStringLiteral(src)), \(size.width), \(size.height));"
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
    }
}
class HandlerCheckbox: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let position = message.body as? String else { return }
        // Toggle the note the preview shows, which can trail the list
        // selection while a render is still landing.
        let preview = message.webView as? MPreviewView
        guard let note = preview?.displayedNote ?? EditTextView.note else { return }
        note.ensureContentLoaded()
        let text = note.content.unLoadImages().string

        guard position.hasPrefix("line:"), let bodyLine = Int(position.dropFirst(5)),
            let range = HandlerCheckbox.taskMarkerRange(in: text, bodyLine: bodyLine)
        else { return }
        let marker = (text as NSString).substring(with: range)
        let toggled = marker == " " ? "x" : " "

        // An editable editor holding this note takes the edit itself, so the
        // next keystroke cannot copy the old buffer back over the toggle. In
        // preview mode the editor is read-only and would drop the insert.
        if let editor = preview?.window.flatMap(HandlerCheckbox.editor(in:)), editor.isEditable,
            editor.storageNote === note, editor.string == text
        {
            editor.insertText(toggled, replacementRange: range)
            return
        }
        let updated = NSMutableAttributedString(string: text)
        updated.replaceCharacters(in: range, with: toggled)
        note.save(content: updated)
    }

    /// The range of the space or x inside `[ ]` on the task item at
    /// `bodyLine`; the iPhone reader ticks through the same `TaskMarker`.
    nonisolated static func taskMarkerRange(in text: String, bodyLine: Int) -> NSRange? {
        TaskMarker.range(in: text, bodyLine: bodyLine)
    }

    private static func editor(in window: NSWindow) -> EditTextView? {
        var stack: [NSView] = window.contentView.map { [$0] } ?? []
        while let view = stack.popLast() {
            if let editor = view as? EditTextView { return editor }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }
}

// Used to solve the adaptation of the left border/title color change with background color in PPT mode.

class HandlerRevealBackgroundColor: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let vc = AppContext.shared.viewController else { return }
        let message = (message.body as! String).trimmingCharacters(in: .whitespacesAndNewlines)
        if message == "" {
            vc.titleLabel.backgroundColor = Theme.backgroundColor
        } else {
            vc.sidebarSplitView.setValue(NSColor(css: message), forKey: "dividerColor")
            vc.splitView.setValue(NSColor(css: message), forKey: "dividerColor")
        }
    }
}

class HandlerPreviewScroll: NSObject, WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard let previewView = message.webView as? MPreviewView else {
            return
        }

        guard let dict = message.body as? [String: Any],
            let lineNum = (dict["line"] as? NSNumber)?.doubleValue
        else { return }
        Task { @MainActor in
            previewView.recordPreviewScroll(line: CGFloat(lineNum))
        }
    }
}
