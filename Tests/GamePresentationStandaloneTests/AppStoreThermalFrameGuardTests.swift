import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1520: the zero-PII diagnostics whitelist, the 60/120 Hz frame
/// grades and the thermal and memory protection ladder with its 45 s
/// cooldown. The sixteen standard lines are held to the registry and to
/// `docs/decisions/1520.md`, which `tools/ui-checks/thermal_frame_guard_audit.py`
/// recomputes and reads too, so Swift and Python agree line for line.
final class AppStoreThermalFrameGuardTests: XCTestCase {
    typealias Registry = AppStoreThermalFrameGuardRegistry
    typealias Engine = AppStoreThermalFrameGuardEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func entry(_ key: String, _ value: String) -> ThermalFrameDiagnosticEntry {
        ThermalFrameDiagnosticEntry(key: key, value: value)
    }

    private func reasons(_ entries: [ThermalFrameDiagnosticEntry]) -> [String] {
        switch Engine.validateDiagnosticPayload(entries) {
        case .accepted: return []
        case let .rejectedPrivacyViolation(_, violations): return violations.map { "\($0.key):\($0.reason.rawValue)" }
        }
    }

    private func tick(_ sec: Int, _ heat: ThermalFrameHeat, _ memoryMiB: Int, _ hitches: Int = 0) -> ThermalFrameGuardTick {
        ThermalFrameGuardTick(sec: sec, heat: heat, memoryMiB: memoryMiB, hitches: hitches)
    }

    private func run(_ device: ThermalFrameDeviceClass, _ ticks: [ThermalFrameGuardTick]) throws -> (ThermalFrameGuardState, [ThermalFrameGuardDecision]) {
        var state = ThermalFrameGuardState(device: device)
        var decisions: [ThermalFrameGuardDecision] = []
        for reading in ticks {
            decisions.append(try Engine.step(&state, reading).get())
        }
        return (state, decisions)
    }

    // MARK: Registry

    func testRegistryIsCompleteAndChecksItself() {
        XCTAssertEqual(Engine.selfCheck(), [])
        XCTAssertEqual(Registry.decision, 1520)
        XCTAssertEqual(Registry.specID, "APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC")
        XCTAssertEqual(Registry.standardCases.count, 16)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.scenarios.map(\.id), (1...12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
        XCTAssertEqual(Registry.scenarios.flatMap(\.caseIDs).sorted(), Registry.standardCases.map(\.id))
        XCTAssertEqual(Set(Registry.thresholds.map(\.id)).count, Registry.thresholds.count)
        XCTAssertEqual(Registry.diagnosticFields.count, 10)
        XCTAssertEqual(Set(Registry.diagnosticFields.map(\.key)).count, 10)
        XCTAssertEqual(Registry.tiers.map(\.tier), QualityProtectionTier.allCases)
        XCTAssertEqual(Registry.memoryRedLines.map(\.device), ThermalFrameDeviceClass.allCases)
        XCTAssertEqual(Registry.heatRules.map(\.heat), ThermalFrameHeat.allCases)
    }

    func testSourcesAndPendingValues() throws {
        for id in ["microsecondsPerSecond", "permilleWhole"] {
            XCTAssertEqual(try XCTUnwrap(Registry.threshold(id)).source, .exactMath, id)
        }
        for id in ["budget60HzUs", "budget120HzUs", "hangFrameUs"] {
            XCTAssertEqual(try XCTUnwrap(Registry.threshold(id)).source, .publicStandard, id)
        }
        for id in ["recoveryCooldownSec", "memoryTier1Permille", "memoryTier2Permille", "memoryTier3Permille", "hitchTier1Count", "hitchTier2Count", "escalationDelaySec"] {
            XCTAssertEqual(try XCTUnwrap(Registry.threshold(id)).source, .gameDefault, id)
        }
        XCTAssertTrue(Registry.memoryRedLines.allSatisfy { $0.source == .gameDefault })
        XCTAssertEqual(Registry.pendingIDs.count, 25)
        XCTAssertTrue(Registry.pendingIDs.contains("recoveryCooldownSec"))
        XCTAssertTrue(Registry.pendingIDs.contains("redLine.gb4"))
        XCTAssertFalse(Registry.pendingIDs.contains("budget120HzUs"))
        XCTAssertFalse(Registry.pendingIDs.contains("hangFrameUs"))
    }

    func testFrameBudgetsAreTheRoundedRefreshPeriods() {
        XCTAssertEqual(Registry.budgetUs(for: .hz60), 16_667)
        XCTAssertEqual(Registry.budgetUs(for: .hz120), 8_333)
        for refresh in ThermalFrameRefreshTarget.allCases {
            XCTAssertEqual(Registry.budgetUs(for: refresh), (1_000_000 + refresh.rawValue / 2) / refresh.rawValue)
        }
    }

    // MARK: Zero-PII payload guard

    func testWhitelistedPayloadPasses() {
        let payload = [
            entry("deviceClass", "gb12Plus"), entry("osMajorVersion", "26"), entry("regionCode", "japan"),
            entry("currentFps", "120"), entry("p95FrameTimeUs", "8333"), entry("memoryFootprintMiB", "0"),
            entry("thermalState", "critical"), entry("qualityTier", "tier3EmergencyLowMemoryBoxMode"),
            entry("activeTrainCount", "100000"), entry("hitchCountInWindow", "240"),
        ]
        XCTAssertEqual(Engine.validateDiagnosticPayload(payload), .accepted(fieldCount: 10))
        XCTAssertEqual(Engine.validateDiagnosticPayload([]), .accepted(fieldCount: 0))
    }

    func testEmailAndFreeTextAreRefused() {
        XCTAssertEqual(reasons([entry("contactEmail", "player@example.com")]), ["contactEmail:email"])
        XCTAssertEqual(reasons([entry("regionCode", "me@home")]), ["regionCode:email"])
        XCTAssertEqual(reasons([entry("note", "lag near the station")]), ["note:unlistedKey"])
        XCTAssertEqual(reasons([entry("deviceName", "Kevin's phone")]), ["deviceName:unlistedKey"])
        // A combining mark after the at sign does not hide it.
        XCTAssertEqual(reasons([entry("x", "a@\u{301}b")]), ["x:email"])
        guard case let .rejectedPrivacyViolation(keys, _) = Engine.validateDiagnosticPayload([
            entry("note", "one"), entry("contactEmail", "a@b.c"), entry("note", "two"),
        ]) else { return XCTFail("refused") }
        XCTAssertEqual(keys, ["note", "contactEmail"], "each refused key once, in order")
    }

    func testAddressesIdentifiersPathsAndCoordinatesAreRefused() {
        XCTAssertEqual(reasons([entry("regionCode", "10.0.0.1")]), ["regionCode:ipAddress"])
        XCTAssertEqual(reasons([entry("server", "fe80::1")]), ["server:ipAddress"])
        XCTAssertEqual(reasons([entry("idfa", "3f2504e0-4f89-11d3-9a0c-0305e82c3301")]), ["idfa:deviceIdentifier"])
        XCTAssertEqual(reasons([entry("token", "0123456789ABCDEF0123456789abcdef")]), ["token:deviceIdentifier"])
        XCTAssertEqual(reasons([entry("save", "/private/var/mobile/x")]), ["save:absolutePath"])
        XCTAssertEqual(reasons([entry("save", "~/Documents")]), ["save:absolutePath"])
        XCTAssertEqual(reasons([entry("save", "FILE:///x")]), ["save:absolutePath"])
        XCTAssertEqual(reasons([entry("save", "C:\\Saves")]), ["save:absolutePath"])
        XCTAssertEqual(reasons([entry("spot", "lat=-33.865 lon=151.209")]), ["spot:preciseCoordinate"])
        // A whitelisted key does not let a sensitive value through.
        XCTAssertEqual(reasons([entry("activeTrainCount", "192.168.0.1")]), ["activeTrainCount:ipAddress"])
        // Not sensitive: two decimals, a non-address dotted number, a plain word.
        XCTAssertNil(Engine.sensitivePattern(in: "25.03"))
        XCTAssertNil(Engine.sensitivePattern(in: "256.1.1.1"))
        XCTAssertNil(Engine.sensitivePattern(in: "gb12Plus"))
        XCTAssertNil(Engine.sensitivePattern(in: "/"))
    }

    func testValuesMustBeListedWordsOrPlainIntegersInRange() {
        XCTAssertEqual(reasons([entry("currentFps", "241")]), ["currentFps:invalidValue"])
        XCTAssertEqual(reasons([entry("currentFps", "060")]), ["currentFps:invalidValue"])
        XCTAssertEqual(reasons([entry("currentFps", "+60")]), ["currentFps:invalidValue"])
        XCTAssertEqual(reasons([entry("currentFps", "\u{FF16}\u{FF10}")]), ["currentFps:invalidValue"], "full-width digits")
        XCTAssertEqual(reasons([entry("osMajorVersion", "14")]), ["osMajorVersion:invalidValue"])
        XCTAssertEqual(reasons([entry("deviceClass", "GB6")]), ["deviceClass:invalidValue"])
        XCTAssertEqual(reasons([entry("thermalState", "hot")]), ["thermalState:invalidValue"])
        XCTAssertEqual(reasons([entry("deviceClass", "gb6"), entry("deviceClass", "gb6")]), ["deviceClass:duplicateKey"])
        XCTAssertEqual(Engine.plainInteger("0"), 0)
        XCTAssertNil(Engine.plainInteger(""))
        XCTAssertNil(Engine.plainInteger("1234567890123"))
    }

    // MARK: Frame grading

    func testP95EdgesAt60And120Hz() {
        let b60 = Registry.budget60HzUs
        let b120 = Registry.budget120HzUs
        // 1_050‰ of 16_667 is 17_500.35 us; 1_350‰ is 22_500.45 us.
        XCTAssertEqual(Engine.classify(p95Us: 17_500, maxUs: 20_000, budgetUs: b60), .smooth)
        XCTAssertEqual(Engine.classify(p95Us: 17_501, maxUs: 20_000, budgetUs: b60), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: 22_500, maxUs: 30_000, budgetUs: b60), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: 22_501, maxUs: 30_000, budgetUs: b60), .hitchDetected)
        // 1_050‰ of 8_333 is 8_749.65 us; 1_350‰ is 11_249.55 us.
        XCTAssertEqual(Engine.classify(p95Us: 8_749, maxUs: 10_000, budgetUs: b120), .smooth)
        XCTAssertEqual(Engine.classify(p95Us: 8_750, maxUs: 10_000, budgetUs: b120), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: 11_249, maxUs: 12_000, budgetUs: b120), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: 11_250, maxUs: 12_000, budgetUs: b120), .hitchDetected)
    }

    func testSingleFrameEdges() {
        let b = Registry.budget60HzUs
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 49_999, budgetUs: b), .smooth)
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 50_000, budgetUs: b), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 99_999, budgetUs: b), .minorJank)
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 100_000, budgetUs: b), .hitchDetected)
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 249_999, budgetUs: b), .hitchDetected)
        XCTAssertEqual(Engine.classify(p95Us: b, maxUs: 250_000, budgetUs: b), .hangAlert)

        let window = Array(repeating: 8_333, count: 19)
        XCTAssertEqual(try Engine.grade(window + [99_999], refresh: .hz120).get().smoothness, .minorJank)
        XCTAssertEqual(try Engine.grade(window + [100_000], refresh: .hz120).get().hitches, 1)
        XCTAssertEqual(try Engine.grade(window + [249_999], refresh: .hz120).get().hangs, 0)
        XCTAssertEqual(try Engine.grade(window + [250_000], refresh: .hz120).get().smoothness, .hangAlert)
    }

    func testPercentilesAreNearestRankAndBadSamplesAreRefused() throws {
        let grade = try Engine.grade(Array(1...100).map { $0 * 1_000 }, refresh: .hz60).get()
        XCTAssertEqual(grade.p50Us, 50_000)
        XCTAssertEqual(grade.p95Us, 95_000)
        XCTAssertEqual(grade.maxUs, 100_000)
        XCTAssertEqual(try Engine.grade([7_000], refresh: .hz120).get().p95Us, 7_000)
        XCTAssertEqual(Engine.grade([], refresh: .hz60), .failure(.noSamples))
        XCTAssertEqual(Engine.grade([16_667, 0], refresh: .hz60), .failure(.sampleOutOfRange(index: 1, us: 0)))
        XCTAssertEqual(Engine.grade([10_000_001], refresh: .hz60), .failure(.sampleOutOfRange(index: 0, us: 10_000_001)))
    }

    func testWindowKeepsTheNewestFrames() {
        var window = ThermalFrameWindow()
        for us in 1...300 { window.append(us) }
        XCTAssertEqual(window.samplesUs.count, Registry.windowCapacity)
        XCTAssertEqual(window.samplesUs.first, 61)
        XCTAssertEqual(window.samplesUs.last, 300)
    }

    // MARK: Memory red lines

    func testMemoryRedLinesOfTheFourDeviceClasses() {
        let lines: [(ThermalFrameDeviceClass, Int)] = [(.gb4, 1_400), (.gb6, 2_200), (.gb8, 3_200), (.gb12Plus, 4_800)]
        for (device, red) in lines {
            XCTAssertEqual(Registry.redLineMiB(for: device), red)
            XCTAssertEqual(Engine.memoryTier(memoryMiB: red, device: device), .tier3EmergencyLowMemoryBoxMode, "\(device)")
            XCTAssertEqual(Engine.memoryTier(memoryMiB: red - 1, device: device), .tier2ReduceLodAndShadows, "\(device)")
            XCTAssertEqual(Engine.memoryTier(memoryMiB: red * 9 / 10, device: device), .tier2ReduceLodAndShadows, "\(device)")
            XCTAssertEqual(Engine.memoryTier(memoryMiB: red * 8 / 10, device: device), .tier1Cap60HzTrimParticles, "\(device)")
            XCTAssertEqual(Engine.memoryTier(memoryMiB: red * 8 / 10 - 1, device: device), .tier0Full, "\(device)")
        }
    }

    // MARK: Ladder

    func testProtectionStepsDownOnTheSameReading() throws {
        let (_, serious) = try run(.gb6, [tick(0, .nominal, 900), tick(10, .serious, 900)])
        XCTAssertEqual(serious.map(\.tier), [.tier0Full, .tier2ReduceLodAndShadows])
        XCTAssertEqual(serious.last?.action, .escalated)
        XCTAssertEqual(Registry.escalationDelaySec, 0)

        let (_, critical) = try run(.gb6, [tick(0, .critical, 900)])
        XCTAssertEqual(critical.map(\.tier), [.tier3EmergencyLowMemoryBoxMode])

        let (_, hitches) = try run(.gb8, [tick(0, .nominal, 1_000, 1), tick(1, .nominal, 1_000, 3)])
        XCTAssertEqual(hitches.map(\.tier), [.tier1Cap60HzTrimParticles, .tier2ReduceLodAndShadows])

        let (_, memory) = try run(.gb4, [tick(0, .nominal, 1_000), tick(1, .nominal, 1_400)])
        XCTAssertEqual(memory.map(\.tier), [.tier0Full, .tier3EmergencyLowMemoryBoxMode])
    }

    func testRecoveryWaits45SecondsPerTier() throws {
        let start = [tick(0, .serious, 900), tick(1, .fair, 900)]
        let (_, at44) = try run(.gb6, start + [tick(45, .fair, 900)])
        XCTAssertEqual(at44.last?.tier, .tier2ReduceLodAndShadows)
        XCTAssertEqual(at44.last?.action, .cooling)
        XCTAssertEqual(at44.last?.remainingSec, 1)

        let (state, at45) = try run(.gb6, start + [tick(46, .fair, 900)])
        XCTAssertEqual(at45.last?.tier, .tier1Cap60HzTrimParticles)
        XCTAssertEqual(at45.last?.action, .recovered)
        XCTAssertEqual(state.calmSinceSec, 46, "the next tier waits from here")

        let (_, full) = try run(.gb6, start + [tick(46, .fair, 900), tick(90, .nominal, 900), tick(91, .nominal, 900)])
        XCTAssertEqual(full.map(\.tier.level), [2, 2, 1, 1, 0])
        XCTAssertEqual(full.map(\.action), [.escalated, .cooling, .recovered, .cooling, .recovered])

        // A long gap still climbs only one tier per reading.
        let (_, gap) = try run(.gb6, [tick(0, .critical, 900), tick(1, .nominal, 900), tick(1_000, .nominal, 900)])
        XCTAssertEqual(gap.last?.tier, .tier2ReduceLodAndShadows)
    }

    func testAnythingNotCalmRestartsTheCooldown() throws {
        let (_, reheated) = try run(.gb6, [
            tick(0, .serious, 900), tick(1, .fair, 900), tick(40, .serious, 900), tick(41, .fair, 900), tick(85, .fair, 900), tick(86, .fair, 900),
        ])
        XCTAssertEqual(reheated.map(\.action), [.escalated, .cooling, .held, .cooling, .cooling, .recovered])
        XCTAssertEqual(reheated[4].remainingSec, 1)

        // Memory at exactly 800‰ of the red line (1_760 MiB on gb6) is not calm.
        let (_, memory) = try run(.gb6, [tick(0, .serious, 1_760), tick(1, .fair, 1_760), tick(100, .fair, 1_760)])
        XCTAssertEqual(memory.map(\.action), [.escalated, .held, .held])
        XCTAssertEqual(memory.last?.tier, .tier2ReduceLodAndShadows)
        let (_, under) = try run(.gb6, [tick(0, .serious, 1_759), tick(1, .fair, 1_759), tick(46, .fair, 1_759)])
        XCTAssertEqual(under.last?.action, .recovered)

        // One hitch in the window is not calm either.
        let (_, hitch) = try run(.gb6, [tick(0, .serious, 900), tick(1, .fair, 900, 1), tick(46, .fair, 900, 1)])
        XCTAssertEqual(hitch.map(\.action), [.escalated, .held, .held])
    }

    func testBadReadingsLeaveTheStateAlone() throws {
        var state = ThermalFrameGuardState(device: .gb6)
        _ = try Engine.step(&state, tick(10, .serious, 900)).get()
        let before = state
        XCTAssertEqual(Engine.step(&state, tick(9, .nominal, 900)), .failure(.timeWentBackwards(previous: 10, sec: 9)))
        XCTAssertEqual(Engine.step(&state, tick(-1, .nominal, 900)), .failure(.negativeTime(sec: -1)))
        XCTAssertEqual(Engine.step(&state, tick(11, .nominal, -1)), .failure(.negativeMemory(miB: -1)))
        XCTAssertEqual(Engine.step(&state, tick(11, .nominal, 900, 241)), .failure(.hitchesOutOfRange(count: 241)))
        XCTAssertEqual(state, before)
    }

    // MARK: Standard cases

    func testSixteenStandardLines() {
        for standardCase in Registry.standardCases {
            XCTAssertEqual(Engine.line(for: standardCase), standardCase.expectedLine, standardCase.id)
        }
        XCTAssertEqual(Engine.standardLines(), Registry.standardCases.map(\.expectedLine))
    }

    /// The decision lists the same sixteen lines, in order; the Python
    /// audit recomputes them on its own and compares with the same
    /// decision, so the two languages agree line for line.
    func testStandardLinesMatchTheDecisionThePythonAuditReads() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1520.md"), encoding: .utf8)
        let caseLine = try NSRegularExpression(pattern: "^C\\d\\d (frame|guard|privacy) ")
        let listed = decision.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            caseLine.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
        }
        XCTAssertEqual(listed, Engine.standardLines())
        XCTAssertTrue(decision.hasPrefix("### 1520. App Store 1.0 零個人資料診斷指標、掉幀監控與熱節流降載契約（APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC）\n"))
        for id in Registry.pendingIDs {
            XCTAssertTrue(decision.contains("`\(id)`"), id)
        }
        let audit = try String(contentsOf: Self.root.appendingPathComponent("tools/ui-checks/thermal_frame_guard_audit.py"), encoding: .utf8)
        for threshold in Registry.thresholds {
            XCTAssertTrue(audit.contains("\"\(threshold.id)\": ("), "the audit pins \(threshold.id)")
        }
    }

    func testCodableRoundTripAndDeterminism() throws {
        let data = try JSONEncoder().encode(Registry.standardCases)
        XCTAssertEqual(try JSONDecoder().decode([ThermalFrameStandardCase].self, from: data), Registry.standardCases)
        let tiers = try JSONEncoder().encode(Registry.tiers)
        XCTAssertEqual(try JSONDecoder().decode([ThermalFrameTierSpec].self, from: tiers), Registry.tiers)
        XCTAssertEqual(Engine.standardLines(), Engine.standardLines())
    }

    // MARK: Decision 2557: public PII guard & report sanitizer

    func testSanitizeDiagnosticPayloadPreservesCleanTechnicalDiagnostics() {
        let clean = """
        Version: 1.0.0 (200)
        System: iOS 26.0, iPhone17,1
        版本：1.0.0 (200)
        系統：iOS 26.0，iPhone17,1
        2026-12-22 14:30:05 UTC Froze 0.42 s (1.0.0, iOS 26.0)
          0 RailwayGame 0x104a2b000 +0x1234 3F2504E0-4F89-11D3-9A0C-0305E82C3301
        Map packs: fukuoka: downloaded (copied out: 12 files, 0 new); 59.8 fps, p95 16.7 ms
        """
        XCTAssertEqual(Engine.sanitizeDiagnosticPayload(clean), clean)
        XCTAssertEqual(Engine.sanitizeDiagnosticPayload(""), "")
    }

    func testSanitizeDiagnosticPayloadRedactsPathsEmailsIPsTokensAndCoordinates() {
        let raw = [
            "path=/private/var/mobile/Containers/Data/Application/A1/save.json",
            "home=~/Documents/debug.log",
            "uri=file:///var/mobile/MapPacks/pack.json",
            "win=C:\\Saves\\game.dat",
            "錯誤：player@example.com。",
            "server=192.168.1.20:8080 ipv6=fe80::1",
            "installId=3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            "hex=0123456789ABCDEF0123456789abcdef",
            "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123456",
            "token=mySecretTokenValue",
            "api=ghp_1234567890abcdef1234567890abcdef",
            "spot=25.0330,121.5654",
            "url=https://example.com/dl?access_token=topsecret999",
        ].joined(separator: "\n")

        let cleaned = Engine.sanitizeDiagnosticPayload(raw)
        for leaked in [
            "/private/var/mobile",
            "~/Documents",
            "file:///var/mobile",
            "C:\\Saves",
            "player@example.com",
            "192.168.1.20",
            "fe80::1",
            "3F2504E0-4F89-11D3-9A0C-0305E82C3301",
            "0123456789ABCDEF0123456789abcdef",
            "eyJhbGciOiJIUzI1NiJ9",
            "mySecretTokenValue",
            "ghp_1234567890abcdef1234567890abcdef",
            "25.0330",
            "121.5654",
            "topsecret999",
        ] {
            XCTAssertFalse(cleaned.contains(leaked), "sanitized payload leaked: \(leaked)\n\(cleaned)")
        }
        XCTAssertTrue(cleaned.contains(Engine.redactionPlaceholder))
        XCTAssertTrue(cleaned.contains("錯誤：[REDACTED]。"))
        XCTAssertTrue(cleaned.contains("Authorization: Bearer [REDACTED]"))
        // Idempotent on second pass.
        XCTAssertEqual(Engine.sanitizeDiagnosticPayload(cleaned), cleaned)
    }

    /// Decision 2580: a path with spaces in it goes whole, and what the
    /// report says after it stays.
    func testSanitizeDiagnosticPayloadRedactsPathsWithSpacesWhole() {
        let cases: [(raw: String, cleaned: String)] = [
            ("log=/Users/John Doe/Library/Caches/debug.log", "log=[REDACTED]"),
            ("/var/mobile/Containers/My Folder/night train 2.json failed 3 times", "[REDACTED] failed 3 times"),
            ("path:/Users/John Doe/Library/x.json: no permission", "path:[REDACTED] no permission"),
            ("uri=file:///Users/Mary Ann Smith/Map Packs/pack.json, next=12 ms", "uri=[REDACTED], next=12 ms"),
            ("win=C:\\Users\\John Doe\\Saved Games\\game.dat; fps 59.8", "win=[REDACTED]; fps 59.8"),
            ("home ~/My Saves/first city.json /var/mobile/Other Folder/b.json done", "home [REDACTED] [REDACTED] done"),
            ("\"/Users/John Doe\" is the home", "\"[REDACTED]\" is the home"),
            ("'/Users/Ann's Mac/Old Saves' (copied 2 files)", "'[REDACTED]' (copied 2 files)"),
            ("/Users/John  Doe/Library/a.json\nVersion: 1.0.0 (200)", "[REDACTED]\nVersion: 1.0.0 (200)"),
            ("token=/Users/John Doe/key.txt fps=60", "token=[REDACTED] fps=60"),
            ("/var/mobile/pack.json: copy failed after 2 tries, 16.7 ms", "[REDACTED] copy failed after 2 tries, 16.7 ms"),
            ("錯誤：/var/mobile/我的 資料夾/存檔 一.json。請再試", "錯誤：[REDACTED]。請再試"),
            ("MapPacks/fukuoka/pack.json 12 / 30 files", "MapPacks/fukuoka/pack.json 12 / 30 files"),
        ]
        for (raw, cleaned) in cases {
            XCTAssertEqual(Engine.sanitizeDiagnosticPayload(raw), cleaned, raw)
            XCTAssertEqual(Engine.sanitizeDiagnosticPayload(cleaned), cleaned, "a second pass changes nothing")
        }
    }

    func testProblemReportExportPipelineWiresSanitizer() throws {
        let recorder = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/App/FrameTimeRecorder.swift"), encoding: .utf8)
        let settings = try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/SettingsView.swift"), encoding: .utf8)
        XCTAssertTrue(recorder.contains("AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload("))
        XCTAssertTrue(settings.contains("AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload("))
    }
}
