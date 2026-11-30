import XCTest
@testable import KShellCore

final class MarkdownTests: XCTestCase {
    func testHeadingsParagraphsAndRules() {
        let blocks = Markdown.parse("# Title ##\n\nOne line\nand the next.\n\n---\n## C#")
        XCTAssertEqual(blocks, [
            .heading(level: 1, text: "Title"),
            .paragraph("One line\nand the next."),
            .rule,
            .heading(level: 2, text: "C#"),
        ])
    }

    func testNestedAndTaskLists() {
        let blocks = Markdown.parse("- one\n  - inner\n    wrapped\n- [x] done\n\n1. first\n2) second")
        XCTAssertEqual(blocks, [
            .list([
                .init(depth: 0, number: nil, checked: nil, text: "one"),
                .init(depth: 1, number: nil, checked: nil, text: "inner\nwrapped"),
                .init(depth: 0, number: nil, checked: true, text: "done"),
                .init(depth: 0, number: 1, checked: nil, text: "first"),
                .init(depth: 0, number: 2, checked: nil, text: "second"),
            ]),
        ])
    }

    func testCodeFencesKeepTheirInsides() {
        XCTAssertEqual(Markdown.parse("```swift\nlet a = 1\n\n# not a heading\n```\nafter"), [
            .code(language: "swift", text: "let a = 1\n\n# not a heading"),
            .paragraph("after"),
        ])
        // still arriving: code to the end
        XCTAssertEqual(Markdown.parse("~~~\npartial"), [.code(language: "", text: "partial")])
    }

    func testTables() {
        let blocks = Markdown.parse("| a | b | c |\n|:--|:-:|--:|\n| 1 | x \\| y |\n| 2 | 3 | 4 | 5 |")
        XCTAssertEqual(blocks, [
            .table(header: ["a", "b", "c"], alignments: [.leading, .center, .trailing],
                   rows: [["1", "x | y", ""], ["2", "3", "4"]]),
        ])
    }

    func testQuotes() {
        XCTAssertEqual(Markdown.parse("> said\n> twice\nafter"), [.quote("said\ntwice"), .paragraph("after")])
    }

    func testInlineCodeIsMonospaced() {
        let text = Markdown.inline("run `ls` now", size: 13, code: .red, codeGround: .clear)
        XCTAssertEqual(String(text.characters), "run ls now")
        let code = text.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }
        XCTAssertEqual(code.count, 1)
        XCTAssertNotNil(code.first?.font)
    }

    func testSoftBreaksJoinHardBreaksStay() {
        XCTAssertEqual(String(Markdown.inline("a\nb  \nc", size: 13, code: .red, codeGround: .clear).characters), "a b\nc")
    }
}
