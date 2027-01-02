package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Modifier
import java.util.concurrent.TimeUnit
import io.github.a91453.railwaygame.AppStoreThermalFrameGuardCodec as Codec
import io.github.a91453.railwaygame.AppStoreThermalFrameGuardEngine as Engine
import io.github.a91453.railwaygame.AppStoreThermalFrameGuardRegistry as Registry

/**
 * Decision 2128: the 1:1 Android port of
 * `Tests/GamePresentationStandaloneTests/AppStoreThermalFrameGuardTests.swift`
 * (iOS decision 1520). Every iOS test has a test of the same name here, with
 * the same inputs and the same answers; the Android-only tests after them read
 * the Swift sources, decision 1520 and `tools/ui-checks/thermal_frame_guard_audit.py`
 * directly and pin FNV-1a 64-bit source locks so any drift turns red.
 */
class AppStoreThermalFrameGuardEngineTest {
    private companion object {
        const val SPEC_PATH = "Sources/GamePresentation/AppStoreThermalFrameGuardSpec.swift"
        const val ENGINE_PATH = "Sources/GamePresentation/AppStoreThermalFrameGuardEngine.swift"
        const val TESTS_PATH = "Tests/GamePresentationStandaloneTests/AppStoreThermalFrameGuardTests.swift"
        const val IOS_DECISION_PATH = "docs/decisions/1520.md"
        const val ANDROID_DECISION_PATH = "docs/decisions/2128.md"
        const val AUDIT_PATH = "tools/ui-checks/thermal_frame_guard_audit.py"

        /**
         * FNV-1a 64-bit hashes of the iOS files with whole-line comments and
         * whitespace stripped. When iOS changes, port the change to Kotlin
         * first, then update the lock here (and record it in the decision doc).
         */
        val SWIFT_SOURCE_LOCKS: Map<String, ULong> = mapOf(
            SPEC_PATH to 0x876e_8d06_5fdd_5671uL,
            ENGINE_PATH to 0x804d_5082_7e30_93eduL,
            TESTS_PATH to 0x659f_1f4c_5b9a_2cc4uL,
        )

        fun repositoryText(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

        fun fnv1a64(text: String): ULong {
            var hash = 0xcbf2_9ce4_8422_2325uL
            for (byte in text.encodeToByteArray()) {
                hash = hash xor (byte.toInt() and 0xff).toULong()
                hash *= 0x0000_0100_0000_01b3uL
            }
            return hash
        }
    }

    private fun entry(key: String, value: String) = ThermalFrameDiagnosticEntry(key = key, value = value)

    private fun reasons(entries: List<ThermalFrameDiagnosticEntry>): List<String> =
        when (val verdict = Engine.validateDiagnosticPayload(entries)) {
            is ThermalFramePrivacyVerdict.Accepted -> emptyList()
            is ThermalFramePrivacyVerdict.RejectedPrivacyViolation ->
                verdict.violations.map { "${it.key}:${it.reason.rawValue}" }
        }

    private fun tick(sec: Long, heat: ThermalFrameHeat, memoryMiB: Long, hitches: Int = 0) =
        ThermalFrameGuardTick(sec = sec, heat = heat, memoryMiB = memoryMiB, hitches = hitches)

    private fun gradeSuccess(samplesUs: List<Long>, refresh: ThermalFrameRefreshTarget): ThermalFrameWindowGrade =
        when (val result = Engine.grade(samplesUs, refresh)) {
            is ThermalFrameGradeResult.Success -> result.grade
            is ThermalFrameGradeResult.Failure -> throw AssertionError("unexpected grade failure: ${result.error}")
        }

    private fun stepSuccess(state: ThermalFrameGuardState, reading: ThermalFrameGuardTick): ThermalFrameGuardDecision =
        when (val result = Engine.step(state, reading)) {
            is ThermalFrameGuardStepResult.Success -> result.decision
            is ThermalFrameGuardStepResult.Failure -> throw AssertionError("unexpected step failure: ${result.error}")
        }

    private fun run(
        device: ThermalFrameDeviceClass,
        ticks: List<ThermalFrameGuardTick>,
    ): Pair<ThermalFrameGuardState, List<ThermalFrameGuardDecision>> {
        val state = ThermalFrameGuardState(device = device)
        val decisions = ticks.map { reading -> stepSuccess(state, reading) }
        return state to decisions
    }

    // region Registry (ported 1:1 from iOS)

    @Test
    fun testRegistryIsCompleteAndChecksItself() {
        assertEquals(emptyList<String>(), Engine.selfCheck())
        assertEquals(1520, Registry.DECISION)
        assertEquals("APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC", Registry.SPEC_ID)
        assertEquals(16, Registry.standardCases.size)
        assertEquals(12, Registry.scenarios.size)
        assertEquals((1..12).map { "S%02d".format(it) }, Registry.scenarios.map { it.id })
        assertEquals((1..16).map { "C%02d".format(it) }, Registry.standardCases.map { it.id })
        assertEquals(Registry.standardCases.map { it.id }, Registry.scenarios.flatMap { it.caseIDs }.sorted())
        assertEquals(Registry.thresholds.size, Registry.thresholds.map { it.id }.toSet().size)
        assertEquals(10, Registry.diagnosticFields.size)
        assertEquals(10, Registry.diagnosticFields.map { it.key }.toSet().size)
        assertEquals(QualityProtectionTier.entries.toList(), Registry.tiers.map { it.tier })
        assertEquals(ThermalFrameDeviceClass.entries.toList(), Registry.memoryRedLines.map { it.device })
        assertEquals(ThermalFrameHeat.entries.toList(), Registry.heatRules.map { it.heat })
    }

    @Test
    fun testSourcesAndPendingValues() {
        for (id in listOf("microsecondsPerSecond", "permilleWhole")) {
            assertEquals(id, ThermalFrameValueSource.EXACT_MATH, assertNotNullAndGet(Registry.threshold(id)).source)
        }
        for (id in listOf("budget60HzUs", "budget120HzUs", "hangFrameUs")) {
            assertEquals(id, ThermalFrameValueSource.PUBLIC_STANDARD, assertNotNullAndGet(Registry.threshold(id)).source)
        }
        for (id in listOf(
            "recoveryCooldownSec", "memoryTier1Permille", "memoryTier2Permille", "memoryTier3Permille",
            "hitchTier1Count", "hitchTier2Count", "escalationDelaySec",
        )) {
            assertEquals(id, ThermalFrameValueSource.GAME_DEFAULT, assertNotNullAndGet(Registry.threshold(id)).source)
        }
        assertTrue(Registry.memoryRedLines.all { it.source == ThermalFrameValueSource.GAME_DEFAULT })
        assertEquals(25, Registry.pendingIDs.size)
        assertTrue("recoveryCooldownSec" in Registry.pendingIDs)
        assertTrue("redLine.gb4" in Registry.pendingIDs)
        assertFalse("budget120HzUs" in Registry.pendingIDs)
        assertFalse("hangFrameUs" in Registry.pendingIDs)
    }

    @Test
    fun testFrameBudgetsAreTheRoundedRefreshPeriods() {
        assertEquals(16_667L, Registry.budgetUs(ThermalFrameRefreshTarget.HZ60))
        assertEquals(8_333L, Registry.budgetUs(ThermalFrameRefreshTarget.HZ120))
        for (refresh in ThermalFrameRefreshTarget.entries) {
            assertEquals((1_000_000L + refresh.rawValue / 2) / refresh.rawValue, Registry.budgetUs(refresh))
        }
    }

    // endregion
    // region Zero-PII payload guard (ported 1:1 from iOS)

    @Test
    fun testWhitelistedPayloadPasses() {
        val payload = listOf(
            entry("deviceClass", "gb12Plus"),
            entry("osMajorVersion", "26"),
            entry("regionCode", "japan"),
            entry("currentFps", "120"),
            entry("p95FrameTimeUs", "8333"),
            entry("memoryFootprintMiB", "0"),
            entry("thermalState", "critical"),
            entry("qualityTier", "tier3EmergencyLowMemoryBoxMode"),
            entry("activeTrainCount", "100000"),
            entry("hitchCountInWindow", "240"),
        )
        assertEquals(ThermalFramePrivacyVerdict.Accepted(fieldCount = 10), Engine.validateDiagnosticPayload(payload))
        assertEquals(ThermalFramePrivacyVerdict.Accepted(fieldCount = 0), Engine.validateDiagnosticPayload(emptyList()))
    }

    @Test
    fun testEmailAndFreeTextAreRefused() {
        assertEquals(listOf("contactEmail:email"), reasons(listOf(entry("contactEmail", "player@example.com"))))
        assertEquals(listOf("regionCode:email"), reasons(listOf(entry("regionCode", "me@home"))))
        assertEquals(listOf("note:unlistedKey"), reasons(listOf(entry("note", "lag near the station"))))
        assertEquals(listOf("deviceName:unlistedKey"), reasons(listOf(entry("deviceName", "Kevin's phone"))))
        // A combining mark after the at sign does not hide it.
        assertEquals(listOf("x:email"), reasons(listOf(entry("x", "a@\u0301b"))))
        val verdict = Engine.validateDiagnosticPayload(
            listOf(
                entry("note", "one"),
                entry("contactEmail", "a@b.c"),
                entry("note", "two"),
            ),
        )
        assertTrue("refused", verdict is ThermalFramePrivacyVerdict.RejectedPrivacyViolation)
        val rejected = verdict as ThermalFramePrivacyVerdict.RejectedPrivacyViolation
        assertEquals("each refused key once, in order", listOf("note", "contactEmail"), rejected.keys)
    }

    @Test
    fun testAddressesIdentifiersPathsAndCoordinatesAreRefused() {
        assertEquals(listOf("regionCode:ipAddress"), reasons(listOf(entry("regionCode", "10.0.0.1"))))
        assertEquals(listOf("server:ipAddress"), reasons(listOf(entry("server", "fe80::1"))))
        assertEquals(
            listOf("idfa:deviceIdentifier"),
            reasons(listOf(entry("idfa", "3f2504e0-4f89-11d3-9a0c-0305e82c3301"))),
        )
        assertEquals(
            listOf("token:deviceIdentifier"),
            reasons(listOf(entry("token", "0123456789ABCDEF0123456789abcdef"))),
        )
        assertEquals(listOf("save:absolutePath"), reasons(listOf(entry("save", "/private/var/mobile/x"))))
        assertEquals(listOf("save:absolutePath"), reasons(listOf(entry("save", "~/Documents"))))
        assertEquals(listOf("save:absolutePath"), reasons(listOf(entry("save", "FILE:///x"))))
        assertEquals(listOf("save:absolutePath"), reasons(listOf(entry("save", "C:\\Saves"))))
        assertEquals(listOf("spot:preciseCoordinate"), reasons(listOf(entry("spot", "lat=-33.865 lon=151.209"))))
        // A whitelisted key does not let a sensitive value through.
        assertEquals(listOf("activeTrainCount:ipAddress"), reasons(listOf(entry("activeTrainCount", "192.168.0.1"))))
        // Not sensitive: two decimals, a non-address dotted number, a plain word.
        assertNull(Engine.sensitivePattern("25.03"))
        assertNull(Engine.sensitivePattern("256.1.1.1"))
        assertNull(Engine.sensitivePattern("gb12Plus"))
        assertNull(Engine.sensitivePattern("/"))
    }

    @Test
    fun testValuesMustBeListedWordsOrPlainIntegersInRange() {
        assertEquals(listOf("currentFps:invalidValue"), reasons(listOf(entry("currentFps", "241"))))
        assertEquals(listOf("currentFps:invalidValue"), reasons(listOf(entry("currentFps", "060"))))
        assertEquals(listOf("currentFps:invalidValue"), reasons(listOf(entry("currentFps", "+60"))))
        assertEquals("full-width digits", listOf("currentFps:invalidValue"), reasons(listOf(entry("currentFps", "\uFF16\uFF10"))))
        assertEquals(listOf("osMajorVersion:invalidValue"), reasons(listOf(entry("osMajorVersion", "14"))))
        assertEquals(listOf("deviceClass:invalidValue"), reasons(listOf(entry("deviceClass", "GB6"))))
        assertEquals(listOf("thermalState:invalidValue"), reasons(listOf(entry("thermalState", "hot"))))
        assertEquals(
            listOf("deviceClass:duplicateKey"),
            reasons(listOf(entry("deviceClass", "gb6"), entry("deviceClass", "gb6"))),
        )
        assertEquals(0L, Engine.plainInteger("0"))
        assertNull(Engine.plainInteger(""))
        assertNull(Engine.plainInteger("1234567890123"))
    }

    // endregion
    // region Frame grading (ported 1:1 from iOS)

    @Test
    fun testP95EdgesAt60And120Hz() {
        val b60 = Registry.BUDGET_60HZ_US
        val b120 = Registry.BUDGET_120HZ_US
        // 1_050‰ of 16_667 is 17_500.35 us; 1_350‰ is 22_500.45 us.
        assertEquals(ThermalFrameSmoothness.SMOOTH, Engine.classify(p95Us = 17_500L, maxUs = 20_000L, budgetUs = b60))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = 17_501L, maxUs = 20_000L, budgetUs = b60))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = 22_500L, maxUs = 30_000L, budgetUs = b60))
        assertEquals(ThermalFrameSmoothness.HITCH_DETECTED, Engine.classify(p95Us = 22_501L, maxUs = 30_000L, budgetUs = b60))
        // 1_050‰ of 8_333 is 8_749.65 us; 1_350‰ is 11_249.55 us.
        assertEquals(ThermalFrameSmoothness.SMOOTH, Engine.classify(p95Us = 8_749L, maxUs = 10_000L, budgetUs = b120))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = 8_750L, maxUs = 10_000L, budgetUs = b120))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = 11_249L, maxUs = 12_000L, budgetUs = b120))
        assertEquals(ThermalFrameSmoothness.HITCH_DETECTED, Engine.classify(p95Us = 11_250L, maxUs = 12_000L, budgetUs = b120))
    }

    @Test
    fun testSingleFrameEdges() {
        val b = Registry.BUDGET_60HZ_US
        assertEquals(ThermalFrameSmoothness.SMOOTH, Engine.classify(p95Us = b, maxUs = 49_999L, budgetUs = b))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = b, maxUs = 50_000L, budgetUs = b))
        assertEquals(ThermalFrameSmoothness.MINOR_JANK, Engine.classify(p95Us = b, maxUs = 99_999L, budgetUs = b))
        assertEquals(ThermalFrameSmoothness.HITCH_DETECTED, Engine.classify(p95Us = b, maxUs = 100_000L, budgetUs = b))
        assertEquals(ThermalFrameSmoothness.HITCH_DETECTED, Engine.classify(p95Us = b, maxUs = 249_999L, budgetUs = b))
        assertEquals(ThermalFrameSmoothness.HANG_ALERT, Engine.classify(p95Us = b, maxUs = 250_000L, budgetUs = b))

        val window = List(19) { 8_333L }
        assertEquals(
            ThermalFrameSmoothness.MINOR_JANK,
            gradeSuccess(window + 99_999L, ThermalFrameRefreshTarget.HZ120).smoothness,
        )
        assertEquals(1, gradeSuccess(window + 100_000L, ThermalFrameRefreshTarget.HZ120).hitches)
        assertEquals(0, gradeSuccess(window + 249_999L, ThermalFrameRefreshTarget.HZ120).hangs)
        assertEquals(
            ThermalFrameSmoothness.HANG_ALERT,
            gradeSuccess(window + 250_000L, ThermalFrameRefreshTarget.HZ120).smoothness,
        )
    }

    @Test
    fun testPercentilesAreNearestRankAndBadSamplesAreRefused() {
        val grade = gradeSuccess((1..100).map { it * 1_000L }, ThermalFrameRefreshTarget.HZ60)
        assertEquals(50_000L, grade.p50Us)
        assertEquals(95_000L, grade.p95Us)
        assertEquals(100_000L, grade.maxUs)
        assertEquals(7_000L, gradeSuccess(listOf(7_000L), ThermalFrameRefreshTarget.HZ120).p95Us)
        assertEquals(
            ThermalFrameGradeResult.Failure(ThermalFrameGradeError.NoSamples),
            Engine.grade(emptyList(), ThermalFrameRefreshTarget.HZ60),
        )
        assertEquals(
            ThermalFrameGradeResult.Failure(ThermalFrameGradeError.SampleOutOfRange(index = 1, us = 0L)),
            Engine.grade(listOf(16_667L, 0L), ThermalFrameRefreshTarget.HZ60),
        )
        assertEquals(
            ThermalFrameGradeResult.Failure(ThermalFrameGradeError.SampleOutOfRange(index = 0, us = 10_000_001L)),
            Engine.grade(listOf(10_000_001L), ThermalFrameRefreshTarget.HZ60),
        )
    }

    @Test
    fun testWindowKeepsTheNewestFrames() {
        val window = ThermalFrameWindow()
        for (us in 1L..300L) window.append(us)
        assertEquals(Registry.WINDOW_CAPACITY, window.samplesUs.size)
        assertEquals(61L, window.samplesUs.first())
        assertEquals(300L, window.samplesUs.last())
    }

    // endregion
    // region Memory red lines (ported 1:1 from iOS)

    @Test
    fun testMemoryRedLinesOfTheFourDeviceClasses() {
        val lines = listOf(
            ThermalFrameDeviceClass.GB4 to 1_400L,
            ThermalFrameDeviceClass.GB6 to 2_200L,
            ThermalFrameDeviceClass.GB8 to 3_200L,
            ThermalFrameDeviceClass.GB12_PLUS to 4_800L,
        )
        for ((device, red) in lines) {
            assertEquals(red, Registry.redLineMiB(device))
            assertEquals(
                device.rawValue,
                QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE,
                Engine.memoryTier(memoryMiB = red, device = device),
            )
            assertEquals(
                device.rawValue,
                QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS,
                Engine.memoryTier(memoryMiB = red - 1, device = device),
            )
            assertEquals(
                device.rawValue,
                QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS,
                Engine.memoryTier(memoryMiB = red * 9 / 10, device = device),
            )
            assertEquals(
                device.rawValue,
                QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES,
                Engine.memoryTier(memoryMiB = red * 8 / 10, device = device),
            )
            assertEquals(
                device.rawValue,
                QualityProtectionTier.TIER0_FULL,
                Engine.memoryTier(memoryMiB = red * 8 / 10 - 1, device = device),
            )
        }
    }

    // endregion
    // region Ladder (ported 1:1 from iOS)

    @Test
    fun testProtectionStepsDownOnTheSameReading() {
        val (_, serious) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(tick(0, ThermalFrameHeat.NOMINAL, 900), tick(10, ThermalFrameHeat.SERIOUS, 900)),
        )
        assertEquals(
            listOf(QualityProtectionTier.TIER0_FULL, QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS),
            serious.map { it.tier },
        )
        assertEquals(ThermalFrameGuardAction.ESCALATED, serious.last().action)
        assertEquals(0L, Registry.ESCALATION_DELAY_SEC)

        val (_, critical) = run(ThermalFrameDeviceClass.GB6, listOf(tick(0, ThermalFrameHeat.CRITICAL, 900)))
        assertEquals(listOf(QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE), critical.map { it.tier })

        val (_, hitches) = run(
            ThermalFrameDeviceClass.GB8,
            listOf(tick(0, ThermalFrameHeat.NOMINAL, 1_000, 1), tick(1, ThermalFrameHeat.NOMINAL, 1_000, 3)),
        )
        assertEquals(
            listOf(QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES, QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS),
            hitches.map { it.tier },
        )

        val (_, memory) = run(
            ThermalFrameDeviceClass.GB4,
            listOf(tick(0, ThermalFrameHeat.NOMINAL, 1_000), tick(1, ThermalFrameHeat.NOMINAL, 1_400)),
        )
        assertEquals(
            listOf(QualityProtectionTier.TIER0_FULL, QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE),
            memory.map { it.tier },
        )
    }

    @Test
    fun testRecoveryWaits45SecondsPerTier() {
        val start = listOf(tick(0, ThermalFrameHeat.SERIOUS, 900), tick(1, ThermalFrameHeat.FAIR, 900))
        val (_, at44) = run(ThermalFrameDeviceClass.GB6, start + tick(45, ThermalFrameHeat.FAIR, 900))
        assertEquals(QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS, at44.last().tier)
        assertEquals(ThermalFrameGuardAction.COOLING, at44.last().action)
        assertEquals(1L, at44.last().remainingSec)

        val (state, at45) = run(ThermalFrameDeviceClass.GB6, start + tick(46, ThermalFrameHeat.FAIR, 900))
        assertEquals(QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES, at45.last().tier)
        assertEquals(ThermalFrameGuardAction.RECOVERED, at45.last().action)
        assertEquals("the next tier waits from here", 46L, state.calmSinceSec)

        val (_, full) = run(
            ThermalFrameDeviceClass.GB6,
            start + listOf(
                tick(46, ThermalFrameHeat.FAIR, 900),
                tick(90, ThermalFrameHeat.NOMINAL, 900),
                tick(91, ThermalFrameHeat.NOMINAL, 900),
            ),
        )
        assertEquals(listOf(2, 2, 1, 1, 0), full.map { it.tier.level })
        assertEquals(
            listOf(
                ThermalFrameGuardAction.ESCALATED,
                ThermalFrameGuardAction.COOLING,
                ThermalFrameGuardAction.RECOVERED,
                ThermalFrameGuardAction.COOLING,
                ThermalFrameGuardAction.RECOVERED,
            ),
            full.map { it.action },
        )

        // A long gap still climbs only one tier per reading.
        val (_, gap) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(
                tick(0, ThermalFrameHeat.CRITICAL, 900),
                tick(1, ThermalFrameHeat.NOMINAL, 900),
                tick(1_000, ThermalFrameHeat.NOMINAL, 900),
            ),
        )
        assertEquals(QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS, gap.last().tier)
    }

    @Test
    fun testAnythingNotCalmRestartsTheCooldown() {
        val (_, reheated) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(
                tick(0, ThermalFrameHeat.SERIOUS, 900),
                tick(1, ThermalFrameHeat.FAIR, 900),
                tick(40, ThermalFrameHeat.SERIOUS, 900),
                tick(41, ThermalFrameHeat.FAIR, 900),
                tick(85, ThermalFrameHeat.FAIR, 900),
                tick(86, ThermalFrameHeat.FAIR, 900),
            ),
        )
        assertEquals(
            listOf(
                ThermalFrameGuardAction.ESCALATED,
                ThermalFrameGuardAction.COOLING,
                ThermalFrameGuardAction.HELD,
                ThermalFrameGuardAction.COOLING,
                ThermalFrameGuardAction.COOLING,
                ThermalFrameGuardAction.RECOVERED,
            ),
            reheated.map { it.action },
        )
        assertEquals(1L, reheated[4].remainingSec)

        // Memory at exactly 800‰ of the red line (1_760 MiB on gb6) is not calm.
        val (_, memory) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(
                tick(0, ThermalFrameHeat.SERIOUS, 1_760),
                tick(1, ThermalFrameHeat.FAIR, 1_760),
                tick(100, ThermalFrameHeat.FAIR, 1_760),
            ),
        )
        assertEquals(
            listOf(ThermalFrameGuardAction.ESCALATED, ThermalFrameGuardAction.HELD, ThermalFrameGuardAction.HELD),
            memory.map { it.action },
        )
        assertEquals(QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS, memory.last().tier)
        val (_, under) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(
                tick(0, ThermalFrameHeat.SERIOUS, 1_759),
                tick(1, ThermalFrameHeat.FAIR, 1_759),
                tick(46, ThermalFrameHeat.FAIR, 1_759),
            ),
        )
        assertEquals(ThermalFrameGuardAction.RECOVERED, under.last().action)

        // One hitch in the window is not calm either.
        val (_, hitch) = run(
            ThermalFrameDeviceClass.GB6,
            listOf(
                tick(0, ThermalFrameHeat.SERIOUS, 900),
                tick(1, ThermalFrameHeat.FAIR, 900, 1),
                tick(46, ThermalFrameHeat.FAIR, 900, 1),
            ),
        )
        assertEquals(
            listOf(ThermalFrameGuardAction.ESCALATED, ThermalFrameGuardAction.HELD, ThermalFrameGuardAction.HELD),
            hitch.map { it.action },
        )
    }

    @Test
    fun testBadReadingsLeaveTheStateAlone() {
        val state = ThermalFrameGuardState(device = ThermalFrameDeviceClass.GB6)
        stepSuccess(state, tick(10, ThermalFrameHeat.SERIOUS, 900))
        val before = state.copy()
        assertEquals(
            ThermalFrameGuardStepResult.Failure(ThermalFrameGuardError.TimeWentBackwards(previous = 10, sec = 9)),
            Engine.step(state, tick(9, ThermalFrameHeat.NOMINAL, 900)),
        )
        assertEquals(
            ThermalFrameGuardStepResult.Failure(ThermalFrameGuardError.NegativeTime(sec = -1)),
            Engine.step(state, tick(-1, ThermalFrameHeat.NOMINAL, 900)),
        )
        assertEquals(
            ThermalFrameGuardStepResult.Failure(ThermalFrameGuardError.NegativeMemory(miB = -1)),
            Engine.step(state, tick(11, ThermalFrameHeat.NOMINAL, -1)),
        )
        assertEquals(
            ThermalFrameGuardStepResult.Failure(ThermalFrameGuardError.HitchesOutOfRange(count = 241)),
            Engine.step(state, tick(11, ThermalFrameHeat.NOMINAL, 900, 241)),
        )
        assertEquals(before, state)
    }

    // endregion
    // region Standard cases & Codable (ported 1:1 from iOS)

    @Test
    fun testSixteenStandardLines() {
        for (standardCase in Registry.standardCases) {
            assertEquals(standardCase.id, standardCase.expectedLine, Engine.line(standardCase))
        }
        assertEquals(Registry.standardCases.map { it.expectedLine }, Engine.standardLines())
    }

    /**
     * Decision 1520 lists the same sixteen lines, in order; the Python audit
     * recomputes them on its own and compares with the same decision, so Swift,
     * Python and Kotlin agree line for line.
     */
    @Test
    fun testStandardLinesMatchTheDecisionThePythonAuditReads() {
        val decision = repositoryText(IOS_DECISION_PATH)
        val caseLine = Regex("^C\\d\\d (frame|guard|privacy) ")
        val listed = decision.split("\n").map { it.trim() }.filter { caseLine.containsMatchIn(it) }
        assertEquals(Engine.standardLines(), listed)
        assertTrue(
            decision.startsWith(
                "### 1520. App Store 1.0 零個人資料診斷指標、掉幀監控與熱節流降載契約（APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC）\n",
            ),
        )
        for (id in Registry.pendingIDs) {
            assertTrue(id, decision.contains("`$id`"))
        }
        val audit = repositoryText(AUDIT_PATH)
        for (threshold in Registry.thresholds) {
            assertTrue("the audit pins ${threshold.id}", audit.contains("\"${threshold.id}\": ("))
        }
    }

    @Test
    fun testCodableRoundTripAndDeterminism() {
        val encodedCases = Codec.encodeStandardCases(Registry.standardCases)
        assertEquals(Registry.standardCases, Codec.decodeStandardCases(encodedCases))
        val encodedTiers = Codec.encodeTiers(Registry.tiers)
        assertEquals(Registry.tiers, Codec.decodeTiers(encodedTiers))
        assertEquals(Engine.standardLines(), Engine.standardLines())
    }

    // endregion
    // region Decision 2557: public PII guard & report sanitizer (ported 1:1 from iOS)

    @Test
    fun testSanitizeDiagnosticPayloadPreservesCleanTechnicalDiagnostics() {
        val clean = """
            Version: 1.0.0 (200)
            System: iOS 26.0, iPhone17,1
            版本：1.0.0 (200)
            系統：iOS 26.0，iPhone17,1
            2026-12-22 14:30:05 UTC Froze 0.42 s (1.0.0, iOS 26.0)
              0 RailwayGame 0x104a2b000 +0x1234 3F2504E0-4F89-11D3-9A0C-0305E82C3301
            Map packs: fukuoka: downloaded (copied out: 12 files, 0 new); 59.8 fps, p95 16.7 ms
        """.trimIndent()
        assertEquals(clean, Engine.sanitizeDiagnosticPayload(clean))
        assertEquals("", Engine.sanitizeDiagnosticPayload(""))
    }

    @Test
    fun testSanitizeDiagnosticPayloadRedactsPathsEmailsIPsTokensAndCoordinates() {
        val raw = listOf(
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
        ).joinToString("\n")

        val cleaned = Engine.sanitizeDiagnosticPayload(raw)
        for (leaked in listOf(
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
        )) {
            assertFalse("sanitized payload leaked: $leaked\n$cleaned", cleaned.contains(leaked))
        }
        assertTrue(cleaned.contains(Engine.REDACTION_PLACEHOLDER))
        assertTrue(cleaned.contains("錯誤：[REDACTED]。"))
        assertTrue(cleaned.contains("Authorization: Bearer [REDACTED]"))
        // Idempotent on second pass.
        assertEquals(cleaned, Engine.sanitizeDiagnosticPayload(cleaned))
    }

    /** Decision 2580: a path with spaces in it goes whole, and what the report says after it stays. */
    @Test
    fun testSanitizeDiagnosticPayloadRedactsPathsWithSpacesWhole() {
        val cases = listOf(
            "log=/Users/John Doe/Library/Caches/debug.log" to "log=[REDACTED]",
            "/var/mobile/Containers/My Folder/night train 2.json failed 3 times" to "[REDACTED] failed 3 times",
            "path:/Users/John Doe/Library/x.json: no permission" to "path:[REDACTED] no permission",
            "uri=file:///Users/Mary Ann Smith/Map Packs/pack.json, next=12 ms" to "uri=[REDACTED], next=12 ms",
            "win=C:\\Users\\John Doe\\Saved Games\\game.dat; fps 59.8" to "win=[REDACTED]; fps 59.8",
            "home ~/My Saves/first city.json /var/mobile/Other Folder/b.json done" to "home [REDACTED] [REDACTED] done",
            "\"/Users/John Doe\" is the home" to "\"[REDACTED]\" is the home",
            "'/Users/Ann's Mac/Old Saves' (copied 2 files)" to "'[REDACTED]' (copied 2 files)",
            "/Users/John  Doe/Library/a.json\nVersion: 1.0.0 (200)" to "[REDACTED]\nVersion: 1.0.0 (200)",
            "token=/Users/John Doe/key.txt fps=60" to "token=[REDACTED] fps=60",
            "/var/mobile/pack.json: copy failed after 2 tries, 16.7 ms" to "[REDACTED] copy failed after 2 tries, 16.7 ms",
            "錯誤：/var/mobile/我的 資料夾/存檔 一.json。請再試" to "錯誤：[REDACTED]。請再試",
            "MapPacks/fukuoka/pack.json 12 / 30 files" to "MapPacks/fukuoka/pack.json 12 / 30 files",
        )
        for ((raw, cleaned) in cases) {
            assertEquals(raw, cleaned, Engine.sanitizeDiagnosticPayload(raw))
            assertEquals("a second pass changes nothing", cleaned, Engine.sanitizeDiagnosticPayload(cleaned))
        }
    }

    @Test
    fun testProblemReportExportPipelineWiresSanitizer() {
        val recorder = repositoryText("RailwayGameApp/App/FrameTimeRecorder.swift")
        val settings = repositoryText("RailwayGameApp/Views/SettingsView.swift")
        assertTrue(recorder.contains("AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload("))
        assertTrue(settings.contains("AppStoreThermalFrameGuardEngine.sanitizeDiagnosticPayload("))
    }

    // endregion
    // region Android-only: Python audit cross-check, helper unit cases, codec and edge checks

    @Test
    fun pythonAuditAgreesOnLinesPendingAndCheck() {
        val candidates = listOf("/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3")
        val python = candidates.firstOrNull { File(it).canExecute() }
        assumeTrue("python3 is not installed", python != null)
        val script = StringsAndWiringTestSources.repositoryFile(AUDIT_PATH).path
        fun runAudit(flag: String): Pair<Int, List<String>> {
            val process = ProcessBuilder(python, "-I", "-B", script, flag).redirectErrorStream(false).start()
            val output = process.inputStream.bufferedReader(Charsets.UTF_8).readText()
            assertTrue("audit timed out for $flag", process.waitFor(60, TimeUnit.SECONDS))
            return process.exitValue() to output.split("\n").filter { it.isNotEmpty() }
        }

        val (linesStatus, printedLines) = runAudit("--lines")
        assertEquals(0, linesStatus)
        assertEquals(Engine.standardLines(), printedLines)

        val (pendingStatus, printedPending) = runAudit("--pending")
        assertEquals(0, pendingStatus)
        val auditPendingIds = printedPending
            .filter { it.startsWith("PENDING gameDefault ") }
            .map { it.removePrefix("PENDING gameDefault ").substringBefore(" =") }
        assertEquals(Registry.pendingIDs, auditPendingIds)

        val (checkStatus, report) = runAudit("--check")
        assertEquals(report.joinToString("\n"), 0, checkStatus)
    }

    @Test
    fun pythonAuditHelperCasesAndExtraEdgesMatch() {
        // All 17 helper unit cases from tools/ui-checks/thermal_frame_guard_audit.py.
        assertEquals(ThermalFramePrivacyReason.EMAIL, Engine.sensitivePattern("player@example.com"))
        assertEquals(ThermalFramePrivacyReason.EMAIL, Engine.sensitivePattern("@\u0301x"))
        assertEquals(ThermalFramePrivacyReason.IP_ADDRESS, Engine.sensitivePattern("10.0.0.1"))
        assertEquals(ThermalFramePrivacyReason.IP_ADDRESS, Engine.sensitivePattern("fe80::1"))
        assertNull(Engine.sensitivePattern("256.1.1.1"))
        assertEquals(ThermalFramePrivacyReason.DEVICE_IDENTIFIER, Engine.sensitivePattern("3f2504e0-4f89-11d3-9a0c-0305e82c3301"))
        assertEquals(ThermalFramePrivacyReason.DEVICE_IDENTIFIER, Engine.sensitivePattern("0123456789abcdef0123456789abcdef"))
        assertEquals(ThermalFramePrivacyReason.ABSOLUTE_PATH, Engine.sensitivePattern("/var/mobile"))
        assertEquals(ThermalFramePrivacyReason.ABSOLUTE_PATH, Engine.sensitivePattern("~/Documents"))
        assertEquals(ThermalFramePrivacyReason.ABSOLUTE_PATH, Engine.sensitivePattern("FILE:///x"))
        assertEquals(ThermalFramePrivacyReason.ABSOLUTE_PATH, Engine.sensitivePattern("C:\\Saves"))
        assertEquals(ThermalFramePrivacyReason.PRECISE_COORDINATE, Engine.sensitivePattern("-33.865"))
        assertNull(Engine.sensitivePattern("25.03"))
        assertNull(Engine.sensitivePattern("gb12Plus"))
        assertNull(Engine.plainInteger("007"))
        assertEquals(0L, Engine.plainInteger("0"))
        assertNull(Engine.plainInteger("\u0661"))

        // Sensitive pattern precedence: email > ipAddress > deviceIdentifier > absolutePath > preciseCoordinate.
        assertEquals(
            ThermalFramePrivacyReason.EMAIL,
            Engine.sensitivePattern("10.0.0.1 /var/mobile 25.0330 a@b"),
        )
        assertEquals(
            ThermalFramePrivacyReason.IP_ADDRESS,
            Engine.sensitivePattern("/var/mobile 25.0330 3f2504e0-4f89-11d3-9a0c-0305e82c3301 fe80::1"),
        )
        assertEquals(
            ThermalFramePrivacyReason.DEVICE_IDENTIFIER,
            Engine.sensitivePattern("/var/mobile 25.0330 0123456789abcdef0123456789abcdef"),
        )
        assertEquals(
            ThermalFramePrivacyReason.ABSOLUTE_PATH,
            Engine.sensitivePattern("25.0330 ~/Documents"),
        )
        // Sensitive pattern in key takes precedence over value.
        assertEquals(
            listOf("a@b:email"),
            reasons(listOf(entry("a@b", "10.0.0.1"))),
        )
        // Combining mark after slash still triggers absolutePath.
        assertEquals(ThermalFramePrivacyReason.ABSOLUTE_PATH, Engine.sensitivePattern("/\u0301"))
        // Verdict isAccepted helper.
        assertTrue(Engine.validateDiagnosticPayload(emptyList()).isAccepted)
        assertFalse(Engine.validateDiagnosticPayload(listOf(entry("note", "x"))).isAccepted)

        // Error line formatting matches Swift's "\(error)" output.
        assertEquals(
            "X1 frame error=noSamples",
            Engine.line(ThermalFrameStandardCase("X1", ThermalFrameCaseInput.Frame(ThermalFrameRefreshTarget.HZ60, emptyList()), "")),
        )
        assertEquals(
            "X2 frame error=sampleOutOfRange(index: 0, us: -5)",
            Engine.line(ThermalFrameStandardCase("X2", ThermalFrameCaseInput.Frame(ThermalFrameRefreshTarget.HZ60, listOf(-5L)), "")),
        )
        assertEquals(
            "X3 guard error=noTicks",
            Engine.line(ThermalFrameStandardCase("X3", ThermalFrameCaseInput.GuardRun(ThermalFrameDeviceClass.GB6, emptyList()), "")),
        )
        assertEquals(
            "X4 guard error=negativeTime(sec: -1)",
            Engine.line(
                ThermalFrameStandardCase(
                    "X4",
                    ThermalFrameCaseInput.GuardRun(ThermalFrameDeviceClass.GB6, listOf(tick(-1, ThermalFrameHeat.NOMINAL, 100))),
                    "",
                ),
            ),
        )
        assertEquals(
            "X5 guard error=timeWentBackwards(previous: 5, sec: 4)",
            Engine.line(
                ThermalFrameStandardCase(
                    "X5",
                    ThermalFrameCaseInput.GuardRun(
                        ThermalFrameDeviceClass.GB6,
                        listOf(tick(5, ThermalFrameHeat.NOMINAL, 100), tick(4, ThermalFrameHeat.NOMINAL, 100)),
                    ),
                    "",
                ),
            ),
        )
        assertEquals(
            "X6 guard error=negativeMemory(miB: -2)",
            Engine.line(
                ThermalFrameStandardCase(
                    "X6",
                    ThermalFrameCaseInput.GuardRun(ThermalFrameDeviceClass.GB6, listOf(tick(0, ThermalFrameHeat.NOMINAL, -2))),
                    "",
                ),
            ),
        )
        assertEquals(
            "X7 guard error=hitchesOutOfRange(count: -1)",
            Engine.line(
                ThermalFrameStandardCase(
                    "X7",
                    ThermalFrameCaseInput.GuardRun(ThermalFrameDeviceClass.GB6, listOf(tick(0, ThermalFrameHeat.NOMINAL, 100, -1))),
                    "",
                ),
            ),
        )

        // Overflow traps before mutating state (matching Swift's trapping integer multiplication).
        assertThrows(ArithmeticException::class.java) {
            Engine.classify(p95Us = Long.MAX_VALUE / 10, maxUs = 10_000L, budgetUs = Registry.BUDGET_60HZ_US)
        }
        assertThrows(ArithmeticException::class.java) {
            Engine.memoryTier(memoryMiB = Long.MAX_VALUE / 10, device = ThermalFrameDeviceClass.GB6)
        }
        val state = ThermalFrameGuardState(device = ThermalFrameDeviceClass.GB6)
        stepSuccess(state, tick(5, ThermalFrameHeat.SERIOUS, 900))
        val snapshotBeforeOverflow = state.copy()
        assertThrows(ArithmeticException::class.java) {
            Engine.step(state, tick(10, ThermalFrameHeat.NOMINAL, Long.MAX_VALUE / 10))
        }
        assertEquals(snapshotBeforeOverflow, state)

        // Window value equality and registry tierSpec lookup.
        val w1 = ThermalFrameWindow().apply { append(8_333L); append(16_667L) }
        val w2 = ThermalFrameWindow().apply { append(8_333L); append(16_667L) }
        val w3 = ThermalFrameWindow().apply { append(8_333L) }
        assertEquals(w1, w2)
        assertEquals(w1.hashCode(), w2.hashCode())
        assertNotEquals(w1, w3)
        for (tier in QualityProtectionTier.entries) {
            assertEquals(tier, assertNotNullAndGet(Registry.tierSpec(tier)).tier)
            assertEquals(tier, QualityProtectionTier.fromLevel(tier.level))
        }
        assertNull(QualityProtectionTier.fromLevel(-1))
        assertNull(QualityProtectionTier.fromLevel(4))
    }

    @Test
    fun codecWritesSwiftsSortedKeysAndRefusesMalformedJson() {
        val encodedTier = Codec.encodeTiers(listOf(Registry.tiers.first()))
        assertEquals(
            """[{"boxModeBuildings":false,"frameCapFps":120,"level":0,"lodStepDown":0,"particleKeepPermille":1000,"shadows":true,"tier":"tier0Full"}]""",
            encodedTier,
        )
        val encodedCase = Codec.encodeStandardCases(listOf(Registry.standardCases.first()))
        assertTrue(encodedCase.startsWith("""[{"expectedLine":"C01 """))
        assertTrue(encodedCase.contains(""""input":{"frame":{"refresh":120,"samplesUs":[8100,"""))

        for (malformed in listOf(
            "",
            "{}",
            """[{"id":"C01","input":{},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"frame":{"refresh":90,"samplesUs":[100]}},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"frame":{"refresh":60,"samplesUs":[100]},"privacy":{"entries":[]}},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"unknown":{}},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"guardRun":{"device":"gb2","ticks":[]}},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"guardRun":{"device":"gb6","ticks":[{"sec":0,"heat":"hot","memoryMiB":0,"hitches":0}]}},"expectedLine":"x"}]""",
            """[{"id":"C01","input":{"privacy":{"entries":[{"key":"a"}]}},"expectedLine":"x"}]""",
        )) {
            assertNull(malformed, Codec.decodeStandardCases(malformed))
        }
        for (malformed in listOf(
            "",
            "{}",
            """[{"tier":"tier9","level":0,"frameCapFps":60,"particleKeepPermille":0,"lodStepDown":0,"shadows":false,"boxModeBuildings":false}]""",
            """[{"tier":"tier0Full","level":0,"frameCapFps":"60","particleKeepPermille":0,"lodStepDown":0,"shadows":false,"boxModeBuildings":false}]""",
        )) {
            assertNull(malformed, Codec.decodeTiers(malformed))
        }
    }

    // endregion
    // region Android-only: cross-platform zero-drift checks & FNV-1a 64 source locks

    private fun swiftBlock(text: String, header: String): String {
        val start = text.indexOf(header)
        assertTrue("$header is not in the Swift source", start >= 0)
        val end = text.indexOf("\n}\n", start)
        assertTrue("$header has no end", end > start)
        return text.substring(start, end)
    }

    private fun swiftEnumCases(text: String, name: String): List<String> =
        Regex("""(?m)^    case ([a-zA-Z]\w*)""").findAll(swiftBlock(text, "enum $name:")).map { it.groupValues[1] }.toList()

    private fun swiftStoredFields(text: String, name: String): List<String> =
        Regex("""(?m)^    (?:public )?(?:private\(set\) )?var (\w+): [^{\n]+$""")
            .findAll(swiftBlock(text, "struct $name:"))
            .map { it.groupValues[1] }
            .toList()

    private fun kotlinFields(type: Class<*>): List<String> =
        type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name }

    @Test
    fun swiftEnumsStructsConstantsAndTablesMatchThePort() {
        val spec = repositoryText(SPEC_PATH)
        val engine = repositoryText(ENGINE_PATH)

        // All 8 raw-value enums match cases and order.
        val rawEnums: List<Pair<String, List<String>>> = listOf(
            "ThermalFrameValueSource" to ThermalFrameValueSource.entries.map { it.rawValue },
            "ThermalFrameDeviceClass" to ThermalFrameDeviceClass.entries.map { it.rawValue },
            "ThermalFrameHeat" to ThermalFrameHeat.entries.map { it.rawValue },
            "ThermalFrameSmoothness" to ThermalFrameSmoothness.entries.map { it.rawValue },
            "QualityProtectionTier" to QualityProtectionTier.entries.map { it.rawValue },
            "ThermalFramePrivacyReason" to ThermalFramePrivacyReason.entries.map { it.rawValue },
        )
        for ((name, raws) in rawEnums) assertEquals(name, swiftEnumCases(spec, name), raws)
        assertEquals(
            swiftEnumCases(spec, "ThermalFrameRefreshTarget"),
            ThermalFrameRefreshTarget.entries.map { "hz${it.rawValue}" },
        )
        assertEquals(
            swiftEnumCases(engine, "ThermalFrameGuardAction"),
            ThermalFrameGuardAction.entries.map { it.rawValue },
        )

        // Associated-value enums match sealed interface variants.
        assertEquals(listOf("frame", "guardRun", "privacy"), swiftEnumCases(spec, "ThermalFrameCaseInput"))
        assertEquals(listOf("accepted", "rejectedPrivacyViolation"), swiftEnumCases(engine, "ThermalFramePrivacyVerdict"))
        assertEquals(listOf("noSamples", "sampleOutOfRange"), swiftEnumCases(engine, "ThermalFrameGradeError"))
        assertEquals(
            listOf("negativeTime", "timeWentBackwards", "negativeMemory", "hitchesOutOfRange"),
            swiftEnumCases(engine, "ThermalFrameGuardError"),
        )

        // Every Swift struct's stored fields match Kotlin data class fields in name and order.
        val structs: List<Triple<String, String, Class<*>>> = listOf(
            Triple(spec, "ThermalFrameThreshold", ThermalFrameThreshold::class.java),
            Triple(spec, "ThermalFrameMemoryRedLine", ThermalFrameMemoryRedLine::class.java),
            Triple(spec, "ThermalFrameHeatRule", ThermalFrameHeatRule::class.java),
            Triple(spec, "ThermalFrameTierSpec", ThermalFrameTierSpec::class.java),
            Triple(spec, "ThermalFrameDiagnosticField", ThermalFrameDiagnosticField::class.java),
            Triple(spec, "ThermalFrameDiagnosticEntry", ThermalFrameDiagnosticEntry::class.java),
            Triple(spec, "ThermalFrameGuardTick", ThermalFrameGuardTick::class.java),
            Triple(spec, "ThermalFrameStandardCase", ThermalFrameStandardCase::class.java),
            Triple(spec, "ThermalFrameScenario", ThermalFrameScenario::class.java),
            Triple(engine, "ThermalFramePrivacyViolation", ThermalFramePrivacyViolation::class.java),
            Triple(engine, "ThermalFrameWindowGrade", ThermalFrameWindowGrade::class.java),
            Triple(engine, "ThermalFrameGuardDecision", ThermalFrameGuardDecision::class.java),
            Triple(engine, "ThermalFrameGuardState", ThermalFrameGuardState::class.java),
        )
        for ((source, name, type) in structs) {
            val swift = swiftStoredFields(source, name)
            assertTrue("$name has no stored fields in Swift", swift.isNotEmpty())
            assertEquals(name, swift, kotlinFields(type))
        }

        // All 21 Swift integer static lets match Kotlin Registry constants.
        val swiftLets = Regex("""(?m)^    static let (\w+) = ([\d_]+)$""")
            .findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        val expectedLets = mapOf(
            "decision" to Registry.DECISION.toLong(),
            "microsecondsPerSecond" to Registry.MICROSECONDS_PER_SECOND,
            "permilleWhole" to Registry.PERMILLE_WHOLE,
            "budget60HzUs" to Registry.BUDGET_60HZ_US,
            "budget120HzUs" to Registry.BUDGET_120HZ_US,
            "smoothP95Permille" to Registry.SMOOTH_P95_PERMILLE,
            "smoothMaxUs" to Registry.SMOOTH_MAX_US,
            "minorJankP95Permille" to Registry.MINOR_JANK_P95_PERMILLE,
            "hitchFrameUs" to Registry.HITCH_FRAME_US,
            "hangFrameUs" to Registry.HANG_FRAME_US,
            "windowCapacity" to Registry.WINDOW_CAPACITY.toLong(),
            "maxSampleUs" to Registry.MAX_SAMPLE_US,
            "memoryTier1Permille" to Registry.MEMORY_TIER1_PERMILLE,
            "memoryTier2Permille" to Registry.MEMORY_TIER2_PERMILLE,
            "memoryTier3Permille" to Registry.MEMORY_TIER3_PERMILLE,
            "hitchTier1Count" to Registry.HITCH_TIER1_COUNT.toLong(),
            "hitchTier2Count" to Registry.HITCH_TIER2_COUNT.toLong(),
            "escalationDelaySec" to Registry.ESCALATION_DELAY_SEC,
            "recoveryCooldownSec" to Registry.RECOVERY_COOLDOWN_SEC,
            "coordinateFractionDigits" to Registry.COORDINATE_FRACTION_DIGITS.toLong(),
            "identifierHexDigits" to Registry.IDENTIFIER_HEX_DIGITS.toLong(),
        )
        assertEquals(21, swiftLets.size)
        assertEquals(expectedLets, swiftLets)

        val swiftRedactionPlaceholder = Regex("""(?m)^    public static let redactionPlaceholder = "([^"]+)"$""")
            .find(engine)?.groupValues?.get(1)
        assertEquals(swiftRedactionPlaceholder, Engine.REDACTION_PLACEHOLDER)

        // Tables: thresholds, memoryRedLines, heatRules, tiers, diagnosticFields, scenarios, standardCases.
        val swiftThresholds = Regex("""ThermalFrameThreshold\(id: "(\w+)", value: (\w+), unit: "(\w+)", source: \.(\w+)\)""")
            .findAll(spec)
            .map { listOf(it.groupValues[1], swiftLets.getValue(it.groupValues[2]).toString(), it.groupValues[3], it.groupValues[4]) }
            .toList()
        assertEquals(
            swiftThresholds,
            Registry.thresholds.map { listOf(it.id, it.value.toString(), it.unit, it.source.rawValue) },
        )

        val swiftRedLines = Regex("""ThermalFrameMemoryRedLine\(device: \.(\w+), redLineMiB: ([\d_]+), source: \.(\w+)\)""")
            .findAll(spec)
            .map { listOf(it.groupValues[1], it.groupValues[2].replace("_", ""), it.groupValues[3]) }
            .toList()
        assertEquals(
            swiftRedLines,
            Registry.memoryRedLines.map { listOf(it.device.rawValue, it.redLineMiB.toString(), it.source.rawValue) },
        )

        val swiftHeatRules = Regex("""ThermalFrameHeatRule\(heat: \.(\w+), requiredTier: \.(\w+), source: \.(\w+)\)""")
            .findAll(spec)
            .map { listOf(it.groupValues[1], it.groupValues[2], it.groupValues[3]) }
            .toList()
        assertEquals(
            swiftHeatRules,
            Registry.heatRules.map { listOf(it.heat.rawValue, it.requiredTier.rawValue, it.source.rawValue) },
        )

        val swiftTiers = Regex(
            """ThermalFrameTierSpec\(tier: \.(\w+), level: (\d+), frameCapFps: ([\d_]+), particleKeepPermille: ([\d_]+), lodStepDown: (\d+), shadows: (true|false), boxModeBuildings: (true|false)\)""",
        ).findAll(spec).map { m ->
            listOf(
                m.groupValues[1],
                m.groupValues[2],
                m.groupValues[3].replace("_", ""),
                m.groupValues[4].replace("_", ""),
                m.groupValues[5],
                m.groupValues[6],
                m.groupValues[7],
            )
        }.toList()
        assertEquals(
            swiftTiers,
            Registry.tiers.map {
                listOf(
                    it.tier.rawValue,
                    it.level.toString(),
                    it.frameCapFps.toString(),
                    it.particleKeepPermille.toString(),
                    it.lodStepDown.toString(),
                    it.shadows.toString(),
                    it.boxModeBuildings.toString(),
                )
            },
        )

        val swiftFields = Regex(
            """ThermalFrameDiagnosticField\(key: "(\w+)", allowedWords: \[(.*?)\], minimum: ([\d_]+), maximum: ([\d_]+)\)""",
        ).findAll(spec).map { m ->
            val words = Regex(""""([^"]+)"""").findAll(m.groupValues[2]).map { it.groupValues[1] }.toList()
            ThermalFrameDiagnosticField(
                key = m.groupValues[1],
                allowedWords = words,
                minimum = m.groupValues[3].replace("_", "").toLong(),
                maximum = m.groupValues[4].replace("_", "").toLong(),
            )
        }.toList()
        assertEquals(swiftFields, Registry.diagnosticFields)

        val swiftPatternOrder = Regex("""\.(\w+)""")
            .findAll(spec.substringAfter("static let sensitivePatternOrder: [ThermalFramePrivacyReason] = [").substringBefore("]"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(swiftPatternOrder, Registry.sensitivePatternOrder.map { it.rawValue })

        val swiftScenarios = Regex("""ThermalFrameScenario\(id: "(\w+)", title: "([^"]+)", caseIDs: \[(.*?)\]\)""")
            .findAll(spec)
            .map { m ->
                ThermalFrameScenario(
                    id = m.groupValues[1],
                    title = m.groupValues[2],
                    caseIDs = Regex(""""([^"]+)"""").findAll(m.groupValues[3]).map { it.groupValues[1] }.toList(),
                )
            }
            .toList()
        assertEquals(swiftScenarios, Registry.scenarios)

        val swiftExpectedLines = Regex("""expectedLine: "([^"]+)"""")
            .findAll(spec)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(swiftExpectedLines, Registry.standardCases.map { it.expectedLine })
    }

    @Test
    fun everyIOSTestAndEngineFunctionHasAKotlinTwin() {
        val swiftTests = Regex("""func (test\w+)\(""").findAll(repositoryText(TESTS_PATH)).map { it.groupValues[1] }.toList()
        assertEquals(23, swiftTests.size)
        val kotlinTests = AppStoreThermalFrameGuardEngineTest::class.java.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        for (name in swiftTests) assertTrue("$name has no Kotlin twin", name in kotlinTests)

        val swiftEngineFunctions = Regex("""(?m)^    (?:(?:public|private) )?static func (\w+)""")
            .findAll(repositoryText(ENGINE_PATH))
            .map { it.groupValues[1] }
            .toSet()
        val kotlinFunctions = Engine::class.java.declaredMethods.map { it.name.substringBefore('$').substringBefore('-') }.toSet()
        for (name in swiftEngineFunctions) assertTrue("Engine.$name is not ported", name in kotlinFunctions)
    }

    @Test
    fun swiftSourcesFnv1a64HashLocksMatch() {
        // Verify FNV-1a 64-bit standard vectors first.
        assertEquals(0xcbf2_9ce4_8422_2325uL, fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, fnv1a64("a"))
        assertEquals(0x8594_4171_f739_67e8uL, fnv1a64("foobar"))

        val actual = SWIFT_SOURCE_LOCKS.keys.associateWith { path ->
            val stripped = repositoryText(path).lines()
                .filterNot { it.trimStart().startsWith("//") }
                .joinToString("") { line -> line.filterNot { it.isWhitespace() } }
            fnv1a64(stripped)
        }
        val report = actual.entries.joinToString("\n") { (path, hash) -> "$path 0x%016x".format(hash.toLong()) }
        assertEquals(report, SWIFT_SOURCE_LOCKS, actual)
    }

    @Test
    fun portIsPureIntegerClockFreeZeroImportsAndNoClassNameClash() {
        val targetFiles = setOf("AppStoreThermalFrameGuardSpec.kt", "AppStoreThermalFrameGuardEngine.kt")
        for (file in targetFiles) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("""(?s)/\*.*?\*/"""), "")
                .replace(Regex("//.*"), "")
            assertFalse("$file must not have imports", Regex("""(?m)^import """).containsMatchIn(code))
            assertFalse(
                "$file must remain integer-only",
                Regex("""\b(Float|Double|BigDecimal|toFloat|toDouble)\b""").containsMatchIn(code),
            )
            assertFalse(
                "$file must stay deterministic and platform-independent",
                Regex("""System\.(currentTimeMillis|nanoTime)|Instant\.now|Random\b|import android""").containsMatchIn(code),
            )
        }

        // Two top-level types whose names differ only in case cannot share a package on a case-insensitive disk.
        val declared = Regex(
            """(?m)^(?:(?:public |internal |private |data |enum |sealed |abstract |open |value |annotation )*)(?:class|object|interface|typealias) (\w+)""",
        )
        val all = File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame")
            .listFiles { file -> file.extension == "kt" }!!
            .flatMap { file -> declared.findAll(file.readText()).map { it.groupValues[1] to file.name }.toList() }
        val ours = all.filter { it.second in targetFiles }.map { it.first }.toSet()
        val others = all.filter { it.second !in targetFiles }.map { it.first.lowercase() }.toSet()
        assertTrue("AppStoreThermalFrameGuardRegistry" in ours)
        assertTrue("AppStoreThermalFrameGuardEngine" in ours)
        for (name in ours) assertFalse("$name clashes with another top-level declaration", name.lowercase() in others)

        val doc = repositoryText(ANDROID_DECISION_PATH)
        assertTrue(doc.startsWith("### 2128. "))
        assertTrue(doc.contains("0xbecd83b26e199757"))
        assertTrue(doc.contains("0xf55be30d4da12a75"))
    }

    private fun <T> assertNotNullAndGet(value: T?): T {
        assertNotNull(value)
        return value!!
    }

    // endregion
}
