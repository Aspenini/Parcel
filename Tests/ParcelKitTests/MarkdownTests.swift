import XCTest
@testable import ParcelKit

final class MarkdownTests: XCTestCase {
    func testRendersHeadingsAndParagraphs() {
        let html = Markdown.renderBody("""
        # Quark

        A downloader.
        """)

        XCTAssertTrue(html.contains("<h1>Quark</h1>"))
        XCTAssertTrue(html.contains("<p>A downloader.</p>"))
    }

    func testJoinsWrappedLinesIntoOneParagraph() {
        let html = Markdown.renderBody("""
        This installer places the tool
        in /usr/local/bin.
        """)

        XCTAssertEqual(html, "<p>This installer places the tool in /usr/local/bin.</p>")
    }

    func testRendersUnorderedLists() {
        let html = Markdown.renderBody("""
        - first
        - second
        """)

        XCTAssertTrue(html.contains("<ul>"))
        XCTAssertTrue(html.contains("<li>first</li>"))
        XCTAssertTrue(html.contains("<li>second</li>"))
    }

    func testRendersOrderedLists() {
        let html = Markdown.renderBody("""
        1. first
        2. second
        """)

        XCTAssertTrue(html.contains("<ol>"))
        XCTAssertTrue(html.contains("<li>second</li>"))
    }

    func testRendersEmphasisAndCode() {
        let html = Markdown.renderBody("Run **quark** with `--help`.")

        XCTAssertTrue(html.contains("<strong>quark</strong>"))
        XCTAssertTrue(html.contains("<code>--help</code>"))
    }

    func testRendersLinks() {
        let html = Markdown.renderBody("See [the manual](https://example.com).")

        XCTAssertTrue(html.contains("<a href=\"https://example.com\">the manual</a>"))
    }

    func testRendersFencedCodeBlocks() {
        let html = Markdown.renderBody("""
        ```
        parcel build release.parcel
        ```
        """)

        XCTAssertTrue(html.contains("<pre><code>parcel build release.parcel</code></pre>"))
    }

    func testRendersBlockQuotesAndRules() {
        let html = Markdown.renderBody("""
        > Careful.

        ---
        """)

        XCTAssertTrue(html.contains("<blockquote>Careful.</blockquote>"))
        XCTAssertTrue(html.contains("<hr>"))
    }

    func testEscapesMarkupInProse() {
        let html = Markdown.renderBody("Use <script> & friends.")

        XCTAssertTrue(html.contains("&lt;script&gt;"))
        XCTAssertTrue(html.contains("&amp;"))
        XCTAssertFalse(html.contains("<script>"))
    }

    func testDoesNotTreatCodeSpanContentsAsMarkup() {
        let html = Markdown.renderBody("Pass `*.txt` to it.")

        XCTAssertTrue(html.contains("<code>*.txt</code>"))
        XCTAssertFalse(html.contains("<em>"))
    }

    func testFullDocumentCarriesATitle() {
        let html = Markdown.render("# Hello", title: "Quark Downloader")

        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<title>Quark Downloader</title>"))
    }
}
