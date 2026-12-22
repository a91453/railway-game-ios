package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Decision 1741: the five launch maps of decision 1738 and decision 1672's free first map. */
class MultiRegionNewGameTest {
    /** `NewWorldRegion.listJSON`, as `MultiRegionNewWorld.swift` writes it. */
    private val listJson =
        """{"schema":1,"regions":[""" +
            """{"regionId":"taiwan","anchorLatE7":250414751,"anchorLonE7":1213111694,"widthUnits":4194304,"heightUnits":4194304,"keepLeft":true,"countryCode":"TW","defaultUnlocked":true},""" +
            """{"regionId":"hongKong","anchorLatE7":223543496,"anchorLonE7":1141375000,"widthUnits":4008773,"heightUnits":2909631,"keepLeft":true,"countryCode":"HK","defaultUnlocked":false},""" +
            """{"regionId":"fukuoka","anchorLatE7":328594971,"anchorLonE7":1307950000,"widthUnits":17415075,"heightUnits":26505660,"keepLeft":true,"countryCode":"JP","defaultUnlocked":false},""" +
            """{"regionId":"jp-kansai","anchorLatE7":349791555,"anchorLonE7":1357300000,"widthUnits":8522739,"heightUnits":11755547,"keepLeft":true,"countryCode":"JP","defaultUnlocked":false},""" +
            """{"regionId":"rovaniemi","anchorLatE7":665512574,"anchorLonE7":264000000,"widthUnits":6804050,"heightUnits":3562176,"keepLeft":true,"countryCode":"FI","defaultUnlocked":true}]}"""

    private val paid = listOf("taiwan", "hongKong", "fukuoka", "jp-kansai")

    @Test
    fun gameCoresList_isReadWordForWord_andMatchesTheFallback() {
        val regions = LaunchRegions.parse(listJson.toByteArray())!!
        assertEquals(LaunchRegions.IDS, regions.map { it.regionId })
        assertEquals(LaunchRegions.FALLBACK, regions)
        val rovaniemi = regions.last()
        // Decision 1743: every launch world keeps left, as iOS's `GameWorld.newGame`; VR lines keep right by their own flag.
        assertTrue(rovaniemi.keepLeft)
        assertEquals("FI", rovaniemi.countryCode)
        assertTrue(rovaniemi.isAlwaysFree)
        assertNull(rovaniemi.paidRegion)
        assertEquals(
            listOf(IapRegion.TAIWAN, IapRegion.HONG_KONG, IapRegion.KYUSHU_YAMAGUCHI, IapRegion.KANSAI),
            regions.take(4).map { it.paidRegion },
        )
        for (region in IapRegion.entries) assertEquals(region, LaunchRegions.paidRegionOf(LaunchRegions.regionIdOf(region)))
    }

    @Test
    fun withoutTheLibrary_theFiveMapsStillShow() {
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { throw UnsatisfiedLinkError("no GameCoreC") })
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { null })
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { "{\"schema\":2,\"regions\":[]}".toByteArray() })
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { "{\"schema\":1,\"regions\":[]}".toByteArray() })
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { "not json".toByteArray() })
        assertEquals(LaunchRegions.FALLBACK, LaunchRegions.load { listJson.toByteArray() })
    }

    @Test
    fun onlyTheFiveLaunchMaps_areEverOffered() {
        val extra = listJson.replace(
            "]}",
            """,{"regionId":"jp-other","anchorLatE7":1,"anchorLonE7":1,"widthUnits":1,"heightUnits":1,"keepLeft":true,"countryCode":"JP","defaultUnlocked":true}]}""",
        )
        assertEquals(LaunchRegions.IDS, LaunchRegions.parse(extra)!!.map { it.regionId })
        // The same map twice is offered once.
        val twice = listJson.replace("]}", "," + listJson.substringAfter("[").substringBefore(",{\"regionId\":\"hongKong\"") + "]}")
        assertEquals(LaunchRegions.IDS, LaunchRegions.parse(twice)!!.map { it.regionId })
        assertNull(LaunchRegions.parse(listJson.replace("\"keepLeft\":true,\"countryCode\":\"FI\"", "\"keepLeft\":0,\"countryCode\":\"FI\"")))
        assertEquals(RegionLaunchDecision.Unknown, NewRegionPicker.decide("jp-other", RegionEntitlement()))
        assertEquals(RegionLaunchDecision.Unknown, NewRegionPicker.decide("sandbox", RegionEntitlement()))
        assertEquals(5, LaunchRegions.IDS.size)
    }

    @Test
    fun rovaniemi_isAlwaysOpen() {
        for (entitlement in listOf(
            RegionEntitlement(paywallActive = true),
            RegionEntitlement(chosenFreeMap = IapRegion.KANSAI, paywallActive = true),
            RegionEntitlement(unlockedAll = true, paywallActive = true),
            RegionEntitlement(paywallActive = false),
        )) {
            assertEquals(RegionLaunchDecision.Launch("rovaniemi", null), NewRegionPicker.decide("rovaniemi", entitlement))
            val row = NewRegionPicker.state(LaunchRegions.FALLBACK, entitlement).rows.last()
            assertEquals(RegionPickStatus.ALWAYS_FREE, row.status)
            assertTrue(row.canStart)
        }
    }

    @Test
    fun withNoFreeMapChosen_anyPaidMapBecomesIt() {
        val entitlement = RegionEntitlement(paywallActive = true)
        val state = NewRegionPicker.state(LaunchRegions.FALLBACK, entitlement)
        assertTrue(state.freePickOpen)
        assertEquals(List(4) { RegionPickStatus.FREE_PICK_AVAILABLE } + RegionPickStatus.ALWAYS_FREE, state.rows.map { it.status })
        for (id in paid) {
            val decision = NewRegionPicker.decide(id, entitlement)
            assertEquals(RegionLaunchDecision.Launch(id, LaunchRegions.paidRegionOf(id)), decision)
        }
    }

    @Test
    fun onceChosen_theFreeMapAndRovaniemiOpen_andTheOtherThreeAreLocked() {
        for (chosen in IapRegion.entries) {
            val entitlement = RegionEntitlement(chosenFreeMap = chosen, paywallActive = true)
            val state = NewRegionPicker.state(LaunchRegions.FALLBACK, entitlement)
            assertFalse(state.freePickOpen)
            for (row in state.rows) {
                val expected = when {
                    row.region.isAlwaysFree -> RegionPickStatus.ALWAYS_FREE
                    row.region.paidRegion == chosen -> RegionPickStatus.OWNED
                    else -> RegionPickStatus.LOCKED
                }
                assertEquals("${chosen.rawValue}: ${row.regionId}", expected, row.status)
            }
            assertEquals(3, state.rows.count { !it.canStart })
            val own = LaunchRegions.regionIdOf(chosen)
            // Starting it again spends nothing.
            assertEquals(RegionLaunchDecision.Launch(own, null), NewRegionPicker.decide(own, entitlement))
            for (other in paid - own) assertEquals(RegionLaunchDecision.Locked, NewRegionPicker.decide(other, entitlement))
        }
    }

    @Test
    fun unlockAll_opensEveryMap_withoutSpendingTheFreePick() {
        val entitlement = RegionEntitlement(chosenFreeMap = null, unlockedAll = true, paywallActive = true)
        val state = NewRegionPicker.state(LaunchRegions.FALLBACK, entitlement)
        assertFalse(state.freePickOpen)
        assertTrue(state.rows.all { it.canStart })
        for (id in paid) assertEquals(RegionLaunchDecision.Launch(id, null), NewRegionPicker.decide(id, entitlement))
    }

    @Test
    fun theFreeMapIsKeptByItsWireName() {
        for (region in IapRegion.entries) assertEquals(region, NewRegionPicker.parseFreeMap(region.rawValue))
        assertNull(NewRegionPicker.parseFreeMap(null))
        assertNull(NewRegionPicker.parseFreeMap("rovaniemi"))
        assertNull(NewRegionPicker.parseFreeMap("Taiwan"))
        // The ledger the picker hands decision 1672's engine holds the pick in its first two layers.
        val ledger = RegionEntitlement(chosenFreeMap = IapRegion.HONG_KONG).ledger
        assertEquals(IapRegion.HONG_KONG, ledger.starterFallback.launcherPreferencesFreeMap)
        assertEquals(IapRegion.HONG_KONG, ledger.starterFallback.keychainFreeMap)
        assertTrue(ledger.events.isEmpty())
        assertEquals(
            IapStarterRegionSource.LAUNCHER_PREFERENCES_FREE_MAP,
            IapEntitlementEngine.snapshot(ledger).starterSource,
        )
    }

    // MARK: - Wiring

    private fun source(path: String) = StringsAndWiringTestSources.source(path)

    @Test
    fun theSessionStartsAMapThroughGameCore_andTheScreenAsksTheContractFirst() {
        val session = source("GameSession.kt")
        assertTrue(session.contains("fun startRegionNewGame("))
        assertTrue(session.contains("GameCoreNative.createRegionNewWorld(regionId, managementMode)"))
        assertTrue(session.contains("if (regionId !in LaunchRegions.IDS)"))
        assertTrue(session.contains("catch (_: LinkageError)"))
        // Taiwan's own way in stays for the existing screens.
        assertTrue(session.contains("GameCoreNative.createTaiwanNewWorld(managementMode)"))

        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("LaunchRegions.load { GameCoreNative.supportedRegionsJson() }"))
        assertTrue(screen.contains("paywallActive = storeConfiguration.isPaywallActive,"))
        assertTrue(screen.contains("NewRegionPicker.state(launchRegions, regionEntitlement, availableRegionIds)"))
        assertTrue(screen.contains("val decision = NewRegionPicker.decide(regionId, regionEntitlement, availableRegionIds)"))
        assertTrue(screen.contains("if (decision is RegionLaunchDecision.Launch)"))
        // The free map is recorded only once its world opened.
        assertTrue(screen.contains(") { request.claimedFreeMap?.let(recordFreeMap) }"))
        assertTrue(screen.contains("miniMapPrefs?.saveStarterFreeMap(region)"))
        assertTrue(screen.contains("regionPicker = ops.regionPicker,"))
        assertTrue(screen.contains("onStartRegionNewGame = ops.onStartRegionNewGame,"))

        val prefs = source("AppPreferences.kt")
        assertTrue(prefs.contains("fun loadStarterFreeMap(): IapRegion?"))
        assertTrue(prefs.contains("fun saveStarterFreeMap(region: IapRegion)"))

        val panel = source("ui/panels/InteractivePanels.kt")
        assertTrue(panel.contains("regionPicker: RegionPickerState? = null,"))
        assertTrue(panel.contains("RegionPickerSection("))
        assertTrue(panel.contains("enabled = row.canStart,"))
        for (name in listOf(
            "region_pick_heading", "region_pick_always_free", "region_pick_owned", "region_pick_free_first",
            "region_pick_locked", "region_pick_unlock_note_fmt", "region_pick_start_free", "region_pick_confirm_free",
            "region_pick_locked_action", "region_pick_name_taiwan", "region_pick_name_hongkong",
            "region_pick_name_fukuoka", "region_pick_name_kansai", "region_pick_name_rovaniemi",
        )) {
            assertTrue("$name is not shown", panel.contains("R.string.$name"))
        }
        // The picker and the contract are pure Kotlin, with no store library.
        for (file in listOf("NewRegionPicker.kt", "AdvisorTelemetryBridge.kt")) {
            val text = source(file)
            assertFalse(file, text.contains("import android"))
            assertFalse(file, text.contains("import androidx"))
            assertFalse(file, text.contains("billingclient"))
            assertFalse(file, text.contains("import org.json"))
        }
    }

    @Test
    fun theNewStrings_areSaidInEveryLanguage_andNameOnlyTheFiveMaps() {
        val main = StringsAndWiringTestSources.mainDir()
        val tables = listOf("values", "values-zh-rTW", "values-ja").associateWith { folder ->
            val text = File(main, "res/$folder/strings.xml").readText()
            Regex("""<string name="([a-z0-9_]+)">(.*?)</string>""").findAll(text).associate { it.groupValues[1] to it.groupValues[2] }
        }
        val english = tables.getValue("values")
        val added = english.keys.filter { it.startsWith("region_pick_") || it.startsWith("live_") }
        assertEquals(17, added.size)
        for (name in added) {
            for ((folder, table) in tables) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                for (word in listOf("gamecore", "jni", "kotlin", "json", "iap", "sharedpreferences")) {
                    assertFalse("$folder/$name says $word", text!!.lowercase().contains(word))
                }
            }
        }
        for ((_, table) in tables) assertTrue(table.getValue("region_pick_unlock_note_fmt").contains("%1\$s"))
        // The picker names exactly the five launch maps, one string each.
        assertEquals(
            listOf("fukuoka", "hongkong", "kansai", "rovaniemi", "taiwan"),
            english.keys.filter { it.startsWith("region_pick_name_") }.map { it.removePrefix("region_pick_name_") }.sorted(),
        )
    }
}
