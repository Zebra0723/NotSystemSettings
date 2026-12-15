import Foundation

public protocol CommandRunning: AnyObject {
    func execute(_ command: ShellCommand) async -> CommandResult
}

/// Runs commands with Foundation.Process.
public final class ProcessRunner: CommandRunning {
    public init() {}

    public func execute(_ command: ShellCommand) async -> CommandResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: ProcessRunner.runSync(command))
            }
        }
    }

    public static func runSync(_ command: ShellCommand, timeout: TimeInterval = 120) -> CommandResult {
        guard FileManager.default.isExecutableFile(atPath: command.executable) else {
            return CommandResult(exitCode: 127, stderr: "\(command.executable): not found")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: command.executable)
        p.arguments = command.arguments
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        let outBox = DataBox(), errBox = DataBox()
        let group = DispatchGroup()
        group.enter(); group.enter()
        DispatchQueue.global().async { outBox.data = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        DispatchQueue.global().async { errBox.data = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        do { try p.run() } catch {
            return CommandResult(exitCode: 126, stderr: error.localizedDescription)
        }
        let deadline = DispatchTime.now() + timeout
        if group.wait(timeout: deadline) == .timedOut { p.terminate() }
        p.waitUntilExit()
        return CommandResult(exitCode: p.terminationStatus,
                             stdout: String(decoding: outBox.data, as: UTF8.self),
                             stderr: String(decoding: errBox.data, as: UTF8.self))
    }
}

/// Written by exactly one reader thread, read after the DispatchGroup completes.
final class DataBox: @unchecked Sendable { var data = Data() }

/// Central gate every command goes through: dry-run, power-user preview, admin batching, activity log.
public final class Executor {
    public typealias Confirm = ([ShellCommand]) async -> Bool
    public typealias Logger = (ActivityEntry) -> Void

    public let runner: CommandRunning
    public var dryRun: Bool
    public var preview: Bool
    public var confirm: Confirm?
    public var logger: Logger?

    public init(runner: CommandRunning = ProcessRunner(), dryRun: Bool = false, preview: Bool = false) {
        self.runner = runner
        self.dryRun = dryRun
        self.preview = preview
    }

    /// Run one command. Admin commands go through osascript.
    @discardableResult
    public func run(_ command: ShellCommand) async throws -> CommandResult {
        try await runBatch([command])[0]
    }

    /// Runs commands in order. Consecutive admin commands are batched into a single password prompt.
    /// Throws `.cancelledByUser` if preview is declined. Does not throw on non-zero exit; inspect results.
    public func runBatch(_ commands: [ShellCommand], title: String? = nil) async throws -> [CommandResult] {
        guard !commands.isEmpty else { return [] }
        let mutating = commands.filter(\.mutating)
        if !mutating.isEmpty {
            if dryRun {
                for c in commands where c.mutating {
                    logger?(ActivityEntry(kind: .dryRun, title: c.label ?? title ?? "Command", detail: c.shellString, success: true))
                }
            } else if preview, let confirm {
                let ok = await confirm(mutating)
                if !ok {
                    logger?(ActivityEntry(kind: .cancelled, title: title ?? "Cancelled", detail: mutating.map(\.shellString).joined(separator: "\n"), success: false))
                    throw CommandError.cancelledByUser
                }
            }
        }

        var results: [CommandResult] = Array(repeating: .dryRun, count: commands.count)
        var i = 0
        while i < commands.count {
            let c = commands[i]
            if c.mutating && dryRun { i += 1; continue }
            if c.requiresAdmin {
                var j = i
                var group: [ShellCommand] = []
                while j < commands.count, commands[j].requiresAdmin, !(commands[j].mutating && dryRun) {
                    group.append(commands[j]); j += 1
                }
                let osa = AdminBatch.osascriptCommand(for: group, prompt: title.map { "NotSystemSettings: \($0)" })
                let r = await runner.execute(osa)
                let parsed: [CommandResult]
                if r.succeeded {
                    parsed = AdminBatch.parse(output: r.stdout, count: group.count)
                } else {
                    let cancelled = r.stderr.contains("-128") || r.stderr.lowercased().contains("user canceled")
                    if cancelled {
                        logger?(ActivityEntry(kind: .cancelled, title: "Administrator prompt cancelled", detail: group.map(\.shellString).joined(separator: "\n"), success: false))
                        throw CommandError.cancelledByUser
                    }
                    parsed = group.map { _ in CommandResult(exitCode: r.exitCode, stdout: r.stdout, stderr: r.stderr) }
                }
                for (k, res) in parsed.enumerated() {
                    results[i + k] = res
                    log(group[k], res, admin: true)
                }
                i = j
            } else {
                let r = await runner.execute(c)
                results[i] = r
                if c.mutating { log(c, r, admin: false) }
                i += 1
            }
        }
        return results
    }

    /// Run and require success.
    @discardableResult
    public func runChecked(_ command: ShellCommand) async throws -> CommandResult {
        let r = try await run(command)
        if !r.succeeded && !r.skipped {
            throw CommandError.failed(command: command.shellString, code: r.exitCode, stderr: r.stderr.isEmpty ? r.stdout : r.stderr)
        }
        return r
    }

    /// Read-only convenience (never gated).
    public func read(_ executable: String, _ args: [String]) async -> CommandResult {
        await runner.execute(ShellCommand(executable, args, mutating: false))
    }

    private func log(_ c: ShellCommand, _ r: CommandResult, admin: Bool) {
        guard c.mutating else { return }
        logger?(ActivityEntry(kind: .command, title: c.label ?? (admin ? "Admin command" : "Command"),
                              detail: c.shellString + (r.succeeded ? "" : "\n→ exit \(r.exitCode): \(r.stderr.isEmpty ? r.stdout : r.stderr)"),
                              success: r.succeeded))
    }
}
