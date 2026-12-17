import AppKit
import MiaoYanCore
import Observation
import SwiftUI
import WebKit

@available(macOS 14, *)
@MainActor
@Observable
final class ShellAIState {
    var isPresented = false
    var webProvider: AIWebProvider = .chatGPT
    var prompt = ""
    var includesNoteContext = true
    var result: LocalAIActionResult?
    var status: String?
    var input: LocalAIInput?
    private(set) var requestID = 0
    @ObservationIgnored weak var webView: WKWebView?

    func clearResult() {
        result = nil
        status = nil
        input = nil
    }

    func beginRequest() -> Int {
        requestID &+= 1
        clearResult()
        return requestID
    }

    func invalidate() {
        requestID &+= 1
        clearResult()
    }

    func close() {
        isPresented = false
    }

    func switchWebProvider(_ provider: AIWebProvider) {
        webProvider = provider
        webView?.load(URLRequest(url: provider.url))
    }

    func insertIntoWeb(_ text: String, append: Bool = true, submit: Bool = false) {
        guard let webView, !text.isEmpty else { return }
        let literal = HtmlManager.jsStringLiteral(text)
        let provider = webProvider.rawValue
        let script = """
            (() => {
              const value = \(literal);
              const provider = \(HtmlManager.jsStringLiteral(provider));
              const append = \(append ? "true" : "false");
              const submit = \(submit ? "true" : "false");
              const selectors = {
                chatGPT: ['#prompt-textarea', 'textarea[data-id="root"]', '[contenteditable="true"][data-testid*="textbox"]', '[contenteditable="true"][aria-label*="Message"]'],
                claude: ['[contenteditable="true"][data-testid="composer"]', '[contenteditable="true"][aria-label*="prompt"]', 'textarea'],
                gemini: ['rich-textarea [contenteditable="true"]', 'textarea', '[contenteditable="true"][aria-label*="Enter"]'],
                deepSeek: ['textarea[placeholder*="Message"]', 'textarea[placeholder*="输入"]', 'textarea', '[contenteditable="true"][aria-label*="message"]']
              }[provider] || [];
              const sendSelectors = {
                chatGPT: ['button[data-testid="send-button"]', 'button[aria-label*="Send"]', 'button[aria-label*="发送"]'],
                claude: ['button[aria-label*="Send"]', 'button[type="submit"]'],
                gemini: ['button[aria-label*="Send"]', 'button[aria-label*="发送"]', 'button[type="submit"]'],
                deepSeek: ['button[aria-label*="Send"]', 'button[aria-label*="发送"]', 'button[type="submit"]']
              }[provider] || [];
              const candidates = selectors.flatMap((selector) => Array.from(document.querySelectorAll(selector)));
              const active = document.activeElement;
              if (active && candidates.includes(active)) candidates.unshift(active);
              const input = candidates.find((element) => {
                const rect = element.getBoundingClientRect();
                if (rect.width <= 0 || rect.height <= 0 || element.disabled || element.readOnly) return false;
                const label = `${element.getAttribute('aria-label') || ''} ${element.getAttribute('placeholder') || ''}`.toLowerCase();
                return !/(search|email|password|login|登录|搜索)/i.test(label);
              });
              if (!input) return false;
              input.focus();
              if (input instanceof HTMLTextAreaElement || input instanceof HTMLInputElement) {
                const next = append && input.value ? input.value + '\\n\\n' + value : value;
                const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(input), 'value')?.set;
                if (setter) setter.call(input, next); else input.value = next;
                input.dispatchEvent(new Event('input', { bubbles: true }));
              } else {
                if (!append) input.textContent = '';
                input.focus();
                document.execCommand('insertText', false, append ? value : value);
                input.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: value }));
              }
              if (submit) {
                const sendCandidates = sendSelectors.flatMap((selector) => Array.from(document.querySelectorAll(selector)));
                const send = sendCandidates.find((element) => {
                  const rect = element.getBoundingClientRect();
                  return rect.width > 0 && rect.height > 0 && !element.disabled;
                });
                if (send) send.click();
                return Boolean(send);
              }
              return true;
            })();
            """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                if submit, (result as? Bool) != true {
                    self.status = I18n.str("The web chat composer is not ready")
                } else if submit {
                    self.status = I18n.str("Sent to web chat")
                }
            }
        }
    }

    func selectedWebText(completion: @escaping (String) -> Void) {
        webView?.evaluateJavaScript("window.getSelection ? window.getSelection().toString() : ''") { result, _ in
            DispatchQueue.main.async { completion(result as? String ?? "") }
        }
    }
}

@available(macOS 14, *)
struct ShellAIPanel: View {
    @Bindable var model: ShellModel
    @Bindable var state: ShellAIState
    @State private var selectedAction: LocalAIAction = .summarize
    @State private var isRunning = false
    @State private var showsLocalTools = false

    var body: some View {
        VStack(spacing: 0) {
            header
            providerTabs
            contextCard
            WebAIWebView(state: state)
                .frame(minHeight: 260)
                .layoutPriority(1)
            composer
            DisclosureGroup(isExpanded: $showsLocalTools) {
                ScrollView {
                    localTools
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                }
                .frame(maxHeight: 230)
            } label: {
                Text(I18n.str("Local Note Tools"))
                    .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                    .foregroundStyle(ShellStyle.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(ShellStyle.field)
        }
        .frame(minWidth: 360, idealWidth: 480, maxWidth: 680)
        .background(ShellStyle.background.ignoresSafeArea())
        .onChange(of: model.selectedNoteURL) { _, _ in
            isRunning = false
            state.invalidate()
        }
        .onChange(of: model.contentRevision) { _, _ in
            isRunning = false
            state.invalidate()
        }
        .onChange(of: model.editorContentRevision) { _, _ in
            isRunning = false
            state.invalidate()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            SwiftUI.Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ShellStyle.accent)
            Text(I18n.str("AI Tools"))
                .font(ShellStyle.interface(14, weight: ShellStyle.titleWeight))
                .foregroundStyle(ShellStyle.text)
            Spacer()
            Button {
                state.close()
            } label: {
                SwiftUI.Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ShellStyle.tertiaryText)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(I18n.str("Close AI Tools"))
        }
        .padding(.horizontal, 14)
        .frame(height: ShellStyle.headerHeight)
        .background(ShellTitleBarArea())
        .background(ShellStyle.background)
    }

    private var providerTabs: some View {
        HStack(spacing: 4) {
            ForEach(AIWebProvider.allCases) { provider in
                Button {
                    guard provider != state.webProvider else { return }
                    state.switchWebProvider(provider)
                } label: {
                    Text(provider.title)
                        .font(ShellStyle.interface(12, weight: provider == state.webProvider ? ShellStyle.titleWeight : .regular))
                        .foregroundStyle(provider == state.webProvider ? ShellStyle.text : ShellStyle.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Metrics.fieldCornerRadius, style: .continuous)
                                .fill(provider == state.webProvider ? ShellStyle.selection : .clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(ShellStyle.field)
    }

    private var contextCard: some View {
        HStack(spacing: 8) {
            SwiftUI.Image(systemName: "doc.text")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ShellStyle.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.selectedNote?.getTitleWithoutLabel().isEmpty == false ? model.selectedNote?.getTitleWithoutLabel() ?? "" : I18n.str("No note selected"))
                    .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                    .foregroundStyle(ShellStyle.text)
                    .lineLimit(1)
                Text(model.selectedNotes.count > 1 ? String(format: I18n.str("%d notes selected for context"), model.selectedNotes.count) : I18n.str("Current note context"))
                    .font(ShellStyle.interface(11))
                    .foregroundStyle(ShellStyle.tertiaryText)
            }
            Spacer(minLength: 4)
            Toggle(I18n.str("Include context"), isOn: $state.includesNoteContext)
                .toggleStyle(.checkbox)
                .font(ShellStyle.interface(11))
                .foregroundStyle(ShellStyle.secondaryText)
                .disabled(model.selectedNote == nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(ShellStyle.background)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(I18n.str("Ask the official web chat"))
                    .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                    .foregroundStyle(ShellStyle.secondaryText)
                Spacer()
                Button {
                    importSelectedWebText()
                } label: {
                    Label(I18n.str("Insert Web Selection"), systemImage: "arrow.down.left.square")
                        .font(ShellStyle.interface(11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(ShellStyle.secondaryText)
            }
            TextEditor(text: $state.prompt)
                .font(ShellStyle.interface(12))
                .foregroundStyle(ShellStyle.text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 52, maxHeight: 82)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Metrics.fieldCornerRadius, style: .continuous)
                        .fill(ShellStyle.background)
                )
                .overlay(alignment: .topLeading) {
                    if state.prompt.isEmpty {
                        Text(I18n.str("Write a request, then send it to the selected provider"))
                            .font(ShellStyle.interface(12))
                            .foregroundStyle(ShellStyle.tertiaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 13)
                            .allowsHitTesting(false)
                    }
                }
            HStack(spacing: 8) {
                Button {
                    insertCurrentContextIntoWeb()
                } label: {
                    Label(I18n.str("Send Note to Web Chat"), systemImage: "doc.text")
                }
                .buttonStyle(.plain)
                .font(ShellStyle.interface(11))
                .foregroundStyle(ShellStyle.secondaryText)
                Spacer()
                Button {
                    sendPromptToWeb()
                } label: {
                    Label(I18n.str("Send"), systemImage: "arrow.up")
                        .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                        .foregroundStyle(ShellStyle.text)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(ShellStyle.selection, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(state.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(ShellStyle.field)
    }

    private var localTools: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(I18n.str("Local Note Tools"))
                .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                .foregroundStyle(ShellStyle.secondaryText)
            actionGrid
            resultView
        }
    }

    private func insertCurrentContextIntoWeb() {
        guard let note = model.selectedNote else { return }
        let selectedURLs = model.selectedNotes.map(\.url)
        let provider = state.webProvider
        model.flushEdits()
        Task { @MainActor in
            let documents = await contextDocuments(for: note)
            guard model.selectedNote?.url == note.url,
                model.selectedNotes.map(\.url) == selectedURLs,
                state.webProvider == provider
            else {
                state.status = I18n.str("The note changed. Run the action again.")
                return
            }
            let text = LocalAIActionService.context(documents: documents)
            state.insertIntoWeb(text)
        }
    }

    private func sendPromptToWeb() {
        let prompt = state.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        let note = model.selectedNote
        let selectedURLs = model.selectedNotes.map(\.url)
        let provider = state.webProvider
        model.flushEdits()
        Task { @MainActor in
            var message = prompt
            if state.includesNoteContext, let note {
                let documents = await contextDocuments(for: note)
                guard model.selectedNote?.url == note.url,
                    model.selectedNotes.map(\.url) == selectedURLs,
                    state.webProvider == provider
                else {
                    state.status = I18n.str("The note changed. Run the action again.")
                    return
                }
                message = "Request:\n\(prompt)\n\nContext:\n\(LocalAIActionService.context(documents: documents))"
            }
            state.insertIntoWeb(message, append: false, submit: true)
            state.prompt = ""
        }
    }

    private func importSelectedWebText() {
        let noteURL = model.selectedNote?.url
        state.selectedWebText { text in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                state.status = I18n.str("Select a web answer first")
                return
            }
            guard model.selectedNote?.url == noteURL else {
                state.status = I18n.str("The note changed. Run the action again.")
                return
            }
            insertIntoCurrentNote(text)
        }
    }

    private func insertIntoCurrentNote(_ text: String) {
        guard let note = model.selectedNote else { return }
        let insertion = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !insertion.isEmpty else { return }
        if model.editorMode != .preview,
            model.editor.textView.storageNote === note,
            model.editor.textView.window != nil
        {
            let range = model.editor.textView.selectedRange()
            model.editor.textView.insertText(insertion, replacementRange: range)
            state.status = I18n.str("Inserted into note")
            return
        }
        note.ensureContentLoaded()
        let current = note.content.string
        let separator = current.isEmpty || current.hasSuffix("\n\n") ? "" : current.hasSuffix("\n") ? "\n" : "\n\n"
        note.save(content: NSMutableAttributedString(string: current + separator + insertion))
        model.noteChangedOnDisk(note)
        state.status = I18n.str("Inserted into note")
    }

    private func contextDocuments(for note: Note) async -> [LocalAIContextDocument] {
        var documents: [LocalAIContextDocument] = []
        for selected in model.selectedNotes {
            await selected.ensureContentLoadedAsync()
            let markdown: String
            if selected.url == note.url,
                model.editor.textView.storageNote === selected,
                model.editor.textView.window != nil
            {
                markdown = model.editor.textView.string
            } else {
                markdown = selected.content.string
            }
            documents.append(LocalAIContextDocument(title: selected.getTitleWithoutLabel(), markdown: markdown))
        }
        if documents.isEmpty {
            await note.ensureContentLoadedAsync()
            documents = [LocalAIContextDocument(title: note.getTitleWithoutLabel(), markdown: note.content.string)]
        }
        return documents
    }

    private func contextHeader(note: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.getTitleWithoutLabel().isEmpty ? I18n.str("Untitled Note") : note.getTitleWithoutLabel())
                .font(ShellStyle.interface(13, weight: ShellStyle.titleWeight))
                .foregroundStyle(ShellStyle.text)
                .lineLimit(2)
            Text(I18n.str("Local actions only · no model or network"))
                .font(ShellStyle.interface(12))
                .foregroundStyle(ShellStyle.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
            if model.selectedNotes.count > 1 {
                Text(String(format: I18n.str("%d notes selected for context"), model.selectedNotes.count))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.tertiaryText)
            }
        }
    }

    private var actionGrid: some View {
        VStack(spacing: 8) {
            ForEach(LocalAIAction.allCases) { action in
                Button {
                    selectedAction = action
                    run(action)
                } label: {
                    HStack(spacing: 9) {
                        SwiftUI.Image(systemName: action.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 18)
                        Text(I18n.str(action.titleKey))
                            .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                        Spacer(minLength: 0)
                        SwiftUI.Image(systemName: "chevron.right")
                            .font(.system(size: Theme.Metrics.rowChevron, weight: .semibold))
                    }
                    .foregroundStyle(selectedAction == action ? ShellStyle.accent : ShellStyle.text)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Metrics.fieldCornerRadius, style: .continuous)
                            .fill(selectedAction == action ? ShellStyle.selection : ShellStyle.field)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(I18n.str(action.titleKey))
            }
        }
    }

    @ViewBuilder private var resultView: some View {
        if isRunning {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(I18n.str("Working locally…"))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.tertiaryText)
            }
        } else if let result = state.result {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(resultTitle)
                        .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                        .foregroundStyle(ShellStyle.text)
                    Spacer()
                    Button {
                        copy(result.copyText)
                    } label: {
                        SwiftUI.Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundStyle(ShellStyle.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(I18n.str("Copy Result"))
                    .accessibilityLabel(I18n.str("Copy Result"))
                }
                resultBody(result)
                if let status = state.status {
                    Text(status)
                        .font(ShellStyle.interface(12))
                        .foregroundStyle(ShellStyle.tertiaryText)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: Theme.Metrics.fieldCornerRadius, style: .continuous)
                    .fill(ShellStyle.field)
            )
        } else {
            Text(I18n.str("Choose an action to inspect this note."))
                .font(ShellStyle.interface(12))
                .foregroundStyle(ShellStyle.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func resultBody(_ result: LocalAIActionResult) -> some View {
        switch result {
        case .summary(let summary):
            if summary.points.isEmpty {
                Text(I18n.str("No readable content found."))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(summary.points.enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .top, spacing: 7) {
                            SwiftUI.Image(systemName: "circle.fill")
                                .font(.system(size: 4))
                                .padding(.top, 6)
                            Text(point)
                                .font(ShellStyle.interface(12))
                                .foregroundStyle(ShellStyle.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        case .cleaned(let text, let changed):
            VStack(alignment: .leading, spacing: 10) {
                Text(changed ? text : I18n.str("Formatting is already clean."))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if changed, canApplyCleanedFormatting {
                    Button {
                        applyCleanedFormatting(text)
                    } label: {
                        Text(I18n.str("Apply to Note"))
                            .font(ShellStyle.interface(12, weight: ShellStyle.titleWeight))
                            .foregroundStyle(ShellStyle.text)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.Metrics.fieldCornerRadius, style: .continuous)
                                    .fill(ShellStyle.selection))
                    }
                    .buttonStyle(.plain)
                }
            }
        case .tasks(let tasks):
            if tasks.isEmpty {
                Text(I18n.str("No open tasks found."))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(tasks) { task in
                        HStack(alignment: .top, spacing: 7) {
                            SwiftUI.Image(systemName: "square")
                                .font(.system(size: 11))
                                .foregroundStyle(ShellStyle.secondaryText)
                            Text(task.text.isEmpty ? I18n.str("Untitled task") : task.text)
                                .font(ShellStyle.interface(12))
                                .foregroundStyle(ShellStyle.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        case .context(let context):
            VStack(alignment: .leading, spacing: 6) {
                Text(context)
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: I18n.str("Approximately %d tokens"), LocalAIActionService.approximateTokenCount(context)))
                    .font(ShellStyle.interface(12))
                    .foregroundStyle(ShellStyle.tertiaryText)
            }
        }
    }

    private var resultTitle: String {
        switch state.result {
        case .summary: return I18n.str("Summary")
        case .cleaned: return I18n.str("Cleaned Formatting")
        case .tasks: return I18n.str("Open Tasks")
        case .context: return I18n.str("Context")
        case nil: return ""
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            SwiftUI.Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 22))
                .foregroundStyle(ShellStyle.tertiaryText)
            Text(I18n.str("Open a note to use local tools."))
                .font(ShellStyle.interface(12))
                .foregroundStyle(ShellStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    private func run(_ action: LocalAIAction) {
        guard let note = model.selectedNote else { return }
        let noteURL = note.url
        selectedAction = action
        let requestID = state.beginRequest()
        isRunning = true
        model.flushEdits()
        Task { @MainActor in
            let markdown: String
            if model.editor.textView.storageNote === note, model.editor.textView.window != nil {
                markdown = model.editor.textView.string
            } else {
                await note.ensureContentLoadedAsync()
                markdown = note.content.string
            }
            guard requestID == state.requestID else { return }
            guard !Task.isCancelled, model.selectedNote?.url == noteURL else {
                isRunning = false
                return
            }
            let input = LocalAIInput(
                noteURL: noteURL,
                title: note.getTitleWithoutLabel(),
                markdown: markdown)
            let output: LocalAIActionResult
            if action == .copyContext, model.selectedNotes.count > 1 {
                var documents = [LocalAIContextDocument(title: input.title, markdown: input.markdown)]
                for other in model.selectedNotes where other.url != note.url {
                    await other.ensureContentLoadedAsync()
                    documents.append(LocalAIContextDocument(title: other.getTitleWithoutLabel(), markdown: other.content.string))
                }
                let context = await Task.detached(priority: .userInitiated) {
                    LocalAIActionService.context(documents: documents)
                }.value
                output = .context(context)
            } else {
                output = await Task.detached(priority: .userInitiated) {
                    LocalAIActionService.perform(action, input: input)
                }.value
            }
            guard requestID == state.requestID, model.selectedNote?.url == noteURL else {
                isRunning = false
                return
            }
            state.input = input
            state.result = output
            state.status = nil
            if action == .copyContext {
                copy(state.result?.copyText ?? "")
            }
            isRunning = false
        }
    }

    private var canApplyCleanedFormatting: Bool {
        guard let note = model.selectedNote else { return false }
        return model.editorMode != .preview && !model.isPresenting
            && model.editor.textView.storageNote === note
            && model.editor.textView.window != nil
    }

    private func applyCleanedFormatting(_ text: String) {
        guard canApplyCleanedFormatting, let note = model.selectedNote,
            state.input?.noteURL == note.url,
            state.input?.markdown == model.editor.textView.string
        else {
            state.status = I18n.str("The note changed. Run the action again.")
            return
        }
        guard model.editor.textView.replaceWholeBuffer(with: text, note: note) else {
            state.status = I18n.str("Formatting could not be applied.")
            return
        }
        note.save(attributed: model.editor.textView.attributedString())
        state.status = I18n.str("Formatting applied")
    }

    private func copy(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.status = I18n.str("Copied to clipboard")
    }
}

@available(macOS 14, *)
@MainActor
struct WebAIWebView: NSViewRepresentable {
    let state: ShellAIState

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15"
        webView.allowsMagnification = true
        context.coordinator.provider = state.webProvider
        webView.navigationDelegate = context.coordinator
        state.webView = webView
        webView.load(URLRequest(url: state.webProvider.url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        state.webView = webView
        context.coordinator.provider = state.webProvider
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var provider: AIWebProvider = .chatGPT

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url, provider.allows(url)
            else {
                if let url = navigationAction.request.url, ["http", "https"].contains(url.scheme?.lowercased()) {
                    NSWorkspace.shared.open(url)
                }
                return .cancel
            }
            return .allow
        }
    }
}
