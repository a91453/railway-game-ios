import Foundation
import GamePresentation
import XCTest

/// Decision 1565: the App Store 1.0 deep-link sanitizer, sandbox / App Review
/// isolation and share-card redaction contract
/// (`AppStoreDeepLinkSandboxGuardRegistry`, `AppStoreDeepLinkSandboxGuardEngine`).
final class AppStoreDeepLinkSandboxGuardTests: XCTestCase {
    typealias Engine = AppStoreDeepLinkSandboxGuardEngine
    typealias Registry = AppStoreDeepLinkSandboxGuardRegistry

    /// The same number `tools/ui-checks/appstore_deeplink_sandbox_guard_audit.py --check`
    /// recomputes from its Python copy of the rules.
    static let pythonAuditDigest: UInt64 = 0xa4bf_5988_79ad_ae00

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1565.md"
    private static let auditPath = "tools/ui-checks/appstore_deeplink_sandbox_guard_audit.py"

    private let today = Registry.referenceTodayDayIndex

    private func reason(_ raw: String) -> DeepLinkSandboxRejection? {
        if case .rejected(let why) = Engine.sanitize(raw, todayDayIndex: today) { return why }
        return nil
    }

    private func route(_ raw: String, file: StaticString = #filePath, line: UInt = #line) throws -> DeepLinkSandboxRoute {
        guard case .accepted(let accepted) = Engine.sanitize(raw, todayDayIndex: today) else {
            XCTFail("rejected: " + raw, file: file, line: line)
            throw DeepLinkSandboxScriptError.badInput(raw)
        }
        return accepted
    }

    // MARK: - Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.decisionNumber, 1565)
        XCTAssertEqual(Registry.actions, [.openRegion, .openLine, .openDailyChallenge, .openStorePack])
        XCTAssertEqual(Registry.environments, [.productionAppStore, .testFlightBeta, .storeKitSandbox, .appReviewDemo])
        XCTAssertEqual(Registry.maxURLChars, 1024)
        XCTAssertEqual(Registry.maxQueryValueChars, 128)
        XCTAssertEqual(Registry.seedMaximum, 4_294_967_295)
        XCTAssertEqual(Registry.microDegreesPerDegree, 1_000_000)

        XCTAssertEqual(Registry.standardScenarios.count, 12)
        XCTAssertEqual(Registry.standardScenarios.map(\.id), (1...12).map { number in "S" + (number < 10 ? "0" : "") + String(number) })
        XCTAssertEqual(Registry.standardAuditCases.count, 16)
        let ids = Registry.standardAuditCases.map(\.id)
        XCTAssertEqual(Set(ids).count, 16)
        let covered = Set(Registry.standardScenarios.flatMap(\.caseIDs))
        XCTAssertEqual(covered, Set(ids), "every case belongs to a scenario and every scenario names real cases")
        XCTAssertEqual(Engine.selfCheck(), [])
    }

    func testConstantsSeparateExactMathFromGameDefaults() {
        let exact = Set(Registry.constants.filter { item in item.source == .exactMath }.map(\.name))
        XCTAssertEqual(exact, ["microDegreesPerDegree", "latitudeLimitMicroDegrees", "longitudeLimitMicroDegrees", "uuidLength", "seedMaximum"])
        let defaults = Registry.constants.filter { item in item.source == .gameDefault }
        XCTAssertEqual(defaults.count, 11)
        let pending = Dictionary(uniqueKeysWithValues: Registry.pendingAssumptions.map { item in (item.key, item) })
        for constant in defaults where pending[constant.name] != nil {
            XCTAssertEqual(pending[constant.name]?.gameDefault, String(constant.value), constant.name)
        }
        for key in ["customScheme", "universalLinkHost", "maxURLChars", "maxQueryValueChars", "forbiddenShareMarkers"] {
            XCTAssertNotNil(pending[key], key)
        }
        XCTAssertEqual(pending["universalLinkHost"]?.gameDefault, Registry.universalLinkHost)
        XCTAssertTrue(Registry.pendingAssumptions.allSatisfy { item in !item.gameDefault.isEmpty })
    }

    // MARK: - The sixteen reference lines

    func testStandardCasesMatchTheirExpectedLines() throws {
        for item in Registry.standardAuditCases {
            XCTAssertEqual(try Engine.runCase(item), item.expected, item.id)
        }
        let lines = try Engine.referenceLines()
        XCTAssertEqual(Engine.fnv1a64(lines.joined(separator: "\n")), Registry.standardCasesDigestFNV1a64)
        XCTAssertEqual(Registry.standardCasesDigestFNV1a64, Self.pythonAuditDigest)
        XCTAssertEqual(Engine.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
    }

    func testEachScenarioHoldsWhatItsTitleSays() throws {
        let lines = Dictionary(uniqueKeysWithValues: try Registry.standardAuditCases.map { item in (item.id, try Engine.runCase(item)) })
        func line(_ id: String) -> String { lines[id] ?? "" }
        XCTAssertTrue(line("dl-01-cold-start-region").contains("verdict=accepted"))
        XCTAssertTrue(line("dl-02-universal-line-zoom-clamp").contains("zoom:16 clamped=zoom"))
        XCTAssertTrue(line("dl-03-daily-future-day-clamp").contains("day:730,seed:20261215 clamped=day"))
        XCTAssertTrue(line("dl-04-store-pack-page-only").contains("landing=storePageAwaitingTap purchase=false"))
        XCTAssertTrue(line("dl-10-silent-buy-rejected").contains("reason=forbiddenSideEffect"))
        for id in ["dl-05-dotdot-traversal", "dl-06-nul-byte", "dl-07-double-slash"] {
            XCTAssertTrue(line(id).contains("reason=pathTraversal"), id)
        }
        XCTAssertTrue(line("dl-08-foreign-host").contains("reason=unknownHost"))
        XCTAssertTrue(line("dl-09-value-129-chars").contains("reason=valueTooLong"))
        XCTAssertTrue(line("dl-11-seed-out-of-range").contains("reason=outOfRange"))
        XCTAssertTrue(line("sb-01-production-normal").contains("revenueSent=1"))
        XCTAssertTrue(line("sb-02-storekit-sandbox-isolated").contains("mainWrites=0 previewWrites=3"))
        XCTAssertTrue(line("sb-03-review-demo-latched").contains("demoUnlock=true exportable=false"))
        XCTAssertTrue(line("sb-03-review-demo-latched").contains("relatchRejected=1"))
        for item in Registry.standardAuditCases where item.kind == .deepLink {
            XCTAssertTrue(line(item.id).contains("purchase=false saveWrite=false"), item.id)
        }
    }

    // MARK: - Deep links

    func testApprovedLinksAreNormalizedAndNeverBuyOrWrite() throws {
        let region = try route("alongtheline://openRegion?region=hongKong")
        XCTAssertEqual(region.action, .openRegion)
        XCTAssertEqual(region.landing, .mapCameraOnly)
        XCTAssertEqual(region.value(of: .region), "hongKong")
        XCTAssertNil(region.value(of: .zoom))

        let universal = try route("HTTPS://AlongTheLine.Example/link/openLine?zoom=1&line=west-coast-2&region=taiwan")
        XCTAssertEqual(universal.parameters.map(\.parameter), [.line, .region, .zoom])
        XCTAssertEqual(universal.value(of: .zoom), String(Registry.minZoomLevel))
        XCTAssertEqual(universal.clampedParameters, [.zoom])

        let daily = try route("alongtheline://openDailyChallenge/")
        XCTAssertEqual(daily.value(of: .day), String(today))
        XCTAssertEqual(daily.landing, .challengeSandboxSlot)
        let old = try route("alongtheline://openDailyChallenge?day=0&seed=0")
        XCTAssertEqual(old.value(of: .day), String(today - Registry.dailyChallengeArchiveDays + 1))
        XCTAssertEqual(old.value(of: .seed), "0")
        XCTAssertEqual(try route("alongtheline://openDailyChallenge?seed=4294967295").value(of: .seed), "4294967295")

        let store = try route("alongtheline://openStorePack?pack=allRegionsBundle")
        XCTAssertEqual(store.landing, .storePageAwaitingTap)
        for accepted in [region, universal, daily, old, store] {
            XCTAssertFalse(accepted.purchaseTriggered)
            XCTAssertFalse(accepted.saveSlotWritten)
        }
    }

    func testMaliciousLinksAreRejected() {
        let cases: [(String, DeepLinkSandboxRejection)] = [
            ("", .emptyInput),
            ("alongtheline:openRegion?region=taiwan", .unknownScheme),
            ("http://alongtheline.example/link/openRegion?region=taiwan", .unknownScheme),
            ("javascript://openRegion?region=taiwan", .unknownScheme),
            ("alongtheline://openRegion?region=../taiwan", .pathTraversal),
            ("alongtheline://openRegion?region=%2E%2Etaiwan", .pathTraversal),
            ("alongtheline://openRegion?region=tai%00wan", .pathTraversal),
            ("alongtheline://openRegion?region=tai\u{0}wan", .pathTraversal),
            ("alongtheline://openRegion?region=tai\\wan", .pathTraversal),
            ("alongtheline://openRegion?region=tai%5Cwan", .pathTraversal),
            ("alongtheline://openRegion//?region=taiwan", .pathTraversal),
            ("alongtheline://openRegion?region=tai%2Fwan", .pathTraversal),
            ("alongtheline://openRegion?region=tai wan", .disallowedCharacter),
            ("alongtheline://openRegion?region=taiwan#frag", .disallowedCharacter),
            ("alongtheline://openRegion?region=taïwan", .disallowedCharacter),
            ("alongtheline://openRegion?region=taiwan%20", .disallowedCharacter),
            ("https://user@alongtheline.example/link/openRegion?region=taiwan", .disallowedCharacter),
            ("https://alongtheline.example:443/link/openRegion?region=taiwan", .disallowedCharacter),
            ("https://evil.test/link/openRegion?region=taiwan", .unknownHost),
            ("https://alongtheline.example/openRegion?region=taiwan", .unknownPath),
            ("https://alongtheline.example/link/openRegion/extra?region=taiwan", .unknownPath),
            ("https://alongtheline.example/link/", .unknownPath),
            ("alongtheline://openRegion/extra?region=taiwan", .unknownPath),
            ("alongtheline://wipeSaves", .unknownAction),
            ("alongtheline://openregion?region=taiwan", .unknownAction),
            ("alongtheline://openRegion?region=taiwan?zoom=3", .malformedQuery),
            ("alongtheline://openRegion?region", .malformedQuery),
            ("alongtheline://openRegion?region=", .malformedQuery),
            ("alongtheline://openRegion?region=taiwan&", .malformedQuery),
            ("alongtheline://openRegion?region=a=b", .malformedQuery),
            ("alongtheline://openStorePack?pack=allRegionsBundle&purchase=1", .forbiddenSideEffect),
            ("alongtheline://openDailyChallenge?saveSlot=1", .forbiddenSideEffect),
            ("alongtheline://openDailyChallenge?OVERWRITE=1", .forbiddenSideEffect),
            ("alongtheline://openStorePack?pack=allRegionsBundle&restore=1", .forbiddenSideEffect),
            ("alongtheline://openRegion?region=taiwan&seed=5", .unknownParameter),
            ("alongtheline://openRegion?Region=taiwan", .unknownParameter),
            ("alongtheline://openRegion?region=taiwan&region=hongKong", .duplicateParameter),
            ("alongtheline://openLine?region=taiwan", .missingParameter),
            ("alongtheline://openStorePack", .missingParameter),
            ("alongtheline://openRegion?region=osaka", .invalidValue),
            ("alongtheline://openLine?region=taiwan&line=West", .invalidValue),
            ("alongtheline://openLine?region=taiwan&line=1west", .invalidValue),
            ("alongtheline://openStorePack?pack=starterFreeRegion.taiwan", .invalidValue),
            ("alongtheline://openRegion?region=taiwan&zoom=08", .invalidValue),
            ("alongtheline://openRegion?region=taiwan&zoom=-1", .invalidValue),
            ("alongtheline://openDailyChallenge?seed=12345678901", .invalidValue),
            ("alongtheline://openDailyChallenge?seed=4294967296", .outOfRange),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(reason(raw), expected, raw)
        }
    }

    func testLengthLimitsAreExact() {
        let base = "alongtheline://openLine?region=taiwan&line="
        let atValueLimit = base + "a" + String(repeating: "b", count: Int(Registry.maxQueryValueChars) - 1)
        XCTAssertEqual(reason(atValueLimit), .invalidValue, "128 chars pass the length check; a 48-char slug limit then applies")
        XCTAssertEqual(reason(atValueLimit + "b"), .valueTooLong)
        let fill = Int(Registry.maxURLChars) - base.unicodeScalars.count
        XCTAssertEqual(reason(base + String(repeating: "a", count: fill)), .valueTooLong)
        XCTAssertEqual(reason(base + String(repeating: "a", count: fill + 1)), .urlTooLong)
        let nine = (0..<9).map { _ in "zoom=3" }.joined(separator: "&")
        XCTAssertEqual(reason("alongtheline://openRegion?" + nine), .tooManyParameters)
        let slug = String(repeating: "a", count: Int(Registry.maxLineIDChars))
        XCTAssertNotNil(try? route("alongtheline://openLine?region=taiwan&line=" + slug))
        XCTAssertEqual(reason("alongtheline://openLine?region=taiwan&line=" + slug + "a"), .invalidValue)
    }

    /// Swift compares `String`s by canonical equivalence (the Kelvin sign
    /// equals "K"); the sanitizer compares scalars, as Python does.
    func testComparisonIsByScalarNotCanonicalEquivalence() {
        XCTAssertEqual(reason("alongtheline://openRegion?region=taiwan&zoom=\u{212A}"), .disallowedCharacter)
        XCTAssertEqual(reason("https://alongtheline.example/link/openRegion?region=taiwan\u{301}"), .disallowedCharacter)
        XCTAssertEqual(reason("alongtheline://openRegion?region=taiwan.\u{301}."), .disallowedCharacter)
        XCTAssertEqual(reason("alongtheline://openRegion?region=taiwan.."), .pathTraversal)
    }

    // MARK: - Environments

    func testEnvironmentResolution() {
        func resolve(_ channel: DeepLinkSandboxBuildChannel, _ store: DeepLinkSandboxStoreEnvironment, _ demo: Bool) -> DeepLinkSandboxEnvironment {
            Engine.resolveEnvironment(DeepLinkSandboxLaunchSignals(buildChannel: channel, storeEnvironment: store, reviewDemoRequested: demo))
        }
        for channel in DeepLinkSandboxBuildChannel.allCases {
            XCTAssertEqual(resolve(channel, .production, true), .productionAppStore, "a demo request never changes production")
            XCTAssertEqual(resolve(channel, .production, false), .productionAppStore)
        }
        XCTAssertEqual(resolve(.appStoreRelease, .sandbox, true), .appReviewDemo)
        XCTAssertEqual(resolve(.appStoreRelease, .sandbox, false), .storeKitSandbox)
        XCTAssertEqual(resolve(.testFlightBeta, .sandbox, false), .testFlightBeta)
        XCTAssertEqual(resolve(.testFlightBeta, .sandbox, true), .testFlightBeta)
        XCTAssertEqual(resolve(.debug, .xcode, true), .storeKitSandbox)
        XCTAssertEqual(resolve(.debug, .sandbox, false), .storeKitSandbox)
    }

    func testSandboxAndReviewNeverTouchTheMainSaveOrRealNumbers() throws {
        for environment in [DeepLinkSandboxEnvironment.storeKitSandbox, .appReviewDemo] {
            let rule = Engine.policy(for: environment)
            XCTAssertFalse(rule.revenueAnalyticsAllowed, environment.rawValue)
            XCTAssertFalse(rule.leaderboardUploadAllowed, environment.rawValue)
            XCTAssertEqual(rule.saveTarget, .previewSlot, environment.rawValue)
            XCTAssertFalse(rule.exportableToMainSave, environment.rawValue)
        }
        XCTAssertTrue(Engine.policy(for: .appReviewDemo).demoShowcaseUnlocked)
        XCTAssertFalse(Engine.policy(for: .storeKitSandbox).demoShowcaseUnlocked)
        XCTAssertEqual(Engine.policy(for: nil), Engine.policy(for: .storeKitSandbox), "until launch the most restrictive policy holds")
        let production = Engine.policy(for: .productionAppStore)
        XCTAssertTrue(production.revenueAnalyticsAllowed && production.leaderboardUploadAllowed && production.exportableToMainSave)
        XCTAssertEqual(production.saveTarget, .mainSave)
        let beta = Engine.policy(for: .testFlightBeta)
        XCTAssertFalse(beta.revenueAnalyticsAllowed)
        XCTAssertEqual(beta.saveTarget, .mainSave)

        let sandbox = try Engine.runSandboxScript("launch debug sandbox 0;save*5;revenue*3;board*2;export*2")
        XCTAssertEqual(sandbox.mainSaveWrites, 0)
        XCTAssertEqual(sandbox.previewWrites, 5)
        XCTAssertEqual(sandbox.revenueSent + sandbox.leaderboardSent + sandbox.exports, 0)
        XCTAssertEqual(sandbox.revenueBlocked, 3)
        XCTAssertEqual(sandbox.leaderboardBlocked, 2)
        XCTAssertEqual(sandbox.exportsRejected, 2)

        let early = try Engine.runSandboxScript("save;revenue;launch appStoreRelease production 0;save")
        XCTAssertEqual(early.previewWrites, 1, "a write before launch goes to the preview slot")
        XCTAssertEqual(early.revenueBlocked, 1)
        XCTAssertEqual(early.mainSaveWrites, 1)

        let latched = try Engine.runSandboxScript("launch appStoreRelease sandbox 1;launch appStoreRelease production 0;launch testFlightBeta sandbox 0;export")
        XCTAssertEqual(latched.environment, .appReviewDemo)
        XCTAssertEqual(latched.relatchRejected, 2)
        XCTAssertEqual(latched.exportsRejected, 1)

        XCTAssertThrowsError(try Engine.runSandboxScript("launch debug moon 0"))
        XCTAssertThrowsError(try Engine.runSandboxScript("save extra"))
        XCTAssertThrowsError(try Engine.runSandboxScript("fly"))
        XCTAssertThrowsError(try Engine.runSandboxScript("save*0"))
    }

    // MARK: - Share cards

    func testShareCardRedactsBeforeAndAfter() throws {
        let before = DeepLinkSandboxShareCardInput(
            text: "Line at 22.6273,120.3014 file:///private/var/a.json /home/p/x 3F2504E0-4F89-11D3-9A0C-0305E82C3301 "
                + "udid=abc deadbeef0123 me@mail.test Simulator v1.2 ok/fine",
            regionName: "",
            latitudeMicroDegrees: 22_627_300,
            longitudeMicroDegrees: 120_301_400)
        let after = Engine.redact(before)
        XCTAssertEqual(after.text, "Line at [loc] [path] [path] [id] [id] [id] [email] [word] v1.2 ok/fine")
        XCTAssertEqual(after.area, "~22N120E")
        XCTAssertEqual(after.coordinate, .coarsened)
        XCTAssertEqual([after.pathCount, after.emailCount, after.idCount, after.locCount, after.wordCount], [2, 1, 3, 1, 1])
        XCTAssertEqual(after.totalRedactions, 8)
        for leak in ["22627300", "120301400", "22.6273", "3F2504E0", "private", "home", "mail.test", "Simulator"] {
            XCTAssertFalse(after.text.contains(leak) || after.area.contains(leak), leak)
        }

        let named = Engine.redact(DeepLinkSandboxShareCardInput(text: "Hello", regionName: "Kaohsiung", latitudeMicroDegrees: 22_627_300, longitudeMicroDegrees: 120_301_400))
        XCTAssertEqual(named.area, "Kaohsiung")
        XCTAssertEqual(named.coordinate, .droppedForRegionName)
        XCTAssertEqual(named.text, "Hello")

        let south = Engine.redact(DeepLinkSandboxShareCardInput(text: "", latitudeMicroDegrees: -999_999, longitudeMicroDegrees: -180_000_000))
        XCTAssertEqual(south.area, "~0S180W")
        let broken = Engine.redact(DeepLinkSandboxShareCardInput(text: "x", latitudeMicroDegrees: Int64.min, longitudeMicroDegrees: 0))
        XCTAssertEqual(broken.area, "none")
        XCTAssertEqual(broken.coordinate, .invalidDropped)
        let halfCoordinate = Engine.redact(DeepLinkSandboxShareCardInput(text: "x", latitudeMicroDegrees: 1))
        XCTAssertEqual(halfCoordinate.coordinate, .invalidDropped)
        XCTAssertEqual(Engine.redact(DeepLinkSandboxShareCardInput(text: "x")).coordinate, .none)

        let long = Engine.redact(DeepLinkSandboxShareCardInput(text: String(repeating: "車", count: 400)))
        XCTAssertEqual(Int64(long.text.unicodeScalars.count), Registry.maxShareTextChars)
        XCTAssertEqual(Engine.redact(DeepLinkSandboxShareCardInput(text: "a  b")).text, "a  b", "spaces are kept as they were")
        XCTAssertEqual(Engine.redact(DeepLinkSandboxShareCardInput(text: "/x 0.12 DEBUG")).text, "/x 0.12 [word]")
        XCTAssertEqual(Engine.redact(DeepLinkSandboxShareCardInput(text: "\u{212A}")).text, "\u{212A}")
    }

    func testShareScriptsParse() throws {
        let card = try Engine.parseShareScript("region=Tainan;lat=-1;lon=2;text=a;b")
        XCTAssertEqual(card, DeepLinkSandboxShareCardInput(text: "a;b", regionName: "Tainan", latitudeMicroDegrees: -1, longitudeMicroDegrees: 2))
        XCTAssertThrowsError(try Engine.parseShareScript("region=Tainan"))
        XCTAssertThrowsError(try Engine.parseShareScript("lat=x;text=a"))
        XCTAssertThrowsError(try Engine.parseShareScript("height=3;text=a"))
    }

    // MARK: - Decision text and Python

    func testReferenceLinesAreInTheDecisionVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1565. App Store 1.0 深層連結淨化、沙盒／審核隔離模式與分享圖卡防漏契約（APPSTORE-DEEPLINK-SANDBOX-GUARD-SPEC）\n"))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text\n").dropFirst().first?.components(separatedBy: "```").first)
        XCTAssertEqual(block.split(separator: "\n").map(String.init), try Engine.referenceLines())
        for boundary in ["舊版功能與既有契約邊界", "1522", "1526", "1535", "1560"] {
            XCTAssertTrue(decision.contains(boundary), boundary)
        }
    }

    /// The Python audit recomputes the sixteen lines on its own.
    func testPythonAuditRecomputesTheSameLines() throws {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        guard let python = candidates.first(where: { path in FileManager.default.isExecutableFile(atPath: path) }) else {
            throw XCTSkip("python3 is not installed")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", Self.root.appendingPathComponent(Self.auditPath).path, "--lines"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let output = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        XCTAssertEqual(output, try Engine.referenceLines())
        #else
        throw XCTSkip("no subprocess on this platform")
        #endif
    }

    // MARK: - Values

    func testDeterministicHashableAndCodable() throws {
        XCTAssertEqual(try Engine.referenceLines(), try Engine.referenceLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode([DeepLinkSandboxScenario].self, from: encoder.encode(Registry.standardScenarios)), Registry.standardScenarios)
        XCTAssertEqual(try decoder.decode([DeepLinkSandboxAuditCase].self, from: encoder.encode(Registry.standardAuditCases)), Registry.standardAuditCases)
        XCTAssertEqual(try decoder.decode([DeepLinkSandboxConstant].self, from: encoder.encode(Registry.constants)), Registry.constants)
        let ledger = try Engine.runSandboxScript(Registry.standardAuditCases[13].input)
        XCTAssertEqual(try decoder.decode(DeepLinkSandboxIsolationLedger.self, from: encoder.encode(ledger)), ledger)
        let accepted = try route("alongtheline://openRegion?region=taiwan&zoom=99")
        XCTAssertEqual(try decoder.decode(DeepLinkSandboxRoute.self, from: encoder.encode(accepted)), accepted)
        let verdicts: Set<DeepLinkSandboxLinkVerdict> = [.accepted(accepted), .rejected(.pathTraversal), .rejected(.pathTraversal)]
        XCTAssertEqual(verdicts.count, 2)
    }
}
