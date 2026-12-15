// Decision 1520 (APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC): the rules
// over `AppStoreThermalFrameGuardRegistry`'s tables. Whole numbers only:
// frame times in microseconds, memory in MiB, time in seconds, shares in
// thousandths; a share is compared by cross-multiplying, never divided
// first, so no rounding decides a grade. The same inputs always give the
// same output, on every platform.
//
// `tools/ui-checks/thermal_frame_guard_audit.py` recomputes the standard
// cases with the same formulas; `AppStoreThermalFrameGuardTests` holds
// this engine, the registry and `docs/decisions/1520.md` to the same lines.

import Foundation

// MARK: - Zero-PII diagnostics

/// One refused entry of a diagnostics export.
struct ThermalFramePrivacyViolation: Codable, Hashable, Sendable {
    var key: String
    var reason: ThermalFramePrivacyReason
}

/// Whether a diagnostics export may be written.
enum ThermalFramePrivacyVerdict: Codable, Hashable, Sendable {
    case accepted(fieldCount: Int)
    /// Every refused entry, in the order they came; `keys` names each
    /// refused key once.
    case rejectedPrivacyViolation(keys: [String], violations: [ThermalFramePrivacyViolation])

    var isAccepted: Bool {
        if case .accepted = self { return true }
        return false
    }
}

// MARK: - Frame grading

/// A window of frame times, graded against a refresh target.
struct ThermalFrameWindowGrade: Codable, Hashable, Sendable {
    var refresh: ThermalFrameRefreshTarget
    var budgetUs: Int
    var count: Int
    var p50Us: Int
    var p95Us: Int
    var maxUs: Int
    /// P95 against the budget, rounded down (for reading only: the grade
    /// itself compares exactly).
    var p95Permille: Int
    /// Frames of at least `hitchFrameUs`.
    var hitches: Int
    /// Frames of at least `hangFrameUs`.
    var hangs: Int
    var smoothness: ThermalFrameSmoothness
}

enum ThermalFrameGradeError: Error, Codable, Hashable, Sendable {
    case noSamples
    case sampleOutOfRange(index: Int, us: Int)
}

/// A sliding window of the newest `windowCapacity` frame times.
struct ThermalFrameWindow: Codable, Hashable, Sendable {
    private(set) var samplesUs: [Int] = []

    mutating func append(_ us: Int) {
        samplesUs.append(us)
        let extra = samplesUs.count - AppStoreThermalFrameGuardRegistry.windowCapacity
        if extra > 0 { samplesUs.removeFirst(extra) }
    }
}

// MARK: - Protection ladder

/// What the ladder did on one reading.
enum ThermalFrameGuardAction: String, CaseIterable, Codable, Hashable, Sendable {
    /// At full quality, nothing asks for protection.
    case steady
    /// Stepped down to the tier asked for, on this very reading.
    case escalated
    /// Something still asks for care: protection stays, the cooldown restarts.
    case held
    /// Calm, but not yet for `recoveryCooldownSec`.
    case cooling
    /// Calm for the whole cooldown: one tier back up.
    case recovered
}

struct ThermalFrameGuardDecision: Codable, Hashable, Sendable {
    var tier: QualityProtectionTier
    var requiredTier: QualityProtectionTier
    var action: ThermalFrameGuardAction
    /// Seconds still to wait, while `cooling`.
    var remainingSec: Int?
}

enum ThermalFrameGuardError: Error, Codable, Hashable, Sendable {
    case negativeTime(sec: Int)
    case timeWentBackwards(previous: Int, sec: Int)
    case negativeMemory(miB: Int)
    case hitchesOutOfRange(count: Int)
}

/// The ladder's state between readings.
struct ThermalFrameGuardState: Codable, Hashable, Sendable {
    var device: ThermalFrameDeviceClass
    var tier: QualityProtectionTier = .tier0Full
    /// When the current calm began, while protection is on.
    var calmSinceSec: Int?
    var lastSec: Int?

    init(device: ThermalFrameDeviceClass) {
        self.device = device
    }
}

// MARK: - Engine

enum AppStoreThermalFrameGuardEngine {
    typealias Registry = AppStoreThermalFrameGuardRegistry

    // MARK: Zero-PII payload guard

    /// Accepts an export only when every key is on the whitelist, every
    /// value is one its field allows, no key comes twice, and neither key
    /// nor value looks like an email, an IP address, a device identifier,
    /// a file path or a precise coordinate.
    static func validateDiagnosticPayload(_ entries: [ThermalFrameDiagnosticEntry]) -> ThermalFramePrivacyVerdict {
        var seen: Set<[UInt8]> = []
        var keys: [String] = []
        var violations: [ThermalFramePrivacyViolation] = []
        for entry in entries {
            if let reason = violation(of: entry, seen: seen) {
                violations.append(ThermalFramePrivacyViolation(key: entry.key, reason: reason))
                if !keys.contains(where: { $0.utf8.elementsEqual(entry.key.utf8) }) { keys.append(entry.key) }
            }
            seen.insert(Array(entry.key.utf8))
        }
        if violations.isEmpty { return .accepted(fieldCount: entries.count) }
        return .rejectedPrivacyViolation(keys: keys, violations: violations)
    }

    static func violation(of entry: ThermalFrameDiagnosticEntry, seen: Set<[UInt8]>) -> ThermalFramePrivacyReason? {
        if let reason = sensitivePattern(in: entry.key) ?? sensitivePattern(in: entry.value) { return reason }
        guard let field = Registry.field(entry.key) else { return .unlistedKey }
        if !allows(field, entry.value) { return .invalidValue }
        if seen.contains(Array(entry.key.utf8)) { return .duplicateKey }
        return nil
    }

    /// The first sensitive pattern, in `sensitivePatternOrder`, that `text`
    /// shows. Every test reads bytes and scalars, never characters, so a
    /// combining mark after an `@`, a slash or a digit hides nothing.
    static func sensitivePattern(in text: String) -> ThermalFramePrivacyReason? {
        let pieces = tokens(text)
        for reason in Registry.sensitivePatternOrder {
            switch reason {
            case .email:
                if text.utf8.contains(UInt8(ascii: "@")) { return reason }
            case .ipAddress:
                if pieces.contains(where: { isIPv4($0) || isIPv6($0) }) { return reason }
            case .deviceIdentifier:
                if pieces.contains(where: isDeviceIdentifier) { return reason }
            case .absolutePath:
                if pieces.contains(where: isAbsolutePath) { return reason }
            case .preciseCoordinate:
                if pieces.contains(where: isPreciseCoordinate) { return reason }
            case .unlistedKey, .invalidValue, .duplicateKey:
                continue
            }
        }
        return nil
    }

    static func tokens(_ text: String) -> [String] {
        text.unicodeScalars.split(whereSeparator: { Registry.tokenSeparators.contains($0) })
            .map { String(String.UnicodeScalarView($0)) }
    }

    static func allows(_ field: ThermalFrameDiagnosticField, _ value: String) -> Bool {
        if !field.isInteger { return field.allowedWords.contains { $0.utf8.elementsEqual(value.utf8) } }
        guard let number = plainInteger(value) else { return false }
        return number >= field.minimum && number <= field.maximum
    }

    /// A whole number written with ASCII digits only, no sign, no leading
    /// zero (but "0" itself), at most 12 digits.
    static func plainInteger(_ text: String) -> Int? {
        let digits = Array(text.utf8)
        guard !digits.isEmpty, digits.count <= 12 else { return nil }
        if digits.count > 1 && digits[0] == UInt8(ascii: "0") { return nil }
        var number = 0
        for byte in digits {
            guard isDigit(byte) else { return nil }
            number = number * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return number
    }

    static func isDigit(_ byte: UInt8) -> Bool { byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") }

    static func isHex(_ byte: UInt8) -> Bool {
        isDigit(byte) || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f")) || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "F"))
    }

    static func isIPv4(_ token: String) -> Bool {
        let parts = Array(token.utf8).split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy(isDigit) else { return false }
            let value = part.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
            if value > 255 { return false }
        }
        return true
    }

    static func isIPv6(_ token: String) -> Bool {
        let bytes = Array(token.utf8)
        let colons = bytes.filter { $0 == UInt8(ascii: ":") }.count
        guard colons >= 2 else { return false }
        guard bytes.allSatisfy({ isHex($0) || $0 == UInt8(ascii: ":") }) else { return false }
        return bytes.contains(where: isHex)
    }

    static func isDeviceIdentifier(_ token: String) -> Bool {
        let bytes = Array(token.utf8)
        if bytes.count == 36 {
            let dashes: Set<Int> = [8, 13, 18, 23]
            var uuid = true
            for (index, byte) in bytes.enumerated() {
                if dashes.contains(index) ? byte != UInt8(ascii: "-") : !isHex(byte) {
                    uuid = false
                    break
                }
            }
            if uuid { return true }
        }
        return bytes.count >= Registry.identifierHexDigits && bytes.allSatisfy(isHex)
    }

    static func isAbsolutePath(_ token: String) -> Bool {
        let bytes = Array(token.utf8)
        guard !bytes.isEmpty else { return false }
        if bytes[0] == UInt8(ascii: "/") && bytes.count >= 2 { return true }
        if bytes.starts(with: Array("~/".utf8)) { return true }
        if bytes.count >= 5, bytes[0..<5].map(asciiLower).elementsEqual(Array("file:".utf8)) { return true }
        if bytes.count >= 3, isLetter(bytes[0]), bytes[1] == UInt8(ascii: ":"), bytes[2] == UInt8(ascii: "\\") { return true }
        return false
    }

    static func asciiLower(_ byte: UInt8) -> UInt8 {
        byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") ? byte + 32 : byte
    }

    static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")) || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
    }

    /// A signed decimal with at least `coordinateFractionDigits` digits
    /// after the point.
    static func isPreciseCoordinate(_ token: String) -> Bool {
        var bytes = Array(token.utf8)
        if let first = bytes.first, first == UInt8(ascii: "-") || first == UInt8(ascii: "+") { bytes.removeFirst() }
        guard let point = bytes.firstIndex(of: UInt8(ascii: ".")) else { return false }
        let whole = bytes[..<point]
        let fraction = bytes[(point + 1)...]
        return !whole.isEmpty && whole.allSatisfy(isDigit)
            && fraction.count >= Registry.coordinateFractionDigits && fraction.allSatisfy(isDigit)
    }

    // MARK: Frame budget and hitch classifier

    /// The nearest-rank percentile: the value at rank ceil(p × n / 100)
    /// of the sorted samples.
    static func percentile(_ sortedUs: [Int], _ percent: Int) -> Int {
        let rank = max(1, (percent * sortedUs.count + 99) / 100)
        return sortedUs[min(rank, sortedUs.count) - 1]
    }

    static func grade(_ samplesUs: [Int], refresh: ThermalFrameRefreshTarget) -> Result<ThermalFrameWindowGrade, ThermalFrameGradeError> {
        guard !samplesUs.isEmpty else { return .failure(.noSamples) }
        for (index, us) in samplesUs.enumerated() where us <= 0 || us > Registry.maxSampleUs {
            return .failure(.sampleOutOfRange(index: index, us: us))
        }
        let budget = Registry.budgetUs(for: refresh)
        let sorted = samplesUs.sorted()
        let p50 = percentile(sorted, 50)
        let p95 = percentile(sorted, 95)
        let longest = sorted[sorted.count - 1]
        let hitches = samplesUs.filter { $0 >= Registry.hitchFrameUs }.count
        let hangs = samplesUs.filter { $0 >= Registry.hangFrameUs }.count
        let smoothness = classify(p95Us: p95, maxUs: longest, budgetUs: budget)
        return .success(ThermalFrameWindowGrade(
            refresh: refresh, budgetUs: budget, count: sorted.count,
            p50Us: p50, p95Us: p95, maxUs: longest,
            p95Permille: p95 * Registry.permilleWhole / budget,
            hitches: hitches, hangs: hangs, smoothness: smoothness
        ))
    }

    /// The four grades, hang first: one frame of 250 ms is a hang; one of
    /// 100 ms, or P95 above 1_350‰ of the budget, a hitch; P95 within
    /// 1_050‰ and no frame of 50 ms is smooth; anything else minor jank.
    static func classify(p95Us: Int, maxUs: Int, budgetUs: Int) -> ThermalFrameSmoothness {
        let p95Scaled = p95Us * Registry.permilleWhole
        if maxUs >= Registry.hangFrameUs { return .hangAlert }
        if maxUs >= Registry.hitchFrameUs || p95Scaled > Registry.minorJankP95Permille * budgetUs { return .hitchDetected }
        if p95Scaled <= Registry.smoothP95Permille * budgetUs && maxUs < Registry.smoothMaxUs { return .smooth }
        return .minorJank
    }

    // MARK: Thermal and memory ladder with cooldown

    /// The tier memory alone asks for: at or over 800‰, 900‰ and 1_000‰
    /// of the device's red line.
    static func memoryTier(memoryMiB: Int, device: ThermalFrameDeviceClass) -> QualityProtectionTier {
        let scaled = memoryMiB * Registry.permilleWhole
        let redLine = Registry.redLineMiB(for: device)
        if scaled >= Registry.memoryTier3Permille * redLine { return .tier3EmergencyLowMemoryBoxMode }
        if scaled >= Registry.memoryTier2Permille * redLine { return .tier2ReduceLodAndShadows }
        if scaled >= Registry.memoryTier1Permille * redLine { return .tier1Cap60HzTrimParticles }
        return .tier0Full
    }

    static func hitchTier(hitches: Int) -> QualityProtectionTier {
        if hitches >= Registry.hitchTier2Count { return .tier2ReduceLodAndShadows }
        if hitches >= Registry.hitchTier1Count { return .tier1Cap60HzTrimParticles }
        return .tier0Full
    }

    static func requiredTier(_ tick: ThermalFrameGuardTick, device: ThermalFrameDeviceClass) -> QualityProtectionTier {
        max(Registry.requiredTier(for: tick.heat), memoryTier(memoryMiB: tick.memoryMiB, device: device), hitchTier(hitches: tick.hitches))
    }

    /// Calm enough to climb back: heat at most fair, memory under 800‰ of
    /// the red line, and no hitch in the window.
    static func isCalm(_ tick: ThermalFrameGuardTick, device: ThermalFrameDeviceClass) -> Bool {
        tick.heat <= .fair
            && tick.memoryMiB * Registry.permilleWhole < Registry.memoryTier1Permille * Registry.redLineMiB(for: device)
            && tick.hitches == 0
    }

    /// One reading. Protection steps down at once (`escalationDelaySec`,
    /// 0 s) to whatever is asked for; it climbs back one tier at a time,
    /// each only after `recoveryCooldownSec` of unbroken calm, and any
    /// reading that is not calm restarts the wait. On failure the state is
    /// left as it was.
    static func step(_ state: inout ThermalFrameGuardState, _ tick: ThermalFrameGuardTick) -> Result<ThermalFrameGuardDecision, ThermalFrameGuardError> {
        if tick.sec < 0 { return .failure(.negativeTime(sec: tick.sec)) }
        if let previous = state.lastSec, tick.sec < previous { return .failure(.timeWentBackwards(previous: previous, sec: tick.sec)) }
        if tick.memoryMiB < 0 { return .failure(.negativeMemory(miB: tick.memoryMiB)) }
        if tick.hitches < 0 || tick.hitches > Registry.windowCapacity { return .failure(.hitchesOutOfRange(count: tick.hitches)) }

        state.lastSec = tick.sec
        let required = requiredTier(tick, device: state.device)
        if required > state.tier {
            state.tier = required
            state.calmSinceSec = nil
            return .success(ThermalFrameGuardDecision(tier: state.tier, requiredTier: required, action: .escalated, remainingSec: nil))
        }
        guard isCalm(tick, device: state.device) else {
            state.calmSinceSec = nil
            let action: ThermalFrameGuardAction = state.tier == .tier0Full ? .steady : .held
            return .success(ThermalFrameGuardDecision(tier: state.tier, requiredTier: required, action: action, remainingSec: nil))
        }
        if state.tier == .tier0Full {
            state.calmSinceSec = nil
            return .success(ThermalFrameGuardDecision(tier: state.tier, requiredTier: required, action: .steady, remainingSec: nil))
        }
        let calmSince = state.calmSinceSec ?? tick.sec
        let calmFor = tick.sec - calmSince
        if calmFor >= Registry.recoveryCooldownSec {
            state.tier = QualityProtectionTier(level: state.tier.level - 1) ?? .tier0Full
            state.calmSinceSec = state.tier == .tier0Full ? nil : tick.sec
            return .success(ThermalFrameGuardDecision(tier: state.tier, requiredTier: required, action: .recovered, remainingSec: nil))
        }
        state.calmSinceSec = calmSince
        return .success(ThermalFrameGuardDecision(tier: state.tier, requiredTier: required, action: .cooling, remainingSec: Registry.recoveryCooldownSec - calmFor))
    }

    // MARK: Standard cases

    /// The line a standard case prints, or the error that stopped it.
    static func line(for standardCase: ThermalFrameStandardCase) -> String {
        let id = standardCase.id
        switch standardCase.input {
        case let .frame(refresh, samplesUs):
            switch grade(samplesUs, refresh: refresh) {
            case let .failure(error):
                return "\(id) frame error=\(error)"
            case let .success(g):
                return "\(id) frame hz=\(refresh.rawValue) budgetUs=\(g.budgetUs) n=\(g.count) p50Us=\(g.p50Us) p95Us=\(g.p95Us) maxUs=\(g.maxUs) p95Permille=\(g.p95Permille) hitches=\(g.hitches) hangs=\(g.hangs) class=\(g.smoothness.rawValue)"
            }
        case let .guardRun(device, ticks):
            var state = ThermalFrameGuardState(device: device)
            var trace: [String] = []
            var last: ThermalFrameGuardDecision?
            for tick in ticks {
                switch step(&state, tick) {
                case let .failure(error):
                    return "\(id) guard error=\(error)"
                case let .success(decision):
                    trace.append(String(decision.tier.level))
                    last = decision
                }
            }
            guard let last else { return "\(id) guard error=noTicks" }
            var text = "\(id) guard device=\(device.rawValue) redLineMiB=\(Registry.redLineMiB(for: device)) trace=\(trace.joined(separator: ",")) final=\(last.tier.rawValue) action=\(last.action.rawValue)"
            if last.action == .escalated { text += " delaySec=\(Registry.escalationDelaySec)" }
            if let remaining = last.remainingSec { text += " remainingSec=\(remaining)" }
            return text
        case let .privacy(entries):
            switch validateDiagnosticPayload(entries) {
            case let .accepted(count):
                return "\(id) privacy fields=\(count) result=accepted"
            case let .rejectedPrivacyViolation(keys, violations):
                let reasons = violations.map { "\($0.key):\($0.reason.rawValue)" }.joined(separator: ",")
                return "\(id) privacy fields=\(entries.count) result=rejectedPrivacyViolation keys=\(keys.joined(separator: ",")) reasons=\(reasons)"
            }
        }
    }

    static func standardLines() -> [String] {
        Registry.standardCases.map(line(for:))
    }

    /// Every way the registry disagrees with itself or with the engine;
    /// empty when it holds.
    static func selfCheck() -> [String] {
        var problems: [String] = []
        let ids = Registry.standardCases.map(\.id)
        if ids.count != 16 { problems.append("standard cases: \(ids.count), want 16") }
        if Set(ids).count != ids.count { problems.append("standard case ids repeat") }
        if Registry.scenarios.count != 12 { problems.append("scenarios: \(Registry.scenarios.count), want 12") }
        let covered = Registry.scenarios.flatMap(\.caseIDs)
        for id in covered where !ids.contains(id) { problems.append("scenario names unknown case \(id)") }
        for id in ids where !covered.contains(id) { problems.append("case \(id) is in no scenario") }
        for standardCase in Registry.standardCases {
            let actual = line(for: standardCase)
            if actual != standardCase.expectedLine { problems.append("\(standardCase.id): got \(actual)") }
        }
        let us = Registry.microsecondsPerSecond
        for refresh in ThermalFrameRefreshTarget.allCases where Registry.budgetUs(for: refresh) != (us + refresh.rawValue / 2) / refresh.rawValue {
            problems.append("budget of \(refresh.rawValue) Hz is not 1_000_000 / Hz rounded half up")
        }
        if Set(Registry.memoryRedLines.map(\.device)) != Set(ThermalFrameDeviceClass.allCases) { problems.append("a device class has no red line") }
        if Set(Registry.heatRules.map(\.heat)) != Set(ThermalFrameHeat.allCases) { problems.append("a heat state has no rule") }
        for (index, tier) in Registry.tiers.enumerated() where tier.level != index || tier.tier.level != index {
            problems.append("tier \(tier.tier.rawValue) is out of order")
        }
        if Registry.escalationDelaySec != 0 { problems.append("escalation must take effect at once") }
        return problems
    }
}
