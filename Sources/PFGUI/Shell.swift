import Foundation

struct ShellResult: Sendable {
    var status: Int32
    var output: String
    var error: String
}

enum Shell {
    /// Runs a program without blocking the caller and collects its output.
    static func run(_ executable: String, _ arguments: [String]) async -> ShellResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: ShellResult(status: -1, output: "", error: error.localizedDescription))
                    return
                }
                let output = out.fileHandleForReading.readDataToEndOfFile()
                let error = err.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: ShellResult(
                    status: process.terminationStatus,
                    output: String(decoding: output, as: UTF8.self),
                    error: String(decoding: error, as: UTF8.self)))
            }
        }
    }
}

/// Runs shell scripts as root. macOS shows its standard password dialog.
enum Privileged {
    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// Throws `CancellationError` if the user dismisses the password dialog.
    static func run(_ script: String, prompt: String) async throws -> String {
        let result = await Shell.run("/usr/bin/osascript", ["-e", appleScript(for: script, prompt: prompt)])
        if result.status == 0 {
            return result.output.replacingOccurrences(of: "\r", with: "\n")
        }
        if result.error.contains("-128") { throw CancellationError() }
        // osascript reports "<position>: execution error: <message> (<code>)".
        var message = result.error.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = message.range(of: "execution error: ") {
            message = String(message[range.upperBound...])
        }
        throw Failure(message: message.isEmpty ? "The command failed." : message)
    }

    /// The AppleScript that runs a shell script, as root unless `asAdmin` is false.
    static func appleScript(for script: String, prompt: String, asAdmin: Bool = true) -> String {
        "do shell script \(quoted(script))" + (asAdmin ? " with prompt \(quoted(prompt)) with administrator privileges" : "")
    }

    private static func quoted(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}
