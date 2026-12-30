import Foundation

/// Reads CSV as RFC 4180 describes it: quoted fields with doubled quotes, line breaks inside
/// quotes, CRLF or LF line endings. Accepts a UTF-8 byte order mark and detects whether fields
/// are separated by commas or (as German Excel writes them) semicolons.
public enum CSVReader {
    /// The rows of the document; empty lines are skipped.
    /// - Throws: ``ProjectsError/importUnreadable`` when the data is not UTF-8 text or a quote is
    ///   never closed.
    public static func rows(from data: Data) throws -> [[String]] {
        guard let text = String(data: data, encoding: .utf8) else { throw ProjectsError.importUnreadable }
        return try rows(from: text)
    }

    public static func rows(from text: String) throws -> [[String]] {
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let delimiter = detectDelimiter(in: text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isQuoted = false
        var characters = text.makeIterator()
        var pending = characters.next()

        func endRow() {
            row.append(field)
            field = ""
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }

        while let character = pending {
            pending = characters.next()
            if isQuoted {
                if character == "\"" {
                    if pending == "\"" {
                        field.append("\"")
                        pending = characters.next()
                    } else {
                        isQuoted = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"" where field.isEmpty:
                isQuoted = true
            case delimiter:
                row.append(field)
                field = ""
            case "\r\n", "\n", "\r":
                endRow()
            default:
                field.append(character)
            }
        }
        guard !isQuoted else { throw ProjectsError.importUnreadable }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }

    /// `;` when the first line has more semicolons than commas outside quotes, otherwise `,`.
    static func detectDelimiter(in text: String) -> Character {
        var commas = 0
        var semicolons = 0
        var isQuoted = false
        for character in text {
            if character == "\"" { isQuoted.toggle() }
            guard !isQuoted else { continue }
            if character == "\n" || character == "\r\n" || character == "\r" { break }
            if character == "," { commas += 1 }
            if character == ";" { semicolons += 1 }
        }
        return semicolons > commas ? ";" : ","
    }
}
