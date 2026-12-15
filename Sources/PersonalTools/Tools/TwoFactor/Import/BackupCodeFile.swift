import Foundation
import PDFKit
import UniformTypeIdentifiers

enum BackupCodeFileError: LocalizedError {
    case unreadable
    case tooLarge
    case noCodes

    var errorDescription: String? {
        switch self {
        case .unreadable: "Couldn't read that file. Open it and paste the codes instead."
        case .tooLarge: "That file is too large to be a list of backup codes."
        case .noCodes: "No backup codes found in that file. Open it and paste the codes instead."
        }
    }
}

/// Reads the text, CSV or PDF file a website offers when it hands out backup codes.
/// The file is only read: it's never copied, changed or removed.
enum BackupCodeFile {
    static let contentTypes: [UTType] = [.text, .pdf]
    private static let maximumBytes = 5_000_000
    private static let codeLengths = 4...64

    static func codes(at url: URL) throws -> [BackupCode] {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw BackupCodeFileError.unreadable }
        guard size <= maximumBytes else { throw BackupCodeFileError.tooLarge }
        let contents = try Data(contentsOf: url)
        guard let text = text(in: contents) else { throw BackupCodeFileError.unreadable }
        let codes = codes(inFileText: text)
        guard !codes.isEmpty else { throw BackupCodeFileError.noCodes }
        return codes
    }

    /// Unlike pasted text, files surround the codes with titles and instructions, which are left out.
    static func codes(inFileText text: String) -> [BackupCode] {
        [].merging(BackupCode.parsing(pastedText: text).filter { looksLikeCode($0.text) })
    }

    private static func text(in contents: Data) -> String? {
        if contents.starts(with: Data("%PDF".utf8)) {
            return PDFDocument(data: contents)?.string
        }
        let hasUTF16Mark = contents.starts(with: [0xFF, 0xFE]) || contents.starts(with: [0xFE, 0xFF])
        return String(data: contents, encoding: hasUTF16Mark ? .utf16 : .utf8)
    }

    /// Words separated by spaces are prose unless each one has a digit, as in "1234 5678".
    private static func looksLikeCode(_ line: String) -> Bool {
        guard codeLengths.contains(line.count) else { return false }
        guard line.range(of: #"^[A-Za-z0-9 _-]+$"#, options: .regularExpression) != nil else { return false }
        let words = line.split(separator: " ")
        return words.count == 1 || words.allSatisfy { $0.contains(where: \.isNumber) }
    }
}
