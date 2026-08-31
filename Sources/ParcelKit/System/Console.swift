import Foundation

public enum Verbosity: Int, Comparable {
    case quiet = 0
    case normal = 1
    case verbose = 2

    public static func < (a: Verbosity, b: Verbosity) -> Bool { a.rawValue < b.rawValue }
}

/// Terminal output. Normal output stays short and readable; `--verbose` opens up
/// the native commands, staging locations and tool output underneath.
public final class Console {
    public static let shared = Console()

    public var verbosity: Verbosity = .normal
    public var useColor: Bool

    private var indentLevel = 0

    public init() {
        let isTTY = isatty(fileno(stdout)) == 1
        let noColor = ProcessInfo.processInfo.environment["NO_COLOR"] != nil
        useColor = isTTY && !noColor
    }

    // MARK: Styling

    public func style(_ text: String, _ codes: String...) -> String {
        guard useColor else { return text }
        return "\u{1B}[" + codes.joined(separator: ";") + "m" + text + "\u{1B}[0m"
    }

    public func bold(_ t: String) -> String { style(t, "1") }
    public func dim(_ t: String) -> String { style(t, "2") }
    public func green(_ t: String) -> String { style(t, "32") }
    public func yellow(_ t: String) -> String { style(t, "33") }
    public func red(_ t: String) -> String { style(t, "31") }
    public func cyan(_ t: String) -> String { style(t, "36") }

    // MARK: Emission

    private func emit(_ text: String, to handle: FileHandle = .standardOutput) {
        let padded = text.isEmpty ? "" : String(repeating: "  ", count: indentLevel) + text
        handle.write(Data((padded + "\n").utf8))
    }

    public func blank() {
        guard verbosity >= .normal else { return }
        emit("")
    }

    public func line(_ text: String) {
        guard verbosity >= .normal else { return }
        emit(text)
    }

    /// A major phase of the build, e.g. "Staging" or "Signing".
    public func step(_ text: String) {
        guard verbosity >= .normal else { return }
        emit(bold(text))
    }

    public func success(_ text: String) {
        guard verbosity >= .normal else { return }
        emit(green("\u{2713} ") + text)
    }

    public func failure(_ text: String) {
        emit(red("\u{2717} ") + text, to: .standardError)
    }

    public func warning(_ text: String) {
        guard verbosity >= .normal else { return }
        emit(yellow("warning: ") + text, to: .standardError)
    }

    public func error(_ text: String) {
        emit(red("error: ") + text, to: .standardError)
    }

    /// Only shown under `--verbose`.
    public func detail(_ text: String) {
        guard verbosity >= .verbose else { return }
        emit(dim(text))
    }

    public func indented<T>(_ body: () throws -> T) rethrows -> T {
        indentLevel += 1
        defer { indentLevel -= 1 }
        return try body()
    }
}
