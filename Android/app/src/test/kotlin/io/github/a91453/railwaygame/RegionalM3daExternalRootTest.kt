package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/**
 * Decision 1737: a regional pack read in place under an external root (where
 * Play Asset Delivery unpacks it), tried before `filesDir/assetpacks/scene3d/`,
 * and never touched by the storage cleanup.
 */
class RegionalM3daExternalRootTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private fun packRoot(): File = RegionalM3daPackLocator.packRoot(File(tempDir.root, "files")).apply { mkdirs() }

    private fun externalRoot(name: String = "pad-kansai"): File = File(tempDir.root, name).apply { mkdirs() }

    private fun mesh(name: String, vertices: Int = 3, indices: Int = 3) = M3daTestPacks.Mesh(name, vertices, indices)

    private val kansaiTrains = M3daTestPacks.encode(
        listOf(mesh("osaka-castle", 4, 6), mesh("set-n700s-head", 5, 6), mesh("set-n700s-car", 4, 9)),
    )

    private fun put(dir: File, pack: RegionalM3daPack, bytes: ByteArray): File =
        File(dir, pack.fileName).apply { parentFile?.mkdirs(); writeBytes(bytes) }

    @Test
    fun externalCandidates_areTheThreeLayouts_inOrder() {
        val root = externalRoot()
        val pack = RegionalM3daPack.KANSAI
        assertEquals(
            listOf(
                File(root, "kansai_pack.m3da"),
                File(root, "scene3d/kansai_pack.m3da"),
                File(root, "assets/scene3d/kansai_pack.m3da"),
            ),
            RegionalM3daPackLocator.externalCandidates(pack, root),
        )
    }

    @Test
    fun eachOfTheThreeLayouts_resolves() {
        val pack = RegionalM3daPack.KANSAI
        for (sub in listOf("", "scene3d", "assets/scene3d")) {
            val root = externalRoot("pad-$sub".replace('/', '-'))
            val file = put(if (sub.isEmpty()) root else File(root, sub), pack, M3daTestPacks.valid())
            assertEquals(sub, file, RegionalM3daPackLocator.resolveExternalPackFile(pack, root))
            assertEquals(sub, file, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot(), mapOf(pack to root)))
            assertEquals(
                sub,
                RegionalPackSource.OnDisk(pack, file),
                RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { if (it == pack) root else null },
            )
        }
        // The first whole one wins; a damaged one earlier in the order is passed over.
        val root = externalRoot("pad-mixed")
        put(root, pack, M3daTestPacks.valid().copyOf(10))
        val nested = put(File(root, "scene3d"), pack, M3daTestPacks.valid())
        put(File(root, "assets/scene3d"), pack, M3daTestPacks.valid())
        assertEquals(nested, RegionalM3daPackLocator.resolveExternalPackFile(pack, root))
    }

    @Test
    fun externalRoot_isPreferred_overTheLocalPack() {
        val pack = RegionalM3daPack.KYUSHU
        val local = put(packRoot(), pack, M3daTestPacks.valid())
        val root = externalRoot()
        val external = put(File(root, "assets/scene3d"), pack, M3daTestPacks.valid())
        assertEquals(external, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot(), mapOf(pack to root)))
        assertEquals(RegionalPackSource.OnDisk(pack, external), RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { root })
        // With no external root, the local pack as before.
        assertEquals(local, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot()))
        assertEquals(RegionalPackSource.OnDisk(pack, local), RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()))
        // Another pack's external root is not this pack's.
        assertEquals(local, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot(), mapOf(RegionalM3daPack.KANSAI to root)))
        // An external pack with no local pack root at all.
        assertEquals(RegionalPackSource.OnDisk(pack, external), RegionalM3daRuntimeResolver.sourceFor(pack, null) { root })
        // Taipei stays the APK's.
        assertEquals(
            RegionalPackSource.Bundled(RegionalM3daPack.TAIPEI, Scene3DAsset.TAIPEI_PACK_PATH),
            RegionalM3daRuntimeResolver.sourceFor(RegionalM3daPack.TAIPEI, packRoot()) { root },
        )
    }

    @Test
    fun aDamagedOrMissingExternalPack_fallsBackToTheLocalOne() {
        val pack = RegionalM3daPack.HONG_KONG
        val root = externalRoot()
        val whole = M3daTestPacks.valid()
        put(root, pack, whole.copyOf(whole.size - 3))
        put(File(root, "scene3d"), pack, M3daTestPacks.encode(listOf(mesh("x")), magic = "M3DB"))
        File(root, "assets/scene3d/${pack.fileName}").mkdirs() // a folder of the pack's name
        assertNull(RegionalM3daPackLocator.resolveExternalPackFile(pack, root))
        assertEquals(RegionalPackSource.Unavailable(pack), RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { root })

        val local = put(packRoot(), pack, whole)
        assertEquals(local, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot(), mapOf(pack to root)))
        assertEquals(RegionalPackSource.OnDisk(pack, local), RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { root })
        // A root that is not there, and a lookup that throws.
        val missing = File(tempDir.root, "nowhere")
        assertEquals(local, RegionalM3daPackLocator.resolveReadablePackFile(pack, packRoot(), mapOf(pack to missing)))
        assertEquals(RegionalPackSource.OnDisk(pack, local), RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { error("no PAD") })
    }

    @Test
    fun inspect_countsAWholeExternalPackAsInstalled_andItsRemnantsNever() {
        val pack = RegionalM3daPack.ROVANIEMI
        val root = externalRoot()
        val external = put(File(root, "scene3d"), pack, M3daTestPacks.valid())
        val inspection = RegionalM3daPackLocator.inspect(pack, packRoot(), externalRoots = mapOf(pack to root))
        assertEquals(RegionalPackStatus.INSTALLED, inspection.status)
        assertEquals(external.length(), inspection.bytes)
        assertEquals(0L, inspection.remnantBytes)
        // A damaged external pack is not a remnant this app may clear.
        put(File(root, "scene3d"), pack, M3daTestPacks.valid().copyOf(9))
        val damaged = RegionalM3daPackLocator.inspect(pack, packRoot(), externalRoots = mapOf(pack to root))
        assertEquals(RegionalPackStatus.NOT_INSTALLED, damaged.status)
        assertEquals(0L, damaged.remnantBytes)
        // Default arguments: as before.
        assertEquals(RegionalPackStatus.NOT_INSTALLED, RegionalM3daPackLocator.inspect(pack, packRoot()).status)
    }

    @Test
    fun cleanup_neverTouchesTheExternalRoot() {
        val root = externalRoot()
        val externalDamaged = put(root, RegionalM3daPack.KANSAI, M3daTestPacks.valid().copyOf(7))
        val externalPart = File(root, RegionalM3daPack.KANSAI.partFileName).apply { writeBytes(ByteArray(11)) }
        val externalNested = put(File(root, "assets/scene3d"), RegionalM3daPack.KYUSHU, M3daTestPacks.valid().copyOf(5))
        val externalWhole = put(File(root, "scene3d"), RegionalM3daPack.KANSAI, M3daTestPacks.valid())
        val localDamaged = put(packRoot(), RegionalM3daPack.KANSAI, M3daTestPacks.valid().copyOf(7))
        val localPart = File(packRoot(), RegionalM3daPack.KYUSHU.partFileName).apply { writeBytes(ByteArray(13)) }

        val externals = RegionalM3daPack.entries.associateWith { root }
        val snapshot = MapPackStorageAdvisor.inspect(
            packRoot(),
            bundledEstimateBytes = 1L,
            probe = object : StorageSpaceProbe {
                override fun availableBytes(): Long = 10L * 1024 * 1024 * 1024
                override fun totalBytes(): Long = 64L * 1024 * 1024 * 1024
            },
            externalRoots = externals,
        )
        assertEquals(2, snapshot.remnantFileCount)
        assertEquals(localDamaged.length() + localPart.length(), snapshot.reclaimableBytes)

        val result = MapPackStorageAdvisor.cleanupRemnants(packRoot())
        assertEquals(2, result.deletedCount)
        for (file in listOf(externalDamaged, externalPart, externalNested, externalWhole)) {
            assertTrue("${file.path} was removed", file.isFile)
        }
        assertTrue(!localDamaged.exists() && !localPart.exists())
        // The external whole pack is still what the map reads.
        assertEquals(externalWhole, RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.KANSAI, packRoot(), externals))
    }

    @Test
    fun theResolver_loadsTrainsFromTheExternalPack() {
        val pack = RegionalM3daPack.KANSAI
        val root = externalRoot()
        put(File(root, "assets/scene3d"), pack, kansaiTrains)
        val source = RegionalM3daRuntimeResolver.sourceFor(pack, packRoot()) { root }
        assertTrue(source is RegionalPackSource.OnDisk)
        val loaded = RegionalM3daRuntimeResolver.loadTrainMeshes(source)
        assertNotNull(loaded)
        val intercity = loaded!!.byVariant.getValue(TrainModelVariant.INTERCITY)
        assertEquals("set-n700s-head" to "set-n700s-car", intercity.first.name to intercity.second.name)
        assertEquals(5 * 36, intercity.first.vertices.remaining())
        assertEquals(9 * 4, intercity.second.indices.remaining())
    }
}
