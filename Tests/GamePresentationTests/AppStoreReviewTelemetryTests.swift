import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1526: ``AppStoreReviewTelemetryRegistry`` and
/// ``AppStoreReviewTelemetryEngine``: the registry, the review request's
/// three-a-year and 45-day limits (44 vs 45 days), the 72-hour crash guard
/// (71 vs 72 hours), one request per version, the deadlock, debt and
/// tutorial guards, opt-in and withdrawal emptying the queue, the
/// whitelist and the personal-data firewall (keys, e-mail, IPv4, UUID,
/// coordinates), the daily caps, and the 16 reference cases line for line
/// against the decision's text and the Python audit.
final class AppStoreReviewTelemetryTests: XCTestCase {
    private typealias Registry = AppStoreReviewTelemetryRegistry
    private typealias Engine = AppStoreReviewTelemetryEngine

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1526.md"
    private static let auditPath = "tools/release/review_telemetry_privacy_audit.py"

    private let now = 100_000_000
    private let day = Registry.secondsPerDay
    private let hour = Registry.secondsPerHour

    // MARK: - Helpers

    private func context(
        version: Int = 2, history: [AppStoreReviewPromptRecord] = [], tutorial: AppStoreReviewTutorialState = .completed,
        arrivals: Int = 0, crashAt: Int? = nil, deadlocks: Int = 0, negative: Bool = false, minutes: Int = 60,
        moment: AppStoreReviewPositiveMoment? = AppStoreReviewPositiveMoment(kind: .onTimeBreakthrough, value: 920)
    ) -> AppStoreReviewPromptContext {
        AppStoreReviewPromptContext(
            nowSeconds: now, appMajorVersion: version, history: history, tutorial: tutorial,
            arrivalsSinceTutorialSkip: arrivals, lastCrashOrRescueAtSeconds: crashAt, activeDeadlockCount: deadlocks,
            balanceBelowZero: negative, playedMinutes: minutes, moment: moment
        )
    }

    private func record(daysAgo: Int, seconds: Int = 0, version: Int = 1) -> AppStoreReviewPromptRecord {
        AppStoreReviewPromptRecord(atSeconds: now - daysAgo * day - seconds, appMajorVersion: version)
    }

    private func verdict(_ context: AppStoreReviewPromptContext) throws -> (AppStoreReviewPromptVerdict, AppStoreReviewPromptReason) {
        let decision = try Engine.evaluatePrompt(context)
        return (decision.verdict, decision.reason)
    }

    private func event(_ name: String, _ fields: [(String, String)]) -> AppStoreReviewTelemetryEvent {
        AppStoreReviewTelemetryEvent(name: name, fields: fields.map { AppStoreReviewTelemetryField(key: $0.0, value: $0.1) })
    }

    private var sample: AppStoreReviewTelemetryEvent {
        event("frame_bucket_sample", [("frame_bucket_ms", "16"), ("device_tier", "mid")])
    }

    private func optedIn() -> AppStoreReviewTelemetryQueue {
        var queue = AppStoreReviewTelemetryQueue()
        XCTAssertTrue(queue.apply(.presentNotice))
        XCTAssertTrue(queue.apply(.accept))
        return queue
    }

    // MARK: - The registry

    func testConstantsMatchStaticLetsAndSources() {
        XCTAssertEqual(Set(Registry.constants.map(\.id)).count, Registry.constants.count)
        XCTAssertEqual(Registry.constant("maxPromptsPerRollingYear")?.value, 3)
        XCTAssertEqual(Registry.constant("maxPromptsPerRollingYear")?.source, .exactMath)
        XCTAssertEqual(Registry.constant("rollingYearDays")?.value, 365)
        XCTAssertEqual(Registry.constant("minCooldownDaysBetweenPrompts")?.value, 45)
        XCTAssertEqual(Registry.constant("maxPromptsPerAppVersion")?.value, 1)
        XCTAssertEqual(Registry.constant("recentCrashWithinHours")?.value, 72)
        for id in ["recentCrashWithinHours", "minPlayMinutesBeforePrompt", "onTimeBreakthroughPermille", "stableNoDeadlockSeconds", "telemetryBatchSize", "maxEventsPerDay", "maxBytesPerDay"] {
            XCTAssertEqual(Registry.constant(id)?.source, .gameDefault, id)
        }
        XCTAssertEqual(Registry.uuidGroupLengths.reduce(0, +) + Registry.uuidGroupLengths.count - 1, Registry.uuidLength)
    }

    func testRegistryIsConsistent() {
        XCTAssertEqual(Engine.selfCheckProblems(), [])
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.promptCases.count + Registry.telemetryCases.count, 16)
        XCTAssertEqual(Registry.fieldRules.map(\.key), ["region_id", "milestone_tier", "frame_bucket_ms", "device_tier", "app_version", "language_code"])
        for key in ["user_id", "apple_id", "email", "ip_address", "idfa", "idfv", "device_name", "latitude", "longitude", "save_raw_payload", "serial"] {
            XCTAssertTrue(Registry.forbiddenKeys.contains(key), key)
        }
        for scenario in Registry.scenarios {
            XCTAssertTrue(["5.1.1", "5.1.2", "5.6.1"].contains(scenario.guideline), scenario.id)
        }
    }

    // MARK: - Review request limits

    func testRollingYearAllowsThreeAndBlocksTheFourth() throws {
        let two = [record(daysAgo: 300, version: 1), record(daysAgo: 200, version: 2)]
        XCTAssertEqual(try verdict(context(version: 4, history: two)).0, .prompt)
        let three = two + [record(daysAgo: 100, version: 3)]
        XCTAssertEqual(try verdict(context(version: 4, history: three)).1, .rollingYearQuota)
        // The oldest exactly 365 days ago has left the window.
        let aged = [record(daysAgo: 365, version: 1), record(daysAgo: 200, version: 2), record(daysAgo: 100, version: 3)]
        let decision = try Engine.evaluatePrompt(context(version: 4, history: aged))
        XCTAssertEqual(decision.verdict, .prompt)
        XCTAssertEqual(decision.yearPrompts, 2)
        // One second inside the window still counts.
        let inside = [AppStoreReviewPromptRecord(atSeconds: now - 365 * day + 1, appMajorVersion: 1)] + aged.dropFirst()
        XCTAssertEqual(try verdict(context(version: 4, history: inside)).1, .rollingYearQuota)
    }

    func testCooldownBlocks44DaysAndAllows45() throws {
        XCTAssertEqual(try verdict(context(history: [record(daysAgo: 44)])).1, .cooldown)
        XCTAssertEqual(try verdict(context(history: [record(daysAgo: 44, seconds: day - 1)])).1, .cooldown)
        let decision = try Engine.evaluatePrompt(context(history: [record(daysAgo: 45)]))
        XCTAssertEqual(decision.verdict, .prompt)
        XCTAssertEqual(decision.daysSinceLast, 45)
    }

    func testOneRequestPerMajorVersion() throws {
        XCTAssertEqual(try verdict(context(version: 2, history: [record(daysAgo: 120, version: 2)])).1, .appVersionLimit)
        XCTAssertEqual(try verdict(context(version: 3, history: [record(daysAgo: 120, version: 2)])).0, .prompt)
    }

    // MARK: - Silent guards

    func testCrashGuard71HoursMutes72Allows() throws {
        XCTAssertEqual(try verdict(context(crashAt: now - 71 * hour)).1, .recentCrash)
        XCTAssertEqual(try verdict(context(crashAt: now - 72 * hour + 1)).1, .recentCrash)
        let decision = try Engine.evaluatePrompt(context(crashAt: now - 72 * hour))
        XCTAssertEqual(decision.verdict, .prompt)
        XCTAssertEqual(decision.hoursSinceCrash, 72)
    }

    func testDeadlockDebtAndTutorialGuards() throws {
        let guarded: [(AppStoreReviewPromptContext, AppStoreReviewPromptReason)] = [
            (context(deadlocks: 1), .activeDeadlock),
            (context(negative: true), .negativeBalance),
            (context(tutorial: .inProgress), .tutorialIncomplete),
            (context(tutorial: .skipped, arrivals: 2), .tutorialSkipWarmup),
        ]
        for (guardedContext, reason) in guarded {
            let decision = try Engine.evaluatePrompt(guardedContext)
            XCTAssertEqual(decision.verdict, .suppressed, reason.rawValue)
            XCTAssertEqual(decision.reason, reason)
        }
        XCTAssertEqual(try verdict(context(tutorial: .skipped, arrivals: 3)).0, .prompt)
    }

    func testGuardsAreReportedBeforeLimits() throws {
        let full = [record(daysAgo: 300, version: 1), record(daysAgo: 200, version: 2), record(daysAgo: 10, version: 3)]
        XCTAssertEqual(try verdict(context(version: 3, history: full, deadlocks: 1)).1, .activeDeadlock)
        XCTAssertEqual(try verdict(context(version: 3, history: full)).1, .rollingYearQuota)
    }

    func testPositiveMomentThresholds() throws {
        XCTAssertEqual(try verdict(context(minutes: 24)).1, .playTimeBelowMinimum)
        XCTAssertEqual(try verdict(context(minutes: 25)).0, .prompt)
        XCTAssertEqual(try verdict(context(moment: nil)).1, .noPositiveMoment)
        let cases: [(AppStoreReviewPositiveMomentKind, Int, Int)] = [(.onTimeBreakthrough, 899, 900), (.regionMilestone, 0, 1), (.stableNoDeadlock, 599, 600)]
        for (kind, below, at) in cases {
            XCTAssertEqual(try verdict(context(moment: AppStoreReviewPositiveMoment(kind: kind, value: below))).1, .momentBelowThreshold, "\(kind)")
            XCTAssertEqual(try verdict(context(moment: AppStoreReviewPositiveMoment(kind: kind, value: at))).0, .prompt, "\(kind)")
        }
    }

    func testInvalidContextsThrow() {
        XCTAssertThrowsError(try Engine.evaluatePrompt(context(history: [AppStoreReviewPromptRecord(atSeconds: now + 1, appMajorVersion: 1)])))
        XCTAssertThrowsError(try Engine.evaluatePrompt(context(crashAt: now + 1)))
        XCTAssertThrowsError(try Engine.evaluatePrompt(context(version: 0)))
        XCTAssertThrowsError(try Engine.evaluatePrompt(context(deadlocks: -1)))
    }

    // MARK: - Consent

    func testDefaultIsUndecidedAndSendsNothing() {
        var queue = AppStoreReviewTelemetryQueue()
        XCTAssertEqual(queue.consent, .undecided)
        XCTAssertEqual(queue.submit(sample, atSeconds: 0), .droppedNoConsent)
        XCTAssertEqual(queue.flush(), [])
        XCTAssertEqual(queue.pending.count, 0)
        XCTAssertEqual(queue.transmitted, 0)
        // Not even inspected: an identifier before consent is not counted as one.
        XCTAssertEqual(queue.submit(event("frame_bucket_sample", [("idfv", "x")]), atSeconds: 0), .droppedNoConsent)
        XCTAssertEqual(queue.rejectedPII, 0)
        XCTAssertEqual(queue.droppedNoConsent, 2)
    }

    func testAcceptNeedsTheNoticeFirst() {
        var queue = AppStoreReviewTelemetryQueue()
        XCTAssertFalse(queue.apply(.accept))
        XCTAssertEqual(queue.consent, .undecided)
        XCTAssertFalse(queue.apply(.revoke))
        queue.apply(.decline)
        XCTAssertEqual(queue.consent, .declined)
        XCTAssertFalse(queue.apply(.accept))
        queue.apply(.presentNotice)
        XCTAssertTrue(queue.apply(.accept))
        XCTAssertEqual(queue.consent, .optedIn)
    }

    func testWithdrawingEmptiesTheQueueAtOnce() {
        for action in [AppStoreReviewTelemetryConsentAction.revoke, .decline] {
            var queue = optedIn()
            for _ in 0..<5 { XCTAssertEqual(queue.submit(sample, atSeconds: 0), .queued) }
            XCTAssertTrue(queue.apply(action))
            XCTAssertEqual(queue.consent, .revoked)
            XCTAssertEqual(queue.pending.count, 0)
            XCTAssertEqual(queue.purged, 5)
            XCTAssertFalse(queue.noticeShown)
            XCTAssertEqual(queue.flush(), [])
            XCTAssertEqual(queue.submit(sample, atSeconds: 0), .droppedNoConsent)
            XCTAssertFalse(queue.apply(.accept), "consenting again needs the notice again")
        }
    }

    // MARK: - Whitelist and firewall

    func testWhitelistedCoarseMetricsPass() {
        let events = [
            event("session_started", [("app_version", "1.0.0"), ("language_code", "ja"), ("device_tier", "high")]),
            event("region_milestone_reached", [("region_id", "kansai-loop"), ("milestone_tier", "9")]),
            event("frame_bucket_sample", [("frame_bucket_ms", "100"), ("device_tier", "low")]),
            event("tutorial_finished", [("app_version", "1.2"), ("device_tier", "mid")]),
            event("review_prompt_shown", [("app_version", "2")]),
        ]
        for item in events { XCTAssertNil(Engine.inspect(item), item.name) }
        var queue = optedIn()
        for item in events { XCTAssertEqual(queue.submit(item, atSeconds: 0), .queued) }
        XCTAssertEqual(queue.flush().count, 5)
        XCTAssertEqual(queue.transmittedBytes, events.map(Engine.encodedBytes).reduce(0, +))
    }

    func testForbiddenKeysDropTheWholePacket() {
        for key in Registry.forbiddenKeys + ["User-ID", "IDFV", "contact_email", "gps_lat", "Device Name", "client_ip"] {
            let packet = event("frame_bucket_sample", [("frame_bucket_ms", "16"), (key, "x")])
            guard case let .rejectedPII(_, rule)? = Engine.inspect(packet) else {
                XCTFail("\(key) was not refused")
                continue
            }
            XCTAssertEqual(rule, .forbiddenKey, key)
        }
        XCTAssertEqual(Engine.inspect(event("frame_bucket_sample", [("Device Name", "x")])), .rejectedPII(key: "redacted", rule: .forbiddenKey))
    }

    func testValuePatternsAreRefused() {
        let values: [(String, AppStoreReviewPIIRule)] = [
            ("player@example.com", .emailLike),
            ("10.0.0.1", .ipv4Like),
            ("ip-192.168.1.20-x", .ipv4Like),
            ("6F9619FF-8B86-D011-B42D-00C04FC964FF", .uuidLike),
            ("6f9619ff-8b86-d011-b42d-00c04fc964ff", .uuidLike),
            ("25.047800", .coordinateLike),
            ("-121.5654", .coordinateLike),
            ("0912345678", .longDigitRun),
        ]
        for (value, rule) in values {
            XCTAssertEqual(Engine.inspect(event("region_milestone_reached", [("region_id", value)])), .rejectedPII(key: "region_id", rule: rule), value)
        }
        XCTAssertNil(Engine.patternRule(Array("1.0.0".utf8)))
        XCTAssertNil(Engine.patternRule(Array("256.1.1.1".utf8)))
        XCTAssertNil(Engine.patternRule(Array("25.047".utf8)))
        XCTAssertNil(Engine.patternRule(Array("12345678".utf8)))
        XCTAssertEqual(Engine.inspect(event("session_started", [("taro@example.com", "1")])), .rejectedPII(key: "redacted", rule: .emailLike))
    }

    func testUnlistedAndInvalidFieldsAreRefused() {
        XCTAssertEqual(Engine.inspect(event("player_profile", [("device_tier", "mid")])), .rejectedUnlistedEvent)
        XCTAssertEqual(Engine.inspect(event("session_started", [("region_id", "taipei")])), .rejectedUnlistedField(key: "region_id"))
        XCTAssertEqual(Engine.inspect(event("session_started", [("Player Label", "x")])), .rejectedUnlistedField(key: "redacted"))
        XCTAssertEqual(Engine.inspect(event("session_started", [("device_tier", "ultra")])), .rejectedInvalid(key: "device_tier"))
        XCTAssertEqual(Engine.inspect(event("session_started", [("device_tier", "mid"), ("device_tier", "low")])), .rejectedInvalid(key: "device_tier"))
        XCTAssertEqual(Engine.inspect(event("region_milestone_reached", [("milestone_tier", "01")])), .rejectedInvalid(key: "milestone_tier"))
        XCTAssertEqual(Engine.inspect(event("region_milestone_reached", [("region_id", "Taipei")])), .rejectedInvalid(key: "region_id"))
        XCTAssertEqual(Engine.inspect(event("session_started", [("app_version", "1.2.3.4")])), .rejectedPII(key: "app_version", rule: .ipv4Like))
        XCTAssertEqual(Engine.inspect(event("session_started", [("app_version", "1.2.3a")])), .rejectedInvalid(key: "app_version"))
        let seven = (0..<7).map { ("device_tier", "mid\($0)") }
        XCTAssertEqual(Engine.inspect(event("session_started", seven)), .rejectedOversized)
        var queue = optedIn()
        XCTAssertEqual(queue.submit(event("session_started", [("app_version", "1.0.0"), ("latitude", "25.0478")]), atSeconds: 0).text, "rejectedPII:latitude:forbiddenKey")
        XCTAssertEqual(queue.pending.count, 0)
        XCTAssertEqual(queue.rejectedPII, 1)
    }

    // MARK: - Caps and batches

    func testDailyEventAndByteCaps() {
        var queue = optedIn()
        for _ in 0..<Registry.maxEventsPerDay { XCTAssertEqual(queue.submit(sample, atSeconds: day), .queued) }
        XCTAssertEqual(queue.submit(sample, atSeconds: 2 * day - 1), .droppedDailyEventCap)
        XCTAssertEqual(queue.submit(sample, atSeconds: 2 * day), .queued, "a new day starts again")

        var bytes = optedIn()
        let big = event("region_milestone_reached", [("region_id", String(repeating: "a", count: Registry.maxValueBytes)), ("milestone_tier", "1")])
        let size = Engine.encodedBytes(big)
        let fits = Registry.maxBytesPerDay / size
        XCTAssertLessThan(fits, Registry.maxEventsPerDay)
        for _ in 0..<fits { XCTAssertEqual(bytes.submit(big, atSeconds: 0), .queued) }
        XCTAssertEqual(bytes.submit(big, atSeconds: 0), .droppedDailyByteCap)
        XCTAssertEqual(bytes.droppedCap, 1)
    }

    func testWithdrawnEventsStillCountAgainstTheDay() {
        var queue = optedIn()
        for _ in 0..<Registry.maxEventsPerDay { queue.submit(sample, atSeconds: 0) }
        queue.apply(.revoke)
        queue.apply(.presentNotice)
        queue.apply(.accept)
        XCTAssertEqual(queue.submit(sample, atSeconds: 0), .droppedDailyEventCap)
    }

    func testFlushSendsAtMostOneBatch() {
        var queue = optedIn()
        for _ in 0..<(Registry.telemetryBatchSize + 5) { queue.submit(sample, atSeconds: 0) }
        XCTAssertEqual(queue.flush().count, Registry.telemetryBatchSize)
        XCTAssertEqual(queue.flush().count, 5)
        XCTAssertEqual(queue.flush().count, 0)
        XCTAssertEqual(queue.batches, 2)
    }

    func testScriptsRejectMalformedSteps() {
        for script in ["", "notice x", "clock -1", "clock abc", "send", "send*0 frame_bucket_sample", "send frame_bucket_sample =16", "jump"] {
            XCTAssertThrowsError(try Engine.runScript(script), script)
        }
    }

    // MARK: - The 16 reference cases

    func testReferenceCasesMatchTheRegistry() throws {
        XCTAssertEqual(try Engine.referenceLines(), Engine.expectedReferenceLines())
        XCTAssertEqual(try Engine.referenceLines().count, 16)
    }

    func testReferenceCasesMatchTheDecisionTextVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1526. "))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text\n").dropFirst().first?.components(separatedBy: "```").first)
        XCTAssertEqual(block.split(separator: "\n").map(String.init), try Engine.referenceLines())
    }

    /// The Python audit recomputes the same 16 lines on its own; it is run
    /// when a `python3` is installed (the audit's `--check` compares the
    /// decision's text, which the test above compares with Swift).
    func testPythonAuditRecomputesTheSameLines() throws {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        guard let python = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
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

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(try Engine.referenceLines(), try Engine.referenceLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let scenarios = try encoder.encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([AppStoreReviewTelemetryScenario].self, from: scenarios), Registry.scenarios)
        let rules = try encoder.encode(Registry.fieldRules)
        XCTAssertEqual(try JSONDecoder().decode([AppStoreReviewTelemetryFieldRule].self, from: rules), Registry.fieldRules)
        let cases = try encoder.encode(Registry.promptCases)
        XCTAssertEqual(try JSONDecoder().decode([AppStoreReviewPromptReferenceCase].self, from: cases), Registry.promptCases)
        let queue = try Engine.runScript(Registry.telemetryCases[1].script)
        XCTAssertEqual(try JSONDecoder().decode(AppStoreReviewTelemetryQueue.self, from: encoder.encode(queue)), queue)
        let outcome = AppStoreReviewTelemetryOutcome.rejectedPII(key: "idfv", rule: .forbiddenKey)
        XCTAssertEqual(try JSONDecoder().decode(AppStoreReviewTelemetryOutcome.self, from: encoder.encode(outcome)), outcome)
    }
}
