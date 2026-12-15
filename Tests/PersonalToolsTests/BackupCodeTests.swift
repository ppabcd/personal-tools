import XCTest
@testable import PersonalTools

@MainActor
final class BackupCodeTests: XCTestCase {
    func testReadsOneCodePerLine() {
        XCTAssertEqual(texts(in: "abcde-12345\n\n  fghij-67890 \r\n"), ["abcde-12345", "fghij-67890"])
    }

    func testReadsNumberedColumnsAndKeepsSpacesInsideCodes() {
        XCTAssertEqual(
            texts(in: "1. 1234 5678\t 6. 2345 6789\n2. 3456 7890    10. 4567 8901"),
            ["1234 5678", "2345 6789", "3456 7890", "4567 8901"]
        )
    }

    func testBlankTextHasNoCodes() {
        XCTAssertEqual(texts(in: " \n\t "), [])
    }

    func testPastingTheSameCodesAgainAddsNothing() {
        let codes = [BackupCode(text: "a", isUsed: true), BackupCode(text: "b")]
        XCTAssertEqual(codes.merging(BackupCode.parsing(pastedText: "a\nb\nb")), codes)
        XCTAssertEqual(codes.unusedCount, 1)
    }

    func testFileTitlesAndInstructionsAreLeftOut() {
        let file = """
        SAVE YOUR BACKUP CODES
        Keep these backup codes somewhere safe but accessible.

         1. 1234 5678\t\t 6. 2345 6789
         2. 3456 7890\t\t 7. 4567 8901

        (alex@example.com)
        * You can only use each backup code once.
        * These codes were generated on: Jan 1, 2020.
        """
        XCTAssertEqual(
            BackupCodeFile.codes(inFileText: file).map(\.text),
            ["1234 5678", "2345 6789", "3456 7890", "4567 8901"]
        )
    }

    func testReadsCodesFromATextFile() throws {
        let url = try temporaryFile(containing: Data("abcde-12345\nfghij-67890\n".utf8))
        XCTAssertEqual(try BackupCodeFile.codes(at: url).map(\.text), ["abcde-12345", "fghij-67890"])
    }

    func testFileWithoutCodesIsRefused() throws {
        let url = try temporaryFile(containing: Data("Nothing to see here.".utf8))
        XCTAssertThrowsError(try BackupCodeFile.codes(at: url))
    }

    func testReadsCodesFromAPDF() throws {
        let page = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        page.string = "Your backup codes:\nabcde-12345\nfghij-67890"
        let url = try temporaryFile(containing: page.dataWithPDF(inside: page.bounds))
        XCTAssertEqual(try BackupCodeFile.codes(at: url).map(\.text), ["abcde-12345", "fghij-67890"])
    }

    private func temporaryFile(containing contents: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try contents.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func texts(in pastedText: String) -> [String] {
        BackupCode.parsing(pastedText: pastedText).map(\.text)
    }
}
