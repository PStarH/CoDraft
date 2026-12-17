import XCTest

@testable import CoDraft

final class LocalAIActionServiceTests: XCTestCase {
    private let url = URL(fileURLWithPath: "/tmp/local-ai.md")

    func testSummaryUsesHeadingsAndReadableParagraphsAndSkipsCode() {
        let markdown = """
            ---
            title: Plan
            ---
            # Release plan

            Ship the local tools next week. Keep the first version small.

            ```swift
            #if DEBUG
            print("ignore this")
            ```

            ## Follow up
            """
        let summary = LocalAIActionService.summarize(markdown)

        XCTAssertEqual(summary.points, ["Release plan", "Ship the local tools next week.", "Follow up"])
    }

    func testFormattingPreservesMarkdownProtectedRegions() {
        let markdown = "使用Swift开发\n\n```\nlet value=中文123\n```\n\n访问 https://example.com/中文path"
        let input = LocalAIInput(noteURL: url, title: "Example", markdown: markdown)
        let result = LocalAIActionService.perform(.cleanFormatting, input: input)

        guard case .cleaned(let text, let changed) = result else {
            return XCTFail("expected cleaned result")
        }
        XCTAssertTrue(changed)
        XCTAssertTrue(text.contains("使用 Swift 开发"))
        XCTAssertTrue(text.contains("let value=中文123"))
        XCTAssertTrue(text.contains("https://example.com/中文path"))
    }

    func testTaskExtractionUsesCoreMarkdownRules() {
        let markdown = """
            - [ ] Ship the release
            - [x] Already done

            ```
            - [ ] Ignore code
            ```
            """
        let input = LocalAIInput(noteURL: url, title: "Tasks", markdown: markdown)
        let result = LocalAIActionService.perform(.extractTasks, input: input)

        guard case .tasks(let tasks) = result else {
            return XCTFail("expected tasks result")
        }
        XCTAssertEqual(tasks.map(\.text), ["Ship the release"])
        XCTAssertEqual(tasks.first?.markdown, "- [ ] Ship the release")
    }

    func testContextIncludesTitleAndMarkdown() {
        let input = LocalAIInput(noteURL: url, title: "Project", markdown: "Body")
        let result = LocalAIActionService.perform(.copyContext, input: input)

        XCTAssertEqual(result.copyText, "# Project\n\nBody")
    }

    func testMultiContextKeepsFileBoundariesAndEstimatesTokens() {
        let context = LocalAIActionService.context(documents: [
            LocalAIContextDocument(title: "One", markdown: "First"),
            LocalAIContextDocument(title: "Two", markdown: "Second"),
        ])

        XCTAssertTrue(context.contains("--- file: One ---"))
        XCTAssertTrue(context.contains("--- end file ---"))
        XCTAssertTrue(context.contains("--- file: Two ---"))
        XCTAssertGreaterThan(LocalAIActionService.approximateTokenCount(context), 1)
    }

    func testWebProvidersOnlyAllowTheirOwnHTTPSOrigins() {
        XCTAssertTrue(AIWebProvider.chatGPT.allows(URL(string: "https://chatgpt.com/c/123")!))
        XCTAssertTrue(AIWebProvider.gemini.allows(URL(string: "https://accounts.google.com/signin")!))
        XCTAssertFalse(AIWebProvider.chatGPT.allows(URL(string: "https://claude.ai/new")!))
        XCTAssertFalse(AIWebProvider.gemini.allows(URL(string: "http://gemini.google.com/app")!))
        XCTAssertFalse(AIWebProvider.deepSeek.allows(URL(string: "https://example.com")!))
    }
}
