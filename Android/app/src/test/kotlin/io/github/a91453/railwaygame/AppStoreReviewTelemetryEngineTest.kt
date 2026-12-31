package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.AppStoreReviewTelemetryEngine as Engine
import io.github.a91453.railwaygame.AppStoreReviewTelemetryRegistry as Registry

/**
 * Decision 2106: Android 1:1 port of iOS decision 1526
 * (`Tests/GamePresentationTests/AppStoreReviewTelemetryTests.swift`), plus
 * additional 64-bit / firewall edge cases and cross-platform zero-drift checks
 * that read the original Swift spec, Swift engine, decision 1526 and Python
 * audit directly.
 */
class AppStoreReviewTelemetryEngineTest {
    private val now = 100_000_000L
    private val day = Registry.SECONDS_PER_DAY
    private val hour = Registry.SECONDS_PER_HOUR

    // Helpers

    private fun context(
        nowSeconds: Long = now,
        version: Long = 2,
        history: List<AppStoreReviewPromptRecord> = emptyList(),
        tutorial: AppStoreReviewTutorialState = AppStoreReviewTutorialState.COMPLETED,
        arrivals: Long = 0,
        crashAt: Long? = null,
        deadlocks: Long = 0,
        negative: Boolean = false,
        minutes: Long = 60,
        moment: AppStoreReviewPositiveMoment? = AppStoreReviewPositiveMoment(
            AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH,
            920,
        ),
    ) = AppStoreReviewPromptContext(
        nowSeconds = nowSeconds,
        appMajorVersion = version,
        history = history,
        tutorial = tutorial,
        arrivalsSinceTutorialSkip = arrivals,
        lastCrashOrRescueAtSeconds = crashAt,
        activeDeadlockCount = deadlocks,
        balanceBelowZero = negative,
        playedMinutes = minutes,
        moment = moment,
    )

    private fun record(daysAgo: Long, seconds: Long = 0, version: Long = 1) =
        AppStoreReviewPromptRecord(atSeconds = now - daysAgo * day - seconds, appMajorVersion = version)

    private fun verdict(context: AppStoreReviewPromptContext): Pair<AppStoreReviewPromptVerdict, AppStoreReviewPromptReason> {
        val decision = Engine.evaluatePrompt(context)
        return decision.verdict to decision.reason
    }

    private fun event(name: String, fields: List<Pair<String, String>>) =
        AppStoreReviewTelemetryEvent(name, fields.map { (k, v) -> AppStoreReviewTelemetryField(k, v) })

    private val sample: AppStoreReviewTelemetryEvent
        get() = event("frame_bucket_sample", listOf("frame_bucket_ms" to "16", "device_tier" to "mid"))

    private fun optedIn(): AppStoreReviewTelemetryQueue {
        val queue = AppStoreReviewTelemetryQueue()
        assertTrue(queue.apply(AppStoreReviewTelemetryConsentAction.PRESENT_NOTICE))
        assertTrue(queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT))
        return queue
    }

    // region The registry (ported from iOS)

    @Test
    fun constantsMatchStaticLetsAndSources() {
        assertEquals(Registry.constants.size, Registry.constants.map { it.id }.toSet().size)
        assertEquals(3L, Registry.constant("maxPromptsPerRollingYear")?.value)
        assertEquals(AppStoreReviewTelemetrySourceLevel.EXACT_MATH, Registry.constant("maxPromptsPerRollingYear")?.source)
        assertEquals(365L, Registry.constant("rollingYearDays")?.value)
        assertEquals(45L, Registry.constant("minCooldownDaysBetweenPrompts")?.value)
        assertEquals(1L, Registry.constant("maxPromptsPerAppVersion")?.value)
        assertEquals(72L, Registry.constant("recentCrashWithinHours")?.value)
        for (id in listOf(
            "recentCrashWithinHours", "minPlayMinutesBeforePrompt", "onTimeBreakthroughPermille",
            "stableNoDeadlockSeconds", "telemetryBatchSize", "maxEventsPerDay", "maxBytesPerDay",
        )) {
            assertEquals(id, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, Registry.constant(id)?.source)
        }
        assertEquals(
            Registry.UUID_LENGTH,
            (Registry.uuidGroupLengths.sum() + Registry.uuidGroupLengths.size - 1).toLong(),
        )
    }

    @Test
    fun registryIsConsistent() {
        assertEquals(emptyList<String>(), Engine.selfCheckProblems())
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.promptCases.size + Registry.telemetryCases.size)
        assertEquals(
            listOf("region_id", "milestone_tier", "frame_bucket_ms", "device_tier", "app_version", "language_code"),
            Registry.fieldRules.map { it.key },
        )
        for (key in listOf(
            "user_id", "apple_id", "email", "ip_address", "idfa", "idfv",
            "device_name", "latitude", "longitude", "save_raw_payload", "serial",
        )) {
            assertTrue(key, key in Registry.forbiddenKeys)
        }
        for (scenario in Registry.scenarios) {
            assertTrue(scenario.id, scenario.guideline in listOf("5.1.1", "5.1.2", "5.6.1"))
        }
    }

    // endregion

    // region Review request limits (ported from iOS)

    @Test
    fun rollingYearAllowsThreeAndBlocksTheFourth() {
        val two = listOf(record(daysAgo = 300, version = 1), record(daysAgo = 200, version = 2))
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, verdict(context(version = 4, history = two)).first)
        val three = two + record(daysAgo = 100, version = 3)
        assertEquals(AppStoreReviewPromptReason.ROLLING_YEAR_QUOTA, verdict(context(version = 4, history = three)).second)
        // The oldest exactly 365 days ago has left the window.
        val aged = listOf(record(daysAgo = 365, version = 1), record(daysAgo = 200, version = 2), record(daysAgo = 100, version = 3))
        val decision = Engine.evaluatePrompt(context(version = 4, history = aged))
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, decision.verdict)
        assertEquals(2L, decision.yearPrompts)
        // One second inside the window still counts.
        val inside = listOf(AppStoreReviewPromptRecord(atSeconds = now - 365 * day + 1, appMajorVersion = 1)) + aged.drop(1)
        assertEquals(AppStoreReviewPromptReason.ROLLING_YEAR_QUOTA, verdict(context(version = 4, history = inside)).second)
    }

    @Test
    fun cooldownBlocks44DaysAndAllows45() {
        assertEquals(AppStoreReviewPromptReason.COOLDOWN, verdict(context(history = listOf(record(daysAgo = 44)))).second)
        assertEquals(
            AppStoreReviewPromptReason.COOLDOWN,
            verdict(context(history = listOf(record(daysAgo = 44, seconds = day - 1)))).second,
        )
        val decision = Engine.evaluatePrompt(context(history = listOf(record(daysAgo = 45))))
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, decision.verdict)
        assertEquals(45L, decision.daysSinceLast)
    }

    @Test
    fun oneRequestPerMajorVersion() {
        assertEquals(
            AppStoreReviewPromptReason.APP_VERSION_LIMIT,
            verdict(context(version = 2, history = listOf(record(daysAgo = 120, version = 2)))).second,
        )
        assertEquals(
            AppStoreReviewPromptVerdict.PROMPT,
            verdict(context(version = 3, history = listOf(record(daysAgo = 120, version = 2)))).first,
        )
    }

    // endregion

    // region Silent guards (ported from iOS)

    @Test
    fun crashGuard71HoursMutes72Allows() {
        assertEquals(AppStoreReviewPromptReason.RECENT_CRASH, verdict(context(crashAt = now - 71 * hour)).second)
        assertEquals(AppStoreReviewPromptReason.RECENT_CRASH, verdict(context(crashAt = now - 72 * hour + 1)).second)
        val decision = Engine.evaluatePrompt(context(crashAt = now - 72 * hour))
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, decision.verdict)
        assertEquals(72L, decision.hoursSinceCrash)
    }

    @Test
    fun deadlockDebtAndTutorialGuards() {
        val guarded = listOf(
            context(deadlocks = 1) to AppStoreReviewPromptReason.ACTIVE_DEADLOCK,
            context(negative = true) to AppStoreReviewPromptReason.NEGATIVE_BALANCE,
            context(tutorial = AppStoreReviewTutorialState.IN_PROGRESS) to AppStoreReviewPromptReason.TUTORIAL_INCOMPLETE,
            context(tutorial = AppStoreReviewTutorialState.SKIPPED, arrivals = 2) to AppStoreReviewPromptReason.TUTORIAL_SKIP_WARMUP,
        )
        for ((guardedContext, reason) in guarded) {
            val decision = Engine.evaluatePrompt(guardedContext)
            assertEquals(reason.rawValue, AppStoreReviewPromptVerdict.SUPPRESSED, decision.verdict)
            assertEquals(reason, decision.reason)
        }
        assertEquals(
            AppStoreReviewPromptVerdict.PROMPT,
            verdict(context(tutorial = AppStoreReviewTutorialState.SKIPPED, arrivals = 3)).first,
        )
    }

    @Test
    fun guardsAreReportedBeforeLimits() {
        val full = listOf(record(daysAgo = 300, version = 1), record(daysAgo = 200, version = 2), record(daysAgo = 10, version = 3))
        assertEquals(
            AppStoreReviewPromptReason.ACTIVE_DEADLOCK,
            verdict(context(version = 3, history = full, deadlocks = 1)).second,
        )
        assertEquals(AppStoreReviewPromptReason.ROLLING_YEAR_QUOTA, verdict(context(version = 3, history = full)).second)
    }

    @Test
    fun positiveMomentThresholds() {
        assertEquals(AppStoreReviewPromptReason.PLAY_TIME_BELOW_MINIMUM, verdict(context(minutes = 24)).second)
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, verdict(context(minutes = 25)).first)
        assertEquals(AppStoreReviewPromptReason.NO_POSITIVE_MOMENT, verdict(context(moment = null)).second)
        val cases = listOf(
            Triple(AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH, 899L, 900L),
            Triple(AppStoreReviewPositiveMomentKind.REGION_MILESTONE, 0L, 1L),
            Triple(AppStoreReviewPositiveMomentKind.STABLE_NO_DEADLOCK, 599L, 600L),
        )
        for ((kind, below, at) in cases) {
            assertEquals(
                kind.rawValue,
                AppStoreReviewPromptReason.MOMENT_BELOW_THRESHOLD,
                verdict(context(moment = AppStoreReviewPositiveMoment(kind, below))).second,
            )
            assertEquals(
                kind.rawValue,
                AppStoreReviewPromptVerdict.PROMPT,
                verdict(context(moment = AppStoreReviewPositiveMoment(kind, at))).first,
            )
        }
    }

    @Test
    fun invalidContextsThrow() {
        assertThrows(AppStoreReviewTelemetryError.InvalidContext::class.java) {
            Engine.evaluatePrompt(context(history = listOf(AppStoreReviewPromptRecord(atSeconds = now + 1, appMajorVersion = 1))))
        }
        assertThrows(AppStoreReviewTelemetryError.InvalidContext::class.java) {
            Engine.evaluatePrompt(context(crashAt = now + 1))
        }
        assertThrows(AppStoreReviewTelemetryError.InvalidContext::class.java) {
            Engine.evaluatePrompt(context(version = 0))
        }
        assertThrows(AppStoreReviewTelemetryError.InvalidContext::class.java) {
            Engine.evaluatePrompt(context(deadlocks = -1))
        }
    }

    // endregion

    // region Consent (ported from iOS)

    @Test
    fun defaultIsUndecidedAndSendsNothing() {
        val queue = AppStoreReviewTelemetryQueue()
        assertEquals(AppStoreReviewTelemetryConsentState.UNDECIDED, queue.consent)
        assertEquals(AppStoreReviewTelemetryOutcome.DroppedNoConsent, queue.submit(sample, atSeconds = 0))
        assertEquals(emptyList<AppStoreReviewTelemetryEvent>(), queue.flush())
        assertEquals(0, queue.pending.size)
        assertEquals(0L, queue.transmitted)
        // Not even inspected: an identifier before consent is not counted as one.
        assertEquals(
            AppStoreReviewTelemetryOutcome.DroppedNoConsent,
            queue.submit(event("frame_bucket_sample", listOf("idfv" to "x")), atSeconds = 0),
        )
        assertEquals(0L, queue.rejectedPII)
        assertEquals(2L, queue.droppedNoConsent)
    }

    @Test
    fun acceptNeedsTheNoticeFirst() {
        val queue = AppStoreReviewTelemetryQueue()
        assertFalse(queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT))
        assertEquals(AppStoreReviewTelemetryConsentState.UNDECIDED, queue.consent)
        assertFalse(queue.apply(AppStoreReviewTelemetryConsentAction.REVOKE))
        queue.apply(AppStoreReviewTelemetryConsentAction.DECLINE)
        assertEquals(AppStoreReviewTelemetryConsentState.DECLINED, queue.consent)
        assertFalse(queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT))
        queue.apply(AppStoreReviewTelemetryConsentAction.PRESENT_NOTICE)
        assertTrue(queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT))
        assertEquals(AppStoreReviewTelemetryConsentState.OPTED_IN, queue.consent)
    }

    @Test
    fun withdrawingEmptiesTheQueueAtOnce() {
        for (action in listOf(AppStoreReviewTelemetryConsentAction.REVOKE, AppStoreReviewTelemetryConsentAction.DECLINE)) {
            val queue = optedIn()
            repeat(5) { assertEquals(AppStoreReviewTelemetryOutcome.Queued, queue.submit(sample, atSeconds = 0)) }
            assertTrue(queue.apply(action))
            assertEquals(AppStoreReviewTelemetryConsentState.REVOKED, queue.consent)
            assertEquals(0, queue.pending.size)
            assertEquals(5L, queue.purged)
            assertFalse(queue.noticeShown)
            assertEquals(emptyList<AppStoreReviewTelemetryEvent>(), queue.flush())
            assertEquals(AppStoreReviewTelemetryOutcome.DroppedNoConsent, queue.submit(sample, atSeconds = 0))
            assertFalse("consenting again needs the notice again", queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT))
        }
    }

    // endregion

    // region Whitelist and firewall (ported from iOS)

    @Test
    fun whitelistedCoarseMetricsPass() {
        val events = listOf(
            event("session_started", listOf("app_version" to "1.0.0", "language_code" to "ja", "device_tier" to "high")),
            event("region_milestone_reached", listOf("region_id" to "kansai-loop", "milestone_tier" to "9")),
            event("frame_bucket_sample", listOf("frame_bucket_ms" to "100", "device_tier" to "low")),
            event("tutorial_finished", listOf("app_version" to "1.2", "device_tier" to "mid")),
            event("review_prompt_shown", listOf("app_version" to "2")),
        )
        for (item in events) assertNull(item.name, Engine.inspect(item))
        val queue = optedIn()
        for (item in events) assertEquals(AppStoreReviewTelemetryOutcome.Queued, queue.submit(item, atSeconds = 0))
        assertEquals(5, queue.flush().size)
        assertEquals(events.sumOf { Engine.encodedBytes(it) }, queue.transmittedBytes)
    }

    @Test
    fun forbiddenKeysDropTheWholePacket() {
        for (key in Registry.forbiddenKeys + listOf("User-ID", "IDFV", "contact_email", "gps_lat", "Device Name", "client_ip")) {
            val packet = event("frame_bucket_sample", listOf("frame_bucket_ms" to "16", key to "x"))
            val result = Engine.inspect(packet)
            assertTrue("$key was not refused", result is AppStoreReviewTelemetryOutcome.RejectedPII)
            assertEquals(key, AppStoreReviewPIIRule.FORBIDDEN_KEY, (result as AppStoreReviewTelemetryOutcome.RejectedPII).rule)
        }
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedPII(key = "redacted", rule = AppStoreReviewPIIRule.FORBIDDEN_KEY),
            Engine.inspect(event("frame_bucket_sample", listOf("Device Name" to "x"))),
        )
    }

    @Test
    fun valuePatternsAreRefused() {
        val values = listOf(
            "player@example.com" to AppStoreReviewPIIRule.EMAIL_LIKE,
            "10.0.0.1" to AppStoreReviewPIIRule.IPV4_LIKE,
            "ip-192.168.1.20-x" to AppStoreReviewPIIRule.IPV4_LIKE,
            "6F9619FF-8B86-D011-B42D-00C04FC964FF" to AppStoreReviewPIIRule.UUID_LIKE,
            "6f9619ff-8b86-d011-b42d-00c04fc964ff" to AppStoreReviewPIIRule.UUID_LIKE,
            "25.047800" to AppStoreReviewPIIRule.COORDINATE_LIKE,
            "-121.5654" to AppStoreReviewPIIRule.COORDINATE_LIKE,
            "0912345678" to AppStoreReviewPIIRule.LONG_DIGIT_RUN,
        )
        for ((value, rule) in values) {
            assertEquals(
                value,
                AppStoreReviewTelemetryOutcome.RejectedPII(key = "region_id", rule = rule),
                Engine.inspect(event("region_milestone_reached", listOf("region_id" to value))),
            )
        }
        assertNull(Engine.patternRule("1.0.0".encodeToByteArray()))
        assertNull(Engine.patternRule("256.1.1.1".encodeToByteArray()))
        assertNull(Engine.patternRule("25.047".encodeToByteArray()))
        assertNull(Engine.patternRule("12345678".encodeToByteArray()))
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedPII(key = "redacted", rule = AppStoreReviewPIIRule.EMAIL_LIKE),
            Engine.inspect(event("session_started", listOf("taro@example.com" to "1"))),
        )
    }

    @Test
    fun unlistedAndInvalidFieldsAreRefused() {
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedUnlistedEvent,
            Engine.inspect(event("player_profile", listOf("device_tier" to "mid"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedUnlistedField(key = "region_id"),
            Engine.inspect(event("session_started", listOf("region_id" to "taipei"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedUnlistedField(key = "redacted"),
            Engine.inspect(event("session_started", listOf("Player Label" to "x"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedInvalid(key = "device_tier"),
            Engine.inspect(event("session_started", listOf("device_tier" to "ultra"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedInvalid(key = "device_tier"),
            Engine.inspect(event("session_started", listOf("device_tier" to "mid", "device_tier" to "low"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedInvalid(key = "milestone_tier"),
            Engine.inspect(event("region_milestone_reached", listOf("milestone_tier" to "01"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedInvalid(key = "region_id"),
            Engine.inspect(event("region_milestone_reached", listOf("region_id" to "Taipei"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedPII(key = "app_version", rule = AppStoreReviewPIIRule.IPV4_LIKE),
            Engine.inspect(event("session_started", listOf("app_version" to "1.2.3.4"))),
        )
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedInvalid(key = "app_version"),
            Engine.inspect(event("session_started", listOf("app_version" to "1.2.3a"))),
        )
        val seven = (0 until 7).map { "device_tier" to "mid$it" }
        assertEquals(AppStoreReviewTelemetryOutcome.RejectedOversized, Engine.inspect(event("session_started", seven)))
        val queue = optedIn()
        assertEquals(
            "rejectedPII:latitude:forbiddenKey",
            queue.submit(event("session_started", listOf("app_version" to "1.0.0", "latitude" to "25.0478")), atSeconds = 0).text,
        )
        assertEquals(0, queue.pending.size)
        assertEquals(1L, queue.rejectedPII)
    }

    // endregion

    // region Caps and batches (ported from iOS)

    @Test
    fun dailyEventAndByteCaps() {
        val queue = optedIn()
        repeat(Registry.MAX_EVENTS_PER_DAY.toInt()) {
            assertEquals(AppStoreReviewTelemetryOutcome.Queued, queue.submit(sample, atSeconds = day))
        }
        assertEquals(AppStoreReviewTelemetryOutcome.DroppedDailyEventCap, queue.submit(sample, atSeconds = 2 * day - 1))
        assertEquals("a new day starts again", AppStoreReviewTelemetryOutcome.Queued, queue.submit(sample, atSeconds = 2 * day))

        val bytes = optedIn()
        val big = event(
            "region_milestone_reached",
            listOf("region_id" to "a".repeat(Registry.MAX_VALUE_BYTES.toInt()), "milestone_tier" to "1"),
        )
        val size = Engine.encodedBytes(big)
        val fits = Registry.MAX_BYTES_PER_DAY / size
        assertTrue(fits < Registry.MAX_EVENTS_PER_DAY)
        repeat(fits.toInt()) {
            assertEquals(AppStoreReviewTelemetryOutcome.Queued, bytes.submit(big, atSeconds = 0))
        }
        assertEquals(AppStoreReviewTelemetryOutcome.DroppedDailyByteCap, bytes.submit(big, atSeconds = 0))
        assertEquals(1L, bytes.droppedCap)
    }

    @Test
    fun withdrawnEventsStillCountAgainstTheDay() {
        val queue = optedIn()
        repeat(Registry.MAX_EVENTS_PER_DAY.toInt()) { queue.submit(sample, atSeconds = 0) }
        queue.apply(AppStoreReviewTelemetryConsentAction.REVOKE)
        queue.apply(AppStoreReviewTelemetryConsentAction.PRESENT_NOTICE)
        queue.apply(AppStoreReviewTelemetryConsentAction.ACCEPT)
        assertEquals(AppStoreReviewTelemetryOutcome.DroppedDailyEventCap, queue.submit(sample, atSeconds = 0))
    }

    @Test
    fun flushSendsAtMostOneBatch() {
        val queue = optedIn()
        repeat(Registry.TELEMETRY_BATCH_SIZE.toInt() + 5) { queue.submit(sample, atSeconds = 0) }
        assertEquals(Registry.TELEMETRY_BATCH_SIZE.toInt(), queue.flush().size)
        assertEquals(5, queue.flush().size)
        assertEquals(0, queue.flush().size)
        assertEquals(2L, queue.batches)
    }

    @Test
    fun scriptsRejectMalformedSteps() {
        for (script in listOf(
            "", "notice x", "clock -1", "clock abc", "send", "send*0 frame_bucket_sample",
            "send frame_bucket_sample =16", "jump",
        )) {
            assertThrows(script, AppStoreReviewTelemetryError.InvalidScript::class.java) {
                Engine.runScript(script)
            }
        }
    }

    // endregion

    // region The 16 reference cases & serialization (ported from iOS)

    @Test
    fun referenceCasesMatchTheRegistry() {
        assertEquals(Engine.expectedReferenceLines(), Engine.referenceLines())
        assertEquals(16, Engine.referenceLines().size)
    }

    @Test
    fun referenceCasesMatchTheDecisionTextVerbatim() {
        assertTrue(decision1526.startsWith("### 1526. "))
        val block = decision1526.substringAfter("```text\n").substringBefore("```").trimEnd('\n')
        assertEquals(Engine.referenceLines(), block.split('\n'))
    }

    @Test
    fun deterministicAndCodable() {
        assertEquals(Engine.referenceLines(), Engine.referenceLines())
        assertEquals(Registry.scenarios, Registry.scenarios.map { it.copy() })
        assertEquals(Registry.fieldRules, Registry.fieldRules.map { it.copy() })
        assertEquals(Registry.promptCases, Registry.promptCases.map { it.copy() })
        val queue = Engine.runScript(Registry.telemetryCases[1].script)
        assertEquals(queue, AppStoreReviewTelemetryCodec.decodeQueue(AppStoreReviewTelemetryCodec.encodeQueue(queue)))
        val pendingQueue = optedIn()
        pendingQueue.submit(sample, atSeconds = 86_400)
        assertEquals(
            pendingQueue,
            AppStoreReviewTelemetryCodec.decodeQueue(AppStoreReviewTelemetryCodec.encodeQueue(pendingQueue)),
        )
        val outcome = AppStoreReviewTelemetryOutcome.RejectedPII(key = "idfv", rule = AppStoreReviewPIIRule.FORBIDDEN_KEY)
        assertEquals(outcome, AppStoreReviewTelemetryCodec.decodeOutcome(AppStoreReviewTelemetryCodec.encodeOutcome(outcome)))
    }

    // endregion

    // region Extra boundary & 64-bit checks

    @Test
    fun allInvalidContextErrorsAnd64BitTimestamps() {
        fun assertInvalid(detail: String, ctx: AppStoreReviewPromptContext) {
            val ex = assertThrows(detail, AppStoreReviewTelemetryError.InvalidContext::class.java) {
                Engine.evaluatePrompt(ctx)
            }
            assertEquals(detail, ex.detail)
        }
        assertInvalid("negativeNow", context(nowSeconds = -1))
        assertInvalid("appMajorVersion", context(version = 0))
        assertInvalid("historyOutsideClock", context(history = listOf(AppStoreReviewPromptRecord(-1, 1))))
        assertInvalid("historyOutsideClock", context(history = listOf(AppStoreReviewPromptRecord(now + 1, 1))))
        assertInvalid("appMajorVersion", context(history = listOf(AppStoreReviewPromptRecord(now, 0))))
        assertInvalid("crashOutsideClock", context(crashAt = -1))
        assertInvalid("crashOutsideClock", context(crashAt = now + 1))
        assertInvalid("negativeCount", context(arrivals = -1))
        assertInvalid("negativeCount", context(deadlocks = -1))
        assertInvalid("negativeCount", context(minutes = -1))
        assertInvalid(
            "negativeMoment",
            context(moment = AppStoreReviewPositiveMoment(AppStoreReviewPositiveMomentKind.REGION_MILESTONE, -1)),
        )

        // Post-2038 64-bit timestamps (> Int.MAX_VALUE) behave identically to Swift's 64-bit Int.
        val futureNow = 5_000_000_000L
        val d1 = Engine.evaluatePrompt(
            context(
                nowSeconds = futureNow,
                version = 2,
                history = listOf(AppStoreReviewPromptRecord(atSeconds = futureNow - 45 * day, appMajorVersion = 1)),
                crashAt = futureNow - 72 * hour,
            ),
        )
        assertEquals(AppStoreReviewPromptVerdict.PROMPT, d1.verdict)
        assertEquals(45L, d1.daysSinceLast)
        assertEquals(72L, d1.hoursSinceCrash)
    }

    @Test
    fun firewallOversizedAndPatternEdgeCases() {
        val queue = optedIn()
        val seven = (0 until 7).map { "device_tier" to "mid" }
        assertEquals(AppStoreReviewTelemetryOutcome.RejectedOversized, queue.submit(event("session_started", seven), atSeconds = 0))
        assertEquals("oversized increments rejectedInvalid", 1L, queue.rejectedInvalid)

        // Oversized packet with PII still counts as rejectedPII (PII checked first).
        val sevenWithPII = sixValidFields() + ("device_tier" to "a@b.c")
        assertEquals(
            AppStoreReviewTelemetryOutcome.RejectedPII("device_tier", AppStoreReviewPIIRule.EMAIL_LIKE),
            queue.submit(event("session_started", sevenWithPII), atSeconds = 0),
        )
        assertEquals(1L, queue.rejectedPII)

        // Negative timestamp is clamped to 0 (day 0).
        assertEquals(AppStoreReviewTelemetryOutcome.Queued, queue.submit(sample, atSeconds = -500))
        assertEquals(0L, queue.dayIndex)

        // Display key boundary: 32 ASCII lowercase/digit/underscore ok, 33 redacted, empty redacted, non-ASCII redacted.
        assertEquals("a".repeat(32), Engine.displayKey("a".repeat(32)))
        assertEquals("redacted", Engine.displayKey("a".repeat(33)))
        assertEquals("redacted", Engine.displayKey(""))
        assertEquals("redacted", Engine.displayKey("台北"))

        // Double dots break IPv4 windows; embedded 9-digit run caught; 8-digit run allowed.
        assertFalse(Engine.looksLikeIPv4("1..2.3.4".encodeToByteArray()))
        assertTrue(Engine.looksLikeIPv4("1.2.3.4.5".encodeToByteArray()))
        assertEquals(AppStoreReviewPIIRule.LONG_DIGIT_RUN, Engine.patternRule("x123456789y".encodeToByteArray()))
        assertNull(Engine.patternRule("x12345678y".encodeToByteArray()))
    }

    private fun sixValidFields() = listOf(
        "app_version" to "1.0.0",
        "language_code" to "en",
        "device_tier" to "mid",
        "region_id" to "taipei",
        "milestone_tier" to "1",
        "frame_bucket_ms" to "16",
    )

    // endregion

    // region Cross-platform zero-drift checks against original Swift files

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()
    private fun upper(name: String) = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()
    private fun typeHere(name: String): Class<*> = Class.forName("${javaClass.packageName}.$name")
    private fun rawValue(value: Any): String = value.javaClass.getMethod("getRawValue").invoke(value) as String

    private val specSwift = repository("Sources/GamePresentation/AppStoreReviewTelemetrySpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/AppStoreReviewTelemetryEngine.swift")
    private val iosTestsSwift = repository("Tests/GamePresentationTests/AppStoreReviewTelemetryTests.swift")
    private val decision1526 = repository("docs/decisions/1526.md")
    private val pythonAudit = repository("tools/release/review_telemetry_privacy_audit.py")

    @Test
    fun everyIosPureTestIsPortedByName() {
        val ios = all("""func test(\w+)\(""", iosTestsSwift)
            .map { (name) -> name.replaceFirstChar { it.lowercase() } }
            .filterNot { it == "pythonAuditRecomputesTheSameLines" }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(24, ios.size)
        assertEquals(emptyList<String>(), ios - here)
    }

    @Test
    fun everySwiftConstantMatchesKotlinRegistry() {
        val swiftLets = all("""(?m)^    static let (\w+) = (\d+)$""", specSwift)
            .associate { (name, value) -> upper(name) to value.toLong() }
        val kotlinConsts = Registry.javaClass.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && it.type == Long::class.java }
            .associate { it.name to it.getLong(null) }
        assertEquals(27, swiftLets.size)
        assertEquals(swiftLets, kotlinConsts)

        val swiftUuidGroups = Regex("""static let uuidGroupLengths = \[([^\]]+)\]""").find(specSwift)!!
            .groupValues[1].split(',').map { it.trim().toInt() }
        assertEquals(swiftUuidGroups, Registry.uuidGroupLengths)

        val swiftTable = all("""constant\("(\w+)", (\d+), \.(\w+), "([^"]+)"\)""", specSwift)
        assertEquals(27, swiftTable.size)
        assertEquals(
            swiftTable,
            Registry.constants.map { listOf(it.id, it.value.toString(), it.source.rawValue, it.note) },
        )
    }

    @Test
    fun everySwiftEnumHasSameCasesInSameOrder() {
        val swiftEnums = all("""(?ms)^enum (\w+): String,[^{]*\{(.*?)^}""", specSwift + engineSwift)
        assertEquals(8, swiftEnums.size)
        for ((name, body) in swiftEnums) {
            val cases = all("""(?m)^    case (\w+)$""", body).map { (c) -> c }
            val here = typeHere(name).enumConstants!!
            assertEquals(name, cases, here.map { rawValue(it) })
            assertEquals(name, cases.map(::upper), here.map { (it as Enum<*>).name })
        }
    }

    @Test
    fun everySwiftWhitelistForbiddenScenarioAndCaseMatchesKotlin() {
        // fieldRules
        val swiftFields = all("""field\("(\w+)", \.(\w+)(?:\(([^)]*)\))?\)""", specSwift)
        assertEquals(6, swiftFields.size)
        assertEquals(
            swiftFields.map { (key, kind, arg) ->
                val formatted = when (kind) {
                    "slug" -> "slug"
                    "version" -> "version"
                    "integerRange" -> "integerRange($arg)"
                    "oneOf" -> "oneOf(${arg.replace(" ", "")})"
                    else -> error("unexpected rule $kind")
                }
                key to formatted
            },
            Registry.fieldRules.map { rule ->
                val formatted = when (val r = rule.rule) {
                    AppStoreReviewTelemetryValueRule.Slug -> "slug"
                    AppStoreReviewTelemetryValueRule.Version -> "version"
                    is AppStoreReviewTelemetryValueRule.IntegerRange -> "integerRange(${r.low}, ${r.high})"
                    is AppStoreReviewTelemetryValueRule.OneOf ->
                        "oneOf([${r.choices.joinToString(",") { "\"$it\"" }}])"
                }
                rule.key to formatted
            },
        )

        // eventRules
        val swiftEvents = all("""event\("(\w+)", fields: \[([^\]]+)\]\)""", specSwift)
            .map { (name, rawFields) -> name to all(""""(\w+)"""", rawFields).map { it[0] } }
        assertEquals(5, swiftEvents.size)
        assertEquals(swiftEvents, Registry.eventRules.map { it.name to it.fields })

        // forbiddenKeys & forbiddenKeySegments
        val swiftForbiddenKeys = all(
            """"(\w+)"""",
            specSwift.substringAfter("static let forbiddenKeys: [String] = [").substringBefore("]"),
        ).map { it[0] }
        assertEquals(swiftForbiddenKeys, Registry.forbiddenKeys)

        val swiftForbiddenSegments = all(
            """"(\w+)"""",
            specSwift.substringAfter("static let forbiddenKeySegments: [String] = [").substringBefore("]"),
        ).map { it[0] }
        assertEquals(swiftForbiddenSegments, Registry.forbiddenKeySegments)

        // scenarios
        val swiftScenarios = all("""scenario\("([^"]+)", "([^"]+)", guideline: "([^"]+)", cases: \[([^\]]+)\]\)""", specSwift)
            .map { (id, title, guideline, rawCases) ->
                listOf(id, title, guideline, all(""""([^"]+)"""", rawCases).joinToString(",") { it[0] })
            }
        assertEquals(12, swiftScenarios.size)
        assertEquals(
            swiftScenarios,
            Registry.scenarios.map { listOf(it.id, it.title, it.guideline, it.caseIDs.joinToString(",")) },
        )

        // promptCases expected & telemetryCases script + expected
        val swiftPromptCases = all("""promptCase\("([^"]+)", .*?expected: "([^"]+)"\)""", specSwift)
        assertEquals(9, swiftPromptCases.size)
        assertEquals(swiftPromptCases, Registry.promptCases.map { listOf(it.id, it.expected) })

        val swiftTelemetryCases = all("""telemetryCase\("([^"]+)", script: "([^"]+)", expected: "([^"]+)"\)""", specSwift)
        assertEquals(7, swiftTelemetryCases.size)
        assertEquals(swiftTelemetryCases, Registry.telemetryCases.map { listOf(it.id, it.script, it.expected) })
    }

    @Test
    fun pythonAuditPinnedConstantsMatchKotlinRegistry() {
        val pinned = all("""(?m)^    "(\w+)": \((\d+), "(exactMath|gameDefault)"\),$""", pythonAudit)
        assertEquals(27, pinned.size)
        assertEquals(
            pinned,
            Registry.constants.map { listOf(it.id, it.value.toString(), it.source.rawValue) },
        )
    }

    /**
     * FNV-1a 64 hash locks on comment- and whitespace-stripped Swift sources.
     * When iOS changes, port the change to Kotlin and then update the lock here.
     */
    @Test
    fun swiftSourceHashLocksMatch() {
        fun lock(swift: String): String {
            val stripped = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
            return IapEntitlementEngine.fnv1a64(stripped).toString(16)
        }
        assertEquals(
            "AppStoreReviewTelemetrySpec.swift changed: port to Kotlin, then update this lock",
            "62fd12fccdd9d55f",
            lock(specSwift),
        )
        assertEquals(
            "AppStoreReviewTelemetryEngine.swift changed: port to Kotlin, then update this lock",
            "9fb3ea257818283e",
            lock(engineSwift),
        )
    }

    @Test
    fun bothKotlinFilesArePureIntegerKotlinWithoutPlatformDependencies() {
        for (file in listOf("AppStoreReviewTelemetrySpec.kt", "AppStoreReviewTelemetryEngine.kt")) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex("//.*"), "")
            val imports = all("""(?m)^import (\S+)""", code).map { it[0] }
            assertEquals(file, emptyList<String>(), imports.filterNot { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse(
                file,
                Regex("""\b(android|androidx|java|javax)\.|\b(Float|Double)\b|currentTimeMillis|nanoTime|Instant\.now""").containsMatchIn(code),
            )
        }
    }

    // endregion
}
