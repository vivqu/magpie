import Foundation

/// Reads comma-separated text: quoted fields, doubled quotes, and line breaks inside quotes.
public enum CSV {
    public struct Record: Equatable, Sendable {
        /// The row a spreadsheet shows it on, counting from 1. Blank lines count, and line breaks inside quotes don't.
        public let row: Int
        public let fields: [String]
        /// True when a quotation mark is never closed, so everything after it ended up in this record.
        public var isUnclosed = false
    }

    /// One line for each row. A field is quoted when it has to be.
    public static func write(_ rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                let isPlain = !field.contains { $0 == "," || $0 == "\"" || $0.isNewline } && field.first?.isWhitespace != true && field.last?.isWhitespace != true
                return isPlain ? field : "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",") + "\n"
        }.joined()
    }

    public static func parse(_ text: String) -> [Record] {
        var records: [Record] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var row = 1

        func endRecord() {
            fields.append(field)
            field = ""
            // A blank line isn't a record.
            if fields != [""] {
                records.append(Record(row: row, fields: fields, isUnclosed: inQuotes))
            }
            fields = []
            row += 1
        }

        // Swift treats "\r\n" as one character, so normalize line endings first.
        var characters = Array(
            text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        )
        if characters.first == "\u{FEFF}" { characters.removeFirst() }

        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"" where field.isEmpty: inQuotes = true
                case ",":
                    fields.append(field)
                    field = ""
                case "\n": endRecord()
                default: field.append(character)
                }
            }
            index += 1
        }
        if !field.isEmpty || !fields.isEmpty || inQuotes { endRecord() }
        return records
    }
}
