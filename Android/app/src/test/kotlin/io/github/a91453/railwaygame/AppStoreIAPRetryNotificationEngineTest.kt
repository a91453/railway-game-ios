package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.AppStoreIAPRetryNotificationEngine as Engine
import io.github.a91453.railwaygame.AppStoreIAPRetryNotificationSpec as Spec

/**
 * Decision 2106: Android 1:1 port of iOS decision 1560
 * (`Tests/GamePresentationStandaloneTests/AppStoreIAPRetryNotificationTests.swift`),
 * plus extra 64-bit / queue transition edge cases and cross-platform zero-drift
 * checks reading the original Swift files, decision 1560 and Python audit.
 */
class AppStoreIAPRetryNotificationEngineTest {
    // region Standard cases and scenarios (ported from iOS)

    @Test
    fun theSixteenStandardCasesMatchVerbatim() {
        assertEquals(16, Spec.standardAuditCases.size)
        for (auditCase in Spec.standardAuditCases) {
            assertEquals(auditCase.id, auditCase.expected, Engine.run(auditCase.id, auditCase.script))
        }
        assertEquals(emptyList<String>(), Engine.auditStandardCases())
    }

    @Test
    fun theTwelveScenariosCoverEveryCase() {
        assertEquals((1..12).map { "S%02d".format(it) }, Spec.standardScenarios.map { it.id })
        val linked = Spec.standardScenarios.flatMap { it.caseIDs }.toSet()
        assertEquals(Spec.standardAuditCases.map { it.id }.toSet(), linked)
    }

    @Test
    fun thePinCoversTheExpectedLines() {
        val joined = Spec.standardAuditCases.joinToString("\n") { it.expected }
        assertEquals(Spec.EXPECTED_LINES_FNV1A64, Engine.fnv1a64(joined))
        assertEquals(0xCBF2_9CE4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xAF63_DC4C_8601_EC8CuL, Engine.fnv1a64("a"))
    }

    @Test
    fun pendingAssumptionsMatchTheConstants() {
        val byKey = Spec.pendingAssumptions.associateBy { it.key }
        assertEquals(Spec.pendingAssumptions.size, byKey.size)
        val defaults = mapOf(
            "baseBackoffSec" to Spec.BASE_BACKOFF_SEC,
            "maxBackoffSec" to Spec.MAX_BACKOFF_SEC,
            "maxRetriesPerDay" to Spec.MAX_RETRIES_PER_DAY,
            "askToBuyGraceHours" to Spec.ASK_TO_BUY_GRACE_HOURS,
            "quietStartHour" to Spec.QUIET_START_HOUR,
            "quietEndHour" to Spec.QUIET_END_HOUR,
            "quietDeliveryDelayMinutes" to Spec.QUIET_DELIVERY_DELAY_MINUTES,
            "maxNotificationsPerRolling24h" to Spec.MAX_NOTIFICATIONS_PER_ROLLING_24H,
            "mapDownloadExpiryHours" to Spec.MAP_DOWNLOAD_EXPIRY_HOURS,
            "dailyChallengeExpiryHours" to Spec.DAILY_CHALLENGE_EXPIRY_HOURS,
            "permissionPrePromptCooldownDays" to Spec.PERMISSION_PRE_PROMPT_COOLDOWN_DAYS,
        )
        for ((key, value) in defaults) {
            assertEquals(key, IAPRetryNotificationValueBasis.GAME_DEFAULT, byKey[key]?.basis)
            assertEquals(key, value.toString(), byKey[key]?.value)
        }
        for (key in listOf("backoffFormula", "maxBackoffExponent", "rollingWindow", "quietCrossMidnight", "quietDeferDelay")) {
            assertEquals(key, IAPRetryNotificationValueBasis.EXACT_MATH, byKey[key]?.basis)
        }
        assertEquals(Spec.MAX_BACKOFF_EXPONENT.toString(), byKey["maxBackoffExponent"]?.value)
    }

    // endregion

    // region Backoff (ported from iOS)

    @Test
    fun backoffDoublesFromFifteenSecondsAndCapsAtHalfAnHour() {
        val delays = (0L until 8L).map { attempt -> Engine.nextRetryDelaySec(attempt) }
        assertEquals(listOf(15L, 30L, 60L, 120L, 240L, 480L, 960L, 1800L), delays)
        assertEquals(3705L, delays.sum())
        assertEquals(1800L, Engine.nextRetryDelaySec(8))
        assertEquals(1800L, Engine.nextRetryDelaySec(Long.MAX_VALUE))
        assertTrue((Spec.BASE_BACKOFF_SEC shl Spec.MAX_BACKOFF_EXPONENT.toInt()) >= Spec.MAX_BACKOFF_SEC)
        assertTrue((Spec.BASE_BACKOFF_SEC shl (Spec.MAX_BACKOFF_EXPONENT.toInt() - 1)) < Spec.MAX_BACKOFF_SEC)
        val ex = assertThrows(IAPRetryNotificationException::class.java) {
            Engine.nextRetryDelaySec(-1)
        }
        assertEquals(IAPRetryNotificationError.INVALID_ATTEMPT, ex.error)
    }

    // endregion

    // region Retry queue (ported from iOS)

    @Test
    fun anAirplaneModePurchaseRetriesAfterFifteenSeconds() {
        val queue = IAPRetryNotificationQueue()
        val entry = queue.enqueue(101, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 1000)
        assertEquals(IAPRetryNotificationRetryPhase.SCHEDULED, entry.phase)
        assertEquals(1015L, entry.nextAttemptAtSec)
        assertFalse(entry.phase.blocksOfflinePlay)
    }

    @Test
    fun eightFailuresLeaveADormantEntryWithNoTimer() {
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(5, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 0)
        val times = ArrayList<Long>()
        while (true) {
            val at = queue.entry(5)?.nextAttemptAtSec ?: break
            times.add(at)
            queue.recordFailure(5, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = at)
        }
        assertEquals(listOf(15L, 45L, 105L, 225L, 465L, 945L, 1905L, 3705L), times)
        val dormant = requireNotNull(queue.entry(5))
        assertEquals(IAPRetryNotificationRetryPhase.DORMANT_MANUAL_RESTORE, dormant.phase)
        assertNull(dormant.nextAttemptAtSec)
        assertEquals(IAPRetryNotificationRetryPhase.DORMANT_MANUAL_RESTORE, queue.tick(5, nowSec = 10 * 86400).phase)
        assertThrows(IAPRetryNotificationException::class.java) {
            queue.recordFailure(5, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 10 * 86400)
        }
        val restored = queue.manualRestore(5, nowSec = 10 * 86400)
        assertEquals(IAPRetryNotificationRetryPhase.SCHEDULED, restored.phase)
        assertEquals(0L, restored.attemptsInWindow)
        assertEquals(10L * 86400L, restored.nextAttemptAtSec)
    }

    @Test
    fun aNewDayStartsANewRetryWindow() {
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(9, IAPRetryNotificationContext.TRANSIENT_STORE_ERROR, nowSec = 0)
        repeat(7) {
            val at = requireNotNull(queue.entry(9)?.nextAttemptAtSec)
            queue.recordFailure(9, IAPRetryNotificationContext.TRANSIENT_STORE_ERROR, nowSec = at)
        }
        assertEquals(7L, queue.entry(9)?.attemptsInWindow)
        // The app was closed; the next attempt runs a day after the window began.
        val later = queue.recordFailure(9, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 86400)
        assertEquals(IAPRetryNotificationRetryPhase.SCHEDULED, later.phase)
        assertEquals(1L, later.attemptsInWindow)
        assertEquals(86400L, later.windowStartSec)
        assertEquals(86430L, later.nextAttemptAtSec)
    }

    @Test
    fun askToBuyWaitsSeventyTwoHoursWithoutCountingFailures() {
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(201, IAPRetryNotificationContext.PENDING_PARENT_APPROVAL, nowSec = 0)
        for (context in listOf(
            IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT,
            IAPRetryNotificationContext.TRANSIENT_STORE_ERROR,
            IAPRetryNotificationContext.PENDING_PARENT_APPROVAL,
        )) {
            val entry = queue.recordFailure(201, context, nowSec = 48 * 3600)
            assertEquals(IAPRetryNotificationRetryPhase.AWAITING_APPROVAL, entry.phase)
            assertEquals(0L, entry.attemptsInWindow)
            assertEquals(259_200L, entry.approvalDeadlineSec)
        }
        assertEquals(IAPRetryNotificationRetryPhase.AWAITING_APPROVAL, queue.manualRestore(201, nowSec = 71 * 3600).phase)
        assertEquals(IAPRetryNotificationRetryPhase.AWAITING_APPROVAL, queue.tick(201, nowSec = 259_199).phase)
        assertEquals(IAPRetryNotificationRetryPhase.EXPIRED, queue.tick(201, nowSec = 259_200).phase)
        assertEquals(IAPRetryNotificationRetryPhase.RESOLVED, queue.recordSuccess(201, nowSec = 300_000).phase)
    }

    @Test
    fun aPermanentFailureStopsUntilRestore() {
        val queue = IAPRetryNotificationQueue()
        val entry = queue.enqueue(7, IAPRetryNotificationContext.PERMANENT_VERIFICATION_FAILURE, nowSec = 10)
        assertEquals(IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE, entry.phase)
        assertNull(entry.nextAttemptAtSec)
        assertEquals(20L, queue.manualRestore(7, nowSec = 20).nextAttemptAtSec)
    }

    @Test
    fun noPhaseBlocksOfflinePlay() {
        for (phase in IAPRetryNotificationRetryPhase.entries) {
            assertFalse(phase.rawValue, phase.blocksOfflinePlay)
        }
    }

    @Test
    fun invalidQueueInputIsRefusedAndLeavesTheQueueUnchanged() {
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(3, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 100)
        val before = queue.copy()
        val attempts: List<Pair<IAPRetryNotificationError, () -> Unit>> = listOf(
            IAPRetryNotificationError.INVALID_TRANSACTION_KEY to {
                queue.enqueue(0, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 0)
            },
            IAPRetryNotificationError.NEGATIVE_TIME to {
                queue.enqueue(4, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = -1)
            },
            IAPRetryNotificationError.DUPLICATE_ENTRY to {
                queue.enqueue(3, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 200)
            },
            IAPRetryNotificationError.UNKNOWN_ENTRY to {
                queue.tick(99, nowSec = 200)
            },
            IAPRetryNotificationError.TIME_WENT_BACKWARDS to {
                queue.recordFailure(3, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 99)
            },
            IAPRetryNotificationError.NEGATIVE_TIME to {
                queue.recordSuccess(3, nowSec = -5)
            },
        )
        for ((expected, attempt) in attempts) {
            val ex = assertThrows(expected.rawValue, IAPRetryNotificationException::class.java) { attempt() }
            assertEquals(expected, ex.error)
            assertEquals(before, queue)
        }
        queue.recordSuccess(3, nowSec = 200)
        val resolvedAgain = assertThrows(IAPRetryNotificationException::class.java) {
            queue.recordSuccess(3, nowSec = 300)
        }
        assertEquals(IAPRetryNotificationError.INVALID_TRANSITION, resolvedAgain.error)
    }

    @Test
    fun theQueueKeepsKeyOrderAndRoundTripsThroughJSON() {
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(30, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = 0)
        queue.enqueue(10, IAPRetryNotificationContext.PENDING_PARENT_APPROVAL, nowSec = 0)
        queue.enqueue(20, IAPRetryNotificationContext.TRANSIENT_STORE_ERROR, nowSec = 0)
        assertEquals(listOf(10L, 20L, 30L), queue.entries.map { it.transactionKey })
        val encoded = IAPRetryNotificationQueue.encodeJson(queue)
        assertEquals(queue, IAPRetryNotificationQueue.decodeJson(encoded))

        val broken = queue.entries.toMutableList().apply {
            val tmp = this[0]
            this[0] = this[2]
            this[2] = tmp
        }
        val exCtor = assertThrows(IAPRetryNotificationException::class.java) {
            IAPRetryNotificationQueue(broken)
        }
        assertEquals(IAPRetryNotificationError.INVALID_QUEUE, exCtor.error)

        // Unsorted JSON payload must also be rejected on decode.
        val brokenJson = buildString {
            append("{\"entries\":[")
            broken.forEachIndexed { index, entry ->
                if (index > 0) append(',')
                append("{\"transactionKey\":").append(entry.transactionKey)
                append(",\"context\":\"").append(entry.context.rawValue).append('"')
                append(",\"phase\":\"").append(entry.phase.rawValue).append('"')
                append(",\"attemptsInWindow\":").append(entry.attemptsInWindow)
                append(",\"windowStartSec\":").append(entry.windowStartSec)
                append(",\"nextAttemptAtSec\":").append(entry.nextAttemptAtSec)
                append(",\"approvalDeadlineSec\":").append(entry.approvalDeadlineSec)
                append(",\"lastEventSec\":").append(entry.lastEventSec)
                append('}')
            }
            append("]}")
        }
        val exDecode = assertThrows(IAPRetryNotificationException::class.java) {
            IAPRetryNotificationQueue.decodeJson(brokenJson)
        }
        assertEquals(IAPRetryNotificationError.INVALID_QUEUE, exDecode.error)
    }

    // endregion

    // region Quiet hours and budget (ported from iOS)

    @Test
    fun quietHoursCrossMidnightAtTheirEdges() {
        val quiet = (0L..23L).filter { hour -> Engine.isQuietHour(hour) }
        assertEquals(listOf(0L, 1L, 2L, 3L, 4L, 5L, 6L, 7L, 22L, 23L), quiet)
        val afternoon = IAPRetryNotificationQuietHours(startHour = 13, endHour = 15)
        assertEquals(listOf(13L, 14L), (0L..23L).filter { hour -> Engine.isQuietHour(hour, quietHours = afternoon) })
        val none = IAPRetryNotificationQuietHours(startHour = 6, endHour = 6)
        assertTrue((0L..23L).all { hour -> !Engine.isQuietHour(hour, quietHours = none) })
        assertThrows(IAPRetryNotificationException::class.java) { Engine.isQuietHour(24) }
        assertThrows(IAPRetryNotificationException::class.java) {
            Engine.isQuietHour(3, quietHours = IAPRetryNotificationQuietHours(startHour = -1, endHour = 8))
        }
        assertEquals(30_900L, Engine.secondsUntilQuietDelivery(84_600))
        assertEquals(29_100L, Engine.secondsUntilQuietDelivery(0))
        assertEquals(301L, Engine.secondsUntilQuietDelivery(28_799))
    }

    @Test
    fun aMapPackFinishingAt2330IsDroppedAndAt0600Deferred() {
        val late = decide(IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE, secondOfDay = 84_600, now = 84_600)
        assertEquals(IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.DISCARDED_EXPIRED, null), late)
        val early = decide(IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE, secondOfDay = 21_600, now = 21_600)
        assertEquals(
            IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.DEFERRED_UNTIL_QUIET_END, 29_100),
            early,
        )
        // 03:55 waits 4 h 10 min (past 4 h): dropped; 04:05 waits exactly 4 h: kept.
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.DISCARDED_EXPIRED,
            decide(IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE, secondOfDay = 14_100, now = 14_100).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.DEFERRED_UNTIL_QUIET_END,
            decide(IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE, secondOfDay = 14_700, now = 14_700).outcome,
        )
        val reminder = decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 84_600, now = 84_600)
        assertEquals(115_500L, reminder.deliverAtSec)
    }

    @Test
    fun foregroundPlayShowsAnInAppHintAndUsesNoQuota() {
        val playing = decide(
            IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE,
            secondOfDay = 84_600,
            now = 84_600,
            foreground = true,
            authorized = false,
            sent = listOf(84_000),
        )
        assertEquals(
            IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.IN_APP_BANNER_ONLY, 84_600),
            playing,
        )
    }

    @Test
    fun onlyOneNotificationInAnyTwentyFourHours() {
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_ROLLING_CAP,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 36_000, now = 90_000, sent = listOf(86_400)).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_ROLLING_CAP,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 36_000, now = 172_799, sent = listOf(86_400)).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.DELIVER_NOW,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 36_000, now = 172_800, sent = listOf(86_400)).outcome,
        )
        // Counted at the delivery time: deferred to 08:05, a day after the last one.
        val deferred = decide(
            IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE,
            secondOfDay = 21_600,
            now = 167_300,
            sent = listOf(86_400),
        )
        assertEquals(
            IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.DEFERRED_UNTIL_QUIET_END, 174_800),
            deferred,
        )
    }

    @Test
    fun purchaseNudgesNeverShowAndOptInIsRequired() {
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_PROMOTIONAL,
            decide(IAPRetryNotificationKind.PURCHASE_PROMOTION, secondOfDay = 36_000, now = 36_000).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_PROMOTIONAL,
            decide(IAPRetryNotificationKind.PURCHASE_PROMOTION, secondOfDay = 36_000, now = 36_000, foreground = true).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_NOT_OPTED_IN,
            decide(IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE, secondOfDay = 36_000, now = 36_000, optedIn = false).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.REJECTED_NOT_AUTHORIZED,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 36_000, now = 36_000, authorized = false).outcome,
        )
    }

    @Test
    fun invalidNotificationInputIsRefused() {
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.INVALID_INPUT,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 86_400, now = 36_000).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.INVALID_INPUT,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = -1, now = 36_000).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.INVALID_INPUT,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 0, now = -1).outcome,
        )
        assertEquals(
            IAPRetryNotificationDeliveryOutcome.INVALID_INPUT,
            decide(IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER, secondOfDay = 0, now = 10, sent = listOf(11)).outcome,
        )
        val badHours = IAPRetryNotificationDeliveryContext(
            kind = IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER,
            nowSec = 0,
            localSecondOfDay = 0,
            isForeground = false,
            playerOptedIn = true,
            systemAuthorized = true,
            previousDeliveriesSec = emptyList(),
            quietHours = IAPRetryNotificationQuietHours(startHour = 22, endHour = 24),
        )
        assertEquals(IAPRetryNotificationDeliveryOutcome.INVALID_INPUT, Engine.decideDelivery(badHours).outcome)
    }

    // endregion

    // region Permission gate (ported from iOS)

    @Test
    fun firstLaunchAsksForNoPermission() {
        assertEquals(
            IAPRetryNotificationPermissionVerdict.NO_OPT_IN_YET,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = 0, reminder = false, declined = null, now = 0),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.ALLOW_PRE_PROMPT,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = 1, reminder = false, declined = null, now = 600),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.ALLOW_PRE_PROMPT,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = 0, reminder = true, declined = null, now = 600),
        )
    }

    @Test
    fun theCooldownAfterLaterIsFourteenDays() {
        val fourteenDays = 14L * 86_400L
        assertEquals(
            IAPRetryNotificationPermissionVerdict.PRE_PROMPT_COOLDOWN,
            permission(
                IAPRetryNotificationSystemStatus.NOT_DETERMINED,
                downloads = 1,
                reminder = false,
                declined = 0,
                now = fourteenDays - 1,
            ),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.ALLOW_PRE_PROMPT,
            permission(
                IAPRetryNotificationSystemStatus.NOT_DETERMINED,
                downloads = 1,
                reminder = false,
                declined = 0,
                now = fourteenDays,
            ),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.SYSTEM_DENIED_SETTINGS_HINT_ONLY,
            permission(IAPRetryNotificationSystemStatus.DENIED, downloads = 1, reminder = true, declined = null, now = 0),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.ALREADY_AUTHORIZED,
            permission(IAPRetryNotificationSystemStatus.AUTHORIZED, downloads = 0, reminder = false, declined = null, now = 0),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.INVALID_INPUT,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = -1, reminder = false, declined = null, now = 0),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.INVALID_INPUT,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = 1, reminder = false, declined = 10, now = 5),
        )
        assertEquals(
            IAPRetryNotificationPermissionVerdict.INVALID_INPUT,
            permission(IAPRetryNotificationSystemStatus.NOT_DETERMINED, downloads = 1, reminder = false, declined = null, now = -1),
        )
    }

    // endregion

    // region Extra boundary & 64-bit checks

    @Test
    fun additionalQueueTransitionsAnd64BitBoundaries() {
        // Ask to Buy receiving permanent verification failure transitions to abandonedPermanentFailure.
        val queue = IAPRetryNotificationQueue()
        queue.enqueue(500, IAPRetryNotificationContext.PENDING_PARENT_APPROVAL, nowSec = 10)
        val abandoned = queue.recordFailure(500, IAPRetryNotificationContext.PERMANENT_VERIFICATION_FAILURE, nowSec = 20)
        assertEquals(IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE, abandoned.phase)

        // Manual restore on a scheduled entry resets window and attempts.
        val q2 = IAPRetryNotificationQueue()
        val futureBase = 5_000_000_000L
        q2.enqueue(501, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = futureBase)
        q2.recordFailure(501, IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT, nowSec = futureBase + 15)
        assertEquals(1L, q2.entry(501)?.attemptsInWindow)
        val restored = q2.manualRestore(501, nowSec = futureBase + 20)
        assertEquals(0L, restored.attemptsInWindow)
        assertEquals(futureBase + 20, restored.windowStartSec)
        assertEquals(futureBase + 20, restored.nextAttemptAtSec)

        // Manual restore on resolved or expired leaves phase intact.
        q2.recordSuccess(501, nowSec = futureBase + 25)
        assertEquals(IAPRetryNotificationRetryPhase.RESOLVED, q2.manualRestore(501, nowSec = futureBase + 30).phase)

        // Queue invariant validation rejects missing nextAttemptAtSec for scheduled and missing deadline for awaitingApproval.
        val badScheduled = IAPRetryNotificationQueueEntry(
            transactionKey = 1,
            context = IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT,
            phase = IAPRetryNotificationRetryPhase.SCHEDULED,
            attemptsInWindow = 0,
            windowStartSec = 0,
            nextAttemptAtSec = null,
            approvalDeadlineSec = null,
            lastEventSec = 0,
        )
        assertThrows(IAPRetryNotificationException::class.java) { IAPRetryNotificationQueue(listOf(badScheduled)) }
        val badApproval = badScheduled.copy(
            context = IAPRetryNotificationContext.PENDING_PARENT_APPROVAL,
            phase = IAPRetryNotificationRetryPhase.AWAITING_APPROVAL,
        )
        assertThrows(IAPRetryNotificationException::class.java) { IAPRetryNotificationQueue(listOf(badApproval)) }
        assertEquals(0L, Engine.expirySec(IAPRetryNotificationKind.PURCHASE_PROMOTION))
        assertEquals("X|err=invalidScript", Engine.run("X", "unknownOp"))
    }

    // endregion

    // region Cross-platform zero-drift checks against original Swift files

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()
    private fun upper(name: String) = name
        .replace(Regex("([a-z0-9])([A-Z])"), "$1_$2")
        .replace("ROLLING24H", "ROLLING_24H")
        .uppercase()
        .replace("ROLLING24H", "ROLLING_24H")
    private fun typeHere(name: String): Class<*> = Class.forName("${javaClass.packageName}.$name")
    private fun rawValue(value: Any): String = value.javaClass.getMethod("getRawValue").invoke(value) as String

    private val specSwift = repository("Sources/GamePresentation/AppStoreIAPRetryNotificationSpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/AppStoreIAPRetryNotificationEngine.swift")
    private val iosTestsSwift = repository("Tests/GamePresentationStandaloneTests/AppStoreIAPRetryNotificationTests.swift")
    private val decision1560 = repository("docs/decisions/1560.md")
    private val pythonAudit = repository("tools/ui-checks/appstore_iap_retry_notification_audit.py")

    @Test
    fun everyIosTestIsPortedByName() {
        val ios = all("""func test(\w+)\(""", iosTestsSwift).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(21, ios.size)
        assertEquals(emptyList<String>(), ios - here)
    }

    @Test
    fun decision1560TextMatchesStandardCasesAndPinVerbatim() {
        assertTrue(decision1560.startsWith("### 1560. "))
        val block = decision1560.substringAfter("```text\n").substringBefore("```").trimEnd('\n')
        val lines = block.split('\n')
        assertEquals(Spec.standardAuditCases.map { it.expected }, lines)
        assertEquals(Spec.EXPECTED_LINES_FNV1A64, Engine.fnv1a64(lines.joinToString("\n")))
        assertTrue(Spec.EXPECTED_LINES_FNV1A64.toString(16).uppercase() in decision1560)
    }

    @Test
    fun everySwiftConstantAndPinMatchesKotlinSpec() {
        val swiftLets = all("""(?m)^    public static let (\w+) = (\d+)$""", specSwift)
            .associate { (name, value) -> upper(name) to value.toLong() }
        val kotlinConsts = Spec.javaClass.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && it.type == Long::class.java && it.name != "EXPECTED_LINES_FNV1A64" }
            .associate { it.name to it.getLong(null) }
        assertEquals(15, swiftLets.size)
        assertEquals(swiftLets, kotlinConsts)

        val swiftPinHex = Regex("""expectedLinesFNV1a64: UInt64 = 0x([0-9A-Fa-f_]+)""")
            .find(specSwift)!!.groupValues[1].replace("_", "")
        assertEquals(swiftPinHex.toULong(16), Spec.EXPECTED_LINES_FNV1A64)
    }

    @Test
    fun everySwiftEnumAndStructMatchesKotlinInExactOrder() {
        val swiftEnums = all("""(?ms)^public enum (\w+): String,[^{]*\{(.*?)^}""", specSwift + engineSwift)
        assertEquals(8, swiftEnums.size)
        for ((name, body) in swiftEnums) {
            val cases = all("""(?m)^    case (\w+)$""", body).map { (c) -> c }
            val here = typeHere(name).enumConstants!!
            assertEquals(name, cases, here.map { rawValue(it) })
            assertEquals(name, cases.map(::upper), here.map { (it as Enum<*>).name })
        }

        val swiftStructs = all("""(?ms)^public struct (\w+):[^{]*\{(.*?)^}""", specSwift)
        assertEquals(8, swiftStructs.size)
        for ((name, body) in swiftStructs) {
            val stored = all("""(?m)^    public var (\w+): (\S+)$""", body).map { (field, type) ->
                field to when {
                    type == "Int" -> "long"
                    type == "Int?" -> "Long"
                    type == "Bool" -> "boolean"
                    type.startsWith("[") -> "List"
                    else -> type.removeSuffix("?")
                }
            }
            val kotlinFields = typeHere(name).declaredFields
                .filter { !Modifier.isStatic(it.modifiers) }
                .map { it.name to it.type.simpleName }
            assertEquals(name, stored, kotlinFields)
        }
    }

    @Test
    fun everySwiftPendingAssumptionScenarioAndAuditCaseMatchesKotlin() {
        val swiftPending = all(
            """IAPRetryNotificationPendingAssumption\(key: "(\w+)", basis: \.(\w+), value: "([^"]*)", note: "([^"]*)"\)""",
            specSwift,
        )
        assertEquals(16, swiftPending.size)
        assertEquals(
            swiftPending,
            Spec.pendingAssumptions.map { listOf(it.key, it.basis.rawValue, it.value, it.note) },
        )

        val swiftScenarios = all(
            """IAPRetryNotificationScenario\(id: "(S\d\d)", title: "([^"]*)", caseIDs: \[([^\]]*)\]\)""",
            specSwift,
        ).map { (id, title, rawIDs) ->
            listOf(id, title, all(""""(C\d\d)"""", rawIDs).joinToString(",") { it[0] })
        }
        assertEquals(12, swiftScenarios.size)
        assertEquals(
            swiftScenarios,
            Spec.standardScenarios.map { listOf(it.id, it.title, it.caseIDs.joinToString(",")) },
        )

        val swiftCases = all(
            """(?s)IAPRetryNotificationAuditCase\(\s*id: "(C\d\d)",\s*script: "([^"]*)",\s*expected: "([^"]*)"\s*\)""",
            specSwift,
        )
        assertEquals(16, swiftCases.size)
        assertEquals(swiftCases, Spec.standardAuditCases.map { listOf(it.id, it.script, it.expected) })
    }

    @Test
    fun pythonAuditConstantsMatchKotlinSpec() {
        fun extractDict(name: String): Map<String, Long> {
            val block = pythonAudit.substringAfter("$name = {").substringBefore("}")
            return all(""""(\w+)": (\d+)""", block).associate { (k, v) -> upper(k) to v.toLong() }
        }
        val combined = extractDict("EXACT_MATH") + extractDict("GAME_DEFAULTS")
        val kotlinConsts = Spec.javaClass.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && it.type == Long::class.java && it.name != "EXPECTED_LINES_FNV1A64" }
            .associate { it.name to it.getLong(null) }
        assertEquals(15, combined.size)
        assertEquals(combined, kotlinConsts)
    }

    /**
     * FNV-1a 64 hash locks on comment- and whitespace-stripped Swift sources.
     * When iOS changes, port the change to Kotlin and then update the lock here.
     */
    @Test
    fun swiftSourceHashLocksMatch() {
        fun lock(swift: String): String {
            val stripped = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
            return Engine.fnv1a64(stripped).toString(16)
        }
        assertEquals(
            "AppStoreIAPRetryNotificationSpec.swift changed: port to Kotlin, then update this lock",
            "f6122bf8ff67fd4e",
            lock(specSwift),
        )
        assertEquals(
            "AppStoreIAPRetryNotificationEngine.swift changed: port to Kotlin, then update this lock",
            "d2e837125791b29f",
            lock(engineSwift),
        )
    }

    @Test
    fun bothKotlinFilesArePureIntegerKotlinWithoutCollisionsOrPlatformDependencies() {
        val entitlementNames = all("""(?m)^(?:enum class|data class|sealed interface|class|interface|object) (\w+)""", StringsAndWiringTestSources.source("EntitlementContract.kt"))
            .map { it[0] }.toSet()
        for (file in listOf("AppStoreIAPRetryNotificationSpec.kt", "AppStoreIAPRetryNotificationEngine.kt")) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex("//.*"), "")
            val imports = all("""(?m)^import (\S+)""", code).map { it[0] }
            assertEquals(file, emptyList<String>(), imports.filterNot { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse(
                file,
                Regex("""\b(android|androidx|java|javax)\.|\b(Float|Double)\b|currentTimeMillis|nanoTime|Instant\.now""").containsMatchIn(code),
            )
            val declared = all("""(?m)^(?:enum class|data class|sealed interface|class|interface|object) (\w+)""", code)
                .map { it[0] }.toSet()
            assertEquals(file, emptySet<String>(), declared intersect entitlementNames)
        }
    }

    // endregion

    // Helpers

    private fun decide(
        kind: IAPRetryNotificationKind,
        secondOfDay: Long,
        now: Long,
        foreground: Boolean = false,
        optedIn: Boolean = true,
        authorized: Boolean = true,
        sent: List<Long> = emptyList(),
    ): IAPRetryNotificationDeliveryDecision = Engine.decideDelivery(
        IAPRetryNotificationDeliveryContext(
            kind = kind,
            nowSec = now,
            localSecondOfDay = secondOfDay,
            isForeground = foreground,
            playerOptedIn = optedIn,
            systemAuthorized = authorized,
            previousDeliveriesSec = sent,
        ),
    )

    private fun permission(
        status: IAPRetryNotificationSystemStatus,
        downloads: Long,
        reminder: Boolean,
        declined: Long?,
        now: Long,
    ): IAPRetryNotificationPermissionVerdict = Engine.evaluatePermission(
        IAPRetryNotificationPermissionContext(
            systemStatus = status,
            activeBackgroundMapDownloads = downloads,
            reminderToggleOn = reminder,
            lastPrePromptDeclinedAtSec = declined,
            nowSec = now,
        ),
    )
}
