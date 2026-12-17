import XCTest

import MiaoYanCore

final class FrontmatterTests: XCTestCase {
    private func body(_ text: String) -> String { String(Frontmatter.body(of: text)) }

    func testStripsFrontmatterWithOrWithoutTitleKey() {
        XCTAssertEqual(body("---\ntitle: Hello\ndate: 2026-07-13\n---\nBody text"), "Body text")
        XCTAssertEqual(body("---\ntags: [ai, notes]\ndraft: true\n---\nBody text"), "Body text")
    }

    func testKeepsTextThatDoesNotOpenWithAFence() {
        let text = "# Heading\n\n---\n\nafter a rule"
        XCTAssertEqual(body(text), text)
    }

    func testKeepsTextWhenTheFenceNeverClosesOnItsOwnLine() {
        XCTAssertEqual(body("---\nkey: value\nno closing fence"), "---\nkey: value\nno closing fence")
        XCTAssertEqual(body("---\nkey: value\n----\nstill inside"), "---\nkey: value\n----\nstill inside")
    }

    func testFrontmatterOnlyDocumentBecomesEmpty() {
        XCTAssertEqual(body("---\nkey: value\n---"), "")
    }

    func testCRLFDocuments() {
        XCTAssertEqual(body("---\r\nkey: value\r\n---\r\nBody"), "Body")
    }

    func testKeepsASlideDeckThatOpensWithARule() {
        let deck = "---\n\n## niaho\n\n---\n\n## niha\n\n---\n"
        XCTAssertEqual(body(deck), deck)
        XCTAssertFalse(Frontmatter.opensUnclosedBlock(deck))
    }

    func testStripsYAMLWithListsAndComments() {
        XCTAssertEqual(body("---\n# draft\ntags:\n  - ai\n- notes\ndate: 2026/10/12\n---\nBody"), "Body")
    }

    func testKeepsABlockWithoutKeys() {
        XCTAssertEqual(body("---\nJust a sentence\n---\nBody"), "---\nJust a sentence\n---\nBody")
        XCTAssertEqual(body("---\nsee https://example.com\n---\nBody"), "---\nsee https://example.com\n---\nBody")
    }

    func testOpensUnclosedBlock() {
        XCTAssertTrue(Frontmatter.opensUnclosedBlock("---\ntitle: Long"))
        XCTAssertFalse(Frontmatter.opensUnclosedBlock("---\ntitle: Long\n---\nBody"))
        XCTAssertFalse(Frontmatter.opensUnclosedBlock("# Heading"))
    }

    func testLineCountCoversTheBlockInBothLineEndings() {
        XCTAssertEqual(Frontmatter.lineCount(of: "---\ntitle: A\ntags: b\n---\nBody"), 4)
        XCTAssertEqual(Frontmatter.lineCount(of: "---\r\ntitle: A\r\n---\r\nBody"), 3)
        XCTAssertEqual(Frontmatter.lineCount(of: "# No frontmatter\nBody"), 0)
    }

    func testPresentationKeepsUnknownYAMLAndExtractsKnownProperties() throws {
        let markdown = "---\ntitle: Hello & goodbye\ndate: 2026-12-12\nauthor: Ada\ntags: [swift, notes]\nstatus: draft\ncustom: <keep>\n---\nBody"

        let presentation = try XCTUnwrap(Frontmatter.presentation(of: markdown))

        XCTAssertEqual(presentation.body, "Body")
        XCTAssertEqual(presentation.lineCount, 8)
        XCTAssertEqual(presentation.raw, "title: Hello & goodbye\ndate: 2026-12-12\nauthor: Ada\ntags: [swift, notes]\nstatus: draft\ncustom: <keep>")
        XCTAssertEqual(presentation.properties.map(\.key), ["title", "date", "author", "tags", "status", "custom"])
        XCTAssertEqual(presentation.properties.map(\.displayValue), ["Hello & goodbye", "2026-12-12", "Ada", "swift, notes", "draft", "<keep>"])
        XCTAssertEqual(presentation.properties.map(\.line), [2, 3, 4, 5, 6, 7])
        XCTAssertFalse(try XCTUnwrap(presentation.properties.first(where: { $0.key == "tags" })).isScalar)
    }

    func testPresentationHandlesBlockTagsAndRejectsSlideDecks() throws {
        let markdown = "---\r\ntitle: Notes\r\ntags:\r\n  - one\r\n  - two\r\n---\r\nBody"
        let presentation = try XCTUnwrap(Frontmatter.presentation(of: markdown))
        let tags = try XCTUnwrap(presentation.properties.first(where: { $0.key == "tags" }))

        XCTAssertEqual(presentation.body, "Body")
        XCTAssertEqual(tags.displayValue, "one, two")
        XCTAssertEqual(tags.line, 3)
        XCTAssertFalse(tags.isScalar)

        let deck = "---\n\n## Slide\n\n---\n\n## Next\n"
        XCTAssertNil(Frontmatter.presentation(of: deck))
    }
}
