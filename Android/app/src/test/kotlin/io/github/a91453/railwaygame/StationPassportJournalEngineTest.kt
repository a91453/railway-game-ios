package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.StationPassportJournalEngine as Engine
import io.github.a91453.railwaygame.StationPassportJournalSpec as Spec

/**
 * Decision 2066: iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/StationPassportJournalTests.swift`) with the
 * same numbers, the 90,000 random questions both platforms answer with the same
 * checksums, and the Swift files read as text and held to the Kotlin ones.
 */
class StationPassportJournalEngineTest {
    private val taiwan = StationPassportRegion.TAIWAN
    private val hongKong = StationPassportRegion.HONG_KONG

    private fun station(
        id: String, region: StationPassportRegion = taiwan, kind: StationPassportKind = StationPassportKind.ORDINARY,
        stops: Long = 0, passengers: Long = 0, stamped: Boolean = false,
    ) = StationPassportInput(id, region, kind, stops, passengers, stamped)

    /** [count] stations of [region], the first [collected] of them visited once. */
    private fun many(count: Int, collected: Int, region: StationPassportRegion = taiwan) =
        (0 until count).map { station("s$it", region, stops = if (it < collected) 1 else 0) }

    // Levels

    @Test
    fun levelsAtEachThreshold() {
        val expected = listOf(
            Long.MIN_VALUE to 0, -1L to 0, 0L to 0, 1L to 1, 9L to 1, 10L to 2, 49L to 2, 50L to 3, 199L to 3, 200L to 4, Long.MAX_VALUE to 4,
        )
        for ((stops, level) in expected) assertEquals("$stops", level, Engine.level(stops, 0, false).rawValue)
    }

    @Test
    fun passengersReachBronzeAndNoFurther() {
        assertEquals(StationPassportLevel.UNCOLLECTED, Engine.level(0, -5, false))
        assertEquals(StationPassportLevel.INK, Engine.level(0, 1, false))
        assertEquals(StationPassportLevel.INK, Engine.level(0, 999, false))
        assertEquals(StationPassportLevel.BRONZE, Engine.level(0, 1_000, false))
        assertEquals(StationPassportLevel.BRONZE, Engine.level(49, Long.MAX_VALUE, false))
    }

    @Test
    fun aStampOnceCollectedIsInkAtLeast() {
        assertEquals(StationPassportLevel.INK, Engine.level(0, 0, true))
        assertEquals(StationPassportLevel.INK, Engine.level(Long.MIN_VALUE, Long.MIN_VALUE, true))
        assertEquals(StationPassportLevel.SILVER, Engine.level(50, 0, true))
    }

    @Test
    fun whatIsLeftToTheNextLevel() {
        fun left(stamp: StationPassportStamp) = listOf(stamp.stopsToNext, stamp.passengersToNext, stamp.progressPermille)
        val new = Engine.stamp(station("a", stops = -7, passengers = Long.MIN_VALUE))
        assertEquals(listOf(0L, 0L), listOf(new.stops, new.passengers))
        assertEquals(listOf(1L, null, 0L), left(new))
        assertFalse(new.isCollected)
        // Bronze is as near as the nearer of its two ways.
        assertEquals(listOf(7L, 60L, 940L), left(Engine.stamp(station("a", stops = 3, passengers = 940))))
        assertEquals(listOf(1L, 900L, 900L), left(Engine.stamp(station("a", stops = 9, passengers = 100))))
        assertEquals(listOf(1L, null, 995L), left(Engine.stamp(station("a", stops = 199, passengers = Long.MAX_VALUE))))
        val gold = Engine.stamp(station("a", stops = Long.MAX_VALUE, passengers = Long.MAX_VALUE))
        assertEquals(listOf(0L, null, 1_000L), left(gold))
        assertTrue(gold.isCollected)
    }

    // Designs

    @Test
    fun hashIsFnv1a() {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in "大阪".encodeToByteArray() + byteArrayOf(-1) + "kansai".encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        assertEquals(hash, Engine.stableHash("大阪", StationPassportRegion.KANSAI))
    }

    @Test
    fun designsAreFixedForGood() {
        val designs = listOf(
            Triple("台北", taiwan, StationPassportKind.SIGNATURE_TERMINUS),
            Triple("猴硐", taiwan, StationPassportKind.ORDINARY),
            Triple("金鐘", hongKong, StationPassportKind.INTERCHANGE_HUB),
            Triple("博多", StationPassportRegion.KYUSHU_YAMAGUCHI, StationPassportKind.SIGNATURE_TERMINUS),
            Triple("門司港", StationPassportRegion.KYUSHU_YAMAGUCHI, StationPassportKind.CULTURAL_LANDMARK),
            Triple("大阪", StationPassportRegion.KANSAI, StationPassportKind.INTERCHANGE_HUB),
            Triple("Rovaniemi", StationPassportRegion.ROVANIEMI, StationPassportKind.SIGNATURE_TERMINUS),
            Triple("Kemijärvi", StationPassportRegion.ROVANIEMI, StationPassportKind.ORDINARY),
        )
        val lines = designs.map { (id, region, kind) ->
            val design = Engine.design(id, region, kind)
            "$id ${design.frame.rawValue} ${design.colorSlot} ${design.rays}-${design.rings}-${design.glyph} ${design.serialText}"
        }
        assertEquals(
            listOf(
                "台北 stationWindow 0 9-2-8 9575",
                "猴硐 circle 2 5-1-14 9350",
                "金鐘 octagon 5 9-4-11 8614",
                "博多 stationWindow 1 3-2-15 8389",
                "門司港 vermilionTorii 7 8-1-6 6951",
                "大阪 stationWindow 3 10-2-9 0818",
                "Rovaniemi snowflakeArctic 1 6-2-5 6664",
                "Kemijärvi circle 6 9-2-14 6559",
            ),
            lines,
        )
    }

    @Test
    fun designPartsStayInRange() {
        val designs = List(60_000) { Engine.design("s$it", taiwan, StationPassportKind.ORDINARY) }
        assertTrue(designs.all { it.serial in 1..9_999 && it.serialText.length == 4 })
        assertEquals((0 until 512).toSet(), designs.map { it.motif }.toSet())
        assertEquals((0 until 8).toSet(), designs.map { it.colorSlot }.toSet())
        assertEquals((3..10).toSet(), designs.map { it.rays }.toSet())
        assertEquals((1..4).toSet(), designs.map { it.rings }.toSet())
        assertEquals((0 until 16).toSet(), designs.map { it.glyph }.toSet())
        assertEquals("each motif is a shape of its own", 512, designs.map { Triple(it.rays, it.rings, it.glyph) }.toSet().size)
        assertEquals(Spec.MOTIF_COUNT, (Spec.RAY_COUNT * Spec.RING_COUNT * Spec.GLYPH_COUNT).toULong())
        assertEquals("0007", StationPassportDesign(StationPassportFrame.CIRCLE, 0, 0, 7).serialText)
    }

    @Test
    fun kindChangesOnlyTheFrame() {
        repeat(200) { index ->
            val all = StationPassportKind.entries.map { Engine.design("s$index", StationPassportRegion.KANSAI, it) }
            assertEquals(1, all.map { Triple(it.serial, it.motif, it.colorSlot) }.toSet().size)
        }
    }

    @Test
    fun framesBelongToTheirPlaces() {
        for (region in StationPassportRegion.entries) for (kind in StationPassportKind.entries) {
            val frames = Spec.frames(region, kind)
            assertFalse(frames.isEmpty())
            if (StationPassportFrame.VERMILION_TORII in frames) {
                assertTrue(region == StationPassportRegion.KANSAI || region == StationPassportRegion.KYUSHU_YAMAGUCHI)
                assertEquals(StationPassportKind.CULTURAL_LANDMARK, kind)
            }
            if (StationPassportFrame.SNOWFLAKE_ARCTIC in frames) assertEquals(StationPassportRegion.ROVANIEMI, region)
            // Each frame a kind may have is one some station gets.
            assertEquals(frames.toSet(), (0 until 200).map { Engine.design("s$it", region, kind).frame }.toSet())
        }
    }

    @Test
    fun theSameNameInTwoRegionsIsTwoStamps() {
        val here = Engine.design("中央", taiwan, StationPassportKind.ORDINARY)
        assertNotEquals(here.serial, Engine.design("中央", hongKong, StationPassportKind.ORDINARY).serial)
        val journal = Engine.journal(listOf(station("中央", hongKong, stops = 1), station("中央")))
        assertEquals(listOf(taiwan, hongKong), journal.stamps.map { it.region })
    }

    // The passport

    @Test
    fun anEmptyPassport() {
        for (stations in listOf(emptyList(), listOf(station("", stops = 500)))) {
            val journal = Engine.journal(stations)
            assertEquals(emptyList<StationPassportStamp>(), journal.stamps)
            assertEquals(StationPassportRegion.entries, journal.regions.map { it.region })
            for (region in journal.regions) {
                assertEquals(StationPassportBadge.LOCKED, region.badge)
                assertEquals(0L, region.collectedPermille)
                assertEquals(0, region.stationsToNextBadge)
            }
            assertEquals(0L, journal.collectedPermille)
            assertEquals(StationPassportRank.NEWCOMER, journal.rank)
            assertEquals(1, journal.pointsToNextRank)
            assertEquals(emptyList<StationPassportStamp>(), Engine.recommendations(journal))
        }
    }

    @Test
    fun badgesUnlockAtTheirShares() {
        // Of 7 stations: 2 are the first quarter, 4 the half, 6 the 80%.
        val badges = (0..7).map { Engine.journal(many(7, it)).regions[0] }
        assertEquals(listOf(0, 0, 1, 1, 2, 2, 3, 4), badges.map { it.badge.rawValue })
        assertEquals(listOf(2, 1, 2, 1, 2, 1, 1, 0), badges.map { it.stationsToNextBadge })
        assertEquals(listOf(0L, 142L, 285L, 428L, 571L, 714L, 857L, 1_000L), badges.map { it.collectedPermille })
        // Exactly on each share, and one short of the last.
        for ((collected, badge) in listOf(249 to 0, 250 to 1, 499 to 1, 500 to 2, 799 to 2, 800 to 3, 999 to 3, 1_000 to 4)) {
            assertEquals("$collected", badge, Engine.journal(many(1_000, collected)).regions[0].badge.rawValue)
        }
        val almost = Engine.journal(many(3_000, 2_999)).regions[0]
        assertEquals(999L, almost.collectedPermille)
        assertEquals(StationPassportBadge.MOST, almost.badge)
        assertEquals(1, almost.stationsToNextBadge)
    }

    @Test
    fun ranks() {
        assertEquals(
            listOf(0, 0, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5),
            (-1..21).map { Engine.rank(it).rawValue },
        )
        assertEquals(StationPassportRegion.entries.size * StationPassportBadge.COMPLETE.rawValue, StationPassportRank.LEGEND.requiredPoints)
        val whole = Engine.journal(StationPassportRegion.entries.flatMap { many(2, 2, it) })
        assertEquals(20, whole.points)
        assertEquals(StationPassportRank.LEGEND, whole.rank)
        assertEquals(0, whole.pointsToNextRank)
        assertEquals(1_000L, whole.collectedPermille)
        val one = Engine.journal(
            many(2, 2, StationPassportRegion.KANSAI) + many(2, 1, StationPassportRegion.ROVANIEMI) + many(2, 0),
        )
        assertEquals(6, one.points)
        assertEquals(StationPassportRank.REGULAR, one.rank)
        assertEquals(2, one.pointsToNextRank)
    }

    @Test
    fun countsByLevel() {
        val journal = Engine.journal(
            listOf(
                station("a"), station("b", stops = 1), station("c", stamped = true), station("d", stops = 10),
                station("e", hongKong, stops = 50), station("f", hongKong, stops = 200), station("g", hongKong, stops = 201),
            ),
        )
        assertEquals(StationPassportLevelCounts(1, 2, 1, 0, 0), journal.regions[0].counts)
        assertEquals(StationPassportLevelCounts(0, 0, 0, 1, 2), journal.regions[1].counts)
        assertEquals(listOf(6, 7), listOf(journal.counts.collected, journal.counts.total))
        assertEquals(857L, journal.collectedPermille)
        assertEquals(listOf(11L, 451L), journal.regions.take(2).map { it.stops })
    }

    @Test
    fun aStationGivenTwiceIsOne() {
        val twice = listOf(
            station("a", stops = 60, passengers = 5),
            station("a", kind = StationPassportKind.INTERCHANGE_HUB, stops = 3, passengers = 9),
            station("a", stops = -4, stamped = true),
        )
        for (stations in listOf(twice, twice.reversed())) {
            val journal = Engine.journal(stations)
            val one = Engine.stamp(station("a", kind = StationPassportKind.INTERCHANGE_HUB, stops = 60, passengers = 9))
            assertEquals(listOf(one), journal.stamps)
            assertEquals(60L, journal.regions[0].stops)
        }
        assertEquals(1, Engine.journal(listOf(station("a"), station("a", stamped = true))).counts.ink)
    }

    @Test
    fun hugeCountsStopAtTheLargestNumber() {
        val journal = Engine.journal(
            listOf(
                station("a", stops = Long.MAX_VALUE, passengers = Long.MAX_VALUE), station("b", stops = Long.MAX_VALUE, passengers = 1),
                station("c", stops = Long.MIN_VALUE, passengers = Long.MIN_VALUE),
            ),
        )
        assertEquals(Long.MAX_VALUE, journal.regions[0].stops)
        assertEquals(Long.MAX_VALUE, journal.regions[0].passengers)
        assertEquals(listOf(2, 1), listOf(journal.counts.gold, journal.counts.uncollected))
        val sum = Engine.journal(listOf(station("a", stops = Long.MAX_VALUE - 1), station("b", stops = 1)))
        assertEquals(Long.MAX_VALUE, sum.regions[0].stops)
    }

    @Test
    fun orderIsByBytesWhateverTheInputs() {
        // UTF-16 puts the emoji before U+FF5E; Swift's own order and equality take the
        // two spellings of é for one.
        val sorted = listOf("B", "a", "e\u0301", "\u00E9", "台北", "\uFF5E", "\uD83D\uDE83", "\uD83D\uDE83a")
        for (order in listOf(sorted.reversed(), sorted.drop(3) + sorted.take(3))) {
            assertEquals(sorted, Engine.journal(order.map { station(it, stops = 1) }).stamps.map { it.id })
        }
    }

    // Recommendations

    @Test
    fun nearestFirst() {
        val journal = Engine.journal(
            listOf(
                station("gold", stops = 200), station("new"), station("newer", hongKong), station("one", stops = 1),
                station("silver", stops = 198), station("nine", stops = 9), station("people", stops = 1, passengers = 900),
                station("bronze", hongKong, stops = 45), station("old", stamped = true),
            ),
        )
        // 990; 900 with 1 stop to go, with 5, with 9; 100; 0 with 1 to go; 0 with 10.
        val all = Engine.recommendations(journal, limit = 99).map { it.id }
        assertEquals(listOf("silver", "nine", "bronze", "people", "one", "new", "newer", "old"), all)
        assertEquals(all.take(5), Engine.recommendations(journal).map { it.id })
        assertEquals(listOf("bronze", "newer"), Engine.recommendations(journal, hongKong).map { it.id })
        assertTrue(Engine.recommendations(journal, StationPassportRegion.KANSAI).isEmpty())
        assertTrue(Engine.recommendations(journal, limit = 0).isEmpty())
        assertTrue(Engine.recommendations(journal, limit = Int.MIN_VALUE).isEmpty())
        assertEquals(8, Engine.recommendations(journal, limit = Int.MAX_VALUE).size)
    }

    // Both platforms

    private fun fnv1a64(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16)
    }

    /**
     * The FNV-1a of every 1,000 answers. `StationPassportJournalTests.swift` has the same
     * numbers: after changing a rule, change both engines and write what both now say.
     */
    @Test
    fun ninetyThousandQuestionsAsIosAnswersThem() {
        for ((kind, expected) in PassportQuestions.answers) {
            val random = PassportQuestions.Random(2_066uL)
            val sums = List(PassportQuestions.BLOCKS) { fnv1a64(buildString { repeat(1_000) { append(PassportQuestions.line(kind, random)).append('\n') } }) }
            assertEquals(kind, expected, sums)
        }
    }

    private fun swift(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val spec = swift("Sources/GamePresentation/StationPassportJournalSpec.swift").replace(Regex("//.*"), "")
    private val engine = swift("Sources/GamePresentation/StationPassportJournalEngine.swift").replace(Regex("//.*"), "")

    @Test
    fun theSwiftTestHoldsTheSameAnswers() {
        val theirs = swift("Tests/GamePresentationStandaloneTests/StationPassportJournalTests.swift")
        for ((kind, sums) in PassportQuestions.answers) {
            val block = theirs.substringAfter("\"$kind\": [").substringBefore("]")
            assertEquals(kind, sums, Regex("\"([0-9a-f]+)\"").findAll(block).map { it.groupValues[1] }.toList())
        }
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val declared = Regex("""static let (\w+)(?:: \w+)? = (\w+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "") }
        val here = mapOf(
            "bronzePassengers" to Spec.BRONZE_PASSENGERS, "permilleScale" to Spec.PERMILLE_SCALE,
            "defaultRecommendations" to Spec.DEFAULT_RECOMMENDATIONS, "fnvOffsetBasis" to Spec.FNV_OFFSET_BASIS,
            "fnvPrime" to Spec.FNV_PRIME, "hashSeparator" to Spec.HASH_SEPARATOR, "serialCount" to Spec.SERIAL_COUNT,
            "motifCount" to Spec.MOTIF_COUNT, "minimumRays" to Spec.MINIMUM_RAYS, "rayCount" to Spec.RAY_COUNT,
            "minimumRings" to Spec.MINIMUM_RINGS, "ringCount" to Spec.RING_COUNT, "glyphCount" to Spec.GLYPH_COUNT,
            "colorSlotCount" to Spec.COLOR_SLOT_COUNT,
        ).mapValues { it.value.toString() }
        assertEquals(
            here,
            declared.mapValues { (_, text) -> if (text.startsWith("0x")) text.drop(2).toULong(16).toString() else text },
        )
    }

    /** The body of the Swift enum [name]. */
    private fun body(name: String) = spec.substringAfter("public enum $name:").substringBefore("\n}")

    /** What the Swift [property] of the enum answers, by case. */
    private fun answers(name: String, property: String): Map<String, String> =
        Regex("""case \.(\w+): "?([^"\n]+)"?""").findAll(body(name).substringAfter("var $property:").substringBefore("\n    }"))
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "") }

    private fun swiftName(entry: Enum<*>) =
        entry.name.lowercase().split("_").reduce { name, part -> name + part.replaceFirstChar { it.uppercase() } }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun declared(name: String) = Regex("""(?m)^    case (\w+)(?: = (\d+))?$""").findAll(body(name))
            .map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(StationPassportRegion.entries.map { swiftName(it) to "" }, declared("StationPassportRegion"))
        assertEquals(StationPassportRegion.entries.map { it.rawValue }, StationPassportRegion.entries.map(::swiftName))
        assertEquals(StationPassportFrame.entries.map { swiftName(it) to "" }, declared("StationPassportFrame"))
        assertEquals(StationPassportFrame.entries.map { it.rawValue }, StationPassportFrame.entries.map(::swiftName))
        assertEquals(StationPassportKind.entries.map { swiftName(it) to "${it.rawValue}" }, declared("StationPassportKind"))
        assertEquals(StationPassportLevel.entries.map { swiftName(it) to "${it.rawValue}" }, declared("StationPassportLevel"))
        assertEquals(StationPassportBadge.entries.map { swiftName(it) to "${it.rawValue}" }, declared("StationPassportBadge"))
        assertEquals(StationPassportRank.entries.map { swiftName(it) to "${it.rawValue}" }, declared("StationPassportRank"))
    }

    @Test
    fun everySwiftSwitchAnswersTheSame() {
        assertEquals(StationPassportRegion.entries.associate { swiftName(it) to "${it.ordinal}" }, answers("StationPassportRegion", "order"))
        assertEquals(StationPassportLevel.entries.associate { swiftName(it) to "${it.requiredStops}" }, answers("StationPassportLevel", "requiredStops"))
        assertEquals(StationPassportBadge.entries.associate { swiftName(it) to "${it.requiredPermille}" }, answers("StationPassportBadge", "requiredPermille"))
        assertEquals(StationPassportRank.entries.associate { swiftName(it) to "${it.requiredPoints}" }, answers("StationPassportRank", "requiredPoints"))
        assertEquals(StationPassportRank.entries.associate { swiftName(it) to it.titleZH }, answers("StationPassportRank", "titleZH"))
        assertEquals(StationPassportRank.entries.associate { swiftName(it) to it.titleEN }, answers("StationPassportRank", "titleEN"))
        assertEquals(StationPassportRank.entries.associate { swiftName(it) to it.titleJA }, answers("StationPassportRank", "titleJA"))
    }

    /**
     * What no table shows: the formulas and the order of the rules. Without comments and
     * white space the two Swift files have these FNV-1a. When they do not, iOS has
     * changed: carry the change over, then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals("StationPassportJournalSpec.swift changed: carry it over, then update this lock", "3d5ef67c93071485", lock(spec))
        assertEquals("StationPassportJournalEngine.swift changed: carry it over, then update this lock", "17c91414c5f26ed4", lock(engine))
    }
}

/** The random questions, the same ones as in `StationPassportJournalTests.swift`. */
private object PassportQuestions {
    const val BLOCKS = 30
    val answers: Map<String, List<String>> = mapOf(
        "stamp" to listOf(
            "43b8b5bc0b351409", "c4093082337960fb", "cf3aadc6925f44e7", "84b6131b00e050f6", "3e8b4fcd28c35418",
            "e4d32383c2f80db", "c9c5aea64bdb9e32", "f096f4cf04e44813", "8eb22fe7f05aa3c5", "25351da8197645fc",
            "81ce025f285c25a2", "46547052522f10ec", "a112a877aac4fdaa", "374d2262fde07f78", "cc70d08daaf9575a",
            "a01363a35bf299e9", "90e7c6eb4c2c094", "27ec0a98423ffa4c", "5227fc04e92c68c8", "be213207d88cc6b5",
            "7d3345592d3cf3df", "fe9aedd6401eaea0", "a0e153292911ed0a", "259d2bdf83a11285", "386135464b4935",
            "92d611ec419d4865", "1a36f057c66de14b", "ed4939b4a58a3dd", "4a817c714cfb27a1", "2cff79cdfc32e387",
        ),
        "journal" to listOf(
            "232a842e75e0d6b", "54db8374457df671", "59330f4c8dd7537c", "c86c4310345a9e47", "782b3e317f6a0505",
            "381b83a8e5a5465f", "bbcc2fed21a34740", "92714d4b3ff5b28e", "b7b57478bef9a2e9", "27d75d30b0b03812",
            "735e56a31711a8ad", "9690a552a7c3ead6", "fd51186347022c74", "c9c3a4f6d51ceafa", "6e5bcd7e5c3683ac",
            "b49a8fdb94b95748", "2123bff6129761e0", "30969b8be99a9e05", "5569b8a1af49da24", "df8e95c00fa38a78",
            "6711745935eb565d", "ba6178ee781ff500", "68425247df0eba8", "53ebf79150aed366", "f5443ae63de81e45",
            "6ca91e21ebf816b", "24aa181b76c14a84", "d8c5a8069e1a24ab", "64e2d29ac52f3561", "8a9128d085a4f203",
        ),
        "nearest" to listOf(
            "c4b2f2db9b219dc2", "6e4618215029a8df", "e448265f465829e9", "3400cbf161f94a8c", "a5d2d8bc98704f0",
            "6b9ea018cd3c3ab4", "131fa24adc60d440", "55e74291beae3bd9", "8de833e741f988ac", "d6e707e42e7667ce",
            "6ea9be307093f14", "36b2c1f974e6db2c", "523c07ca4068c6e1", "c5fd2fb815f883c", "343e8062847a6c33",
            "a0885d4c314cf0bf", "68afd0451949a728", "92701e4978ed7e84", "ec2f90e827061035", "c6dea9db3d4bd382",
            "94109bf506a042c4", "610206820516b604", "a4d5a265d12dcc96", "4c53e0e7f7da967b", "179f177287d36d11",
            "b3eee3f31e1ce99b", "a9f8503231fcc5e", "57ed88f48cb266dc", "bff64df4cb3b8cc2", "2095efec06437708",
        ),
    )

    private val pieces = listOf(
        "台北", "臺北", "左營", "金鐘", "大阪", "博多", "Rovaniemi", "Kemijärvi", "\u00E9", "e\u0301", "ō",
        "\uE000", "\uFF5E", "\uD83D\uDE83", "站", "1", "2", " ", "a", "B",
    )
    private val edges = listOf(
        Long.MIN_VALUE, -1, 0, 1, 9, 10, 11, 49, 50, 51, 199, 200, 201, 999, 1_000, 1_001, Long.MAX_VALUE - 1, Long.MAX_VALUE,
    )

    class Random(private var state: ULong) {
        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> pick(list: List<T>): T = list[next(list.size)]

        fun id(): String {
            if (next(25) == 0) return ""
            val count = 1 + next(3)
            return List(count) { pick(pieces) }.joinToString("")
        }

        /** 0 to [limit], or one time in five a number at an edge. */
        private fun count(limit: Int): Long = if (next(5) == 0) pick(edges) else next(limit + 1).toLong()

        fun station(id: String): StationPassportInput {
            val region = pick(StationPassportRegion.entries)
            val kind = pick(StationPassportKind.entries)
            val stops = count(if (next(2) == 0) 12 else 260)
            val passengers = count(if (next(2) == 0) 0 else 1_300)
            return StationPassportInput(id, region, kind, stops, passengers, next(6) == 0)
        }

        fun stations(): List<StationPassportInput> {
            val count = if (next(20) == 0) 60 else next(14)
            val few = next(2) == 0
            return List(count) {
                val id = if (few) pick(pieces) else id()
                station(id)
            }
        }
    }

    private fun text(s: StationPassportStamp): String {
        val d = s.design
        return "${s.region.rawValue}/${s.id} ${s.kind.rawValue} ${s.stops} ${s.passengers} ${s.level.rawValue} ${s.isCollected} " +
            "${d.frame.rawValue} ${d.colorSlot} ${d.motif} ${d.rays} ${d.rings} ${d.glyph} ${d.serialText} " +
            "${s.stopsToNext} ${s.passengersToNext ?: "nil"} ${s.progressPermille}"
    }

    private fun text(c: StationPassportLevelCounts) =
        "${c.uncollected},${c.ink},${c.bronze},${c.silver},${c.gold},${c.collected},${c.total}"

    fun line(kind: String, r: Random): String = when (kind) {
        "stamp" -> {
            val id = r.id()
            val input = r.station(id)
            "${Engine.stableHash(id, input.region).toString(16)} ${text(Engine.stamp(input))}"
        }
        "journal" -> {
            val j = Engine.journal(r.stations())
            val regions = j.regions.joinToString(";") {
                "${it.region.rawValue} ${text(it.counts)} ${it.collectedPermille} ${it.badge.rawValue} ${it.stationsToNextBadge} " +
                    "${it.stops} ${it.passengers}"
            }
            j.stamps.joinToString(";") { text(it) } + "|" + regions +
                "|${text(j.counts)} ${j.collectedPermille} ${j.points} ${j.rank.titleEN} ${j.pointsToNextRank}"
        }
        else -> {
            val j = Engine.journal(r.stations())
            val region = if (r.next(2) == 0) null else r.pick(StationPassportRegion.entries)
            val limit = r.pick(listOf(-1, 0, 1, 3, 5, 100))
            Engine.recommendations(j, region, limit)
                .joinToString(";") { "${it.region.rawValue}/${it.id} ${it.progressPermille} ${it.stopsToNext}" }
        }
    }
}
