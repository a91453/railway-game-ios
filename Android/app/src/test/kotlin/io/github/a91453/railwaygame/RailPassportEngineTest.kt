package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight
import io.github.a91453.railwaygame.RailPassportEngine as Engine
import io.github.a91453.railwaygame.RailPassportStampCatalogue as Stamps

/** Decision 2320: iOS's own cases (`RailPassportEngineTests.swift`, decision 2318) with the same numbers. */
class RailPassportEngineTest {
    private val spots = PostcardCatalogue.spots
    private val regions = StationPassportRegion.entries

    // The tables

    @Test
    fun everyPostcardIsOnceAndCountsForAStampOfItsRegion() {
        assertEquals(49, spots.size)
        assertEquals(49, spots.map { it.id }.toSet().size)
        assertEquals(15, Stamps.stamps.size)
        assertEquals(emptyList<Stamps.Problem>(), Stamps.problems())
        assertTrue(Stamps.isValid)
        assertEquals(listOf(4, 2, 5, 3, 1), regions.map { Stamps.stamps(it).size })
        assertEquals(listOf(10, 10, 10, 10, 9), regions.map { PostcardCatalogue.spots(it).size })
        for (spot in spots) assertEquals(spot.id, spot.region, Stamps.stamp(spot.stampID)?.region)
        // East Taiwan's stamp asks for stations alone; every other city has a postcard.
        assertEquals(listOf("tw:city:east"), Stamps.stamps.filter { PostcardCatalogue.spots(it.id).isEmpty() }.map { it.id })
        assertEquals(listOf("tw:city:east"), Stamps.stamps.filter { it.requiredPostcards == 0 }.map { it.id })
    }

    @Test
    fun theCatalogueFindsByLandmarkRegionAndStamp() {
        for (spot in spots) {
            assertEquals(spot, PostcardCatalogue.spot(spot.landmarkID))
            assertTrue(spot in PostcardCatalogue.spots(spot.region))
            assertTrue(spot in PostcardCatalogue.spots(spot.stampID))
        }
        for (stamp in Stamps.stamps) assertEquals(stamp, Stamps.stamp(stamp.id))
        assertNull(PostcardCatalogue.spot("nowhere"))
        assertEquals(emptyList<PostcardSpot>(), PostcardCatalogue.spots("nowhere"))
        assertNull(Stamps.stamp("nowhere"))
    }

    @Test
    fun everyTextIsThereInThreeLanguagesAndFitsItsCard() {
        fun check(text: RailPassportText, id: String, vararg most: Int) {
            for ((language, limit) in DisplayLanguage.entries.zip(most.toList())) {
                val line = text.text(language)
                assertFalse("$id $language", line.isBlank())
                assertEquals(id, line.trim(), line)
                assertTrue("$id: $line", line.codePointCount(0, line.length) <= limit)
            }
            assertTrue(id, text.english.all { it.code < 0x2E80 })
            assertFalse(id, text.chinese.any { it.code in 0x3041..0x30FA })
        }
        for (spot in spots) {
            check(spot.title, spot.id, 40, 14, 20)
            check(spot.tip, spot.id, 76, 32, 32)
        }
        for (stamp in Stamps.stamps) {
            check(stamp.name, stamp.id, 36, 12, 14)
            check(stamp.unlockHint, stamp.id, 90, 34, 36)
            check(stamp.rewardText, stamp.id, 68, 24, 28)
            // The hint gives the figures the stamp asks for.
            for (language in DisplayLanguage.entries) assertTrue(stamp.id, "${stamp.requiredStationStops}" in stamp.unlockHint.text(language))
        }
    }

    @Test
    fun theRecommendationsAreOnThePhotoModesDials() {
        assertEquals(setOf(-3, -2, -1, 0, 2, 3), spots.map { it.recommendedEV.steps }.toSet())
        assertEquals(
            listOf(
                PhotoLightingOverride.DAWN, PhotoLightingOverride.NOON, PhotoLightingOverride.DUSK,
                PhotoLightingOverride.NIGHT, PhotoLightingOverride.NIGHT,
            ),
            PostcardTimeOfDay.entries.map { it.lighting },
        )
    }

    @Test
    fun theCheckFindsWhatIsWrong() {
        val stamp = Stamps.stamp("jp-kansai:city:kobe")!!
        val spot = PostcardCatalogue.spots(stamp.id).first()
        assertEquals(emptyList<Stamps.Problem>(), Stamps.problems(listOf(stamp), listOf(spot)))
        assertEquals(
            listOf(Stamps.Problem.RepeatedStamp(stamp.id), Stamps.Problem.RepeatedPostcard(spot.id)),
            Stamps.problems(listOf(stamp, stamp), listOf(spot, spot)),
        )
        assertEquals(listOf(Stamps.Problem.TooFewPostcards(stamp.id)), Stamps.problems(listOf(stamp), emptyList()))
        assertEquals(listOf(Stamps.Problem.StrayPostcard(spot.id)), Stamps.problems(emptyList(), listOf(spot)))
        val blank = stamp.copy(id = "x", requiredStationStops = 0, requiredPostcards = 0, name = RailPassportText("X", "\u3000", "X"))
        assertEquals(listOf(Stamps.Problem.FreeStamp("x"), Stamps.Problem.MissingText("x")), Stamps.problems(listOf(blank), emptyList()))
    }

    // Held to iOS

    private fun line(text: RailPassportText) = "${text.english}|${text.chinese}|${text.japanese}"

    private val spotLines = spots.map {
        "${it.landmarkID}|${it.region.rawValue}|${it.stampID}|${it.vantage.rawValue}|${it.recommendedLens.focalLength}|" +
            "${it.recommendedTimeOfDay.rawValue}|${it.recommendedEV.steps}|${line(it.title)}|${line(it.tip)}"
    }
    private val stampLines = Stamps.stamps.map {
        "${it.id}|${it.region.rawValue}|${it.frameShape.rawValue}|${it.requiredStationStops}|${it.requiredPostcards}|" +
            "${line(it.name)}|${line(it.unlockHint)}|${line(it.rewardText)}"
    }

    /** The FNV-1a of iOS's two tables, every field of every entry, as its own compiled code wrote them out. */
    @Test
    fun theTablesAreIosOwn() {
        assertEquals("733f010c945632c6", PhotoPassportQuestions.fnv1a64(spotLines.joinToString("") { "$it\n" }))
        assertEquals("b76f77f1a06dc8f7", PhotoPassportQuestions.fnv1a64(stampLines.joinToString("") { "$it\n" }))
    }

    /** iOS's file, or a skipped test where this checkout is from before decision 2318 reached it. */
    private fun swift(name: String): String {
        val file = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift")
        assumeTrue("$name.swift is not here yet", file.isFile)
        return file.readText()
    }

    @Test
    fun theTablesAreTheSwiftSourcesEntryByEntry() {
        fun entries(source: String) = source.split("\n        .init(").drop(1).map { it.substringBefore("\n    ]") }
        fun words(entry: String) = Regex("\"([^\"]*)\"").findAll(entry).map { it.groupValues[1] }.toList()
        fun field(entry: String, name: String) = Regex("$name: \\.?(\\w+)").find(entry)!!.groupValues[1]
        val postcards = entries(swift("PostcardCatalogue")).map { entry ->
            val (id, stamp) = words(entry)
            val lens = PhotoLensPreset.entries.first { it.name.replace("_", "").equals(field(entry, "recommendedLens"), ignoreCase = true) }
            val steps = Regex("steps: (-?\\d+)").find(entry)!!.groupValues[1]
            "$id|${field(entry, "region")}|$stamp|${field(entry, "vantage")}|${lens.focalLength}|${field(entry, "recommendedTimeOfDay")}|$steps|" +
                words(entry).drop(2).joinToString("|")
        }
        assertEquals(postcards, spotLines)
        val stamps = entries(swift("RailPassportStampCatalogue")).map { entry ->
            "${words(entry).first()}|${field(entry, "region")}|${field(entry, "frameShape")}|${field(entry, "requiredStationStops")}|" +
                "${field(entry, "requiredPostcards")}|${words(entry).drop(1).joinToString("|")}"
        }
        assertEquals(stamps, stampLines)
    }

    /**
     * As [PhotoCameraPresetsEngineTest.theSwiftCodeIsTheOneThisMatches]. Decision 2323 has what iOS's
     * decision 2322 added to it, so both are the one this matches: the file before that and since.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val locks = listOf("78efce2aabb99877", "1552401be15a24dc")
        val lock = PhotoPassportQuestions.lock(swift("RailPassportEngine"))
        assertTrue("RailPassportEngine.swift changed: $lock", lock in locks)
    }

    @Test
    fun verdictsAnswerAsIosDoes() = PhotoPassportQuestions.assertAnswers("verdict", PhotoPassportQuestions.verdicts)

    // The stamps

    private fun visiting(stations: List<String>, stampID: String, from: RailPassportProgress = RailPassportProgress.EMPTY) =
        stations.fold(from) { progress, station -> Engine.recordStop(station, stampID, true, progress).progress }

    private fun isUnlocked(stampID: String, progress: RailPassportProgress) = Engine.status(Stamps.stamp(stampID)!!, progress).isUnlocked

    private fun taken(vararg ids: String) = RailPassportProgress.of(postcards = ids.toSet())

    private fun shot(
        id: String, distance: Float, lens: PhotoLensPreset, height: Float, width: Float, place: Sight.Place = Sight.Place.FREE,
        turned: Float = 0f, occluders: List<Sight.Occluder> = emptyList(),
    ) = PostcardShot(
        Sight.Landmark.of(id, Point.ZERO, height, width), Sight.Viewpoint(Point(0f, 20f, distance), place), turned, lens,
        occluders = occluders,
    )

    private fun fukuoka(
        distance: Float, lens: PhotoLensPreset = PhotoLensPreset.STANDARD, place: Sight.Place = Sight.Place.FREE, turned: Float = 0f,
        occluders: List<Sight.Occluder> = emptyList(),
    ) = shot("fukuoka-tower", distance, lens, 234f, 44f, place, turned, occluders)

    @Test
    fun aStampNeedsBothItsStationsAndItsPostcard() {
        val osaka = "jp-kansai:city:osaka"
        val castle = "kansai-osaka-castle-keep"
        val twoStations = visiting(listOf("大阪", "天王寺"), osaka, taken(castle))
        assertFalse("a station short", isUnlocked(osaka, twoStations))
        val noPicture = visiting(listOf("大阪", "天王寺", "京橋"), osaka)
        assertFalse("a postcard short", isUnlocked(osaka, noPicture))
        assertFalse("Kyoto's is not Osaka's", isUnlocked(osaka, visiting(listOf("大阪", "天王寺", "京橋"), osaka, taken("kansai-kyoto-tower"))))

        val last = Engine.recordStop("京橋", osaka, true, twoStations)
        assertTrue(isUnlocked(osaka, last.progress))
        assertEquals(listOf(RailPassportEvent.StationVisited(osaka, "京橋"), RailPassportEvent.StampUnlocked(osaka)), last.events)
        // The same the other way round: the picture last.
        val picture = Engine.recordPhoto(shot(castle, 200f, PhotoLensPreset.STANDARD, 58f, 40f), noPicture)
        assertEquals(PostcardVerdict.Accepted, picture.verdict)
        assertEquals(last.progress, picture.update.progress)
        assertEquals(listOf(RailPassportEvent.PostcardTaken(castle), RailPassportEvent.StampUnlocked(osaka)), picture.update.events)
    }

    @Test
    fun eachStampUnlocksAtExactlyWhatItAsksFor() {
        for (stamp in Stamps.stamps) {
            val stations = List(stamp.requiredStationStops) { "S$it" }
            val postcards = taken(*PostcardCatalogue.spots(stamp.id).take(stamp.requiredPostcards).map { it.id }.toTypedArray())
            assertTrue(stamp.id, isUnlocked(stamp.id, visiting(stations, stamp.id, postcards)))
            assertFalse(stamp.id, isUnlocked(stamp.id, visiting(stations.dropLast(1), stamp.id, postcards)))
            if (stamp.requiredPostcards > 0) assertFalse(stamp.id, isUnlocked(stamp.id, visiting(stations, stamp.id)))
        }
    }

    @Test
    fun doingTheSameAgainChangesNothing() {
        val east = "tw:city:east"
        val thrice = visiting(listOf("花蓮", "花蓮", "花蓮"), east)
        assertEquals(visiting(listOf("花蓮"), east), thrice)
        assertFalse(isUnlocked(east, thrice))
        val done = visiting(listOf("花蓮", "臺東", "玉里"), east)
        assertTrue(isUnlocked(east, done))
        assertEquals(Engine.Update(done, emptyList()), Engine.recordStop("玉里", east, true, done))
        // A fourth station counts, and does not unlock it a second time.
        assertEquals(listOf(RailPassportEvent.StationVisited(east, "池上")), Engine.recordStop("池上", east, true, done).events)
        assertEquals("in any order", done, visiting(listOf("玉里", "花蓮", "臺東"), east))
        assertEquals("one name, however its accent is written", 1, visiting(listOf("Kemij\u00E4rvi", "Kemija\u0308rvi"), east).stations.getValue(east).size)

        val once = Engine.recordPhoto(fukuoka(810f), done).update.progress
        assertEquals(Engine.Update(once, emptyList()), Engine.recordPhoto(fukuoka(810f), once).update)
    }

    @Test
    fun whatDoesNotCountIsNotRecorded() {
        val none = RailPassportProgress.EMPTY
        val nothing = Engine.Update(none, emptyList())
        assertEquals(nothing, Engine.recordStop("臺北", "tw:city:north", false, none))
        assertEquals(nothing, Engine.recordStop("臺北", "nowhere", true, none))
        assertEquals(nothing, Engine.recordStop(" \u3000", "tw:city:north", true, none))
    }

    // The regions and the passport

    @Test
    fun eachRegionCountsItsOwn() {
        var progress = visiting(listOf("花蓮", "臺東", "玉里"), "tw:city:east")
        // One name in two cities is two stations.
        progress = visiting(listOf("中央"), "hk:city:island-kowloon", visiting(listOf("中央"), "jp-kansai:city:kobe", progress))
        progress = RailPassportProgress.of(progress.stations, setOf("hk-m-plus", "hk-peak-tower", "from-a-later-version"))
        assertEquals(RailPassportCompletion(1, 4, 0, 10), Engine.completion(progress, StationPassportRegion.TAIWAN))
        assertEquals(RailPassportCompletion(0, 2, 2, 10), Engine.completion(progress, StationPassportRegion.HONG_KONG))
        assertEquals(RailPassportCompletion(0, 3, 0, 10), Engine.completion(progress, StationPassportRegion.KANSAI))
        val all = Engine.completion(progress)
        assertEquals(RailPassportCompletion(1, 15, 2, 49), all)
        assertEquals(4, all.percent)
        val each = regions.map { Engine.completion(progress, it) }
        assertEquals(
            all,
            RailPassportCompletion(each.sumOf { it.unlockedStamps }, each.sumOf { it.totalStamps }, each.sumOf { it.postcards }, each.sumOf { it.totalPostcards }),
        )
        assertEquals(Stamps.stamps.map { it.id }, Engine.statuses(progress).map { it.id })
    }

    @Test
    fun theLastPostcardCompletesTheRegionAndThePassport() {
        val stations = Stamps.stamps.associate { stamp -> stamp.id to List(stamp.requiredStationStops) { "S$it" }.toSet() }
        val before = RailPassportProgress.of(stations, spots.map { it.id }.toSet() - "fukuoka-tower")
        assertEquals(RailPassportCompletion(15, 15, 48, 49), Engine.completion(before))
        assertEquals(98, Engine.completion(before).percent)
        val last = Engine.recordPhoto(fukuoka(810f), before).update
        assertEquals(
            listOf(
                RailPassportEvent.PostcardTaken("fukuoka-tower"),
                RailPassportEvent.RegionCompleted(StationPassportRegion.KYUSHU_YAMAGUCHI),
                RailPassportEvent.PassportCompleted,
            ),
            last.events,
        )
        assertTrue(Engine.completion(last.progress).isComplete)
        assertEquals(100, Engine.completion(last.progress).percent)
        // From nothing to everything at once: each thing once.
        val whole = Engine.events(RailPassportProgress.EMPTY, last.progress)
        assertEquals("49 postcards, 15 stamps, 5 regions, the passport", Stamps.stamps.sumOf { it.requiredStationStops } + 70, whole.size)
        assertEquals(whole.size, whole.toSet().size)
        assertEquals(RailPassportEvent.PassportCompleted, whole.last())
        assertEquals(emptyList<RailPassportEvent>(), Engine.events(last.progress, last.progress))
        assertEquals("nothing is new in having less", emptyList<RailPassportEvent>(), Engine.events(last.progress, RailPassportProgress.EMPTY))
    }

    // Written down

    @Test
    fun theSameProgressIsWrittenTheSameWayAndReadBackAsItWas() {
        val progress = RailPassportProgress.of(mapOf("b" to setOf("2", "1", "3"), "a" to setOf("9")), setOf("y", "x"))
        // What iOS's encoder writes for the same progress.
        assertEquals("""{"postcards":["x","y"],"stations":{"a":["9"],"b":["1","2","3"]}}""", progress.encoded())
        val odd = RailPassportProgress.of(
            mapOf("tw:city:north" to setOf("臺北", "淡水", "\"\\/\n\uD83D\uDE83"), "from-a-later-version" to setOf("X")),
            setOf("taipei-101", "from-a-later-version"),
        )
        for (each in listOf(progress, odd, RailPassportProgress.EMPTY)) assertEquals(each, RailPassportProgress.decoded(each.encoded()))
    }

    @Test
    fun anOddFileIsReadSafely() {
        assertEquals(RailPassportProgress.EMPTY, RailPassportProgress.decoded("{}"))
        assertEquals(RailPassportProgress.EMPTY, RailPassportProgress.decoded("""{"stations":null,"postcards":null}"""))
        assertEquals(
            RailPassportProgress.of(mapOf("a" to setOf("1")), setOf("x")),
            RailPassportProgress.decoded("""{"stations":{"a":["1","1"," "],"b":[]," ":["1"]},"postcards":["","x"]}"""),
        )
        for (text in listOf("", "[]", """{"stations":3}""", """{"stations":{"a":"1"}}""", """{"postcards":[1]}""")) {
            assertThrows(text, MultiRegionDecodingException::class.java) { RailPassportProgress.decoded(text) }
        }
    }

    // The picture

    @Test
    fun aPictureNeedsTheLandmarkAtAGoodSize() {
        // 234 m through 50 mm on a picture 24 mm tall fills it from 487.5 m and a fifth of it from 2,437.5 m.
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(fukuoka(488f)))
        assertEquals(PostcardVerdict.CutOff, Engine.verdict(fukuoka(487f)))
        assertEquals("a wider lens takes it in", PostcardVerdict.Accepted, Engine.verdict(fukuoka(487f, PhotoLensPreset.STREET)))
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(fukuoka(2_437f)))
        assertEquals(PostcardVerdict.TooSmall, Engine.verdict(fukuoka(2_438f)))
        assertEquals("a longer lens brings it near", PostcardVerdict.Accepted, Engine.verdict(fukuoka(2_438f, PhotoLensPreset.TELEPHOTO)))
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(fukuoka(4_000f, PhotoLensPreset.SUPER_TELEPHOTO)))
        assertEquals(PostcardVerdict.TooFar, Engine.verdict(fukuoka(4_001f, PhotoLensPreset.SUPER_TELEPHOTO)))
        assertEquals(PostcardVerdict.Underground, Engine.verdict(fukuoka(810f, place = Sight.Place.UNDERGROUND_TRACK)))
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(fukuoka(810f, place = Sight.Place.TRACK)))
        assertEquals(PostcardVerdict.NoPostcard, Engine.verdict(shot("nowhere", 300f, PhotoLensPreset.STANDARD, 100f, 20f)))
    }

    @Test
    fun aPictureNeedsTheCameraToFaceTheLandmark() {
        for (turned in listOf(0f, 19f, -19f, 341f, 360f, 719f)) {
            assertEquals("$turned", PostcardVerdict.Accepted, Engine.verdict(fukuoka(810f, turned = turned)))
        }
        for (turned in listOf(21f, -21f, 90f, 180f, Float.NaN, Float.POSITIVE_INFINITY)) {
            assertEquals("$turned", PostcardVerdict.NotInPicture, Engine.verdict(fukuoka(810f, turned = turned)))
        }
    }

    @Test
    fun besideTheLineTheAdvisedLensIsEnough() {
        // 300 m tall and 100 m from the platforms.
        fun harukas(lens: PhotoLensPreset) = Engine.verdict(shot("kansai-abeno-harukas", 100f, lens, 300f, 80f, Sight.Place.TRACK))
        assertEquals(PostcardVerdict.Accepted, harukas(PhotoLensPreset.ULTRA_WIDE))
        assertEquals(PostcardVerdict.CutOff, harukas(PhotoLensPreset.WIDE))
        // Inside a station's hall, whichever way.
        val hall = shot("jp-station-kyoto", 30f, PhotoLensPreset.ULTRA_WIDE, 68f, 470f, Sight.Place.TRACK, turned = 120f)
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(hall))
    }

    @Test
    fun whatStandsInTheWayIsSaidWithTheWayRound() {
        val slab = Sight.Occluder.of("slab", Point(-20f, 0f, 390f), Point(20f, 200f, 410f))
        val refused = Engine.recordPhoto(fukuoka(810f, occluders = listOf(slab)), RailPassportProgress.EMPTY)
        assertEquals(Engine.Update(RailPassportProgress.EMPTY, emptyList()), refused.update)
        val obstruction = (refused.verdict as PostcardVerdict.Hidden).obstruction
        assertEquals("slab", obstruction.occluder)
        // From there, facing the landmark, the picture counts.
        val there = obstruction.sidestep!!.eye
        val landmark = Sight.Landmark.of("fukuoka-tower", Point.ZERO, 234f, 44f)
        val again = PostcardShot(
            landmark, Sight.Viewpoint(there, Sight.Place.FREE), Sight.bearing(there, landmark), PhotoLensPreset.STANDARD,
            occluders = listOf(slab),
        )
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(again))
        // A low house hides its foot alone.
        val house = Sight.Occluder.of("house", Point(-20f, 0f, 390f), Point(20f, 12f, 410f))
        assertEquals(PostcardVerdict.Accepted, Engine.verdict(fukuoka(810f, occluders = listOf(house))))
    }
}
