import Foundation

public struct VerificationResult: Codable, Hashable, Sendable {
    public init(settingID: String, readable: Bool, writable: Bool, note: String) { self.settingID = settingID; self.readable = readable; self.writable = writable; self.note = note }
    public var settingID: String
    public var readable: Bool
    public var writable: Bool
    public var note: String
    public var verified: Bool { readable && writable }
}

/// Confirms each setting reads and writes correctly on THIS macOS build, without leaving
/// anything changed: an existing value is written back unchanged and re-read; a missing key is
/// written with its default, re-read, then deleted again.
public struct SettingVerifier {
    public let executor: Executor
    public init(executor: Executor) { self.executor = executor }

    private func ro(_ c: ShellCommand) -> ShellCommand { c.asReadOnly() }

    public func verify(_ s: SettingDefinition) async -> VerificationResult {
        let type = s.control.valueType
        let r = await executor.runner.execute(DefaultsCommands.read(s.key))
        if r.succeeded {
            guard let current = DefaultsValue.parse(r.stdout, as: type) else {
                return VerificationResult(settingID: s.id, readable: false, writable: false, note: "Unreadable value: \(r.trimmedOut.prefix(60))")
            }
            let w = await executor.runner.execute(ro(DefaultsCommands.write(s.key, current)))
            let back = await executor.runner.execute(DefaultsCommands.read(s.key))
            let ok = w.succeeded && back.succeeded && DefaultsValue.parse(back.stdout, as: type).map { $0.looselyEquals(current) } == true
            return VerificationResult(settingID: s.id, readable: true, writable: ok, note: ok ? "Round-trip OK" : "Write-back failed: \(w.stderr)")
        }
        guard DefaultsCommands.isMissing(r) else {
            return VerificationResult(settingID: s.id, readable: false, writable: false, note: r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let probe = s.defaultValue ?? probeValue(for: s.control)
        let w = await executor.runner.execute(ro(DefaultsCommands.write(s.key, probe)))
        let back = await executor.runner.execute(DefaultsCommands.read(s.key))
        _ = await executor.runner.execute(ro(DefaultsCommands.delete(s.key)))
        let gone = DefaultsCommands.isMissing(await executor.runner.execute(DefaultsCommands.read(s.key)))
        let ok = w.succeeded && back.succeeded && DefaultsValue.parse(back.stdout, as: type).map { $0.looselyEquals(probe) } == true && gone
        return VerificationResult(settingID: s.id, readable: true, writable: ok, note: ok ? "Round-trip OK (key not set)" : "Probe write failed: \(w.stderr)")
    }

    func probeValue(for c: SettingControl) -> DefaultsValue {
        switch c {
        case .toggle(_, let off): return off
        case let .slider(min, _, _, _, t): return t == .int ? .int(Int(min)) : .float(min)
        case .picker(let o): return o.first?.value ?? .string("")
        case .text, .folder: return .string("nss-probe")
        }
    }
}
