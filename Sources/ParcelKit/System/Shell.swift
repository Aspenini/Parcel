import Foundation

public struct CommandResult {
    public var command: String
    public var arguments: [String]
    public var exitCode: Int32
    public var standardOutput: String
    public var standardError: String

    public var succeeded: Bool { exitCode == 0 }

    /// stdout with trailing newline trimmed, which is what callers almost
    /// always want out of a command-line tool.
    public var trimmedOutput: String {
        standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var combinedOutput: String {
        var parts: [String] = []
        let out = standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { parts.append(out) }
        if !err.isEmpty { parts.append(err) }
        return parts.joined(separator: "\n")
    }
}

/// Runs the native macOS packaging tools. Every invocation is echoed under
/// `--verbose` so a build can be reproduced by hand.
public enum Shell {
    @discardableResult
    public static func run(
        _ launchPath: String,
        _ arguments: [String],
        currentDirectory: URL? = nil,
        environment: [String: String]? = nil,
        stdin: String? = nil
    ) throws -> CommandResult {
        let console = Console.shared
        console.detail("$ " + displayCommand(launchPath, arguments))

        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }
        if let environment { process.environment = environment }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let inPipe: Pipe?
        if stdin != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            inPipe = pipe
        } else {
            inPipe = nil
        }

        do {
            try process.run()
        } catch {
            throw ParcelError(
                "Could not run \(URL(fileURLWithPath: launchPath).lastPathComponent).",
                detail: error.localizedDescription
            )
        }

        if let inPipe, let stdin {
            inPipe.fileHandleForWriting.write(Data(stdin.utf8))
            inPipe.fileHandleForWriting.closeFile()
        }

        // Drain both pipes concurrently; hdiutil and notarytool can produce
        // more than a pipe buffer's worth of output and would otherwise block.
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "parcel.shell", attributes: .concurrent)
        let lock = NSLock()

        queue.async(group: group) {
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            lock.lock(); outData = data; lock.unlock()
        }
        queue.async(group: group) {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            lock.lock(); errData = data; lock.unlock()
        }
        group.wait()
        process.waitUntilExit()

        let result = CommandResult(
            command: launchPath,
            arguments: arguments,
            exitCode: process.terminationStatus,
            standardOutput: String(decoding: outData, as: UTF8.self),
            standardError: String(decoding: errData, as: UTF8.self)
        )

        if !result.combinedOutput.isEmpty {
            for line in result.combinedOutput.split(separator: "\n", omittingEmptySubsequences: false) {
                console.detail("  " + line)
            }
        }
        return result
    }

    /// Runs a command and turns a non-zero exit into a `ParcelError` carrying
    /// the tool's own output, which is nearly always the useful part.
    @discardableResult
    public static func check(
        _ launchPath: String,
        _ arguments: [String],
        failureMessage: String,
        hint: String? = nil,
        currentDirectory: URL? = nil
    ) throws -> CommandResult {
        let result = try run(launchPath, arguments, currentDirectory: currentDirectory)
        guard result.succeeded else {
            throw ParcelError(
                failureMessage,
                detail: indentOutput(result.combinedOutput),
                hint: hint
            )
        }
        return result
    }

    /// Runs a command with the terminal attached, for tools that prompt the
    /// user themselves. Nothing is captured, so nothing sensitive the user
    /// types passes through Parcel.
    @discardableResult
    public static func runInteractive(_ launchPath: String, _ arguments: [String]) throws -> Int32 {
        Console.shared.detail("$ " + displayCommand(launchPath, arguments))

        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardInput = FileHandle.standardInput
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError

        do {
            try process.run()
        } catch {
            throw ParcelError(
                "Could not run \(URL(fileURLWithPath: launchPath).lastPathComponent).",
                detail: error.localizedDescription
            )
        }
        process.waitUntilExit()
        return process.terminationStatus
    }

    public static func displayCommand(_ launchPath: String, _ arguments: [String]) -> String {
        ([launchPath] + arguments).map(quoteIfNeeded).joined(separator: " ")
    }

    private static func quoteIfNeeded(_ argument: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789./_-=:+@,")
        if argument.isEmpty { return "''" }
        if argument.unicodeScalars.allSatisfy({ safe.contains($0) }) { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func indentOutput(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "    " + $0 }
            .joined(separator: "\n")
    }
}
