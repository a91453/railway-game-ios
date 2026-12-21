package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1727: the traction power advisor ported from iOS
 * `TractionPowerNeutralSectionAdvisor` (decision 1633) and its rules
 * (decision 1501), held to the 29 reference cases of
 * `TractionPowerNeutralSectionSpec.swift` and the figures
 * `TractionPowerNeutralSectionAdvisorTests.swift` pins.
 */
class TractionPowerNeutralSectionAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private data class Ref(
        val id: String,
        val profile: String,
        val boundary: String,
        val fromSideA: Boolean,
        val entryKmh: Int,
        val poweredInside: Boolean,
        val gradeOverride: Int?,
        val expected: String,
    )

    /** `TractionPowerNeutralSectionSpec.referenceCases`. */
    private val references = listOf(
        Ref("moji-415-clear", "acdc-60hz-emu", "moji", true, 70, false, null, "clear:62"),
        Ref("moji-415-slow", "acdc-60hz-emu", "moji", true, 25, false, null, "accelerate:30"),
        Ref("moji-eh500-clear", "triple-current-locomotive", "moji", false, 60, false, null, "clear:61"),
        Ref("moji-815-blocked", "kyushu-ac60-emu", "moji", false, 60, false, null, "blocked:unsupportedVoltage-1500"),
        Ref("moji-223-blocked", "dc1500-emu", "moji", true, 60, false, null, "blocked:missingACTransformer"),
        Ref("moji-415-powered", "acdc-60hz-emu", "moji", true, 70, true, null, "powered"),
        Ref("toride-e531-overspeed", "acdc-50hz-emu", "toride-fujishiro", true, 125, false, null, "overspeed:120"),
        Ref("toride-415-frequency", "acdc-60hz-emu", "toride-fujishiro", true, 90, false, null, "blocked:unsupportedFrequency-50"),
        Ref("tsuruga-521-stopped", "acdc-60hz-emu", "tsuruga-minamiimajo", true, 0, false, null, "accelerate:39"),
        Ref("tsuruga-eh500-heavy", "triple-current-locomotive", "tsuruga-minamiimajo", true, 40, false, null, "accelerate:57"),
        Ref("fujikawa-n700s", "shinkansen-60hz", "fujikawa", true, 285, false, null, "groundSwitched"),
        Ref("karuizawa-e7", "shinkansen-dual-frequency", "karuizawa-sakudaira", true, 260, false, null, "groundSwitched"),
        Ref("karuizawa-e5-blocked", "shinkansen-50hz", "karuizawa-sakudaira", true, 260, false, null, "blocked:unsupportedFrequency-60"),
        Ref("qidu-emu3000-clear", "tra-ac25-emu", "tra-qidu", true, 80, false, null, "clear:74"),
        Ref("qidu-emu3000-slow", "tra-ac25-emu", "tra-qidu", true, 20, false, null, "accelerate:29"),
        Ref("hualien-emu-uphill-stall", "tra-ac25-emu", "tra-hualien", true, 15, false, null, "accelerate:31"),
        Ref("xinzuoying-downhill", "tra-ac25-emu", "tra-xinzuoying", true, 15, false, null, "clear:15"),
        Ref("hsinchu-emu-powered", "tra-ac25-emu", "tra-hsinchu", true, 100, true, null, "powered"),
        Ref("thsr-700t-clear", "thsr-700t", "thsr-hsinchu-miaoli", true, 300, false, null, "clear:298"),
        Ref("thsr-700t-crawl", "thsr-700t", "thsr-hsinchu-miaoli", true, 10, false, null, "accelerate:35"),
        Ref("moji-eh500-steep-what-if", "triple-current-locomotive", "moji", true, 40, false, 300, "prohibited:88"),
        Ref("moji-diesel-own-engine", "diesel", "moji", true, 40, false, null, "selfPowered"),
        Ref("fujikawa-n700s-overspeed", "shinkansen-60hz", "fujikawa", true, 300, false, null, "overspeed:285"),
        Ref("ikoma-keihanna", "third-rail-750", "ikoma", true, 30, false, null, "blocked:missingPantograph,unsupportedVoltage-1500,boundaryClosed"),
        Ref("ikoma-8a", "dc1500-emu", "ikoma", false, 30, false, null, "blocked:missingThirdRailShoe,unsupportedVoltage-750,boundaryClosed"),
        Ref("fushimi-n1000", "third-rail-600", "nagoya-fushimi", true, 30, false, null, "blocked:missingPantograph,unsupportedVoltage-1500,boundaryClosed"),
        Ref("sandiaoling-emu", "tra-ac25-emu", "sandiaoling", true, 30, false, null, "blocked:needsSelfPower"),
        Ref("sandiaoling-diesel", "diesel", "sandiaoling", true, 30, false, null, "selfPowered"),
        Ref("kinosaki-diesel", "diesel", "kinosakionsen", false, 40, false, null, "selfPowered"),
    )

    private fun train(kind: TractionTrainKind, cars: Int, length: Int, name: String = "T", topSpeed: Int? = null, id: Long = 0) =
        TractionFleetTrain(trainId = id, name = name, kind = kind, cars = cars, lengthMetres = length, topSpeedKmh = topSpeed)

    // MARK: - Rules (decision 1501)

    @Test
    fun everyReferenceCaseGivesItsVerdict() {
        assertEquals(29, references.size)
        for (case in references) {
            val profile = TractionPowerNeutralSectionSpec.profile(case.profile)!!
            val boundary = TractionPowerNeutralSectionSpec.boundary(case.boundary)!!
            val verdict = TractionPowerNeutralSectionEngine.assess(
                profile, boundary, case.fromSideA, case.entryKmh, case.poweredInside, case.gradeOverride,
            )
            assertEquals(case.id, case.expected, TractionPowerNeutralSectionEngine.verdictCode(verdict))
        }
    }

    @Test
    fun squareRootFloorsAndCoastingStopsAtTheStall() {
        assertEquals(0L, TractionPowerNeutralSectionEngine.isqrt(0))
        assertEquals(3L, TractionPowerNeutralSectionEngine.isqrt(15))
        assertEquals(4L, TractionPowerNeutralSectionEngine.isqrt(16))
        assertEquals(3_037_000_499L, TractionPowerNeutralSectionEngine.isqrt(Long.MAX_VALUE))
        val still = TractionPowerNeutralSectionEngine.coast(0, 10, 0, RunningResistance.METRO, 110)
        assertEquals(0, still.exitKmh)
        assertEquals(1, still.stalledAtMetre)
        assertEquals(CoastingResult(40, null), TractionPowerNeutralSectionEngine.coast(40, 0, 0, RunningResistance.METRO, 110))
    }

    @Test
    fun regionsFromTheMapCentre() {
        assertEquals(TractionRegion.TAIWAN, TractionRegion.of(250_330_000, 1_215_650_000, "TW"))
        assertEquals(TractionRegion.OTHER, TractionRegion.of(250_330_000, 1_215_650_000, "JP"))
        assertEquals(TractionRegion.KYUSHU, TractionRegion.of(335_900_000, 1_304_200_000, "JP"))
        assertEquals(TractionRegion.SANYO, TractionRegion.of(343_900_000, 1_324_600_000, "JP"))
        assertEquals(TractionRegion.KANSAI, TractionRegion.of(346_900_000, 1_355_000_000, "JP"))
        assertEquals(TractionRegion.CHUBU, TractionRegion.of(351_800_000, 1_369_000_000, "JP"))
        assertEquals(TractionRegion.HOKURIKU, TractionRegion.of(365_600_000, 1_366_500_000, "JP"))
        assertEquals(TractionRegion.KANTO, TractionRegion.of(356_800_000, 1_397_600_000, "JP"))
        assertEquals(TractionRegion.TOHOKU, TractionRegion.of(382_600_000, 1_408_700_000, "JP"))
        assertEquals(TractionRegion.HOKKAIDO, TractionRegion.of(430_600_000, 1_413_500_000, "JP"))
        assertEquals(TractionRegion.OTHER, TractionRegion.of(223_000_000, 1_141_700_000, "HK"))
        assertEquals(TractionRegion.TAIWAN, TractionRegion.of(null as AdvisorRailRegion?))
        assertEquals(TractionRegion.OTHER, TractionRegion.of(AdvisorRailRegion.HONG_KONG))
    }

    // MARK: - The report (decision 1633)

    @Test
    fun emptyFleetHasNoReport() {
        assertNull(TractionPowerNeutralSectionAdvisor.report(emptyList(), TractionRegion.TAIWAN, en))
    }

    @Test
    fun taiwanUsesTheLongestFormationOfEachFamily() {
        val fleet = listOf(
            train(TractionTrainKind.LOCAL, 1, 20, "Push-pull", id = 1),
            train(TractionTrainKind.METRO, 6, 140, id = 2),
            train(TractionTrainKind.DIESEL, 3, 60, id = 3),
            train(TractionTrainKind.DIESEL, 2, 40, id = 4),
            // 12 × 20.3 m, rounded up once.
            train(TractionTrainKind.LOCAL, 12, 244, "Express", id = 5),
            train(TractionTrainKind.HIGH_SPEED, 12, 300, "HSR", id = 6),
        )
        val report = TractionPowerNeutralSectionAdvisor.report(fleet, TractionRegion.TAIWAN, en)!!
        assertEquals(
            listOf(ElectrificationSystem.DC750_THIRD_RAIL, ElectrificationSystem.AC25K_60HZ, ElectrificationSystem.NON_ELECTRIFIED),
            report.supplies.map { it.system },
        )
        assertEquals(listOf(1, 3, 2), report.supplies.map { it.count })
        assertEquals("Estimated fleet power systems · Taiwan", report.heading)
        val qidu = report.crossings.first { it.id == "tra-qidu" }
        assertEquals(304, qidu.breakerOpenMetres)
        assertEquals(29, qidu.minimumEntryKmh)
        assertTrue(qidu.detail!!.contains("Express · 12 cars · Manual cut-off"))
        assertEquals(
            listOf(TractionBlocker.MissingPantograph, TractionBlocker.MissingAcTransformer),
            qidu.blockers[ElectrificationSystem.DC750_THIRD_RAIL],
        )
        assertNull(qidu.blockers[ElectrificationSystem.NON_ELECTRIFIED])
        val highSpeed = report.crossings.first { it.id == "thsr-hsinchu-miaoli" }
        assertEquals(380, highSpeed.breakerOpenMetres)
        assertEquals(35, highSpeed.minimumEntryKmh)
        assertTrue(highSpeed.detail!!.contains("HSR"))
        assertTrue(highSpeed.detail.contains("Automatic cut-off"))
        val end = report.crossings.first { it.id == "sandiaoling" }
        assertEquals(listOf<TractionBlocker>(TractionBlocker.NeedsSelfPower), end.blockers[ElectrificationSystem.AC25K_60HZ])
        assertNull(end.blockers[ElectrificationSystem.NON_ELECTRIFIED])
        assertNull(end.breakerOpenMetres)
        assertEquals("AC 25 kV 60 Hz → No wire", end.supply)
        assertEquals("Only self-powered trains can continue.", end.detail)
    }

    @Test
    fun theFormationsLengthAndTopSpeedMoveTheEstimate() {
        val short = TractionPowerNeutralSectionAdvisor.report(listOf(train(TractionTrainKind.LOCAL, 1, 16)), TractionRegion.TAIWAN, en)!!
        assertEquals(17, short.crossings.first().minimumEntryKmh)
        assertEquals(76, short.crossings.first().breakerOpenMetres)
        val long = TractionPowerNeutralSectionAdvisor.report(listOf(train(TractionTrainKind.LOCAL, 12, 192)), TractionRegion.TAIWAN, en)!!
        assertEquals(short.supplies, long.supplies)
        assertEquals(27, long.crossings.first().minimumEntryKmh)
        assertEquals(252, long.crossings.first().breakerOpenMetres)
        val limited = TractionPowerNeutralSectionAdvisor.report(
            listOf(train(TractionTrainKind.LOCAL, 12, 192, topSpeed = 26)), TractionRegion.TAIWAN, en,
        )!!
        assertNull(limited.crossings.first().minimumEntryKmh)
        assertTrue(limited.crossings.first().warning!!.contains("speed limit"))
        // A formation of unknown length keeps the reference train.
        val unknown = TractionPowerNeutralSectionAdvisor.report(listOf(train(TractionTrainKind.LOCAL, 0, 0)), TractionRegion.TAIWAN, en)!!
        assertEquals(300, unknown.crossings.first().breakerOpenMetres)
        assertTrue(unknown.crossings.first().detail!!.startsWith("Reference train · EMU3000"))
    }

    @Test
    fun kyushuKeepsThe415ExampleAndItsBlockers() {
        val fleet = listOf(
            train(TractionTrainKind.METRO, 6, 120),
            train(TractionTrainKind.LOCAL, 4, 80),
            train(TractionTrainKind.DIESEL, 1, 20),
        )
        val report = TractionPowerNeutralSectionAdvisor.report(fleet, TractionRegion.KYUSHU, en)!!
        assertEquals(
            listOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ, ElectrificationSystem.NON_ELECTRIFIED),
            report.supplies.map { it.system },
        )
        val moji = report.crossings.single()
        assertEquals("moji", moji.id)
        assertEquals(30, moji.minimumEntryKmh)
        assertEquals(480, moji.breakerOpenMetres)
        assertEquals(listOf<TractionBlocker>(TractionBlocker.UnsupportedVoltage(1_500)), moji.blockers[ElectrificationSystem.AC20K_60HZ])
        assertEquals(listOf<TractionBlocker>(TractionBlocker.MissingAcTransformer), moji.blockers[ElectrificationSystem.DC1500_OVERHEAD])
        assertEquals("DC 1500 V overhead → AC 20 kV 60 Hz", moji.supply)
    }

    @Test
    fun kansaiThirdRailMeetsTheWireWithNoThroughTrack() {
        val report = TractionPowerNeutralSectionAdvisor.report(
            listOf(train(TractionTrainKind.METRO, 8, 150), train(TractionTrainKind.LOCAL, 8, 160), train(TractionTrainKind.DIESEL, 1, 20)),
            TractionRegion.KANSAI, en,
        )!!
        val ikoma = report.crossings.first { it.id == "ikoma" }
        assertEquals(
            listOf(TractionBlocker.MissingPantograph, TractionBlocker.UnsupportedVoltage(1_500), TractionBlocker.BoundaryClosed),
            ikoma.blockers[ElectrificationSystem.DC750_THIRD_RAIL],
        )
        assertEquals(TractionBlocker.MissingThirdRailShoe, ikoma.blockers[ElectrificationSystem.DC1500_OVERHEAD]?.first())
        assertEquals(listOf<TractionBlocker>(TractionBlocker.BoundaryClosed), ikoma.blockers[ElectrificationSystem.NON_ELECTRIFIED])
        assertEquals("Third rail and overhead lines have no through track here.", ikoma.warning)
        assertNull(ikoma.detail)
        assertEquals(39, report.crossings.first { it.id == "tsuruga-minamiimajo" }.minimumEntryKmh)
    }

    @Test
    fun aMapOutsideTheRegionsBorrowsNoBoundary() {
        val report = TractionPowerNeutralSectionAdvisor.report(
            listOf(train(TractionTrainKind.HIGH_SPEED, 8, 200), train(TractionTrainKind.DIESEL, 2, 40)), TractionRegion.OTHER, en,
        )!!
        assertEquals(listOf(ElectrificationSystem.NON_ELECTRIFIED, null), report.supplies.map { it.system })
        assertEquals("Unclassified stock", report.supplies.last().label)
        assertTrue(report.crossings.isEmpty())
        assertEquals("No representative power boundary for this map.", report.caption)
        assertEquals("Estimated fleet power systems", report.heading)
    }

    @Test
    fun everyLanguageSaysTheSameReport() {
        val fleet = listOf(train(TractionTrainKind.LOCAL, 12, 192, "區間車"), train(TractionTrainKind.METRO, 6, 140))
        val zhReport = TractionPowerNeutralSectionAdvisor.report(fleet, TractionRegion.TAIWAN, zh)!!
        assertEquals("車隊供電制式估算 · 台灣", zhReport.heading)
        assertEquals("交流 25 kV 60 Hz", zhReport.supplies.first { it.system == ElectrificationSystem.AC25K_60HZ }.label)
        assertEquals("直流 750 V 第三軌", zhReport.supplies.first().label)
        assertTrue(zhReport.crossings.first().detail!!.contains("最低進相速度 27 km/h・主斷路器斷開距離 252 m"))
        assertTrue(zhReport.crossings.first().warning!!.contains("直流 750 V 第三軌 × 1 無法直通・缺少集電弓"))
        val jaReport = TractionPowerNeutralSectionAdvisor.report(fleet, TractionRegion.TAIWAN, ja)!!
        assertEquals("保有車両の電源方式（推定） · 台湾", jaReport.heading)
        assertTrue(jaReport.crossings.first().detail!!.contains("12両"))
        assertTrue(jaReport.crossings.first().warning!!.contains("直流 750 V 第三軌条の1編成は直通不可・パンタグラフなし"))
        assertEquals("電化方式とデッドセクションの惰行ガイド", TractionPowerNeutralSectionAdvisor.title(ja))
        assertEquals(3, AdvisorLanguage.entries.map { TractionPowerNeutralSectionAdvisor.title(it) }.toSet().size)
        val source = StringsAndWiringTestSources.source("TractionPowerNeutralSectionAdvisor.kt")
        for (term in listOf("折返し", "閉そく", "台湾鉄道", "軽鉄")) assertFalse(term, source.contains(term))
    }
}
