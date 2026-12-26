import Foundation

/// Reads comma-separated text: quoted fields, doubled quotes, and line breaks inside quotes.
public enum CSV {
    public struct Record: Equatable, Sendable {
        /// The line in the file where this record starts, counting from 1.
        public let line: Int
        public let fields: [String]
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
        var line = 1
        var startLine = 1

        func endRecord() {
            fields.append(field)
            field = ""
            // A blank line isn't a record.
            if fields != [""] {
                records.append(Record(line: startLine, fields: fields))
            }
            fields = []
        }

        // Swift treats "\r\n" as one character, so normalize line endings first.
        var characters = Array(
            text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        )
        if characters.first == "\u{FEFF}" { characters.removeFirst() }

        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\n" { line += 1 }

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
                case "\n":
                    endRecord()
                    startLine = line
                default: field.append(character)
                }
            }
            index += 1
        }
        if !field.isEmpty || !fields.isEmpty { endRecord() }
        return records
    }
}
