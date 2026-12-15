// Decision 1560: the offline purchase retry queue, the notification quiet
// hours and budget, and the permission gate.

import Foundation
import XCTest
@testable import GamePresentation

final class AppStoreIAPRetryNotificationTests: XCTestCase {
    private typealias Spec = AppStoreIAPRetryNotificationSpec
    private typealias Engine = AppStoreIAPRetryNotificationEngine

    // MARK: Standard cases and scenarios

    func testTheSixteenStandardCasesMatchVerbatim() {
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        for auditCase in Spec.standardAuditCases {
            XCTAssertEqual(Engine.run(caseID: auditCase.id, script: auditCase.script), auditCase.expected, auditCase.id)
        }
        XCTAssertEqual(Engine.auditStandardCases(), [])
    }

    func testTheTwelveScenariosCoverEveryCase() {
        XCTAssertEqual(Spec.standardScenarios.map { scenario in scenario.id }, (1...12).map { number in String(format: "S%02d", number) })
        let linked = Set(Spec.standardScenarios.flatMap { scenario in scenario.caseIDs })
        XCTAssertEqual(linked, Set(Spec.standardAuditCases.map { auditCase in auditCase.id }))
    }

    func testThePinCoversTheExpectedLines() {
        let joined = Spec.standardAuditCases.map { auditCase in auditCase.expected }.joined(separator: "\n")
        XCTAssertEqual(Engine.fnv1a64(joined), Spec.expectedLinesFNV1a64)
        XCTAssertEqual(Engine.fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
    }

    func testPendingAssumptionsMatchTheConstants() {
        let byKey = Dictionary(uniqueKeysWithValues: Spec.pendingAssumptions.map { item in (item.key, item) })
        XCTAssertEqual(byKey.count, Spec.pendingAssumptions.count)
        let defaults: [String: Int] = [
            "baseBackoffSec": Spec.baseBackoffSec, "maxBackoffSec": Spec.maxBackoffSec,
            "maxRetriesPerDay": Spec.maxRetriesPerDay, "askToBuyGraceHours": Spec.askToBuyGraceHours,
            "quietStartHour": Spec.quietStartHour, "quietEndHour": Spec.quietEndHour,
            "quietDeliveryDelayMinutes": Spec.quietDeliveryDelayMinutes,
            "maxNotificationsPerRolling24h": Spec.maxNotificationsPerRolling24h,
            "mapDownloadExpiryHours": Spec.mapDownloadExpiryHours,
            "dailyChallengeExpiryHours": Spec.dailyChallengeExpiryHours,
            "permissionPrePromptCooldownDays": Spec.permissionPrePromptCooldownDays,
        ]
        for (key, value) in defaults {
            XCTAssertEqual(byKey[key]?.basis, .gameDefault, key)
            XCTAssertEqual(byKey[key]?.value, String(value), key)
        }
        for key in ["backoffFormula", "maxBackoffExponent", "rollingWindow", "quietCrossMidnight", "quietDeferDelay"] {
            XCTAssertEqual(byKey[key]?.basis, .exactMath, key)
        }
        XCTAssertEqual(byKey["maxBackoffExponent"]?.value, String(Spec.maxBackoffExponent))
    }

    // MARK: Backoff

    func testBackoffDoublesFromFifteenSecondsAndCapsAtHalfAnHour() throws {
        let delays = try (0..<8).map { attempt in try Engine.nextRetryDelaySec(attempt: attempt) }
        XCTAssertEqual(delays, [15, 30, 60, 120, 240, 480, 960, 1800])
        XCTAssertEqual(delays.reduce(0, +), 3705)
        XCTAssertEqual(try Engine.nextRetryDelaySec(attempt: 8), 1800)
        XCTAssertEqual(try Engine.nextRetryDelaySec(attempt: Int.max), 1800)
        XCTAssertGreaterThanOrEqual(Spec.baseBackoffSec << Spec.maxBackoffExponent, Spec.maxBackoffSec)
        XCTAssertLessThan(Spec.baseBackoffSec << (Spec.maxBackoffExponent - 1), Spec.maxBackoffSec)
        XCTAssertThrowsError(try Engine.nextRetryDelaySec(attempt: -1)) { error in
            XCTAssertEqual(error as? IAPRetryNotificationError, .invalidAttempt)
        }
    }

    // MARK: Retry queue

    func testAnAirplaneModePurchaseRetriesAfterFifteenSeconds() throws {
        var queue = IAPRetryNotificationQueue()
        let entry = try queue.enqueue(transactionKey: 101, context: .offlineCachedReceipt, nowSec: 1000)
        XCTAssertEqual(entry.phase, .scheduled)
        XCTAssertEqual(entry.nextAttemptAtSec, 1015)
        XCTAssertFalse(entry.phase.blocksOfflinePlay)
    }

    func testEightFailuresLeaveADormantEntryWithNoTimer() throws {
        var queue = IAPRetryNotificationQueue()
        try queue.enqueue(transactionKey: 5, context: .offlineCachedReceipt, nowSec: 0)
        var times: [Int] = []
        while let at = queue.entry(for: 5)?.nextAttemptAtSec {
            times.append(at)
            try queue.recordFailure(transactionKey: 5, context: .offlineCachedReceipt, nowSec: at)
        }
        XCTAssertEqual(times, [15, 45, 105, 225, 465, 945, 1905, 3705])
        let dormant = try XCTUnwrap(queue.entry(for: 5))
        XCTAssertEqual(dormant.phase, .dormantManualRestore)
        XCTAssertNil(dormant.nextAttemptAtSec)
        XCTAssertEqual(try queue.tick(transactionKey: 5, nowSec: 10 * 86400).phase, .dormantManualRestore)
        XCTAssertThrowsError(try queue.recordFailure(transactionKey: 5, context: .offlineCachedReceipt, nowSec: 10 * 86400))
        let restored = try queue.manualRestore(transactionKey: 5, nowSec: 10 * 86400)
        XCTAssertEqual(restored.phase, .scheduled)
        XCTAssertEqual(restored.attemptsInWindow, 0)
        XCTAssertEqual(restored.nextAttemptAtSec, 10 * 86400)
    }

    func testANewDayStartsANewRetryWindow() throws {
        var queue = IAPRetryNotificationQueue()
        try queue.enqueue(transactionKey: 9, context: .transientStoreError, nowSec: 0)
        for _ in 0..<7 {
            let at = try XCTUnwrap(queue.entry(for: 9)?.nextAttemptAtSec)
            try queue.recordFailure(transactionKey: 9, context: .transientStoreError, nowSec: at)
        }
        XCTAssertEqual(queue.entry(for: 9)?.attemptsInWindow, 7)
        // The app was closed; the next attempt runs a day after the window began.
        let later = try queue.recordFailure(transactionKey: 9, context: .offlineCachedReceipt, nowSec: 86400)
        XCTAssertEqual(later.phase, .scheduled)
        XCTAssertEqual(later.attemptsInWindow, 1)
        XCTAssertEqual(later.windowStartSec, 86400)
        XCTAssertEqual(later.nextAttemptAtSec, 86430)
    }

    func testAskToBuyWaitsSeventyTwoHoursWithoutCountingFailures() throws {
        var queue = IAPRetryNotificationQueue()
        try queue.enqueue(transactionKey: 201, context: .pendingParentApproval, nowSec: 0)
        for context in [IAPRetryNotificationContext.offlineCachedReceipt, .transientStoreError, .pendingParentApproval] {
            let entry = try queue.recordFailure(transactionKey: 201, context: context, nowSec: 48 * 3600)
            XCTAssertEqual(entry.phase, .awaitingApproval)
            XCTAssertEqual(entry.attemptsInWindow, 0)
            XCTAssertEqual(entry.approvalDeadlineSec, 259_200)
        }
        XCTAssertEqual(try queue.manualRestore(transactionKey: 201, nowSec: 71 * 3600).phase, .awaitingApproval)
        XCTAssertEqual(try queue.tick(transactionKey: 201, nowSec: 259_199).phase, .awaitingApproval)
        XCTAssertEqual(try queue.tick(transactionKey: 201, nowSec: 259_200).phase, .expired)
        XCTAssertEqual(try queue.recordSuccess(transactionKey: 201, nowSec: 300_000).phase, .resolved)
    }

    func testAPermanentFailureStopsUntilRestore() throws {
        var queue = IAPRetryNotificationQueue()
        let entry = try queue.enqueue(transactionKey: 7, context: .permanentVerificationFailure, nowSec: 10)
        XCTAssertEqual(entry.phase, .abandonedPermanentFailure)
        XCTAssertNil(entry.nextAttemptAtSec)
        XCTAssertEqual(try queue.manualRestore(transactionKey: 7, nowSec: 20).nextAttemptAtSec, 20)
    }

    func testNoPhaseBlocksOfflinePlay() {
        for phase in IAPRetryNotificationRetryPhase.allCases {
            XCTAssertFalse(phase.blocksOfflinePlay, phase.rawValue)
        }
    }

    func testInvalidQueueInputIsRefusedAndLeavesTheQueueUnchanged() throws {
        var queue = IAPRetryNotificationQueue()
        try queue.enqueue(transactionKey: 3, context: .offlineCachedReceipt, nowSec: 100)
        let before = queue
        let attempts: [(IAPRetryNotificationError, () throws -> Void)] = [
            (.invalidTransactionKey, { try queue.enqueue(transactionKey: 0, context: .offlineCachedReceipt, nowSec: 0) }),
            (.negativeTime, { try queue.enqueue(transactionKey: 4, context: .offlineCachedReceipt, nowSec: -1) }),
            (.duplicateEntry, { try queue.enqueue(transactionKey: 3, context: .offlineCachedReceipt, nowSec: 200) }),
            (.unknownEntry, { try queue.tick(transactionKey: 99, nowSec: 200) }),
            (.timeWentBackwards, { try queue.recordFailure(transactionKey: 3, context: .offlineCachedReceipt, nowSec: 99) }),
            (.negativeTime, { try queue.recordSuccess(transactionKey: 3, nowSec: -5) }),
        ]
        for (expected, attempt) in attempts {
            XCTAssertThrowsError(try attempt()) { error in
                XCTAssertEqual(error as? IAPRetryNotificationError, expected)
            }
            XCTAssertEqual(queue, before)
        }
        try queue.recordSuccess(transactionKey: 3, nowSec: 200)
        XCTAssertThrowsError(try queue.recordSuccess(transactionKey: 3, nowSec: 300))
    }

    func testTheQueueKeepsKeyOrderAndRoundTripsThroughJSON() throws {
        var queue = IAPRetryNotificationQueue()
        try queue.enqueue(transactionKey: 30, context: .offlineCachedReceipt, nowSec: 0)
        try queue.enqueue(transactionKey: 10, context: .pendingParentApproval, nowSec: 0)
        try queue.enqueue(transactionKey: 20, context: .transientStoreError, nowSec: 0)
        XCTAssertEqual(queue.entries.map { entry in entry.transactionKey }, [10, 20, 30])
        let data = try JSONEncoder().encode(queue)
        XCTAssertEqual(try JSONDecoder().decode(IAPRetryNotificationQueue.self, from: data), queue)
        var broken = queue.entries
        broken.swapAt(0, 2)
        XCTAssertThrowsError(try IAPRetryNotificationQueue(entries: broken))
        let brokenData = try JSONEncoder().encode(["entries": broken])
        XCTAssertThrowsError(try JSONDecoder().decode(IAPRetryNotificationQueue.self, from: brokenData))
    }

    // MARK: Quiet hours and budget

    func testQuietHoursCrossMidnightAtTheirEdges() throws {
        let quiet = (0...23).filter { hour in (try? Engine.isQuietHour(hour)) == true }
        XCTAssertEqual(quiet, [0, 1, 2, 3, 4, 5, 6, 7, 22, 23])
        let afternoon = IAPRetryNotificationQuietHours(startHour: 13, endHour: 15)
        XCTAssertEqual((0...23).filter { hour in (try? Engine.isQuietHour(hour, quietHours: afternoon)) == true }, [13, 14])
        let none = IAPRetryNotificationQuietHours(startHour: 6, endHour: 6)
        XCTAssertTrue((0...23).allSatisfy { hour in (try? Engine.isQuietHour(hour, quietHours: none)) == false })
        XCTAssertThrowsError(try Engine.isQuietHour(24))
        XCTAssertThrowsError(try Engine.isQuietHour(3, quietHours: IAPRetryNotificationQuietHours(startHour: -1, endHour: 8)))
        XCTAssertEqual(Engine.secondsUntilQuietDelivery(localSecondOfDay: 84_600), 30_900)
        XCTAssertEqual(Engine.secondsUntilQuietDelivery(localSecondOfDay: 0), 29_100)
        XCTAssertEqual(Engine.secondsUntilQuietDelivery(localSecondOfDay: 28_799), 301)
    }

    func testAMapPackFinishingAt2330IsDroppedAndAt0600Deferred() {
        let late = decide(.mapDownloadComplete, secondOfDay: 84_600, now: 84_600)
        XCTAssertEqual(late, IAPRetryNotificationDeliveryDecision(outcome: .discardedExpired, deliverAtSec: nil))
        let early = decide(.mapDownloadComplete, secondOfDay: 21_600, now: 21_600)
        XCTAssertEqual(early, IAPRetryNotificationDeliveryDecision(outcome: .deferredUntilQuietEnd, deliverAtSec: 29_100))
        // 03:55 waits 4 h 10 min (past 4 h): dropped; 04:05 waits exactly 4 h: kept.
        XCTAssertEqual(decide(.mapDownloadComplete, secondOfDay: 14_100, now: 14_100).outcome, .discardedExpired)
        XCTAssertEqual(decide(.mapDownloadComplete, secondOfDay: 14_700, now: 14_700).outcome, .deferredUntilQuietEnd)
        let reminder = decide(.dailyChallengeReminder, secondOfDay: 84_600, now: 84_600)
        XCTAssertEqual(reminder.deliverAtSec, 115_500)
    }

    func testForegroundPlayShowsAnInAppHintAndUsesNoQuota() {
        let playing = decide(.mapDownloadComplete, secondOfDay: 84_600, now: 84_600, foreground: true, authorized: false, sent: [84_000])
        XCTAssertEqual(playing, IAPRetryNotificationDeliveryDecision(outcome: .inAppBannerOnly, deliverAtSec: 84_600))
    }

    func testOnlyOneNotificationInAnyTwentyFourHours() {
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 36_000, now: 90_000, sent: [86_400]).outcome, .rejectedRollingCap)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 36_000, now: 172_799, sent: [86_400]).outcome, .rejectedRollingCap)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 36_000, now: 172_800, sent: [86_400]).outcome, .deliverNow)
        // Counted at the delivery time: deferred to 08:05, a day after the last one.
        let deferred = decide(.mapDownloadComplete, secondOfDay: 21_600, now: 167_300, sent: [86_400])
        XCTAssertEqual(deferred, IAPRetryNotificationDeliveryDecision(outcome: .deferredUntilQuietEnd, deliverAtSec: 174_800))
    }

    func testPurchaseNudgesNeverShowAndOptInIsRequired() {
        XCTAssertEqual(decide(.purchasePromotion, secondOfDay: 36_000, now: 36_000).outcome, .rejectedPromotional)
        XCTAssertEqual(decide(.purchasePromotion, secondOfDay: 36_000, now: 36_000, foreground: true).outcome, .rejectedPromotional)
        XCTAssertEqual(decide(.mapDownloadComplete, secondOfDay: 36_000, now: 36_000, optedIn: false).outcome, .rejectedNotOptedIn)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 36_000, now: 36_000, authorized: false).outcome, .rejectedNotAuthorized)
    }

    func testInvalidNotificationInputIsRefused() {
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 86_400, now: 36_000).outcome, .invalidInput)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: -1, now: 36_000).outcome, .invalidInput)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 0, now: -1).outcome, .invalidInput)
        XCTAssertEqual(decide(.dailyChallengeReminder, secondOfDay: 0, now: 10, sent: [11]).outcome, .invalidInput)
        let badHours = IAPRetryNotificationDeliveryContext(
            kind: .dailyChallengeReminder, nowSec: 0, localSecondOfDay: 0, isForeground: false,
            playerOptedIn: true, systemAuthorized: true, previousDeliveriesSec: [],
            quietHours: IAPRetryNotificationQuietHours(startHour: 22, endHour: 24)
        )
        XCTAssertEqual(Engine.decideDelivery(badHours).outcome, .invalidInput)
    }

    // MARK: Permission gate

    func testFirstLaunchAsksForNoPermission() {
        XCTAssertEqual(permission(.notDetermined, downloads: 0, reminder: false, declined: nil, now: 0), .noOptInYet)
        XCTAssertEqual(permission(.notDetermined, downloads: 1, reminder: false, declined: nil, now: 600), .allowPrePrompt)
        XCTAssertEqual(permission(.notDetermined, downloads: 0, reminder: true, declined: nil, now: 600), .allowPrePrompt)
    }

    func testTheCooldownAfterLaterIsFourteenDays() {
        let fourteenDays = 14 * 86_400
        XCTAssertEqual(permission(.notDetermined, downloads: 1, reminder: false, declined: 0, now: fourteenDays - 1), .prePromptCooldown)
        XCTAssertEqual(permission(.notDetermined, downloads: 1, reminder: false, declined: 0, now: fourteenDays), .allowPrePrompt)
        XCTAssertEqual(permission(.denied, downloads: 1, reminder: true, declined: nil, now: 0), .systemDeniedSettingsHintOnly)
        XCTAssertEqual(permission(.authorized, downloads: 0, reminder: false, declined: nil, now: 0), .alreadyAuthorized)
        XCTAssertEqual(permission(.notDetermined, downloads: -1, reminder: false, declined: nil, now: 0), .invalidInput)
        XCTAssertEqual(permission(.notDetermined, downloads: 1, reminder: false, declined: 10, now: 5), .invalidInput)
        XCTAssertEqual(permission(.notDetermined, downloads: 1, reminder: false, declined: nil, now: -1), .invalidInput)
    }

    // MARK: Helpers

    private func decide(
        _ kind: IAPRetryNotificationKind,
        secondOfDay: Int,
        now: Int,
        foreground: Bool = false,
        optedIn: Bool = true,
        authorized: Bool = true,
        sent: [Int] = []
    ) -> IAPRetryNotificationDeliveryDecision {
        Engine.decideDelivery(IAPRetryNotificationDeliveryContext(
            kind: kind, nowSec: now, localSecondOfDay: secondOfDay, isForeground: foreground,
            playerOptedIn: optedIn, systemAuthorized: authorized, previousDeliveriesSec: sent
        ))
    }

    private func permission(
        _ status: IAPRetryNotificationSystemStatus,
        downloads: Int,
        reminder: Bool,
        declined: Int?,
        now: Int
    ) -> IAPRetryNotificationPermissionVerdict {
        Engine.evaluatePermission(IAPRetryNotificationPermissionContext(
            systemStatus: status, activeBackgroundMapDownloads: downloads, reminderToggleOn: reminder,
            lastPrePromptDeclinedAtSec: declined, nowSec: now
        ))
    }
}
