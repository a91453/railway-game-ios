package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Decision 1744: the bundled 2D style pointed at a launch map's own tiles. */
class TrainMapStyleRewriterTest {
    private val styles = listOf("light", "dark").associateWith { name ->
        File(StringsAndWiringTestSources.mainDir(), "assets/basemap/style-$name.json").readText()
    }

    private val hk = ResolvedBasemapSources(
        regionId = "hongKong",
        basemapUrl = "pmtiles://file:///data/files/assetpacks/mappacks/hongkong/basemap.pmtiles",
        terrainUrl = "pmtiles://file:///data/files/assetpacks/mappacks/hongkong/terrain.pmtiles",
    )

    @Suppress("UNCHECKED_CAST")
    private fun parse(json: String) = StyleJson.parse(json) as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun sources(style: Map<String, Any?>) = style["sources"] as Map<String, Map<String, Any?>>

    @Suppress("UNCHECKED_CAST")
    private fun layers(style: Map<String, Any?>) = style["layers"] as List<Map<String, Any?>>

    @Test
    fun theBundledStyles_areTaiwans() {
        for ((name, json) in styles) {
            val s = sources(parse(json))
            assertEquals(name, RegionalBasemapPackLocator.BUNDLED_BASEMAP_URL, s["openmaptiles"]!!["url"])
            assertEquals(name, RegionalBasemapPackLocator.BUNDLED_TERRAIN_URL, s["terrain"]!!["url"])
            // What the reader reads, the writer writes back to the same value.
            assertEquals(parse(json), parse(StyleJson.write(parse(json))))
        }
    }

    @Test
    fun taiwan_comesBackUnchanged() {
        for (json in styles.values) {
            assertSame(json, TrainMapStyleRewriter.rewrite(json, ResolvedBasemapSources("taiwan")))
            assertSame(json, TrainMapStyleRewriter.rewrite(json, ResolvedBasemapSources(null)))
        }
    }

    @Test
    fun aPack_pointsBothSourcesAtIt_andKeepsEveryLayer() {
        for ((name, json) in styles) {
            val before = parse(json)
            val after = parse(TrainMapStyleRewriter.rewrite(json, hk))
            assertEquals(name, hk.basemapUrl, sources(after)["openmaptiles"]!!["url"])
            assertEquals(name, hk.terrainUrl, sources(after)["terrain"]!!["url"])
            assertEquals(setOf("openmaptiles", "terrain"), sources(after).keys)
            assertEquals(layers(before), layers(after))
            assertEquals(before["glyphs"], after["glyphs"])
            assertEquals(before["name"], after["name"])
            // Only the two addresses differ.
            val attribution = sources(before)["openmaptiles"]!!["attribution"]
            assertEquals(attribution, sources(after)["openmaptiles"]!!["attribution"])
            assertEquals(sources(before)["terrain"]!!["encoding"], sources(after)["terrain"]!!["encoding"])
        }
    }

    @Test
    fun noTerrain_dropsTheShadingAndItsSource_leavingNoDanglingId() {
        for (json in styles.values) {
            val before = parse(json)
            val after = parse(TrainMapStyleRewriter.rewrite(json, hk.copy(terrainUrl = null)))
            assertNull(sources(after)["terrain"])
            val kept = layers(before).filter { it["source"] != "terrain" }
            assertTrue(layers(before).size > kept.size)
            assertEquals(kept, layers(after))
            for (layer in layers(after)) {
                val source = layer["source"] ?: continue
                assertTrue("${layer["id"]}", source in sources(after).keys)
            }
        }
    }

    @Test
    fun prefectureParts_eachASource_drawnRightAfterEveryVectorLayer() {
        val parts = listOf(
            "pmtiles://file:///p/kansai-hyogo/basemap.pmtiles",
            "pmtiles://file:///p/kansai-kyoto/basemap.pmtiles",
        )
        for (json in styles.values) {
            val before = parse(json)
            val after = parse(TrainMapStyleRewriter.rewrite(json, hk.copy(regionId = "jp-kansai", partUrls = parts)))
            val s = sources(after)
            assertEquals(parts[0], s["openmaptiles-1"]!!["url"])
            assertEquals(parts[1], s["openmaptiles-2"]!!["url"])
            assertEquals("vector", s["openmaptiles-2"]!!["type"])
            assertEquals(s["openmaptiles"]!!["attribution"], s["openmaptiles-1"]!!["attribution"])

            val vectorLayers = layers(before).count { it["source"] == "openmaptiles" }
            assertEquals(layers(before).size + 2 * vectorLayers, layers(after).size)
            val ids = layers(after).map { it["id"] as String }
            assertEquals(ids.size, ids.toSet().size)
            for ((index, layer) in layers(after).withIndex()) {
                if (layer["source"] != "openmaptiles") continue
                val id = layer["id"] as String
                for (n in 1..2) {
                    val copy = layers(after)[index + n]
                    assertEquals("$id-$n", copy["id"])
                    assertEquals("openmaptiles-$n", copy["source"])
                    assertEquals(layer["source-layer"], copy["source-layer"])
                    assertEquals(layer["paint"], copy["paint"])
                }
            }
            for (layer in layers(after)) {
                val source = layer["source"] ?: continue
                assertTrue("${layer["id"]}", source in s.keys)
            }
        }
    }

    @Test
    fun pathsWithSpecialCharacters_stayValidJson() {
        val odd = "pmtiles://file:///data/a \"quoted\" \\ back/香港/\n\tbasemap.pmtiles"
        val json = styles.getValue("light")
        val out = TrainMapStyleRewriter.rewrite(json, hk.copy(basemapUrl = odd, terrainUrl = odd + "\u0001"))
        assertFalse(out.contains('\n'))
        val after = parse(out)
        assertEquals(odd, sources(after)["openmaptiles"]!!["url"])
        assertEquals(odd + "\u0001", sources(after)["terrain"]!!["url"])
    }

    @Test
    fun anUnreadableStyle_comesBackAsItWas() {
        for (bad in listOf("", "{", "not json", "{\"sources\":{}}", "{\"version\":8}", "[1,2]", "{\"a\":1} x")) {
            assertSame(bad, TrainMapStyleRewriter.rewrite(bad, hk))
        }
    }

    @Test
    fun styleJson_keepsNumbersAndOrder_andRejectsBrokenText() {
        val text = """{"b":1.50,"a":[-2e-3,0,true,false,null,"\u00e9\/"],"c":{}}"""
        assertEquals("""{"b":1.50,"a":[-2e-3,0,true,false,null,"é/"],"c":{}}""", StyleJson.write(StyleJson.parse(text)))
        for (bad in listOf("{\"a\":}", "[1,]", "\"open", "01x", "{\"a\" 1}", "tru")) {
            val failed = runCatching { StyleJson.parse(bad) }.isFailure
            assertTrue(bad, failed)
        }
    }
}
