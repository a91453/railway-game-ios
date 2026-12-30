package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.WornTrainModels.Car.CAB
import io.github.a91453.railwaygame.WornTrainModels.Car.MIDDLE
import io.github.a91453.railwaygame.WornTrainModels.Car.TAIL
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import io.github.a91453.railwaygame.RegionalM3daRuntimeResolver as Resolver

/** Decision 2464: the 3D map draws a line's trains as the appearance chosen for it. */
class WornTrainModelsTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val taipei = WorldRegionInfo("taiwan", false, true, 0, 0, 250_470_000, 1_215_170_000, 0, 0)

    private fun meshes(vararg names: String) = M3daTestPacks.encode(names.map { M3daTestPacks.Mesh(it, 3, 3) })

    /** A phone with [packs] downloaded. */
    private fun sources(vararg packs: Pair<RegionalM3daPack, ByteArray>): List<RegionalPackSource?> {
        val root = RegionalM3daPackLocator.packRoot(tempDir.newFolder()).apply { mkdirs() }
        for ((pack, bytes) in packs) File(root, pack.fileName).writeBytes(bytes)
        return Resolver.wornTrainSources(taipei, root)
    }

    @Test
    fun everyAppearanceIsAKindOfItsOwn_afterTheOrdinaryOnes() {
        assertEquals(TrainAppearanceOverrideRegistry.CATALOG.map { it.trainSetKey }.toSet(), WornTrainModels.SET_KEYS.toSet())
        val kinds = WornTrainModels.SET_KEYS.map { requireNotNull(WornTrainModels.kindOf(it)) }
        assertEquals((TrainModelVariant.entries.size until WornTrainModels.KINDS).toList(), kinds)
        assertEquals(WornTrainModels.SET_KEYS, kinds.map(WornTrainModels::setKeyOf))
        assertNull(WornTrainModels.setKeyOf(0))
        assertNull(WornTrainModels.setKeyOf(WornTrainModels.KINDS))
        assertNull(WornTrainModels.kindOf(""))
        assertTrue(WornTrainModels.SET_KEYS.containsAll(WornTrainModels.BUNDLED.keys))
        assertEquals(
            mapOf(2 to WornTrainModels.kindOf("alishanEvi")),
            WornTrainModels.kindsByLine(mapOf(2 to "alishanEvi", 3 to "no such set")),
        )
        assertTrue(WornTrainModels.kindsByLine(emptyMap()).isEmpty())
    }

    @Test
    fun theTrainsOfALine_wearItsKind_andOthersDoNot() {
        val evi = requireNotNull(WornTrainModels.kindOf("alishanEvi"))
        val table = TrainVariantTable()
        table.setTrainLines(mapOf(11L to 2, 12L to 0))
        assertEquals(-1, table.wornKindOf(11, null))
        table.setWornKinds(mapOf(2 to evi))
        assertEquals(evi, table.wornKindOf(11, null))
        assertEquals(-1, table.wornKindOf(12, null))
        assertEquals("on no line", -1, table.wornKindOf(13, null))
        table.setWornKinds(emptyMap())
        assertEquals(-1, table.wornKindOf(11, null))
    }

    @Test
    fun aTrainIsMadeUpOfTheCarsItsSetHas() {
        fun train(cars: Int, middle: Boolean, tail: Boolean) = List(cars) { WornTrainModels.carAt(it, cars, middle, tail) }
        assertEquals(listOf(CAB, MIDDLE, MIDDLE, TAIL), train(4, middle = true, tail = true))
        assertEquals(listOf(CAB, MIDDLE, MIDDLE, CAB), train(4, middle = true, tail = false))
        assertEquals("two two-car sets", listOf(CAB, TAIL, CAB, TAIL), train(4, middle = false, tail = true))
        assertEquals(listOf(CAB, CAB, CAB), train(3, middle = false, tail = false))
        assertEquals(listOf(CAB), train(1, middle = true, tail = true))
        assertEquals(listOf(CAB, TAIL), train(2, middle = true, tail = true))
    }

    @Test
    fun aSetsMeshes_areItsFarOnesWhereThereAreAny() {
        val near = listOf("set-ALISHAN-head", "set-ALISHAN-mid", "set-ALISHAN-tail")
        assertEquals(WornTrainModels.Names(near[0], near[1], near[2]), Resolver.wornTrainMeshes("ALISHAN", near))
        val far = near.map { it.replace("ALISHAN", "ALISHANFar") }
        assertEquals(WornTrainModels.Names(far[0], far[1], far[2]), Resolver.wornTrainMeshes("ALISHAN", near + far))
        assertNull(Resolver.wornTrainMeshes("alishanEvi", near))
        assertNull(Resolver.wornTrainMeshes("", near))
        assertNull(Resolver.wornTrainMeshes("ALISHAN", emptyList()))
    }

    @Test
    fun aTrainIsFoundInAnyDownloadedPack_theWorldsOwnFirst() {
        val south = RegionalM3daPack.TAIWAN_SOUTH to meshes("set-ALISHAN-head", "set-ALISHAN-mid", "set-alishanEvi-head", "landmark-a")
        val order = sources(south).map { it?.pack }
        assertEquals(listOf(RegionalM3daPack.TAIPEI, RegionalM3daPack.TAIPEI_NORTH), order.take(2))
        assertEquals("each once", RegionalM3daPack.entries.toSet(), order.toSet())
        assertEquals(order.size, order.distinct().size)

        val here = sources(south)
        assertEquals(WornTrainModels.BUNDLED.keys + setOf("ALISHAN", "alishanEvi"), WornTrainModels.drawable(here))
        val loaded = WornTrainModels.load(setOf("ALISHAN", "alishanEvi", "emu800", "no such set"), here)
        assertEquals("what none has is left out", setOf("ALISHAN", "alishanEvi"), loaded.keys)
        assertNotNull(loaded.getValue("ALISHAN").middle)
        assertNull(loaded.getValue("alishanEvi").middle)
        assertNull(loaded.getValue("alishanEvi").tail)
    }

    @Test
    fun nothingDownloaded_orADamagedPack_leavesTheOrdinaryTrains() {
        for (none in listOf(sources(), sources(RegionalM3daPack.TAIWAN_SOUTH to ByteArray(9)), Resolver.wornTrainSources(null, null), emptyList())) {
            assertTrue(WornTrainModels.load(setOf("ALISHAN"), none).isEmpty())
            assertEquals(WornTrainModels.BUNDLED.keys, WornTrainModels.drawable(none))
        }
        assertTrue(WornTrainModels.load(emptySet(), sources()).isEmpty())
    }
}
