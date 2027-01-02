package io.github.a91453.railwaygame

import java.security.MessageDigest
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2588: the Lunar New Year event as iOS has it (`LunarNewYearEventTests.swift`), by the device's date, and never in a save. */
class LunarNewYearEventEngineTest {
    private val taipei = ZoneId.of("Asia/Taipei")
    private fun at(text: String, zone: ZoneId = taipei): Long = LocalDateTime.parse(text).atZone(zone).toInstant().toEpochMilli()
    private fun isOn(text: String) = LunarNewYearEventEngine.isOn(at(text), taipei)
    private val all = LunarNewYearMission.entries.toList()
    private val everything = LunarNewYearFacts(trainsOnTime = 3, stationsVisited = 5, minuteOfDay = 20 * 60, photographedLandmark = true)
    private val maps: List<Map3DScenicMapID?> = Map3DScenicMapID.entries + null

    private fun opening(
        text: String, told: String? = null, openingTold: String? = null, lastToldDay: String? = null, map: Map3DScenicMapID? = Map3DScenicMapID.TAIWAN,
    ) = LunarNewYearStationMaster.opening(at(text), taipei, told, openingTold, lastToldDay, map)

    // region The source

    @Test
    fun theSwiftItWasPortedFrom_isTheSwiftThereIs() {
        val bytes = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LunarNewYearEvent.swift").readBytes()
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        assertEquals(
            "LunarNewYearEvent.swift changed: carry the change over to LunarNewYearEventEngine.kt, then lock the new one",
            "1354a58c78911c9d6ffb307f6dd427830c832b0453e1ab12a7b4e3d703019a62", hash,
        )
    }

    // endregion
    // region The days

    /** iOS keeps its own copy of the New Years; the table here is the game's. They are the same. */
    @Test
    fun theNewYearsAreIosOwn() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LunarNewYearEvent.swift").readText()
        val table = swift.substringAfter("static let newYearDays = [").substringBefore("]")
            .lines().flatMap { line -> Regex("""\d{3}""").findAll(line.substringBefore("//")).map { it.value.toInt() } }
        assertEquals(76, table.size)
        table.forEachIndexed { row, mmdd ->
            val day = LunarNewYearEventEngine.newYear(2025 + row)
            assertEquals("${2025 + row}", mmdd, day.monthValue * 100 + day.dayOfMonth)
        }
        // Outside the table the dates come round again after 19 years.
        assertEquals(LunarNewYearEventEngine.newYear(2082).withYear(2101), LunarNewYearEventEngine.newYear(2101))
    }

    @Test
    fun theEventIsNewYearsEveToTheLanternFestival() {
        val expected = mapOf(
            2027 to "2/5–2/20", 2028 to "1/25–2/9", 2029 to "2/12–2/27", 2030 to "2/2–2/17", 2031 to "1/22–2/6", 2032 to "2/10–2/25",
            2033 to "1/30–2/14", 2034 to "2/18–3/5", 2035 to "2/7–2/22", 2036 to "1/27–2/11", 2037 to "2/14–3/1", 2038 to "2/3–2/18",
            2039 to "1/23–2/7", 2040 to "2/11–2/26", 2041 to "1/31–2/15", 2052 to "1/31–2/15", 2053 to "2/18–3/5", 2072 to "2/18–3/4",
        )
        for ((year, text) in expected) assertEquals("$year", text, LunarNewYearEventEngine.window(year).periodText)
        for (year in 2025..2120) assertEquals("$year", year, LunarNewYearEventEngine.window(year).run { if (first.year == last.year) year else 0 })
    }

    @Test
    fun theEventOf2027_runsFrom5To20February_byThePlayersOwnMidnight() {
        for ((text, on) in listOf(
            "2027-02-04T12:00:00" to false, "2027-02-04T23:59:59.999" to false, "2027-02-05T00:00:00" to true,
            "2027-02-20T12:00:00" to true, "2027-02-20T23:59:59.999" to true, "2027-02-21T00:00:00" to false, "2027-07-15T12:00:00" to false,
        )) assertEquals(text, on, isOn(text))
        val morning = at("2027-02-05T07:00:00")
        assertFalse("23:00 on the 4th in London", LunarNewYearEventEngine.isOn(morning, ZoneId.of("UTC")))
        val finland = ZoneId.of("Europe/Helsinki")
        assertTrue("01:00 on the 5th in Finland", LunarNewYearEventEngine.isOn(morning, finland))
        assertFalse(LunarNewYearEventEngine.isOn(at("2027-02-05T05:59:59"), finland))
        assertTrue(LunarNewYearEventEngine.isOn(at("2027-02-21T05:59:59"), finland))
    }

    @Test
    fun theOpeningFestival_mayBeOnToo() {
        for ((text, opening) in listOf("2027-01-31T23:59:59" to true, "2027-02-01T00:00:00" to false, "2027-02-04T23:59:59" to false)) {
            assertEquals(text, opening, OpeningEventEngine.isOn(at(text), taipei))
            assertFalse(text, isOn(text))
        }
        assertFalse(isOn("2028-01-24T23:59:59"))
        for (day in 25..31) assertTrue("1/$day", isOn("2028-01-${day}T12:00:00") && OpeningEventEngine.isOn(at("2028-01-${day}T12:00:00"), taipei))
        assertTrue(isOn("2028-02-01T12:00:00") && !OpeningEventEngine.isOn(at("2028-02-01T12:00:00"), taipei))
        assertEquals(
            listOf(2028, 2031, 2033, 2036, 2039, 2041, 2042, 2044, 2047, 2050, 2052, 2055, 2058),
            (2027..2058).filter { LunarNewYearEventEngine.window(it).first <= LocalDate.of(it, 1, 31) },
        )
        // Never the winter event, whose last day is 6 January.
        for (year in 2025..2120) assertTrue("$year", LunarNewYearEventEngine.window(year).first > LocalDate.of(year, 1, 6))
    }

    @Test
    fun theDecorationsFollowTheEventAndTheSwitch() {
        assertTrue(LunarNewYearEventEngine.showsDecorations(at("2027-02-10T12:00:00"), taipei, switchedOn = true))
        assertFalse(LunarNewYearEventEngine.showsDecorations(at("2027-02-10T12:00:00"), taipei, switchedOn = false))
        assertFalse(LunarNewYearEventEngine.showsDecorations(at("2027-02-21T12:00:00"), taipei, switchedOn = true))
    }

    @Test
    fun theLanternFestivalsOf2027_eachOnItsOwnMap() {
        fun on(text: String, map: Map3DScenicMapID?) = LanternFestival.on(at(text), taipei, map)
        for ((text, on) in listOf(
            "2027-02-19T23:59:59" to false, "2027-02-20T00:00:00" to true, "2027-03-01T12:00:00" to true,
            "2027-03-07T23:59:59" to true, "2027-03-08T00:00:00" to false, "2028-02-25T12:00:00" to false,
        )) assertEquals(text, LanternFestival.TAIWAN_2027.takeIf { on }, on(text, Map3DScenicMapID.TAIWAN))
        for ((text, on) in listOf(
            "2027-02-04T23:59:59" to false, "2027-02-05T00:00:00" to true, "2027-02-21T23:59:59" to true,
            "2027-02-22T00:00:00" to false, "2028-02-05T12:00:00" to false,
        )) assertEquals(text, LanternFestival.NAGASAKI_2027.takeIf { on }, on(text, Map3DScenicMapID.FUKUOKA))
        for (map in listOf(Map3DScenicMapID.HONG_KONG, Map3DScenicMapID.KANSAI, Map3DScenicMapID.ROVANIEMI, null)) {
            assertNull(on("2027-02-20T12:00:00", map))
        }
        assertEquals("2/20–3/7", LanternFestival.TAIWAN_2027.window.periodText)
        assertEquals("2/5–2/21", LanternFestival.NAGASAKI_2027.window.periodText)
        assertEquals("tw-station-hsr-miaoli", LanternFestival.TAIWAN_2027.landmarkId)
        assertEquals(listOf("taiwan2027", "nagasaki2027"), LanternFestival.entries.map { it.id })
        assertNull(LanternFestival.NAGASAKI_2027.card)
    }

    // endregion
    // region The missions

    @Test
    fun whatEachMissionAsks() {
        assertEquals(listOf("homeward", "lantern", "wander"), all.map { it.id })
        fun met(facts: LunarNewYearFacts) = all.filter { it.isMetBy(facts) }
        assertEquals(emptyList<LunarNewYearMission>(), met(LunarNewYearFacts()))
        assertEquals(emptyList<LunarNewYearMission>(), met(LunarNewYearFacts(trainsOnTime = 2, stationsVisited = 4)))
        assertEquals(listOf(LunarNewYearMission.HOMEWARD), met(LunarNewYearFacts(trainsOnTime = 3)))
        assertEquals(listOf(LunarNewYearMission.WANDER), met(LunarNewYearFacts(stationsVisited = 5)))
        // A landmark by day, and the night alone, are not enough.
        for ((minute, isNight) in listOf(0 to true, 359 to true, 360 to false, 720 to false, 1_079 to false, 1_080 to true, 1_439 to true)) {
            val lantern = met(LunarNewYearFacts(photographedLandmark = true, minuteOfDay = minute))
            assertEquals("$minute", if (isNight) listOf(LunarNewYearMission.LANTERN) else emptyList(), lantern)
            assertEquals("$minute", emptyList<LunarNewYearMission>(), met(LunarNewYearFacts(minuteOfDay = minute)))
        }
        assertEquals(all, met(everything))
    }

    @Test
    fun howFarAMissionHasCome() {
        val facts = LunarNewYearFacts(trainsOnTime = 2, stationsVisited = 12)
        assertEquals(OpeningProgress(2, 3), LunarNewYearMission.HOMEWARD.progressOf(facts))
        assertEquals("no more than it asks for", OpeningProgress(5, 5), LunarNewYearMission.WANDER.progressOf(facts))
        assertNull(LunarNewYearMission.LANTERN.progressOf(facts))
    }

    @Test
    fun theTimeOfDayIsTheGames() {
        assertEquals(0, LunarNewYearFacts.minuteOfDay(0))
        assertEquals(1_079, LunarNewYearFacts.minuteOfDay(3 * 86_400L + 18 * 3_600 - 1))
        assertEquals(1_080, LunarNewYearFacts.minuteOfDay(3 * 86_400L + 18 * 3_600))
        assertEquals(1_439, LunarNewYearFacts.minuteOfDay(-1))
    }

    /** Trains [ids], each a row of the 3D map's buffer. */
    private fun trains(vararg ids: Long) = FloatArray(ids.size * GameCoreNative.TRAIN_3D_STRIDE).also { rows ->
        ids.forEachIndexed { row, id -> rows[row * GameCoreNative.TRAIN_3D_STRIDE] = id.toFloat() }
    }

    @Test
    fun theTrainsOnTime_areCountedTogether_andNoFurtherThanAsked() {
        val rows = trains(1, 2, 3, 4, 5)
        fun count(late: Map<Long, Double>) = TrainsOnTimeLook().look(rows, 5) { late[it] }
        assertEquals("of no line, or without a service", 0L, count(emptyMap()))
        assertEquals(2L, count(mapOf(1L to 0.0, 2L to 120.0, 3L to 121.0)))
        assertEquals(3L, count((1L..5L).associateWith { 0.0 }))
        assertEquals("no train out", 0L, TrainsOnTimeLook().look(trains(), 0) { 0.0 })
        assertEquals("one train is one, however often it is asked", 1L, TrainsOnTimeLook().run { repeat(3) { look(trains(7), 1) { 0.0 } }; look(trains(7), 1) { 0.0 } })
    }

    @Test
    fun aLargeFleet_isAskedAFewAtATime_andATrainThatFallsBehindNoLongerCounts() {
        val rows = trains(*LongArray(200) { it + 1L })
        val onTime = mutableSetOf(10L, 90L, 170L)
        var asked = 0
        val look = TrainsOnTimeLook()
        fun once() = look.look(rows, 200) { asked += 1; if (it in onTime) 60.0 else 600.0 }
        assertEquals(1L, once())
        assertEquals("64 a look", 64, asked)
        assertEquals(2L, once())
        assertEquals("three out of two hundred, over the looks", 3L, once())
        asked = 0
        assertEquals(3L, once())
        assertEquals("then only those three", 3, asked)
        onTime -= 90L
        assertEquals(2L, once())
        assertEquals("gone from the track", 1L, look.look(trains(10), 1) { 0.0 })
        look.clear()
        assertEquals(0L, look.look(trains(), 0) { 0.0 })
    }

    // endregion
    // region The badges

    @Test
    fun badgesAreEarnedDuringTheEvent_onceAYear() {
        val store = InMemoryLunarNewYearStore()
        val none = LunarNewYearRecords.read(store)
        assertEquals("no records, none earned", emptyMap<String, Long>(), none.earned)
        for (text in listOf("2027-02-04T23:59:59", "2027-02-21T00:00:00")) {
            assertEquals(text, emptyList<LunarNewYearMission>(), none.earn(everything, at(text), taipei, store).missions)
        }
        assertNull("nothing is written", store.records)
        val first = none.earn(LunarNewYearFacts(trainsOnTime = 3), at("2027-02-05T00:00:00"), taipei, store)
        assertEquals(listOf(LunarNewYearMission.HOMEWARD), first.missions)
        assertFalse(first.records.hasAllBadges(2027))
        val (kept, given) = first.records.earn(everything, at("2027-02-06T12:00:00"), taipei, store)
        assertEquals("the first not again", listOf(LunarNewYearMission.LANTERN, LunarNewYearMission.WANDER), given)
        assertTrue(kept.hasAllBadges(2027))
        assertEquals(emptyList<LunarNewYearMission>(), kept.earn(everything, at("2027-02-07T12:00:00"), taipei, store).missions)
        assertEquals("read back", kept, LunarNewYearRecords.read(store))
        // The next year starts again, and keeps this one's.
        assertEquals(emptyList<LunarNewYearMission>(), kept.badges(2028))
        assertEquals(all, kept.earn(everything, at("2028-01-25T12:00:00"), taipei, store).missions)
        val read = LunarNewYearRecords.read(store)
        assertEquals(all, read.badges(2027))
        assertEquals(6, read.earned.size)
    }

    /** What the device keeps, for good. */
    @Test
    fun theRecordsAsTheyAreWritten() {
        val store = InMemoryLunarNewYearStore()
        LunarNewYearRecords.read(store).earn(everything, at("2027-02-05T08:00:00"), taipei, store)
        assertEquals(
            """{"earned":{"2027.homeward":1801785600000,"2027.lantern":1801785600000,"2027.wander":1801785600000},"version":1}""", store.records,
        )
        val preferences = StringsAndWiringTestSources.source("AppPreferences.kt")
        for (key in listOf("lunar_new_year", "lunar_new_year_damaged", "lunar_new_year_told", "event_last_told_day")) {
            assertEquals(key, 1, Regex("= \"$key\"").findAll(preferences).count())
        }
    }

    @Test
    fun whatCannotBeRead_isSetAside_notLost() {
        for (damaged in listOf("not json", "", "[]", """{"version":1}""", """{"earned":{}}""", """{"version":1,"earned":{"2027.wander":"x"}}""")) {
            val store = InMemoryLunarNewYearStore(damaged)
            val none = LunarNewYearRecords.read(store)
            assertEquals(damaged, emptyMap<String, Long>(), none.earned)
            val given = none.earn(LunarNewYearFacts(stationsVisited = 5), at("2027-02-09T12:00:00"), taipei, store).missions
            assertEquals(damaged, listOf(LunarNewYearMission.WANDER), given)
            assertEquals(damaged, store.damaged)
            assertEquals(damaged, listOf(LunarNewYearMission.WANDER), LunarNewYearRecords.read(store).badges(2027))
        }
    }

    @Test
    fun aNewerVersionsRecords_areNeverWrittenOver() {
        val newer = """{"version":2,"earned":{"2027.wander":5}}"""
        val store = InMemoryLunarNewYearStore(newer)
        val none = LunarNewYearRecords.read(store)
        assertEquals(emptyMap<String, Long>(), none.earned)
        assertEquals(all, none.earn(everything, at("2027-02-09T12:00:00"), taipei, store).missions)
        assertEquals(newer, store.records)
        assertNull(store.damaged)
    }

    @Test
    fun whatWasWrittenMeanwhile_isKept_withTheEarlierMoment() {
        val store = InMemoryLunarNewYearStore()
        val stale = LunarNewYearRecords.read(store)
        stale.earn(LunarNewYearFacts(trainsOnTime = 3), at("2027-02-06T12:00:00"), taipei, store)
        val merged = stale.earn(everything, at("2027-02-08T12:00:00"), taipei, store).records
        assertEquals(at("2027-02-06T12:00:00"), merged.earned["2027.homeward"])
        assertEquals(merged, LunarNewYearRecords.read(store))
    }

    @Test
    fun bothEvents_keepTheirOwn() {
        val openingStore = InMemoryOpeningEventStore()
        val store = InMemoryLunarNewYearStore()
        val now = at("2028-01-28T12:00:00")
        val photo = OpeningFacts(deed = OpeningDeed.PHOTOGRAPHED_LANDMARK)
        assertEquals(listOf(OpeningMission.STAMPS), OpeningEventRecords.read(openingStore).earn(photo, now, taipei, openingStore).missions)
        val night = LunarNewYearFacts(photographedLandmark = true, minuteOfDay = 19 * 60)
        assertEquals(listOf(LunarNewYearMission.LANTERN), LunarNewYearRecords.read(store).earn(night, now, taipei, store).missions)
        assertEquals(mapOf("stamps" to now), OpeningEventRecords.read(openingStore).earned)
        assertEquals(mapOf("2028.lantern" to now), LunarNewYearRecords.read(store).earned)
    }

    // endregion
    // region The station master

    @Test
    fun theEventIsToldOf_onceAYear() {
        assertNull(opening("2027-02-04T12:00:00"))
        val told = opening("2027-02-05T12:00:00")
        assertEquals("2027" to "2027-2-5", told?.year to told?.day)
        assertNull(opening("2027-02-06T12:00:00", told = "2027"))
        assertNotNull(opening("2028-02-03T12:00:00", told = "2027"))
        assertNull(opening("2027-02-21T12:00:00"))
    }

    @Test
    fun onDaysOfBoth_theStationMasterTellsOfOne() {
        val first = "2028-01-25T12:00:00"
        assertEquals("2028", OpeningEventEngine.announcement(at(first), taipei, told = null))
        assertNull("the opening festival's first", opening(first))
        val today = LunarNewYearStationMaster.dayKey(at(first), taipei)
        assertNull("told of one today", opening("2028-01-25T23:00:00", openingTold = "2028", lastToldDay = today))
        assertEquals("the next day", "2028", opening("2028-01-26T00:00:00", openingTold = "2028", lastToldDay = today)?.year)
        assertNotNull("told of weeks ago", opening(first, openingTold = "2028", lastToldDay = "2028-1-7"))
        assertNotNull("the opening festival is over", opening("2028-02-01T12:00:00"))
    }

    @Test
    fun theOpeningOfAnotherYear_hasItsOwnDays() {
        fun words(text: String, map: Map3DScenicMapID?) = opening(text, openingTold = "2028", map = map)?.words
        assertEquals(
            TrilingualLabel(
                "Everyone is heading home for the New Year. Three small things until 9 February, no hurry.",
                "大家要回家過年了。2 月 9 日前有三件小事，慢慢來。", "みんなが里帰りする季節です。2月9日まで、小さなお願いが3つ。ごゆっくり。",
            ),
            words("2028-01-26T12:00:00", Map3DScenicMapID.HONG_KONG),
        )
        assertEquals(
            "not February yet, and no dates for Nagasaki's lanterns",
            TrilingualLabel(
                "It is still cold out. Three small things until 9 February, no hurry.",
                "外面還很冷。2 月 9 日前有三件小事，慢慢來。", "まだ寒い日が続きます。2月9日まで、小さなお願いが3つ。ごゆっくり。",
            ),
            words("2028-01-26T12:00:00", Map3DScenicMapID.FUKUOKA),
        )
        assertEquals(
            "It is February, and still cold out. Three small things until 5 March, no hurry.", words("2034-02-20T12:00:00", Map3DScenicMapID.KANSAI)?.english,
        )
        assertEquals("外面還很冷。3 月 5 日前有三件小事，慢慢來。", words("2034-03-01T12:00:00", Map3DScenicMapID.KANSAI)?.traditionalChinese)
    }

    @Test
    fun eachMapHasItsOwnWords() {
        val home = LunarNewYearVoice.HOMECOMING
        val february = LunarNewYearVoice.FEBRUARY
        assertEquals(listOf(home, home, february, february, february, february), maps.map(LunarNewYearVoice::of))
        val newYear = listOf(
            "New Year", "Lunar", "Lantern Festival", "新春", "新年", "過年", "年貨", "元宵", "農曆", "春節", "返鄉", "回家", "正月", "里帰り", "旧正月",
        )
        for (map in maps) {
            val said = listOf(LunarNewYearVoice.of(map).title, opening("2027-02-05T12:00:00", map = map)?.words) +
                listOf(2, 1, 0).map { LunarNewYearStationMaster.word(it, map) }
            assertEquals("$map", 5, said.filterNotNull().size)
            for (language in AdvisorLanguage.entries) {
                val text = said.filterNotNull().joinToString("\n") { it.text(language) }
                assertEquals("$map $language", LunarNewYearVoice.of(map) == home, newYear.any { it in text })
                val isKyushu = map == Map3DScenicMapID.FUKUOKA
                assertEquals("$map $language", isKyushu, listOf("Nagasaki", "長崎").any { it in text })
                assertEquals("$map $language", isKyushu, listOf("lanterns", "燈籠", "ランタン").any { it in text })
            }
            assertNull("nothing done, nothing to say", LunarNewYearStationMaster.word(3, map))
        }
    }

    // endregion
    // region The words

    private fun said(key: String, branch: String): (AdvisorLanguage) -> String {
        val map = if (branch == "jpfi") Map3DScenicMapID.ROVANIEMI else Map3DScenicMapID.TAIWAN
        val voice = LunarNewYearVoice.of(map)
        val card = checkNotNull(LanternFestival.TAIWAN_2027.card)
        fun words(map: Map3DScenicMapID) = checkNotNull(opening("2027-02-05T12:00:00", map = map)).words
        fun word(left: Int) = checkNotNull(LunarNewYearStationMaster.word(left, map))
        val label = when (key) {
            "lny.period" -> return { LunarNewYearEventEngine.window(2027).periodText }
            "lny.news.badge" -> return { voice.news(LunarNewYearMission.HOMEWARD, it) }
            "lny.master.open.nagasaki" -> return { language ->
                val without = words(Map3DScenicMapID.KANSAI).text(language)
                val with = words(Map3DScenicMapID.FUKUOKA).text(language)
                assertTrue(with.startsWith(without))
                with.removePrefix(without).trim()
            }
            "lny.title" -> voice.title
            "lny.master.open" -> words(map)
            "lny.master.mid.2" -> word(2)
            "lny.master.mid.1" -> word(1)
            "lny.master.done" -> word(0)
            "lny.footer" -> LunarNewYearMission.FOOTER
            "lantern.banner.title" -> card.title
            "lantern.banner.sub" -> card.detail
            "lantern.photo.hint" -> card.photoHint
            "lantern.postcard.title" -> card.postcardTitle
            "lantern.postcard.desc" -> card.postcardDetail
            else -> {
                val (_, number, part) = key.split(".")
                val mission = all[number.drop(1).toInt() - 1]
                when (part) {
                    "title" -> mission.title
                    "how" -> mission.how
                    "badge" -> mission.badge
                    "cheer" -> mission.cheer
                    else -> error("no words for $key")
                }
            }
        }
        return label::text
    }

    /** The approved copy is kept once, in iOS's test: both say the same, in every language. */
    @Test
    fun theWordsAreTheCopy_inEveryLanguage() {
        val rows = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationTests/LunarNewYearEventTests.swift").readText()
            .substringAfter("static let approvedCopy = \"\"\"\n").substringBefore("\"\"\"").lines().map { it.trim() }.filter { it.isNotEmpty() }.map { it.split("|") }
        assertEquals(32, rows.size)
        val mission = LunarNewYearMission.HOMEWARD
        for (row in rows) {
            assertEquals(row[0], 5, row.size)
            val words = said(row[0], row[1])
            for ((language, text) in listOf(AdvisorLanguage.TRADITIONAL_CHINESE, AdvisorLanguage.ENGLISH, AdvisorLanguage.JAPANESE).zip(row.drop(2))) {
                val expected = text.replace("{mission}", mission.title.text(language)).replace("{badge}", mission.badge.text(language))
                assertEquals("${row[0]} ${row[1]} $language", expected, words(language))
            }
        }
    }

    // endregion
}
