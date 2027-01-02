// Decision 1520 (APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC): what the
// App Store 1.0 build may write into a local diagnostics export (a fixed
// list of numbers and words, nothing that could identify a player or their
// device), how a window of frame times is graded for 60 Hz and 120 Hz
// screens, and the quality-protection ladder the phone's heat, memory and
// hitches push the 3D map down, with a 45 s cooldown before each step back
// up.
//
// Data and rules only: nothing here is wired into the app, the renderer,
// `Map3DQuality`, `DeviceDiagnostics`, GameCore or a save. Every value is
// an integer: microseconds (`us`), seconds, MiB, frames a second and
// thousandths (permille). `AppStoreThermalFrameGuardEngine` applies these
// tables; `AppStoreThermalFrameGuardTests` and
// `tools/ui-checks/thermal_frame_guard_audit.py --check` recompute the
// sixteen standard cases below and compare them line for line, with each
// other and with `docs/decisions/1520.md`.
//
// A value marked `gameDefault` has not been measured on a device; the
// audit's `--pending` lists every one of them.

import Foundation

/// Where a number comes from.
enum ThermalFrameValueSource: String, CaseIterable, Codable, Hashable, Sendable {
    /// Arithmetic: a unit conversion or a rounding of another value.
    case exactMath
    /// A published platform fact (a display refresh rate, Apple's hang).
    case publicStandard
    /// The game's own choice, not yet measured on a device.
    case gameDefault
}

/// A device's memory class, by its installed RAM.
enum ThermalFrameDeviceClass: String, CaseIterable, Codable, Hashable, Sendable {
    case gb4
    case gb6
    case gb8
    case gb12Plus
}

/// `ProcessInfo.ThermalState`'s four steps, by name.
enum ThermalFrameHeat: String, CaseIterable, Codable, Hashable, Sendable, Comparable {
    case nominal
    case fair
    case serious
    case critical

    var level: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        }
    }

    static func < (a: ThermalFrameHeat, b: ThermalFrameHeat) -> Bool { a.level < b.level }
}

/// The screen refresh a window of frames is graded against.
enum ThermalFrameRefreshTarget: Int, CaseIterable, Codable, Hashable, Sendable {
    case hz60 = 60
    case hz120 = 120
}

/// How smooth a window of frames was.
enum ThermalFrameSmoothness: String, CaseIterable, Codable, Hashable, Sendable {
    case smooth
    case minorJank
    case hitchDetected
    case hangAlert
}

/// The quality-protection ladder, from full quality to the emergency mode.
enum QualityProtectionTier: String, CaseIterable, Codable, Hashable, Sendable, Comparable {
    case tier0Full
    case tier1Cap60HzTrimParticles
    case tier2ReduceLodAndShadows
    case tier3EmergencyLowMemoryBoxMode

    var level: Int {
        switch self {
        case .tier0Full: return 0
        case .tier1Cap60HzTrimParticles: return 1
        case .tier2ReduceLodAndShadows: return 2
        case .tier3EmergencyLowMemoryBoxMode: return 3
        }
    }

    init?(level: Int) {
        guard let tier = Self.allCases.first(where: { $0.level == level }) else { return nil }
        self = tier
    }

    static func < (a: QualityProtectionTier, b: QualityProtectionTier) -> Bool { a.level < b.level }
}

/// Why a diagnostics entry was refused.
public enum ThermalFramePrivacyReason: String, CaseIterable, Codable, Hashable, Sendable {
    case email
    case ipAddress
    case deviceIdentifier
    case absolutePath
    case preciseCoordinate
    case unlistedKey
    case invalidValue
    case duplicateKey
}

/// One named threshold, with its unit and where it comes from.
struct ThermalFrameThreshold: Codable, Hashable, Sendable {
    var id: String
    var value: Int
    var unit: String
    var source: ThermalFrameValueSource
}

/// The memory footprint at which a device class is at its red line.
struct ThermalFrameMemoryRedLine: Codable, Hashable, Sendable {
    var device: ThermalFrameDeviceClass
    var redLineMiB: Int
    var source: ThermalFrameValueSource
}

/// The lowest protection tier a heat state asks for.
struct ThermalFrameHeatRule: Codable, Hashable, Sendable {
    var heat: ThermalFrameHeat
    var requiredTier: QualityProtectionTier
    var source: ThermalFrameValueSource
}

/// What a tier asks of the map. The budgets that own LOD, particles,
/// weather and pedestrians read these as requests; this table does not
/// set their own numbers.
struct ThermalFrameTierSpec: Codable, Hashable, Sendable {
    var tier: QualityProtectionTier
    var level: Int
    /// The highest frame rate the map aims for.
    var frameCapFps: Int
    /// The share of particles kept, in thousandths.
    var particleKeepPermille: Int
    /// How many LOD steps coarser than the device's own.
    var lodStepDown: Int
    var shadows: Bool
    /// Buildings drawn as plain boxes.
    var boxModeBuildings: Bool
}

/// One key a local diagnostics export may carry. A field with
/// `allowedWords` takes exactly one of them; one without takes a whole
/// number from `minimum` to `maximum`.
struct ThermalFrameDiagnosticField: Codable, Hashable, Sendable {
    var key: String
    var allowedWords: [String]
    var minimum: Int
    var maximum: Int

    var isInteger: Bool { allowedWords.isEmpty }
}

/// One key and value of a diagnostics export, as text.
public struct ThermalFrameDiagnosticEntry: Codable, Hashable, Sendable {
    public var key: String
    public var value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// One reading the protection ladder takes.
struct ThermalFrameGuardTick: Codable, Hashable, Sendable {
    /// Seconds since the ladder started, never going back.
    var sec: Int
    var heat: ThermalFrameHeat
    var memoryMiB: Int
    /// Frames of at least `hitchFrameUs` in the current window.
    var hitches: Int
}

/// The input of one standard case.
enum ThermalFrameCaseInput: Codable, Hashable, Sendable {
    case frame(refresh: ThermalFrameRefreshTarget, samplesUs: [Int])
    case guardRun(device: ThermalFrameDeviceClass, ticks: [ThermalFrameGuardTick])
    case privacy(entries: [ThermalFrameDiagnosticEntry])
}

/// One standard case and the exact line the engine prints for it.
struct ThermalFrameStandardCase: Codable, Hashable, Sendable {
    var id: String
    var input: ThermalFrameCaseInput
    var expectedLine: String
}

/// One device or privacy-review scenario, and the standard cases that
/// answer it.
struct ThermalFrameScenario: Codable, Hashable, Sendable {
    var id: String
    var title: String
    var caseIDs: [String]
}

/// Every table of decision 1520.
enum AppStoreThermalFrameGuardRegistry {
    static let decision = 1520
    static let specID = "APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC"

    // MARK: Units and frame budgets

    static let microsecondsPerSecond = 1_000_000
    static let permilleWhole = 1_000
    /// 1_000_000 / 60 rounded half up.
    static let budget60HzUs = 16_667
    /// 1_000_000 / 120 rounded half up (ProMotion).
    static let budget120HzUs = 8_333

    // MARK: Frame grading

    static let smoothP95Permille = 1_050
    static let smoothMaxUs = 50_000
    static let minorJankP95Permille = 1_350
    static let hitchFrameUs = 100_000
    static let hangFrameUs = 250_000
    static let windowCapacity = 240
    static let maxSampleUs = 10_000_000

    // MARK: Protection ladder

    static let memoryTier1Permille = 800
    static let memoryTier2Permille = 900
    static let memoryTier3Permille = 1_000
    static let hitchTier1Count = 1
    static let hitchTier2Count = 3
    static let escalationDelaySec = 0
    static let recoveryCooldownSec = 45

    static let thresholds: [ThermalFrameThreshold] = [
        ThermalFrameThreshold(id: "microsecondsPerSecond", value: microsecondsPerSecond, unit: "us", source: .exactMath),
        ThermalFrameThreshold(id: "permilleWhole", value: permilleWhole, unit: "permille", source: .exactMath),
        ThermalFrameThreshold(id: "budget60HzUs", value: budget60HzUs, unit: "us", source: .publicStandard),
        ThermalFrameThreshold(id: "budget120HzUs", value: budget120HzUs, unit: "us", source: .publicStandard),
        ThermalFrameThreshold(id: "smoothP95Permille", value: smoothP95Permille, unit: "permille", source: .gameDefault),
        ThermalFrameThreshold(id: "smoothMaxUs", value: smoothMaxUs, unit: "us", source: .gameDefault),
        ThermalFrameThreshold(id: "minorJankP95Permille", value: minorJankP95Permille, unit: "permille", source: .gameDefault),
        ThermalFrameThreshold(id: "hitchFrameUs", value: hitchFrameUs, unit: "us", source: .gameDefault),
        ThermalFrameThreshold(id: "hangFrameUs", value: hangFrameUs, unit: "us", source: .publicStandard),
        ThermalFrameThreshold(id: "windowCapacity", value: windowCapacity, unit: "frames", source: .gameDefault),
        ThermalFrameThreshold(id: "maxSampleUs", value: maxSampleUs, unit: "us", source: .gameDefault),
        ThermalFrameThreshold(id: "memoryTier1Permille", value: memoryTier1Permille, unit: "permille", source: .gameDefault),
        ThermalFrameThreshold(id: "memoryTier2Permille", value: memoryTier2Permille, unit: "permille", source: .gameDefault),
        ThermalFrameThreshold(id: "memoryTier3Permille", value: memoryTier3Permille, unit: "permille", source: .gameDefault),
        ThermalFrameThreshold(id: "hitchTier1Count", value: hitchTier1Count, unit: "frames", source: .gameDefault),
        ThermalFrameThreshold(id: "hitchTier2Count", value: hitchTier2Count, unit: "frames", source: .gameDefault),
        ThermalFrameThreshold(id: "escalationDelaySec", value: escalationDelaySec, unit: "s", source: .gameDefault),
        ThermalFrameThreshold(id: "recoveryCooldownSec", value: recoveryCooldownSec, unit: "s", source: .gameDefault),
    ]

    static let memoryRedLines: [ThermalFrameMemoryRedLine] = [
        ThermalFrameMemoryRedLine(device: .gb4, redLineMiB: 1_400, source: .gameDefault),
        ThermalFrameMemoryRedLine(device: .gb6, redLineMiB: 2_200, source: .gameDefault),
        ThermalFrameMemoryRedLine(device: .gb8, redLineMiB: 3_200, source: .gameDefault),
        ThermalFrameMemoryRedLine(device: .gb12Plus, redLineMiB: 4_800, source: .gameDefault),
    ]

    static let heatRules: [ThermalFrameHeatRule] = [
        ThermalFrameHeatRule(heat: .nominal, requiredTier: .tier0Full, source: .gameDefault),
        ThermalFrameHeatRule(heat: .fair, requiredTier: .tier0Full, source: .gameDefault),
        ThermalFrameHeatRule(heat: .serious, requiredTier: .tier2ReduceLodAndShadows, source: .gameDefault),
        ThermalFrameHeatRule(heat: .critical, requiredTier: .tier3EmergencyLowMemoryBoxMode, source: .gameDefault),
    ]

    static let tiers: [ThermalFrameTierSpec] = [
        ThermalFrameTierSpec(tier: .tier0Full, level: 0, frameCapFps: 120, particleKeepPermille: 1_000, lodStepDown: 0, shadows: true, boxModeBuildings: false),
        ThermalFrameTierSpec(tier: .tier1Cap60HzTrimParticles, level: 1, frameCapFps: 60, particleKeepPermille: 500, lodStepDown: 0, shadows: true, boxModeBuildings: false),
        ThermalFrameTierSpec(tier: .tier2ReduceLodAndShadows, level: 2, frameCapFps: 60, particleKeepPermille: 250, lodStepDown: 1, shadows: false, boxModeBuildings: false),
        ThermalFrameTierSpec(tier: .tier3EmergencyLowMemoryBoxMode, level: 3, frameCapFps: 30, particleKeepPermille: 0, lodStepDown: 2, shadows: false, boxModeBuildings: true),
    ]

    // MARK: Zero-PII diagnostics

    static let diagnosticFields: [ThermalFrameDiagnosticField] = [
        ThermalFrameDiagnosticField(key: "deviceClass", allowedWords: ["gb4", "gb6", "gb8", "gb12Plus"], minimum: 0, maximum: 0),
        ThermalFrameDiagnosticField(key: "osMajorVersion", allowedWords: [], minimum: 15, maximum: 99),
        ThermalFrameDiagnosticField(key: "regionCode", allowedWords: ["taiwan", "japan", "korea", "hongKong", "singapore", "europe", "northAmerica", "other"], minimum: 0, maximum: 0),
        ThermalFrameDiagnosticField(key: "currentFps", allowedWords: [], minimum: 0, maximum: 240),
        ThermalFrameDiagnosticField(key: "p95FrameTimeUs", allowedWords: [], minimum: 0, maximum: 10_000_000),
        ThermalFrameDiagnosticField(key: "memoryFootprintMiB", allowedWords: [], minimum: 0, maximum: 65_536),
        ThermalFrameDiagnosticField(key: "thermalState", allowedWords: ["nominal", "fair", "serious", "critical"], minimum: 0, maximum: 0),
        ThermalFrameDiagnosticField(key: "qualityTier", allowedWords: ["tier0Full", "tier1Cap60HzTrimParticles", "tier2ReduceLodAndShadows", "tier3EmergencyLowMemoryBoxMode"], minimum: 0, maximum: 0),
        ThermalFrameDiagnosticField(key: "activeTrainCount", allowedWords: [], minimum: 0, maximum: 100_000),
        ThermalFrameDiagnosticField(key: "hitchCountInWindow", allowedWords: [], minimum: 0, maximum: 240),
    ]

    /// The order the sensitive patterns are tried in; the first that
    /// matches an entry's key or value is its reason.
    static let sensitivePatternOrder: [ThermalFramePrivacyReason] = [
        .email, .ipAddress, .deviceIdentifier, .absolutePath, .preciseCoordinate,
    ]

    /// Unicode scalars that split a key or value into the tokens the
    /// patterns look at (scalars, not characters, so a combining mark
    /// cannot glue a separator away).
    static let tokenSeparators: [Unicode.Scalar] = [" ", "\t", "\n", "\r", ",", ";", "=", "&", "\"", "'", "(", ")", "[", "]", "<", ">", "|"]

    /// Fewest digits after the point that make a number a precise
    /// coordinate (three decimals of a degree is about 110 m).
    static let coordinateFractionDigits = 3
    /// Fewest hex digits in a row that make a token a device identifier.
    static let identifierHexDigits = 32

    // MARK: Scenarios and standard cases

    static let scenarios: [ThermalFrameScenario] = [
        ThermalFrameScenario(id: "S01", title: "iPhone ProMotion 120 Hz full frame rate", caseIDs: ["C01"]),
        ThermalFrameScenario(id: "S02", title: "60 Hz light jitter and the 99_999 us edge", caseIDs: ["C02", "C03"]),
        ThermalFrameScenario(id: "S03", title: "100 ms single-frame hitch and the 249_999 us edge", caseIDs: ["C04", "C05"]),
        ThermalFrameScenario(id: "S04", title: "250 ms Apple hang alert", caseIDs: ["C06"]),
        ThermalFrameScenario(id: "S05", title: "120 Hz P95 over 1_350 permille with no long frame", caseIDs: ["C07"]),
        ThermalFrameScenario(id: "S06", title: "serious heat drops to tier2 at once", caseIDs: ["C08"]),
        ThermalFrameScenario(id: "S07", title: "critical heat drops to tier3 at once", caseIDs: ["C09"]),
        ThermalFrameScenario(id: "S08", title: "cooled only 30 s keeps protection", caseIDs: ["C10"]),
        ThermalFrameScenario(id: "S09", title: "cooled 44 s still keeps protection", caseIDs: ["C11"]),
        ThermalFrameScenario(id: "S10", title: "45 s cool and memory under 80 percent climbs one tier at a time", caseIDs: ["C12"]),
        ThermalFrameScenario(id: "S11", title: "4 GB phone at 1_400 MiB goes to tier3", caseIDs: ["C13"]),
        ThermalFrameScenario(id: "S12", title: "privacy review: whitelist passes, email, free text and identifiers are refused", caseIDs: ["C14", "C15", "C16"]),
    ]

    static let standardCases: [ThermalFrameStandardCase] = [
        ThermalFrameStandardCase(
            id: "C01",
            input: .frame(refresh: .hz120, samplesUs: [8_100, 8_200, 8_250, 8_300, 8_333, 8_333, 8_310, 8_290, 8_280, 8_333]),
            expectedLine: "C01 frame hz=120 budgetUs=8333 n=10 p50Us=8290 p95Us=8333 maxUs=8333 p95Permille=1000 hitches=0 hangs=0 class=smooth"
        ),
        ThermalFrameStandardCase(
            id: "C02",
            input: .frame(refresh: .hz60, samplesUs: [16_600, 16_667, 16_700, 16_650, 16_680, 16_690, 17_000, 16_640, 16_667, 16_670, 16_660, 17_200, 16_667, 16_655, 16_700, 16_668, 18_900, 16_667, 19_400, 40_000]),
            expectedLine: "C02 frame hz=60 budgetUs=16667 n=20 p50Us=16668 p95Us=19400 maxUs=40000 p95Permille=1163 hitches=0 hangs=0 class=minorJank"
        ),
        ThermalFrameStandardCase(
            id: "C03",
            input: .frame(refresh: .hz60, samplesUs: [16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 99_999]),
            expectedLine: "C03 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=99999 p95Permille=1000 hitches=0 hangs=0 class=minorJank"
        ),
        ThermalFrameStandardCase(
            id: "C04",
            input: .frame(refresh: .hz60, samplesUs: [16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 100_000]),
            expectedLine: "C04 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=100000 p95Permille=1000 hitches=1 hangs=0 class=hitchDetected"
        ),
        ThermalFrameStandardCase(
            id: "C05",
            input: .frame(refresh: .hz60, samplesUs: [16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 16_667, 249_999]),
            expectedLine: "C05 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=249999 p95Permille=1000 hitches=1 hangs=0 class=hitchDetected"
        ),
        ThermalFrameStandardCase(
            id: "C06",
            input: .frame(refresh: .hz120, samplesUs: [8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 8_333, 250_000]),
            expectedLine: "C06 frame hz=120 budgetUs=8333 n=20 p50Us=8333 p95Us=8333 maxUs=250000 p95Permille=1000 hitches=1 hangs=1 class=hangAlert"
        ),
        ThermalFrameStandardCase(
            id: "C07",
            input: .frame(refresh: .hz120, samplesUs: [8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 8_300, 11_000, 11_250, 11_300, 12_000]),
            expectedLine: "C07 frame hz=120 budgetUs=8333 n=20 p50Us=8300 p95Us=11300 maxUs=12000 p95Permille=1356 hitches=0 hangs=0 class=hitchDetected"
        ),
        ThermalFrameStandardCase(
            id: "C08",
            input: .guardRun(device: .gb6, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 10, heat: .serious, memoryMiB: 900, hitches: 0),
            ]),
            expectedLine: "C08 guard device=gb6 redLineMiB=2200 trace=0,2 final=tier2ReduceLodAndShadows action=escalated delaySec=0"
        ),
        ThermalFrameStandardCase(
            id: "C09",
            input: .guardRun(device: .gb6, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 5, heat: .critical, memoryMiB: 900, hitches: 0),
            ]),
            expectedLine: "C09 guard device=gb6 redLineMiB=2200 trace=0,3 final=tier3EmergencyLowMemoryBoxMode action=escalated delaySec=0"
        ),
        ThermalFrameStandardCase(
            id: "C10",
            input: .guardRun(device: .gb6, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 10, heat: .serious, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 20, heat: .fair, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 50, heat: .fair, memoryMiB: 900, hitches: 0),
            ]),
            expectedLine: "C10 guard device=gb6 redLineMiB=2200 trace=0,2,2,2 final=tier2ReduceLodAndShadows action=cooling remainingSec=15"
        ),
        ThermalFrameStandardCase(
            id: "C11",
            input: .guardRun(device: .gb6, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 10, heat: .serious, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 20, heat: .fair, memoryMiB: 900, hitches: 0),
                ThermalFrameGuardTick(sec: 64, heat: .fair, memoryMiB: 900, hitches: 0),
            ]),
            expectedLine: "C11 guard device=gb6 redLineMiB=2200 trace=0,2,2,2 final=tier2ReduceLodAndShadows action=cooling remainingSec=1"
        ),
        ThermalFrameStandardCase(
            id: "C12",
            input: .guardRun(device: .gb6, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 1_700, hitches: 0),
                ThermalFrameGuardTick(sec: 10, heat: .serious, memoryMiB: 1_700, hitches: 0),
                ThermalFrameGuardTick(sec: 20, heat: .fair, memoryMiB: 1_700, hitches: 0),
                ThermalFrameGuardTick(sec: 65, heat: .fair, memoryMiB: 1_700, hitches: 0),
                ThermalFrameGuardTick(sec: 110, heat: .nominal, memoryMiB: 1_700, hitches: 0),
            ]),
            expectedLine: "C12 guard device=gb6 redLineMiB=2200 trace=0,2,2,1,0 final=tier0Full action=recovered"
        ),
        ThermalFrameStandardCase(
            id: "C13",
            input: .guardRun(device: .gb4, ticks: [
                ThermalFrameGuardTick(sec: 0, heat: .nominal, memoryMiB: 1_000, hitches: 0),
                ThermalFrameGuardTick(sec: 1, heat: .nominal, memoryMiB: 1_400, hitches: 0),
            ]),
            expectedLine: "C13 guard device=gb4 redLineMiB=1400 trace=0,3 final=tier3EmergencyLowMemoryBoxMode action=escalated delaySec=0"
        ),
        ThermalFrameStandardCase(
            id: "C14",
            input: .privacy(entries: [
                ThermalFrameDiagnosticEntry(key: "deviceClass", value: "gb6"),
                ThermalFrameDiagnosticEntry(key: "osMajorVersion", value: "18"),
                ThermalFrameDiagnosticEntry(key: "regionCode", value: "taiwan"),
                ThermalFrameDiagnosticEntry(key: "currentFps", value: "60"),
                ThermalFrameDiagnosticEntry(key: "p95FrameTimeUs", value: "17250"),
                ThermalFrameDiagnosticEntry(key: "memoryFootprintMiB", value: "1650"),
                ThermalFrameDiagnosticEntry(key: "thermalState", value: "fair"),
                ThermalFrameDiagnosticEntry(key: "qualityTier", value: "tier1Cap60HzTrimParticles"),
                ThermalFrameDiagnosticEntry(key: "activeTrainCount", value: "42"),
                ThermalFrameDiagnosticEntry(key: "hitchCountInWindow", value: "0"),
            ]),
            expectedLine: "C14 privacy fields=10 result=accepted"
        ),
        ThermalFrameStandardCase(
            id: "C15",
            input: .privacy(entries: [
                ThermalFrameDiagnosticEntry(key: "deviceClass", value: "gb8"),
                ThermalFrameDiagnosticEntry(key: "contactEmail", value: "player@example.com"),
                ThermalFrameDiagnosticEntry(key: "note", value: "the bridge near my house stutters"),
                ThermalFrameDiagnosticEntry(key: "currentFps", value: "60"),
            ]),
            expectedLine: "C15 privacy fields=4 result=rejectedPrivacyViolation keys=contactEmail,note reasons=contactEmail:email,note:unlistedKey"
        ),
        ThermalFrameStandardCase(
            id: "C16",
            input: .privacy(entries: [
                ThermalFrameDiagnosticEntry(key: "deviceClass", value: "gb6"),
                ThermalFrameDiagnosticEntry(key: "lastServerIp", value: "192.168.1.20"),
                ThermalFrameDiagnosticEntry(key: "installId", value: "3F2504E0-4F89-11D3-9A0C-0305E82C3301"),
                ThermalFrameDiagnosticEntry(key: "saveFolder", value: "/var/mobile/Containers/Data/Application/A1"),
                ThermalFrameDiagnosticEntry(key: "homeSpot", value: "25.0330,121.5654"),
                ThermalFrameDiagnosticEntry(key: "currentFps", value: "sixty"),
                ThermalFrameDiagnosticEntry(key: "deviceClass", value: "gb6"),
            ]),
            expectedLine: "C16 privacy fields=7 result=rejectedPrivacyViolation keys=lastServerIp,installId,saveFolder,homeSpot,currentFps,deviceClass reasons=lastServerIp:ipAddress,installId:deviceIdentifier,saveFolder:absolutePath,homeSpot:preciseCoordinate,currentFps:invalidValue,deviceClass:duplicateKey"
        ),
    ]

    // MARK: Lookups

    static func threshold(_ id: String) -> ThermalFrameThreshold? {
        thresholds.first { $0.id == id }
    }

    static func redLineMiB(for device: ThermalFrameDeviceClass) -> Int {
        memoryRedLines.first { $0.device == device }?.redLineMiB ?? 0
    }

    static func requiredTier(for heat: ThermalFrameHeat) -> QualityProtectionTier {
        heatRules.first { $0.heat == heat }?.requiredTier ?? .tier3EmergencyLowMemoryBoxMode
    }

    static func budgetUs(for refresh: ThermalFrameRefreshTarget) -> Int {
        switch refresh {
        case .hz60: return budget60HzUs
        case .hz120: return budget120HzUs
        }
    }

    /// Compared byte for byte, so no differently encoded look-alike of a
    /// listed key passes as it.
    static func field(_ key: String) -> ThermalFrameDiagnosticField? {
        diagnosticFields.first { $0.key.utf8.elementsEqual(key.utf8) }
    }

    static func tierSpec(_ tier: QualityProtectionTier) -> ThermalFrameTierSpec? {
        tiers.first { $0.tier == tier }
    }

    /// Every `gameDefault` value, by id: the thresholds, the red lines,
    /// the heat rules and the tier table.
    static var pendingIDs: [String] {
        thresholds.filter { $0.source == .gameDefault }.map(\.id)
            + memoryRedLines.filter { $0.source == .gameDefault }.map { "redLine.\($0.device.rawValue)" }
            + heatRules.filter { $0.source == .gameDefault }.map { "heat.\($0.heat.rawValue)" }
            + tiers.map { "tier.\($0.tier.rawValue)" }
    }
}
