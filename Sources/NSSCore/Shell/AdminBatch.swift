import Foundation

/// Builds a single `osascript` invocation that runs several commands with administrator
/// privileges behind ONE password prompt, and parses the per-command exit codes back out.
public enum AdminBatch {
    static let marker = "__NSS_RC_"

    /// The shell script run as root: each command's stdout+stderr is captured, followed by a marker line.
    public static func shellScript(for commands: [ShellCommand]) -> String {
        commands.enumerated().map { i, cmd in
            "echo '\(marker)BEGIN_\(i)'; ( \(cmd.shellString) ) 2>&1; echo \"\(marker)\(i)=$?\""
        }.joined(separator: "; ")
    }

    /// The AppleScript source passed to osascript -e.
    public static func appleScript(for commands: [ShellCommand], prompt: String? = nil) -> String {
        var s = "do shell script \(ShellQuote.appleScriptString(shellScript(for: commands))) with administrator privileges"
        if let prompt { s += " with prompt \(ShellQuote.appleScriptString(prompt))" }
        return s
    }

    public static func osascriptCommand(for commands: [ShellCommand], prompt: String? = nil) -> ShellCommand {
        ShellCommand("/usr/bin/osascript", ["-e", appleScript(for: commands, prompt: prompt)],
                     admin: false, mutating: commands.contains { $0.mutating },
                     label: "Administrator batch (\(commands.count) command\(commands.count == 1 ? "" : "s"))")
    }

    /// Splits combined output into one CommandResult per command. Missing entries => exit 255.
    public static func parse(output: String, count: Int) -> [CommandResult] {
        // `do shell script` converts \n to \r; normalise.
        let text = output.replacingOccurrences(of: "\r", with: "\n")
        var results = Array(repeating: CommandResult(exitCode: 255, stdout: "", stderr: "no result"), count: count)
        var current: Int?
        var buffer: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix(marker + "BEGIN_"), let i = Int(line.dropFirst((marker + "BEGIN_").count)) {
                current = i; buffer = []
                continue
            }
            if line.hasPrefix(marker), let eq = line.firstIndex(of: "=") {
                let idxStr = line[line.index(line.startIndex, offsetBy: marker.count)..<eq]
                if let i = Int(idxStr), let code = Int32(line[line.index(after: eq)...]), i < count {
                    let out = buffer.joined(separator: "\n")
                    results[i] = CommandResult(exitCode: code, stdout: out, stderr: code == 0 ? "" : out)
                }
                current = nil; buffer = []
                continue
            }
            if current != nil { buffer.append(line) }
        }
        return results
    }
}
