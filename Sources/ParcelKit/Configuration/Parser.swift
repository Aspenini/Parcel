import Foundation

// MARK: - Raw document

public struct RawEntry {
    public var key: String
    public var value: String
    public var line: Int
}

public struct RawSection {
    public var name: String
    public var label: String?
    public var line: Int
    public var entries: [RawEntry] = []

    /// `Component "CLI"` for labelled sections, `Files` otherwise.
    public var displayName: String {
        if let label { return "\(name) \"\(label)\"" }
        return name
    }
}

public struct RawDocument {
    public var url: URL
    public var sections: [RawSection]

    public func sections(named name: String) -> [RawSection] {
        sections.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// All entries from every section with this name, in file order.
    public func entries(inSectionNamed name: String) -> [RawEntry] {
        sections(named: name).flatMap(\.entries)
    }
}

// MARK: - Variables

/// Values substituted into `{Placeholder}` references. Build systems such as
/// `cargo-parcel` inject their metadata here so a `.parcel` file does not have
/// to repeat a name or a version that is already recorded elsewhere.
public struct VariableTable {
    private var values: [String: String] = [:]

    public init(_ values: [String: String] = [:]) {
        self.values = values
    }

    public subscript(name: String) -> String? {
        get { values[name] }
        set { values[name] = newValue }
    }

    public var names: [String] { values.keys.sorted() }

    public mutating func merge(_ other: [String: String]) {
        values.merge(other) { _, new in new }
    }

    /// Variables passed in by a wrapping build tool via the environment.
    public static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> VariableTable {
        var table = VariableTable()
        let prefix = "PARCEL_VAR_"
        for (key, value) in environment where key.hasPrefix(prefix) {
            table[String(key.dropFirst(prefix.count))] = value
        }
        return table
    }

    /// Replaces `{Name}` references. `{{` and `}}` are literal braces.
    /// Unknown names are reported rather than silently left in place.
    public func expand(_ text: String, at location: SourceLocation, into bag: DiagnosticBag) -> String {
        guard text.contains("{") || text.contains("}") else { return text }

        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "{" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] == "{" {
                    out.append("{")
                    index = text.index(after: next)
                    continue
                }
                guard let close = text[next...].firstIndex(of: "}") else {
                    bag.add(.error(
                        "Unterminated variable reference in '\(text)'.",
                        at: location,
                        hint: "Write a literal brace as '{{'."
                    ))
                    out.append(contentsOf: text[index...])
                    break
                }
                let name = String(text[next..<close])
                if let value = values[name] {
                    out += value
                } else {
                    bag.add(.error(
                        "Unknown variable '{\(name)}'.",
                        at: location,
                        hint: names.isEmpty
                            ? "No variables are defined. Pass one with --define \(name)=value."
                            : "Available variables: " + names.map { "{\($0)}" }.joined(separator: ", ")
                    ))
                }
                index = text.index(after: close)
            } else if character == "}" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] == "}" {
                    out.append("}")
                    index = text.index(after: next)
                    continue
                }
                out.append(character)
                index = next
            } else {
                out.append(character)
                index = text.index(after: index)
            }
        }
        return out
    }
}

// MARK: - Parser

/// Parses the INI-style `.parcel` syntax into sections and entries. This stage
/// only understands the shape of the file; meaning is applied by the decoder.
public enum ParcelParser {
    public static func parse(contentsOf url: URL, into bag: DiagnosticBag) throws -> RawDocument {
        guard FileSystem.exists(url) else {
            throw ParcelError(
                "No configuration file at \(FileSystem.displayPath(url)).",
                hint: "Parcel configurations use the .parcel extension, for example packaging/release.parcel."
            )
        }
        let text: String
        do {
            text = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw ParcelError(
                "Could not read \(FileSystem.displayPath(url)).",
                detail: error.localizedDescription
            )
        }
        return parse(text: text, url: url, into: bag)
    }

    public static func parse(text: String, url: URL, into bag: DiagnosticBag) -> RawDocument {
        var sections: [RawSection] = []
        var current: RawSection?

        let lines = text.components(separatedBy: .newlines)
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let location = SourceLocation(file: url, line: lineNumber)

            if line.isEmpty { continue }
            if line.hasPrefix("#") || line.hasPrefix(";") { continue }

            if line.hasPrefix("[") {
                guard line.hasSuffix("]") else {
                    bag.add(.error("Unterminated section header '\(line)'.", at: location))
                    continue
                }
                if let section = current { sections.append(section) }
                let inner = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                let (name, label) = splitSectionHeader(inner)
                if name.isEmpty {
                    bag.add(.error("Section header is missing a name.", at: location))
                }
                current = RawSection(name: name, label: label, line: lineNumber)
                continue
            }

            guard let separator = line.firstIndex(of: "=") else {
                bag.add(.error(
                    "Expected 'Key=Value' but found '\(line)'.",
                    at: location,
                    hint: "Comments start with '#'."
                ))
                continue
            }

            let key = String(line[line.startIndex..<separator]).trimmingCharacters(in: .whitespaces)
            let value = unquote(String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces))

            if key.isEmpty {
                bag.add(.error("Missing key before '=' .", at: location))
                continue
            }
            guard current != nil else {
                bag.add(.error(
                    "'\(key)' appears before any section.",
                    at: location,
                    hint: "Start the file with a section such as [Package]."
                ))
                continue
            }
            current?.entries.append(RawEntry(key: key, value: value, line: lineNumber))
        }

        if let section = current { sections.append(section) }
        return RawDocument(url: url, sections: sections)
    }

    /// Splits `Component "CLI"` into a name and an optional label.
    private static func splitSectionHeader(_ text: String) -> (String, String?) {
        guard let quote = text.firstIndex(of: "\"") else {
            return (text, nil)
        }
        let name = String(text[text.startIndex..<quote]).trimmingCharacters(in: .whitespaces)
        let rest = text[text.index(after: quote)...]
        guard let closing = rest.firstIndex(of: "\"") else {
            return (name, String(rest))
        }
        return (name, String(rest[rest.startIndex..<closing]))
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2 else { return value }
        if value.hasPrefix("\"") && value.hasSuffix("\"") { return String(value.dropFirst().dropLast()) }
        if value.hasPrefix("'") && value.hasSuffix("'") { return String(value.dropFirst().dropLast()) }
        return value
    }
}
