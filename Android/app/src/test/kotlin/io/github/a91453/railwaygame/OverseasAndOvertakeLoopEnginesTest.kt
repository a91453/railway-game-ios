package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.OverseasMapsEngine as Maps
import io.github.a91453.railwaygame.OverseasMapsEngine.OverseasMap as City
import io.github.a91453.railwaygame.OvertakeLoopPrioritySpecEngine as Spec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.security.MessageDigest

class OverseasAndOvertakeLoopEnginesTest {
    @get:Rule val folder = TemporaryFolder()

    private fun hash(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test fun swiftSources() {
        fun source(name: String) = hash(StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readBytes())
        assertEquals("e74bd9df92986a7e2e4a5d402774ca5664f4c294a3334b6b36c1e9cc0f86eef5", source("OverseasMaps"))
        assertEquals("8dedec1b4518777730ad8129c6adcffd0642fb6fe096f3976aa41b17249dffa1", source("OvertakeLoopPrioritySpec"))
    }

    // Swift 6.4.4 JSONEncoder, sortedKeys and withoutEscapingSlashes, one array per LF-terminated line.
    @Test fun swiftSpecSweep() {
        val text = buildString {
            fun row(values: List<MultiRegionEncodable>) = appendLine(MultiRegionJson.encode(values).replace("\\/", "/"))
            row(Spec.OvertakeAssumptionProvenance.entries)
            row(Spec.TrainServiceClass.entries)
            appendLine(Spec.TrainServiceClass.entries.joinToString(",", "[", "]") { it.isFreight.toString() })
            row(Spec.OvertakeStatusCode.entries)
            row(Spec.OvertakeAction.entries)
            row(Spec.OvertakeDecisionFlag.entries)
            row(Spec.pendingAssumptions)
            row(Spec.standardScenarios)
            row(Spec.standardAuditCases)
        }
        assertEquals("e2fbdb36b94f2e0c42fef7f35aaa9c27bbb9a09e1c273720925681bc90dfd141", hash(text.encodeToByteArray()))
    }

    @Test fun auditCoverageAndCodable() {
        assertEquals(1545L, Spec.decisionNumber)
        assertEquals("overtake-loop-priority-v1", Spec.formulaVersion)
        val constants = listOf(
            Spec.metersPerKilometer, Spec.secondsPerHour, Spec.permilleDenominator, Spec.doubleIslandMinTracks,
            Spec.sidingLengthOverflowToleranceM, Spec.defaultPassAheadMarginSec, Spec.refugeSwitchClearanceSec,
            Spec.timedTransferWindowSec, Spec.refugeReentryHeadwaySec, Spec.heavyFreightMinClimbGradePermille,
            Spec.heavyFreightMinClimbLengthM, Spec.heavyFreightClimbPriorityBonusSec, Spec.minEmergencyMainTracks,
            Spec.pocketSidingLockoutThresholdPermille, Spec.maxUpstreamHoldSec,
        )
        assertEquals(constants, Spec.pendingAssumptions.map { it.value })
        for (item in Spec.pendingAssumptions) assertEquals(item, Spec.OvertakeAssumption.fromJson(item.toJson()))
        for (item in Spec.standardScenarios) {
            assertEquals(item, Spec.OvertakeScenarioDescriptor.fromJson(item.toJson()))
            assertEquals(item.caseIDs, Spec.standardAuditCases.filter { it.scenarioID == item.id }.map { it.id })
        }
        for (item in Spec.standardAuditCases) {
            assertEquals(item.id, item.input.caseID)
            assertEquals(item, Spec.OvertakeAuditCase.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(item))))
        }
        val result = Spec.OvertakeDecisionResult(
            Spec.OvertakeStatusCode.rejectedInvalidInput, Spec.OvertakeAction.rejectInput, 0, -1,
            listOf(Spec.OvertakeDecisionFlag.invalidDistance),
        )
        assertEquals(result, Spec.OvertakeDecisionResult.fromJson(result.toJson()))
    }

    private val manifest = """
        {"extent":{"north":35,"south":34,"west":135,"east":136},
         "earlier":[{"north":35,"south":34.8,"west":135,"east":135.2}],
         "starts":[{"name":"a","english":"A","latitude":35,"longitude":135},
                   {"name":"b","english":"B","latitude":34,"longitude":136}]}
    """.trimIndent()

    private fun ground(layout: Maps.Layout, city: City = City.kansai, population: Maps.Population? = null) = Maps.OverseasGround<String>(
        city, layout, Maps.Extent(35.0, 34.0, 135.0, 136.0), population, emptyList(), null, null, null, null,
    )

    // Swift 6.4.4, unmodified GamePresentation. Declaration order, sorted colour keys, then 300 projected layouts.
    @Test fun swiftMapsSweep() {
        val text = buildString {
            fun row(vararg fields: Any) = appendLine(fields.joinToString(" "))
            fun tiles(items: List<ZoningTile>) = items.joinToString(",") { "${it.row}:${it.column}" }
            for (city in City.entries) {
                row(city, city.system, city.systems.joinToString(","), city.packFolder, city.opensByFlights, city.namesInLatin,
                    city.arrival.latitude.toBits(), city.arrival.longitude.toBits(), city in Maps.open)
            }
            for (system in Maps.everyOverseas) {
                row(system.id, system.english, system.chinese, system.namesInLatin)
                for ((key, color) in system.lineColors.toSortedMap()) row(key, color)
            }
            for (line in Maps.overseasLines) {
                row(line.system, line.network, line.english, line.chinese, line.shares ?: "-", line.tier, line.leavesALine)
                for (lane in Maps.lanes(line.id)) row(lane.beside, lane.offset, lane.turnCosine, lane.sharesIslands)
            }
            repeat(300) { i ->
                val n = (i % 140 - 70).toDouble()
                val w = (i - 150).toDouble()
                val first = Maps.Extent(n, n - 0.2, w, w + 0.3)
                val last = Maps.Extent(n, n - 0.8, w, w + 1)
                val starts = if (i % 3 == 0) emptyList() else listOf(
                    Maps.Start("x", "y", Maps.Coordinate(n - i % 11 / 10.0, w + i % 13 / 10.0)),
                )
                val stages = Maps.Stages(last, if (i % 2 == 0) listOf(first) else emptyList())
                val l = requireNotNull(Maps.Layout.create(stages, starts))
                row(l.anchor.latitude, l.anchor.longitude, l.bounds.width, l.bounds.height,
                    l.anchorBounds?.width ?: 0L, l.anchorBounds?.height ?: 0L, tiles(l.startTiles))
            }
            val ground = ground(requireNotNull(Maps.Layout.fromManifest(manifest.encodeToByteArray())))
            for (i in 0..1) appendLine(tiles(requireNotNull(Maps.newOverseasGame(ground, start = i).world.mapExpansion).owned))
        }
        // Decision 2386: Nankai's Airport Line shares the Main Line's Izumisano; with that put back, every row is as it was.
        // Decision 2416: Haruka has no lane of its own beside the Hanwa Line; with that put back too.
        val haruka = text.substringAfter("jrwest HRK ")
        assertEquals(listOf("jrwest:A -26.0 0.8 false", "jrwest:O 25.0 0.8 false", "jrwest:S 30.0 0.5 false"), haruka.lines().drop(1).take(3))
        // Decision 2549: and 6 m further off the JR Kyoto Line; with that put back too.
        val before = text.replace(haruka, haruka.replaceFirst("jrwest:A -26.0", "jrwest:A -20.0").replaceFirst("jrwest:S 30.0 0.5 false", "jrwest:R 35.0 0.92 false\njrwest:S 30.0 0.5 false"))
            .replace("南海空港線 nankai:NK ", "南海空港線 - ")
        assertEquals("83ea4f58f5e21ec90627de531b3344340253b3e7641c1f6b5932502ca91cbf6b", hash(before.encodeToByteArray()))
    }

    /** Decision 2565: a new game at Rovaniemi has no riders from beyond its edge; the other maps keep theirs. */
    @Test fun onlyRovaniemiHasNoOutsideConnections() {
        val layout = requireNotNull(Maps.Layout.fromManifest(manifest.encodeToByteArray()))
        for (city in City.entries) assertEquals(city.name, city != City.rovaniemi, Maps.newOverseasGame(ground(layout, city = city)).outsideConnections)
    }

    @Test fun sharedSystemAndLanes() {
        assertNull(City.map("unknown"))
        assertEquals(City.fukuoka, City.map("sanyoshinkansen", "博多"))
        for (name in listOf("新大阪", "新神戶", "新神戸", "西明石", "姬路", "姫路")) {
            assertEquals(City.kansai, City.map("sanyoshinkansen", "臺鐵${name}火車站"))
        }
        assertEquals(City.kansai, City.map("sanyoshinkansen", "新　大阪"))
        assertTrue(Maps.sharesALane("jrwest:R"))
        assertFalse(Maps.sharesALane("jrwest:Z"))
        assertEquals(3, Maps.lanes("jrwest:HRK").size)
    }

    @Test fun joiningPreservesFirstAndOnlyFiltersAgainstOriginalIds() {
        fun join(a: String, b: String) = Maps.joinedLines(a.encodeToByteArray(), b.encodeToByteArray()).decodeToString()
        assertEquals(
            """{"lines":[{"id":"a"},{"id":"b"},{"id":"b"}],"v":1}""",
            join("""{"v":1,"lines":[{"id":"a"}]}""", """{"lines":[{},{"id":"a"},{"id":"b"},{"id":"b"}]}"""),
        )
        assertEquals("""{"lines":{"a":1,"b":2}}""", join("""{"lines":{"a":1}}""", """{"lines":{"a":0,"b":2}}"""))
        assertEquals("""{"lines":{"2":1,"3":3,"10":2}}""", join("""{"lines":{"2":1.0,"10":2,"3":3}}""", "{}"))
        assertEquals("""{"lines":[]}""", join("""{"lines":[]}""", """{"lines":[1,{"id":"x"}]}"""))
    }

    @Test fun layoutHistoryAndGrowth() {
        val l = requireNotNull(Maps.Layout.fromManifest(manifest.encodeToByteArray()))
        assertNull(Maps.Layout.fromManifest(manifest.replace("34.8", "33.9").encodeToByteArray()))
        assertNull(Maps.Extent(85.0, 84.0, 0.0, 1.0).anchor)
        assertNull(Maps.Extent(35.0, 34.0, -180.0, 180.0).bounds)
        assertEquals(l.startTiles, l.startTiles(-1))
        assertNotEquals(l.startTiles, l.startTiles(1))
        val original = MapRulesWorld(requireNotNull(l.anchorBounds), l.anchor)
        val current = requireNotNull(Maps.Layout.create(Maps.Stages(Maps.Extent(23.0, 22.0, 114.0, 115.0), emptyList())))
        val g = ground(current.copy(older = listOf(l)))
        assertEquals(l, g.layout.layout(original))
        assertFalse(g.holds(original.copy(geoAnchorBounds = original.bounds)))
        val grown = requireNotNull(g.grown(original))
        assertEquals(l.bounds, grown.bounds)
        assertEquals(l.startTiles, grown.mapExpansion?.owned)
        assertNull(g.grown(grown))
        assertNull(g.grown(original.copy(wholeMapOpen = true))?.mapExpansion)
        val plain = l.copy(earlier = emptyList())
        val populated = ground(plain) { area ->
            sequenceOf(Maps.Cell(area.north, area.west, 100_000), Maps.Cell(area.south - 1, area.east, 1_000_000))
        }
        val game = Maps.newOverseasGame(populated, start = 1)
        assertEquals(plain.startTiles(1), game.world.mapExpansion?.owned)
        assertEquals(20_000L, game.world.mapExpansion?.ridersStep)
    }

    @Test fun olderManifestRequiresItsOwnValidGrowthChain() {
        val old = """{"extent":{"north":23,"south":22,"west":114,"east":115}}"""
        fun withHistory(stage: String) = (manifest.dropLast(1) + ""","older":[$stage]}""").encodeToByteArray()
        val place = requireNotNull(Maps.OverseasPlace.fromManifest(City.kansai, withHistory(old)))
        val prior = place.layout.older.single()
        assertTrue(place.holds(MapRulesWorld(prior.bounds, prior.anchor)))
        val repeated = old.dropLast(1) + ""","earlier":[{"north":23,"south":22,"west":114,"east":115}]}"""
        // extents() checks only the current chain. Layout also validates historical stages.
        assertEquals(35.0, Maps.MapPack.extent(withHistory(repeated)).north, 0.0)
        assertNull(Maps.Layout.fromManifest(withHistory(repeated)))
    }

    @Test fun partsAndRequiredGrids() {
        val root = folder.newFolder("MapPacks", "tokyo")
        val bundle = Maps.Bundle(folder.root)
        val pack = Maps.MapPack(root, activeParts = setOf("b"))
        val json = File(root, "pack.json")
        fun files(names: String) = json.writeText(manifest.dropLast(1) + ""","files":{$names}}""")
        files(""""a/basemap.pmtiles":{},"b/basemap.pmtiles":{}""")
        assertFalse(Maps.MapPack.isWhole(root))
        for (dir in listOf("a", "b")) File(folder.newFolder("MapPacks", dir), "basemap.pmtiles").writeText(dir)
        File(root, "basemap.pmtiles").writeText("root")
        assertTrue(City.tokyo in bundle.openForDebug)
        assertEquals(listOf("root", "b"), pack.baseMapFiles.map { it.readText() })
        assertEquals(listOf("a", "b"), Maps.MapPack.listedFiles("""{"files":{"b":42,"a":null}}""".encodeToByteArray()))
        assertThrows(IllegalArgumentException::class.java) { Maps.MapPack.listedFiles("""{"files":null}""".encodeToByteArray()) }
        val reader = object : Maps.GridReader<String> {
            override fun population(data: ByteArray) = Maps.Population { emptySequence() }
            override fun decode(file: String, data: ByteArray) = data.decodeToString().also { require(it.isNotEmpty()) }
            override fun streetLevels(files: List<File>): String? = null
        }
        fun load() = Maps.OverseasGround.load(City.tokyo, pack, reader)
        val loaded = load()
        assertEquals(2, loaded.baseMaps.size)
        assertTrue(requireNotNull(loaded.baseMap).isReadOnly)
        assertEquals('r'.code.toByte(), requireNotNull(loaded.baseMap).get(0))
        files(""""water.json":{}""")
        assertThrows(IllegalArgumentException::class.java) { load() }
        files(""""landcover.dat":{}""")
        assertNull(load().landCover)
        File(root, "landcover.dat").writeText("")
        assertThrows(IllegalArgumentException::class.java) { load() }
        files("")
        assertNull(load().landCover)
    }
}
