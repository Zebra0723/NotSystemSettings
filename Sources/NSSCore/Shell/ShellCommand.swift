import Foundation

/// One external command. `mutating` commands are gated by dry-run / power-user preview;
/// read-only commands always run (so the UI can show current values even in dry-run).
public struct ShellCommand: Codable, Hashable, Sendable {
    public var executable: String
    public var arguments: [String]
    public var requiresAdmin: Bool
    public var mutating: Bool
    /// Short human description shown in previews / history ("Set Dock icon size to 48").
    public var label: String?

    public init(_ executable: String, _ arguments: [String] = [], admin: Bool = false, mutating: Bool = true, label: String? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.requiresAdmin = admin
        self.mutating = mutating
        self.label = label
    }

    /// Exact shell form of the command, safe to paste into Terminal.
    public var shellString: String {
        ([executable] + arguments).map(ShellQuote.quote).joined(separator: " ")
    }

    public func asReadOnly() -> ShellCommand { var c = self; c.mutating = false; return c }
    public func asAdmin() -> ShellCommand { var c = self; c.requiresAdmin = true; return c }
}

public struct CommandResult: Codable, Hashable, Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var skipped: Bool

    public init(exitCode: Int32, stdout: String = "", stderr: String = "", skipped: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.skipped = skipped
    }

    public var succeeded: Bool { exitCode == 0 }
    public var trimmedOut: String { stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
    public static let dryRun = CommandResult(exitCode: 0, stdout: "", stderr: "", skipped: true)
}

public enum CommandError: Error, LocalizedError, Equatable {
    case cancelledByUser
    case failed(command: String, code: Int32, stderr: String)
    case notFound(String)
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .cancelledByUser: return "Cancelled."
        case let .failed(cmd, code, err): return "`\(cmd)` failed (\(code)): \(err.trimmingCharacters(in: .whitespacesAndNewlines))"
        case let .notFound(what): return "\(what) not found."
        case let .refused(why): return why
        }
    }
}

public enum ShellQuote {
    private static let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-./:=@%+,")

    /// POSIX single-quote quoting. Leaves obviously-safe words untouched for readability.
    public static func quote(_ s: String) -> String {
        if !s.isEmpty && s.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Escapes text for use inside an AppleScript double-quoted string literal.
    public static func appleScriptString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
