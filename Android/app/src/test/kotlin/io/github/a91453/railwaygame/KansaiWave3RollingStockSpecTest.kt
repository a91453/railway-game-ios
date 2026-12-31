package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier

/**
 * Decision 2110: Android 1:1 port of iOS decision 1391
 * (`Tests/GamePresentationStandaloneTests/KansaiWave3RollingStockTests.swift`)
 * plus cross-platform drift-lock checks reading
 * `KansaiWave3RollingStockSpec.swift`, `TrackGauge.swift`, `RealLineDepot.swift`,
 * `Map3DRealTrainsJapan.swift`, all referenced `Map3D*.swift` train models,
 * `tools/kansai-map/kansai_wave3_spec.json`, and
 * `tools/kansai-map/kansai_lines.json`.
 */
class KansaiWave3RollingStockSpecTest {
    private val spec = KansaiWave3RollingStockSpec

    @Suppress("UNCHECKED_CAST")
    private fun repositoryJson(path: String): Map<String, Any?> {
        val text = StringsAndWiringTestSources.repositoryFile(path).readText()
        return StyleJson.parse(text) as Map<String, Any?>
    }

    /** The contract's lines: id -> (wave, Chinese name). */
    @Suppress("UNCHECKED_CAST")
    private fun contractLines(): Map<String, Pair<String, String>> {
        val root = repositoryJson("tools/kansai-map/kansai_wave3_spec.json")
        val lines = root["lines"] as List<Map<String, Any?>>
        val found = LinkedHashMap<String, Pair<String, String>>()
        for (line in lines) {
            val id = line["id"] as String
            found[id] = (line["wave"] as String) to (line["zh"] as String)
        }
        return found
    }

    /** The Kansai map's line sections: `system:lineID` -> Chinese name. */
    @Suppress("UNCHECKED_CAST")
    private fun mapLines(): Map<String, String> {
        val root = repositoryJson("tools/kansai-map/kansai_lines.json")
        val found = LinkedHashMap<String, String>()
        for (line in root["lines"] as List<Map<String, Any?>>) {
            for (section in (line["sections"] as? List<Map<String, Any?>>).orEmpty()) {
                val id = "${section["system"] as String}:${section["lineID"] as String}"
                found[id] = section["zh"] as String
            }
        }
        return found
    }

    // Ported 1:1 from KansaiWave3RollingStockTests.swift

    @Test
    fun everyContractLineIsCoveredWithItsWaveAndName() {
        val contract = contractLines()
        val covered = spec.lines.filter {
            it.scope != KansaiWave3Scope.GAME_EXISTING && it.scope != KansaiWave3Scope.OUTSIDE_SPEC
        }
        assertEquals("a contract line is missing or one was added", contract.keys, covered.map { it.id }.toSet())
        assertEquals(contract.size, covered.size)
        for (line in covered) {
            val (wave, chinese) = checkNotNull(contract[line.id]) { line.id }
            assertEquals(line.id, wave, line.scope.rawValue)
            assertEquals(line.id, chinese, line.chinese)
        }
        // Wave 3 is nine lines: 3A four, 3B four, 3C one.
        assertEquals(9, contract.values.count { it.first.startsWith("3") })
        assertEquals(
            listOf("kitaosaka:NB", "hankyu:HKKB", "hankyu:HKTB", "osakametro:T"),
            spec.lines.filter { it.scope == KansaiWave3Scope.WAVE3A }.map { it.id },
        )
        assertEquals(
            listOf("osakametro:C", "jrwest:H", "jrwest:HZ", "jrwest:G"),
            spec.lines.filter { it.scope == KansaiWave3Scope.WAVE3B }.map { it.id },
        )
        assertEquals(
            listOf("osakametro:Y"),
            spec.lines.filter { it.scope == KansaiWave3Scope.WAVE3C }.map { it.id },
        )
    }

    @Test
    fun partnersAreOnTheMapAndTheOthersAreNot() {
        val contract = contractLines()
        val map = mapLines()
        for (line in spec.lines.filter { it.scope == KansaiWave3Scope.GAME_EXISTING }) {
            assertEquals(line.id, line.chinese, map[line.id])
            assertNull(line.id, contract[line.id])
        }
        val outside = spec.lines.filter { it.scope == KansaiWave3Scope.OUTSIDE_SPEC }
        assertEquals(listOf("osakametro:K", "osakametro:S"), outside.map { it.id })
        for (line in outside) {
            assertNull("${line.id} is on the map now: record its scope", map[line.id])
            assertNull("${line.id} is in the contract now: record its wave", contract[line.id])
        }
        assertEquals(spec.lines.size, spec.lines.map { it.id }.toSet().size)
    }

    @Test
    fun everyLineStockAndThroughPairFits() {
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations())
    }

    @Test
    fun gaugeAndSupplyByLine() {
        val thirdRail = spec.lines.filter { it.traction.power == KansaiPowerSupply.DC750_THIRD_RAIL }.map { it.id }.toSet()
        assertEquals(
            setOf("kitaosaka:NB", "osakametro:M", "osakametro:T", "osakametro:C", "osakametro:Y", "osakametro:S"),
            thirdRail,
        )
        val overhead = spec.lines.filter { it.traction.power == KansaiPowerSupply.DC1500_OVERHEAD }.map { it.id }.toSet()
        assertEquals(
            setOf(
                "hankyu:HK", "hankyu:HKKB", "hankyu:HKTB", "osakametro:K", "kintetsu:A",
                "hanshin:HSN", "hanshin:HS", "jrwest:H", "jrwest:HZ", "jrwest:G",
            ),
            overhead,
        )
        val cape = spec.lines.filter { it.traction.gauge == KansaiRailGauge.CAPE }.map { it.id }.toSet()
        assertEquals(setOf("jrwest:H", "jrwest:HZ", "jrwest:G"), cape)
        for (line in spec.lines.filter { it.traction.gauge == KansaiRailGauge.STANDARD }) {
            assertEquals(line.id, 1_435, line.traction.gauge.millimetres)
        }
        // Only the Kita-Osaka Kyuko's system is not yet laid by GameCore.
        assertEquals(listOf("kitaosaka:NB"), spec.gaugeNotYetInGame)
    }

    @Test
    fun sakaisujiHankyuAndKintetsuHanshinRunThrough() {
        val pairs = spec.throughPairs.map { listOf(it.from, it.to) }.toSet()
        assertTrue(listOf("osakametro:K", "hankyu:HK") in pairs)
        assertTrue(listOf("kintetsu:A", "hanshin:HSN") in pairs)
        assertTrue(listOf("hanshin:HSN", "hanshin:HS") in pairs)
        for (pair in spec.throughPairs) {
            val from = checkNotNull(spec.line(pair.from))
            val to = checkNotNull(spec.line(pair.to))
            assertEquals("${pair.from} <-> ${pair.to}", from.traction, to.traction)
        }
        for (id in listOf("osakametro:K", "hankyu:HK", "kintetsu:A", "hanshin:HSN", "hanshin:HS")) {
            assertEquals(id, KansaiTraction.STANDARD_OVERHEAD, spec.line(id)?.traction)
        }
    }

    @Test
    fun throughPairsMeetWhereTheContractSharesAStation() {
        val contract = repositoryJson("tools/kansai-map/kansai_wave3_spec.json")
        @Suppress("UNCHECKED_CAST")
        val shared = contract["shared"] as Map<String, List<String>>
        for (pair in spec.throughPairs) {
            val key = pair.sharedKey ?: continue
            val members = checkNotNull(shared[key]) { key }.map { it.substringBefore("|") }.toSet()
            assertTrue("$key: ${pair.from} <-> ${pair.to}", members.containsAll(listOf(pair.from, pair.to)))
            assertTrue(key, key.endsWith("|${pair.at}"))
        }
    }

    @Test
    fun thirdRailAndOverheadTrainsAreNotMixed() {
        // A Midosuji train onto the overhead-wired Sakaisuji Line, Hankyu, Kintetsu or Hanshin.
        for (id in listOf("osakametro:K", "hankyu:HKKB", "hankyu:HKTB", "kintetsu:A", "hanshin:HS")) {
            assertEquals(
                id,
                listOf(KansaiWave3StockViolation.PowerMismatch(line = id, stock = "osakaMetro30000")),
                KansaiWave3StockValidator.violations(dispatching = "osakaMetro30000", onto = id),
            )
        }
        // An overhead train onto a third-rail line.
        for (id in listOf("kitaosaka:NB", "osakametro:T", "osakametro:C", "osakametro:Y", "osakametro:S")) {
            assertEquals(
                id,
                listOf(KansaiWave3StockViolation.PowerMismatch(line = id, stock = "hankyu2300")),
                KansaiWave3StockValidator.violations(dispatching = "hankyu2300", onto = id),
            )
            assertEquals(
                id,
                listOf(KansaiWave3StockViolation.PowerMismatch(line = id, stock = "hanshin1000")),
                KansaiWave3StockValidator.violations(dispatching = "hanshin1000", onto = id),
            )
        }
        // Chuo 400 and Sakaisuji 66 swapped: one Osaka Metro system, two supplies.
        assertEquals(
            listOf(KansaiWave3StockViolation.PowerMismatch(line = "osakametro:K", stock = "osakaMetro400")),
            KansaiWave3StockValidator.violations(dispatching = "osakaMetro400", onto = "osakametro:K"),
        )
        assertEquals(
            listOf(KansaiWave3StockViolation.PowerMismatch(line = "osakametro:C", stock = "osakaMetro66")),
            KansaiWave3StockValidator.violations(dispatching = "osakaMetro66", onto = "osakametro:C"),
        )
        // Kyoto 20 series is overhead-wired, not Chuo 20 series.
        assertEquals(
            listOf(KansaiWave3StockViolation.PowerMismatch(line = "osakametro:C", stock = "kyotoSubway20")),
            KansaiWave3StockValidator.violations(dispatching = "kyotoSubway20", onto = "osakametro:C"),
        )
        // Kita-Osaka Kyuko 9000 onto Hankyu.
        assertEquals(
            listOf(KansaiWave3StockViolation.PowerMismatch(line = "hankyu:HK", stock = "kitaOsaka9000")),
            KansaiWave3StockValidator.violations(dispatching = "kitaOsaka9000", onto = "hankyu:HK"),
        )
        // Sakaisuji Line wired with third-rail stand-in.
        val lines = spec.lines.map {
            if (it.id == "osakametro:K") it.copy(standInKey = "osakaMetro30000") else it
        }
        assertEquals(
            listOf(KansaiWave3StockViolation.PowerMismatch(line = "osakametro:K", stock = "osakaMetro30000")),
            KansaiWave3StockValidator.violations(lines = lines),
        )
        // Pair joining third-rail line to overhead line.
        val broken = listOf(
            KansaiWave3ThroughPair(
                from = "osakametro:K",
                to = "osakametro:T",
                at = "天神橋筋六丁目",
                sharedKey = null,
                via = null,
            ),
        )
        assertEquals(
            listOf(KansaiWave3StockViolation.ThroughPowerMismatch(from = "osakametro:K", to = "osakametro:T")),
            KansaiWave3StockValidator.violations(through = broken),
        )
    }

    @Test
    fun capeGaugeTrainsAreKeptOffStandardGauge() {
        // JR train: same 1,500 V overhead supply, but 1,067 mm.
        for (id in listOf("hankyu:HK", "hankyu:HKKB", "hankyu:HKTB", "osakametro:K", "kintetsu:A", "hanshin:HSN", "hanshin:HS")) {
            assertEquals(
                id,
                listOf(KansaiWave3StockViolation.GaugeMismatch(line = id, stock = "jrWest323")),
                KansaiWave3StockValidator.violations(dispatching = "jrWest323", onto = id),
            )
        }
        // Nankai Rapi:t onto third-rail metro: both wrong.
        assertEquals(
            listOf(
                KansaiWave3StockViolation.GaugeMismatch(line = "osakametro:Y", stock = "nankai50000"),
                KansaiWave3StockViolation.PowerMismatch(line = "osakametro:Y", stock = "nankai50000"),
            ),
            KansaiWave3StockValidator.violations(dispatching = "nankai50000", onto = "osakametro:Y"),
        )
        // Hankyu onto JR, and JR 321 onto Hankyu.
        assertEquals(
            listOf(KansaiWave3StockViolation.GaugeMismatch(line = "jrwest:G", stock = "hankyu2300")),
            KansaiWave3StockValidator.violations(dispatching = "hankyu2300", onto = "jrwest:G"),
        )
        assertEquals(
            listOf(KansaiWave3StockViolation.GaugeMismatch(line = "jrwest:H", stock = "hankyu1000")),
            KansaiWave3StockValidator.violations(dispatching = "hankyu1000", onto = "jrwest:H"),
        )
        assertEquals(
            listOf(KansaiWave3StockViolation.GaugeMismatch(line = "hankyu:HKKB", stock = "jrWest321")),
            KansaiWave3StockValidator.violations(dispatching = "jrWest321", onto = "hankyu:HKKB"),
        )
        // A pending series recorded at the wrong gauge.
        val wrong = KansaiWave3Stock(name = "JR 207 系", traction = KansaiTraction.CAPE_OVERHEAD, modelKey = null)
        val lines = spec.lines.map { if (it.id == "hankyu:HKKB") it.copy(fleet = it.fleet + wrong) else it }
        assertEquals(
            listOf(KansaiWave3StockViolation.GaugeMismatch(line = "hankyu:HKKB", stock = "JR 207 系")),
            KansaiWave3StockValidator.violations(lines = lines),
        )
        val broken = listOf(
            KansaiWave3ThroughPair(from = "jrwest:H", to = "hankyu:HK", at = "京橋", sharedKey = null, via = null),
        )
        assertEquals(
            listOf(KansaiWave3StockViolation.ThroughGaugeMismatch(from = "jrwest:H", to = "hankyu:HK")),
            KansaiWave3StockValidator.violations(through = broken),
        )
    }

    @Test
    fun unknownModelsAndLinesAreRejected() {
        assertNull(spec.modelTraction["osakaMetroMissing"])
        assertEquals(
            listOf(KansaiWave3StockViolation.UnknownModel(line = "osakametro:T", model = "osakaMetroMissing")),
            KansaiWave3StockValidator.violations(dispatching = "osakaMetroMissing", onto = "osakametro:T"),
        )
        val fukuokaKey = swiftModelKey("Map3DFukuokaAirportLine")
        assertEquals(
            listOf(KansaiWave3StockViolation.UnknownModel(line = "osakametro:T", model = fukuokaKey)),
            KansaiWave3StockValidator.violations(dispatching = fukuokaKey, onto = "osakametro:T"),
        )
        // The sets the lines' own series now have fit.
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations("osakaMetro400", "osakametro:C"))
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations("osakaMetro22", "osakametro:T"))
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations("osakaMetro23", "osakametro:Y"))
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations("kitaOsaka9000", "osakametro:M"))
        assertEquals(emptyList<KansaiWave3StockViolation>(), KansaiWave3StockValidator.violations("kintetsu8A", "kintetsu:A"))
        assertEquals(
            listOf(KansaiWave3StockViolation.UnknownLine("kintetsu:KN")),
            KansaiWave3StockValidator.violations("hankyu2300", "kintetsu:KN"),
        )
    }

    @Test
    fun depotsAreRecordedAsTheGameHasThem() {
        val measured = spec.lines.filter { it.depot is KansaiWave3Depot.Measured }
        assertEquals(listOf("hanshin:HS", "kintetsu:A"), measured.map { it.id })
        for (line in spec.lines) {
            if (line.depot is KansaiWave3Depot.SurveyPending) {
                assertEquals(line.id, 0, KansaiMeasuredDepotSites.sites(line.id).size)
            }
        }
        val lines = spec.lines.map { line ->
            when (line.id) {
                "kitaosaka:NB" -> line.copy(depot = KansaiWave3Depot.Measured(english = "Momoyamadai Depot"))
                "hanshin:HS" -> line.copy(depot = KansaiWave3Depot.SurveyPending(candidate = "尼崎車庫"))
                else -> line
            }
        }
        assertEquals(
            listOf(
                KansaiWave3StockViolation.DepotSiteMissing(line = "kitaosaka:NB", depot = "Momoyamadai Depot"),
                KansaiWave3StockViolation.DepotAlreadyMeasured(line = "hanshin:HS"),
            ),
            KansaiWave3StockValidator.violations(lines = lines),
        )
    }

    @Test
    fun reusedAndPendingModels() {
        assertTrue(spec.modelTraction.keys.containsAll(spec.reusedModelKeys))
        assertEquals(
            setOf(
                "osakaMetro30000", "osakaMetro400", "osakaMetro20", "osakaMetro22", "osakaMetro23",
                "osakaMetro25", "osakaMetro30000A", "osakaMetro66", "kitaOsaka9000", "kitaOsaka8000",
                "hankyu2300", "hankyu1300", "hankyu1000", "hankyu8000", "hankyu9000",
                "hanshin1000", "hanshin5700", "hanshin8000", "kintetsu5820", "kintetsu8A", "kintetsu9020",
                "jrWest207", "jrWest321", "jrWest223", "jrWest225",
            ),
            spec.reusedModelKeys,
        )
        // Every line now has a model of its own.
        assertEquals(emptyList<String>(), spec.lines.filter { it.standInKey != null }.map { it.id })
        assertEquals(emptyList<String>(), spec.pendingModels)
        val pending = spec.pendingModels.toSet()
        for (name in listOf(
            "阪神 1000 系", "阪神 5700 系", "阪神 8000 系", "大阪地鐵 30000 系", "大阪地鐵 30000A 系",
            "阪急 2300 系", "阪急 1300 系", "JR 223 系", "JR 225 系", "阪急 1000 系",
            "阪急 8000 系", "阪急 9000 系", "大阪地鐵 400 系", "大阪地鐵 20 系", "大阪地鐵 22 系",
            "大阪地鐵 23 系", "大阪地鐵 25 系", "大阪地鐵 66 系", "近鐵 8A 系", "近鐵 5820 系",
            "近鐵 9020 系", "北大阪急行 9000 形", "北大阪急行 8000 形", "JR 207 系", "JR 321 系",
        )) {
            assertFalse(name, name in pending)
        }
        assertEquals(pending.size, spec.pendingModels.size)
        for (line in spec.lines.filter { l -> l.fleet.all { it.isPending } }) {
            assertNotNull(line.id, line.standInKey)
        }
    }

    @Test
    fun modelsToday() {
        val drawn = spec.lines.associate { it.id to spec.drawnModelKeys(it) }
        assertEquals(listOf("kitaOsaka9000", "osakaMetro30000", "kitaOsaka8000"), drawn["kitaosaka:NB"])
        assertEquals(listOf("hankyu1000", "hankyu8000"), drawn["hankyu:HKKB"])
        assertEquals(listOf("hankyu1000", "hankyu9000"), drawn["hankyu:HKTB"])
        assertEquals(listOf("osakaMetro400", "osakaMetro20", "osakaMetro30000A"), drawn["osakametro:C"])
        for (id in listOf("jrwest:H", "jrwest:HZ", "jrwest:G")) {
            assertEquals(id, listOf("jrWest321", "jrWest207"), drawn[id])
        }
        assertEquals(listOf("hankyu2300", "hankyu1300"), drawn["hankyu:HK"])
        assertEquals(listOf("osakaMetro30000", "kitaOsaka9000"), drawn["osakametro:M"])
        assertEquals(listOf("hanshin1000", "hanshin5700", "hanshin8000"), drawn["hanshin:HS"])
        assertEquals(listOf("hanshin1000", "kintetsu5820", "kintetsu9020"), drawn["hanshin:HSN"])
        assertEquals(listOf("kintetsu5820", "kintetsu9020", "kintetsu8A"), drawn["kintetsu:A"])
        assertEquals(listOf("osakaMetro66", "hankyu1300"), drawn["osakametro:K"])
        assertEquals(listOf("osakaMetro22"), drawn["osakametro:T"])
        assertEquals(listOf("osakaMetro23"), drawn["osakametro:Y"])
        assertEquals(listOf("osakaMetro25"), drawn["osakametro:S"])
        assertEquals(emptyList<String>(), spec.notYetDrawn)
        assertEquals(
            mapOf(
                "osakametro:T" to listOf("大阪地鐵 30000 系"),
                "jrwest:G" to listOf("JR 223 系", "JR 225 系"),
                "kintetsu:A" to listOf("阪神 1000 系"),
            ),
            spec.modelledButNotDrawn,
        )
    }

    @Test
    fun carsMatchWhatTheMapDrawsToday() {
        for (line in spec.lines) {
            assertTrue(line.id, line.cars > 0)
            val drawn = KansaiJapanFormationCatalog.japanFormation(line.system, line.network, line.network)
            if (drawn == null || drawn.key.isEmpty()) continue
            assertEquals(line.id, drawn.cars, line.cars)
            for (key in spec.drawnModelKeys(line)) {
                assertTrue(
                    "${line.id}: $key",
                    line.fleet.any { it.modelKey == key } || line.standInKey == key,
                )
            }
        }
        assertEquals(swiftModelCars("Map3DKitaOsaka9000"), spec.line("kitaosaka:NB")?.cars)
        assertEquals(swiftModelCars("Map3DOsakaMetro400"), spec.line("osakametro:C")?.cars)
        assertEquals(swiftModelCars("Map3DOsakaMetro22"), spec.line("osakametro:T")?.cars)
        assertEquals(swiftModelCars("Map3DOsakaMetro23"), spec.line("osakametro:Y")?.cars)
        assertEquals(swiftModelCars("Map3DOsakaMetro66"), spec.line("osakametro:K")?.cars)
        assertEquals(swiftModelCars("Map3DHankyu1000"), spec.line("hankyu:HKKB")?.cars)
        assertEquals(swiftModelCars("Map3DJRWest321"), spec.line("jrwest:G")?.cars)
        assertEquals(swiftModelCars("Map3DJRWest207"), spec.line("jrwest:G")?.cars)
        assertEquals(swiftModelCars("Map3DKintetsu5820"), spec.line("kintetsu:A")?.cars)
    }

    @Test
    fun additionalValidatorEdgeCases() {
        // Duplicate line, zero cars, empty fleet, GameGaugeDisagrees, UnknownLine in through pair.
        val sample = spec.line("osakametro:T")!!
        val brokenLines = listOf(
            sample,
            sample.copy(cars = 0, fleet = emptyList(), traction = KansaiTraction.CAPE_OVERHEAD),
        )
        val found = KansaiWave3StockValidator.violations(
            lines = brokenLines,
            through = listOf(
                KansaiWave3ThroughPair("missing:A", "osakametro:T", "X", null, null),
                KansaiWave3ThroughPair("osakametro:T", "missing:B", "Y", null, null),
            ),
        )
        assertTrue(KansaiWave3StockViolation.DuplicateLine("osakametro:T") in found)
        assertTrue(KansaiWave3StockViolation.NoCars("osakametro:T") in found)
        assertTrue(KansaiWave3StockViolation.EmptyFleet("osakametro:T") in found)
        assertTrue(KansaiWave3StockViolation.GameGaugeDisagrees("osakametro:T") in found)
        assertTrue(KansaiWave3StockViolation.UnknownLine("missing:A") in found)
        assertTrue(KansaiWave3StockViolation.UnknownLine("missing:B") in found)
    }

    // Cross-platform zero-drift Swift source parity and hash lock checks

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val kansaiSwift = swift("Sources/GamePresentation/KansaiWave3RollingStockSpec.swift")
    private val trackGaugeSwift = swift("Sources/GameCore/Railway/TrackGauge.swift")
    private val realLineDepotSwift = swift("Sources/GamePresentation/RealLineDepot.swift")
    private val japanTrainsSwift = swift("Sources/GamePresentation/Map3DRealTrainsJapan.swift")

    private fun swiftModelKey(typeName: String): String {
        val text = swift("Sources/GamePresentation/$typeName.swift")
        return Regex("""public static let key = "(\w+)"""").find(text)!!.groupValues[1]
    }

    private fun swiftModelCars(typeName: String): Int {
        val text = swift("Sources/GamePresentation/$typeName.swift")
        return Regex("""public static let cars = (\d+)""").find(text)!!.groupValues[1].toInt()
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01b3uL
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift("Tests/GamePresentationStandaloneTests/KansaiWave3RollingStockTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(13, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun everySwiftEnumModelTableDepotAndGaugeMatchesSource() {
        // String-backed enums in KansaiWave3RollingStockSpec.swift.
        val enumMap = mapOf(
            "KansaiPowerSupply" to KansaiPowerSupply.entries.map { it.rawValue },
            "KansaiWave3Scope" to KansaiWave3Scope.entries.map { it.rawValue },
        )
        for ((name, kotlinRaws) in enumMap) {
            val block = Regex("""(?ms)^enum $name: String[^{]*\{(.*?)^}""").find(kansaiSwift)!!.groupValues[1]
            val swiftRaws = Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?""").findAll(block)
                .map { m -> m.groupValues[2].ifEmpty { m.groupValues[1] } }
                .toList()
            assertEquals(name, swiftRaws, kotlinRaws)
        }

        // RailGauge in GameCore TrackGauge.swift.
        val railGaugeBlock = Regex("""(?ms)^public enum RailGauge: Int[^{]*\{(.*?)^}""").find(trackGaugeSwift)!!.groupValues[1]
        val swiftGauges = Regex("""(?m)^ {4}case (\w+) = ([\d_]+)""").findAll(railGaugeBlock)
            .map { it.groupValues[1] to it.groupValues[2].replace("_", "").toInt() }
            .toList()
        assertEquals(
            swiftGauges,
            KansaiRailGauge.entries.map { it.name.lowercase() to it.millimetres },
        )

        // TrackGauge.ofRealLine parity for every system in TrackGauge.swift.
        assertEquals(KansaiTrackGauge.CAPE, KansaiTrackGauge.ofRealLine("kintetsu:F"))
        assertEquals(KansaiTrackGauge.STANDARD, KansaiTrackGauge.ofRealLine("kintetsu:A"))
        assertEquals(KansaiTrackGauge.STANDARD, KansaiTrackGauge.ofRealLine("fksubway:N"))
        assertEquals(KansaiTrackGauge.CAPE, KansaiTrackGauge.ofRealLine("fksubway:K"))
        assertEquals(KansaiTrackGauge.BROAD, KansaiTrackGauge.ofRealLine("vr:MAIN"))
        assertEquals(KansaiTrackGauge.FOREST, KansaiTrackGauge.ofRealLine("afr:MAIN"))
        assertNull(KansaiTrackGauge.ofRealLine("kitaosaka:NB"))
        assertNull(KansaiTrackGauge.ofRealLine(""))

        // Every modelTraction entry resolved directly from the referenced Map3D*.swift files!
        val tableBlock = Regex("""(?ms)static let modelTraction: \[String: KansaiTraction] = \[(.*?)\n {4}]""")
            .find(kansaiSwift)!!.groupValues[1]
        val swiftTraction = Regex("""(Map3D\w+)\.key: \.(\w+),""").findAll(tableBlock).map { m ->
            val key = swiftModelKey(m.groupValues[1])
            val traction = when (m.groupValues[2]) {
                "metroThirdRail" -> KansaiTraction.METRO_THIRD_RAIL
                "standardOverhead" -> KansaiTraction.STANDARD_OVERHEAD
                "capeOverhead" -> KansaiTraction.CAPE_OVERHEAD
                else -> error("Unknown traction ${m.groupValues[2]}")
            }
            key to traction
        }.toList()
        assertEquals(35, swiftTraction.size)
        assertEquals(swiftTraction, spec.modelTraction.entries.map { it.key to it.value })

        // Violation sealed cases match Swift enum cases.
        val violationBlock = Regex("""(?ms)^enum KansaiWave3StockViolation:[^{]*\{(.*?)^}""").find(kansaiSwift)!!.groupValues[1]
        val swiftViolations = Regex("""(?m)^ {4}case (\w+)""").findAll(violationBlock).map { it.groupValues[1] }.toSet()
        val kotlinViolations = KansaiWave3StockViolation::class.java.declaredClasses
            .filter { !it.isSynthetic && KansaiWave3StockViolation::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(12, swiftViolations.size)
        assertEquals(swiftViolations, kotlinViolations)

        // Struct stored fields order matches Swift.
        fun kotlinFields(clazz: Class<*>): List<String> = clazz.declaredFields
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name }

        val structs = listOf(
            KansaiTraction::class.java,
            KansaiWave3Stock::class.java,
            KansaiWave3StockLine::class.java,
            KansaiWave3ThroughPair::class.java,
        )
        for (clazz in structs) {
            val block = Regex("""(?ms)^struct ${clazz.simpleName}:[^{]*\{(.*?)^}""").find(kansaiSwift)!!.groupValues[1]
            val swiftFields = Regex("""(?m)^ {4}let (\w+): [^{\n]+$""").findAll(block).map { it.groupValues[1] }.toList()
            assertEquals(clazz.simpleName, swiftFields, kotlinFields(clazz))
        }

        // Measured Kansai depots in RealLineDepot.swift match KansaiMeasuredDepotSites.
        val depotDefs = Regex("""static let (\w+) = RealLineDepotSite\(\s*line: "([^"]+)", english: "([^"]+)"""")
            .findAll(realLineDepotSwift)
            .associate { it.groupValues[1] to (it.groupValues[2] to it.groupValues[3]) }
        val allBlock = Regex("""(?ms)static let all: \[RealLineDepotSite] = \[(.*?)]""").find(realLineDepotSwift)!!.groupValues[1]
        val allNames = Regex("""\b(\w+)\b""").findAll(allBlock).map { it.groupValues[1] }.toList()
        val kansaiLineIds = spec.lines.map { it.id }.toSet()
        val swiftSitesForSpecLines = LinkedHashMap<String, MutableList<String>>()
        for (name in allNames) {
            val pair = depotDefs[name] ?: continue
            if (pair.first in kansaiLineIds) {
                swiftSitesForSpecLines.getOrPut(pair.first) { ArrayList() }.add(pair.second)
            }
        }
        for (lineId in kansaiLineIds) {
            assertEquals(lineId, swiftSitesForSpecLines[lineId].orEmpty(), KansaiMeasuredDepotSites.sites(lineId))
        }

        // Map3DRealTrainsJapan.swift still contains the exact expected formation lines for Kansai systems.
        for (marker in listOf(
            """case "G", "H", "HZ": return Formation(key: Map3DJRWest321.key, cars: Map3DJRWest321.cars, alternate: Map3DJRWest207.key)""",
            """case "HKKB": return Formation(key: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternate: Map3DHankyu8000.key)""",
            """case "HKTB": return Formation(key: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternate: Map3DHankyu9000.key)""",
            """case "K": return Formation(key: Map3DOsakaMetro66.key, cars: Map3DOsakaMetro66.cars, alternate: Map3DHankyu1300.key)""",
            """case "T": return Formation(key: Map3DOsakaMetro22.key, cars: Map3DOsakaMetro22.cars)""",
            """case "Y": return Formation(key: Map3DOsakaMetro23.key, cars: Map3DOsakaMetro23.cars)""",
            """case "S": return Formation(key: Map3DOsakaMetro25.key, cars: Map3DOsakaMetro25.cars)""",
        )) {
            assertTrue("Missing marker in Map3DRealTrainsJapan.swift: $marker", marker in japanTrainsSwift)
        }
    }

    @Test
    fun theSwiftSourceHashLockMatches() {
        val compact = kansaiSwift.replace(Regex("\\s+"), "")
        assertEquals(
            "KansaiWave3RollingStockSpec.swift changed: port changes to Kotlin first, then update this lock",
            "78fed35131425b23",
            fnv1a64(compact),
        )
    }
}
