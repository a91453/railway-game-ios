package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2314: Kansai's 75 sights are iOS's (decision 2304), and what counts as reached is too. */
class KansaiSightsTest {
    private val sights = KansaiSightsCatalog.sights

    private fun swift(path: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$path").readText()

    private val japanese: Map<String, String> by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles().orEmpty()
            .filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }
            .mapNotNull { line -> line.split('\t').takeIf { it.size == 2 }?.let { it[0] to it[1] } }.toMap()
    }

    @Test fun everySightIsIOSsToTheLastDigit() {
        val table = swift("AttractionCatalog.swift").substringAfter("static let kansaiSpots").substringBefore("\n    ]\n")
        val heading = Regex("""// (\w+) Prefecture's (\d+)\.""")
        val spot = Regex("""Spot\("(\w+)", "(.*?)", "(.*?)", \.(\w+), (\d+), ([\d.]+), ([\d.]+)\)""")
        var prefecture = ""
        val counts = mutableMapOf<String, Int>()
        val ios = table.lines().mapNotNull { line ->
            heading.find(line)?.let {
                prefecture = it.groupValues[1]
                counts[prefecture] = it.groupValues[2].toInt()
            }
            spot.find(line)?.groupValues?.let { (_, id, zh, en, kind, stars, lat, lon) ->
                KansaiSight(
                    id, zh, en, japanese.getValue(en), AttractionKind.entries.single { it.rawValue == kind }, stars.toInt(),
                    lat.toDouble(), lon.toDouble(), KansaiPrefecture.entries.single { it.titleEN == prefecture },
                )
            }
        }
        assertEquals(75, ios.size)
        assertEquals(ios, sights)
        assertEquals(counts, KansaiPrefecture.entries.associate { place -> place.titleEN to sights.count { it.prefecture == place } })
        assertEquals(listOf(20, 22, 12, 9, 6, 6), KansaiPrefecture.entries.map { place -> sights.count { it.prefecture == place } })
    }

    private operator fun List<String>.component6() = this[5]
    private operator fun List<String>.component7() = this[6]
    private operator fun List<String>.component8() = this[7]

    @Test fun idsAndNamesAreEachSightsOwn() {
        assertEquals((1..75).map { "ks%02d".format(it) }, sights.map { it.id })
        assertEquals(75, sights.map { it.nameZH }.toSet().size)
        assertEquals(75, sights.map { it.nameEN }.toSet().size)
        assertEquals(75, sights.map { it.nameJA }.toSet().size)
        assertTrue(sights.all { it.stars in 100..500 && it.latitude in 33.4..35.8 && it.longitude in 134.2..136.5 })
        assertEquals(
            listOf("ks01", "ks03", "ks21", "ks22", "ks23", "ks34", "ks42", "ks43", "ks48", "ks55", "ks59", "ks65", "ks70"),
            sights.filter { it.stars >= 400 }.map { it.id },
        )
    }

    @Test fun ratingsAndKindsReadAsOnIOS() {
        val (english, chinese) = SightsPassportText(AdvisorLanguage.ENGLISH) to SightsPassportText(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals("4★", chinese.stars(sights[0]))
        assertEquals("3.5★", chinese.stars(sights[1]))
        assertEquals("大阪城，4 顆星，地標，大阪，列車到得了", chinese.read(sights[0], true))
        val panel = swift("TourismText.swift")
        for (kind in AttractionKind.entries) {
            assertTrue(kind.name, "case .${kind.rawValue}: language.text(\"${english.title(kind)}\", \"${chinese.title(kind)}\")" in panel)
        }
        assertTrue("case .noStation: language.text(\"${english.state(false)}\", \"${chinese.state(false)}\")" in panel)
        assertEquals(japanese.getValue(english.state(false)), SightsPassportText(AdvisorLanguage.JAPANESE).state(false))
    }

    // Reached

    private fun station(sight: KansaiSight, north: Double = 0.0, east: Double = 0.0, takes: Boolean = true) = SightStation(
        sight.latitude + north / 111_319.49, sight.longitude + east / (111_319.49 * Math.cos(Math.toRadians(sight.latitude))), takes,
    )

    private fun reached(sight: KansaiSight, vararg stations: SightStation) = SightsPassportEngine.reached(stations.toList(), sight.latitude, listOf(sight))

    @Test fun aSightIsReachedWithin800Metres() {
        val castle = sights[0]
        assertTrue("public static let reach" in StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Passenger/Tourism.swift").readText())
        assertEquals(setOf("ks01"), reached(castle, station(castle, north = 799.0)))
        assertEquals(setOf("ks01"), reached(castle, station(castle, east = -799.0)))
        assertEquals(emptySet<String>(), reached(castle, station(castle, north = 801.0)))
        assertEquals(emptySet<String>(), reached(castle, station(castle, north = 600.0, east = 600.0)))
        assertEquals("no passenger train calls there", emptySet<String>(), reached(castle, station(castle, takes = false)))
        assertEquals(emptySet<String>(), SightsPassportEngine.reached(emptyList(), 34.7))
    }

    @Test fun progressAndFiltersCountTheSameSights() {
        val reached = setOf("ks01", "ks03", "ks21", "ks75")
        assertEquals(SightProgress(4, 75), SightsPassportEngine.progress(null, reached))
        assertEquals(SightProgress(2, 20), SightsPassportEngine.progress(KansaiPrefecture.OSAKA, reached))
        assertEquals(SightProgress(0, 12), SightsPassportEngine.progress(KansaiPrefecture.HYOGO, reached))
        assertEquals(0.1f, SightsPassportEngine.progress(KansaiPrefecture.OSAKA, reached).fraction, 1e-6f)
        for (place in listOf(null) + KansaiPrefecture.entries) {
            val all = SightsPassportEngine.shown(place, SightFilter.ALL, reached)
            val (yes, no) = SightsPassportEngine.shown(place, SightFilter.REACHED, reached) to SightsPassportEngine.shown(place, SightFilter.NOT_REACHED, reached)
            assertEquals(all.toSet(), (yes + no).toSet())
            assertEquals(all.size, yes.size + no.size)
            assertEquals(yes.size, SightsPassportEngine.progress(place, reached).reached)
        }
        assertEquals(1f, SightsPassportEngine.progress(null, sights.mapTo(HashSet()) { it.id }).fraction, 0f)
    }

    @Test fun onlyTheKansaiMapHasSights() {
        assertTrue(SightsPassportEngine.hasSights("jp-kansai"))
        for (other in listOf("taiwan", "hongKong", "fukuoka", "rovaniemi", null)) assertFalse(SightsPassportEngine.hasSights(other))
        assertNull(DistrictJournalPresenter.homeRegion(null))
        assertEquals(PassportRegionCode.KANSAI, DistrictJournalPresenter.homeRegion("jp-kansai"))
    }
}
