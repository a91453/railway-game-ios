package io.github.a91453.railwaygame

import java.io.File
import java.nio.ByteBuffer

/** Decision 1721: where the 3D map reads the live world's regional pack from. */
internal sealed interface RegionalPackSource {
    val pack: RegionalM3daPack

    /** In the APK (Taipei's): its trains and landmarks are the map's bundled ones. */
    data class Bundled(override val pack: RegionalM3daPack, val assetPath: String) : RegionalPackSource

    /** Decision 2287: a whole pack that is not Taipei's, wherever it lies. What cannot be read throws. */
    sealed interface Whole : RegionalPackSource {
        fun meshTriangles(): Map<String, Int>

        fun loadMeshes(include: (name: String) -> Boolean): Map<String, PackedMesh3D>

        /** The text of the anchors file beside it, `null` for none or one too long to be one. */
        fun anchorsText(): String?
    }

    /** A whole pack downloaded into `filesDir/assetpacks/scene3d/`, or (decision 1737) read in place under its external root. */
    data class OnDisk(override val pack: RegionalM3daPack, val file: File) : Whole {
        override fun meshTriangles(): Map<String, Int> = Scene3DAsset.meshTriangles(file)

        override fun loadMeshes(include: (name: String) -> Boolean): Map<String, PackedMesh3D> = Scene3DAsset.loadPack(file, include)

        override fun anchorsText(): String? =
            anchorsFileBeside(file)?.takeIf { it.isFile && it.length() <= MAX_ANCHORS_FILE_BYTES }?.readText()
    }

    /** Decision 2287: a whole pack of an install-time asset pack ([PlayInstallTimeAssetPack]), read among the game's own assets. */
    data class InstalledWithGame(
        override val pack: RegionalM3daPack,
        val assetPath: String,
        private val assets: InstalledSceneAssets,
    ) : Whole {
        private fun open(path: String): ByteBuffer = requireNotNull(assets.open(path)) { "No asset $path" }

        override fun meshTriangles(): Map<String, Int> = Scene3DAsset.meshTriangles(open(assetPath))

        override fun loadMeshes(include: (name: String) -> Boolean): Map<String, PackedMesh3D> =
            Scene3DAsset.loadPack(open(assetPath), include)

        override fun anchorsText(): String? {
            val path = assetPath.substringBeforeLast('/') + "/" + anchorsFileName(pack.regionKey)
            return assets.open(path)?.takeIf { it.remaining() <= MAX_ANCHORS_FILE_BYTES }?.let { Charsets.UTF_8.decode(it).toString() }
        }
    }

    /** Not downloaded, damaged or unfinished: the bundled trains, and no landmarks. */
    data class Unavailable(override val pack: RegionalM3daPack) : RegionalPackSource
}

/** The cab and middle car mesh names of one train model in a regional pack. */
internal data class RegionalTrainMeshPair(val cab: String, val mid: String)

/**
 * Decision 1721: joins the live world ([WorldRegionInfo]) to decision 1717's
 * packs ([RegionalM3daPack], [RegionalM3daPackLocator]) for the 3D map. Plain
 * Kotlin, tested without a device; nothing here throws or writes a file.
 *
 * - [packFor]: the live regions only, Taiwan split at 24.5° N as decision
 *   1716 splits its landmarks; every other region (Tokyo, Nagoya, Hokuriku,
 *   Sanyō, a blank map, a sandbox) has no pack.
 * - [supplementaryPackFor] (decision 1983): the download that adds northern
 *   Taiwan's other landmarks to Taipei's bundled pack, never in its place.
 * - [sourceFor]: Taipei's pack is in the APK, and Taiwan's other two are
 *   installed with it (decision 2287); the others are read from the
 *   disk only when [RegionalM3daPackLocator.resolveReadablePackFile] finds
 *   them whole, an external (Play Asset Delivery) root first (decision 1737).
 * - [trainMeshes]: which of a regional pack's train sets stands in for each
 *   [TrainModelVariant]; a variant with none keeps the bundled model.
 */
internal object RegionalM3daRuntimeResolver {
    /** Decision 1716's `taiwanSouthNorthEdge` (24.5° N, Hsinchu's south edge), in 1e-7 degrees. */
    const val TAIWAN_SOUTH_NORTH_EDGE_E7 = 245_000_000L

    /**
     * GameCore's region ids (`MultiRegionContracts.swift`) and decision 1716's
     * pack keys of the live regions other than Taiwan.
     */
    private val REGION_PACKS: Map<String, RegionalM3daPack> = mapOf(
        "taipei" to RegionalM3daPack.TAIPEI,
        "taipeiNorth" to RegionalM3daPack.TAIPEI_NORTH,
        "taiwanSouth" to RegionalM3daPack.TAIWAN_SOUTH,
        "kansai" to RegionalM3daPack.KANSAI,
        "jp-kansai" to RegionalM3daPack.KANSAI,
        "kyushu" to RegionalM3daPack.KYUSHU,
        "fukuoka" to RegionalM3daPack.KYUSHU,
        "hongKong" to RegionalM3daPack.HONG_KONG,
        "rovaniemi" to RegionalM3daPack.ROVANIEMI,
    )

    /** The pack of the live world, `null` for no world, an unknown or an unreleased region. */
    fun packFor(region: WorldRegionInfo?): RegionalM3daPack? =
        region?.let { packFor(it.regionId, it.anchorLatitudeE7, it.anchorLongitudeE7) }

    fun packFor(regionId: String?, anchorLatitudeE7: Long, anchorLongitudeE7: Long): RegionalM3daPack? {
        if (regionId.isNullOrEmpty()) return null
        if (regionId == "taiwan") {
            // A blank map's anchor is 0, 0: no place to tell north from south.
            if (anchorLatitudeE7 == 0L && anchorLongitudeE7 == 0L) return null
            return if (anchorLatitudeE7 >= TAIWAN_SOUTH_NORTH_EDGE_E7) RegionalM3daPack.TAIPEI else RegionalM3daPack.TAIWAN_SOUTH
        }
        return REGION_PACKS[regionId]
    }

    /**
     * Decision 1983: the pack to draw as well as [packFor]'s: [RegionalM3daPack.TAIPEI_NORTH]
     * in a Taiwan world from 24.5° N, whose own pack is Taipei's bundled one;
     * `null` everywhere else.
     */
    fun supplementaryPackFor(region: WorldRegionInfo?): RegionalM3daPack? =
        RegionalM3daPack.TAIPEI_NORTH.takeIf {
            region != null && region.regionId == "taiwan" && region.anchorLatitudeE7 >= TAIWAN_SOUTH_NORTH_EDGE_E7
        }

    /**
     * Where [pack] is read from: Taipei's in the APK ([Scene3DAsset.TAIPEI_PACK_PATH]),
     * one that came with the game (decision 2287) among [installed]'s assets when it
     * is whole there, another one in [packRoot] when it is whole there; [RegionalPackSource.Unavailable]
     * when it is not (or there is no [packRoot]). `null` for no pack.
     */
    fun sourceFor(
        pack: RegionalM3daPack?,
        packRoot: File?,
        installed: InstalledSceneAssets? = null,
        externalRootFor: (RegionalM3daPack) -> File? = { null },
    ): RegionalPackSource? {
        pack ?: return null
        if (pack.isBundledInApk) return RegionalPackSource.Bundled(pack, pack.bundledAssetPath ?: Scene3DAsset.TAIPEI_PACK_PATH)
        // Decision 2287: the one of this very version of the game, before any file left from another.
        val assetPath = pack.installTimeAssetPath
        if (installed != null && assetPath != null) {
            val source = RegionalPackSource.InstalledWithGame(pack, assetPath, installed)
            if (runCatching { source.meshTriangles().isNotEmpty() }.getOrDefault(false)) return source
        }
        // Decision 1737: a whole pack under its external (Play Asset Delivery) root first, read in place.
        val external = runCatching { externalRootFor(pack) }.getOrNull()
            ?.let { RegionalM3daPackLocator.resolveExternalPackFile(pack, it) }
        val file = external
            ?: packRoot?.let { RegionalM3daPackLocator.resolveReadablePackFile(pack, it) }
            ?: return RegionalPackSource.Unavailable(pack)
        return RegionalPackSource.OnDisk(pack, file)
    }

    fun sourceFor(
        region: WorldRegionInfo?,
        packRoot: File?,
        installed: InstalledSceneAssets? = null,
        externalRootFor: (RegionalM3daPack) -> File? = { null },
    ): RegionalPackSource? = sourceFor(packFor(region), packRoot, installed, externalRootFor)

    /** Decision 1983: where [supplementaryPackFor]'s pack is read from, `null` where there is none. */
    fun supplementarySourceFor(
        region: WorldRegionInfo?,
        packRoot: File?,
        installed: InstalledSceneAssets? = null,
        externalRootFor: (RegionalM3daPack) -> File? = { null },
    ): RegionalPackSource? = sourceFor(supplementaryPackFor(region), packRoot, installed, externalRootFor)

    /**
     * Whether Taipei's bundled landmarks stand in [region]'s world: Taipei's
     * pack and the Taipei basin ([isTaipeiBasinRegion]); never in another
     * region's, whether or not its own pack is on the disk.
     */
    fun showsTaipeiLandmarks(region: WorldRegionInfo?): Boolean =
        packFor(region) == RegionalM3daPack.TAIPEI && isTaipeiBasinRegion(region)

    /**
     * Each region's trains (decisions 1716, 1983 and 2227's auto-derived
     * `trainKeys`, `Map3DTrainSet` keys) for each [TrainModelVariant], the
     * likeliest first: intercity is the high-speed or limited-express train,
     * express the airport, rapid or express one, commuter the metro or
     * stopping one.
     */
    private val TRAIN_SETS: Map<RegionalM3daPack, Map<TrainModelVariant, List<String>>> = mapOf(
        RegionalM3daPack.TAIPEI_NORTH to mapOf(
            TrainModelVariant.INTERCITY to listOf(
                "emu3000", "puyuma", "highSpeed", "taroko", "pushPull", "pushPullE1000", "dieselExpress", "E200CK",
            ),
            TrainModelVariant.EXPRESS to listOf("puyuma", "emu3000", "taoyuanAirport2000", "taroko", "dieselExpress"),
            TrainModelVariant.COMMUTER to listOf(
                "emu900", "emu800", "emu700", "emu500", "taoyuanAirport1000", "metroC341", "metroC381", "metroC371",
                "circular610", "wenhu370", "wenhuVAL256", "sanying", "danhaiLRT", "ankengLRT", "dieselRailcar",
            ),
        ),
        RegionalM3daPack.TAIWAN_SOUTH to mapOf(
            TrainModelVariant.INTERCITY to listOf(
                "puyuma", "highSpeed", "emu3000", "taroko", "pushPull", "pushPullE1000", "dieselExpress", "E200CK", "BLUE",
            ),
            TrainModelVariant.EXPRESS to listOf("emu900", "puyuma", "emu3000", "taroko", "dieselExpress"),
            TrainModelVariant.COMMUTER to listOf(
                "kaohsiung", "taichungGreen", "klrtCAF", "klrtCitadis", "emu900", "emu800", "emu700", "emu500",
                "dieselRailcar", "ALISHAN", "alishanEvi",
            ),
        ),
        RegionalM3daPack.KANSAI to mapOf(
            TrainModelVariant.INTERCITY to listOf("n700s", "shinkansen500", "n700a", "kyushuN700", "hankyu2300"),
            TrainModelVariant.EXPRESS to listOf(
                "hankyu2300", "nankai50000", "jrWest281", "jrWest271", "keihan8000", "keihan3000", "nankai12000", "jrWest323",
            ),
            TrainModelVariant.COMMUTER to listOf(
                "osakaMetro30000", "jrWest323", "jrWest223", "jrWest225", "hankyu1300", "hanshin1000", "hanshin5700",
                "hanshin8000", "kintetsu5820", "kintetsu9020", "kintetsu8A", "keihan13000", "nankai8300", "kitaOsaka9000",
            ),
        ),
        RegionalM3daPack.KYUSHU to mapOf(
            TrainModelVariant.INTERCITY to listOf(
                "n700sKamome", "kyushu885", "kyushu787", "shinkansen500", "n700s", "n700a", "kyushuN700", "kyushu800",
            ),
            TrainModelVariant.EXPRESS to listOf(
                "kyushu787", "kyushu883", "kyushu885", "kyushu783", "kyushuKiha185", "kyushuAsoboy", "kyushuKawasemiYamasemi",
            ),
            TrainModelVariant.COMMUTER to listOf(
                "fukuokaKaizukaLine", "fukuokaAirportLine", "fukuokaNanakumaLine", "kyushu305",
                "kyushuKiha200", "kyushuKiha220", "kumamotoTram", "kumamotoTram1200",
                "nagasakiTram5000", "nagasakiTram3000", "nagasakiTram6000", "nagasakiTram300",
                "kagoshimaTram1000", "kagoshimaTram7000", "kagoshimaTram7500", "kagoshimaTram9500",
                "MONORAIL",
            ),
        ),
        RegionalM3daPack.HONG_KONG to mapOf(
            TrainModelVariant.INTERCITY to listOf("mtrEastRailLine", "mtrTuenMaLine", "mtrTungChung"),
            TrainModelVariant.EXPRESS to listOf("mtrAirportExpress", "mtrTungChung"),
            TrainModelVariant.COMMUTER to listOf(
                "mtrUrbanLine", "mtrTuenMaLine", "mtrEastRailLine", "mtrSouthIslandLine", "mtrDisneylandLine", "hkPeakTram",
            ),
        ),
        RegionalM3daPack.ROVANIEMI to mapOf(
            TrainModelVariant.INTERCITY to listOf("finlandIntercity", "finlandNight", "finlandNightSr3", "finlandIntercitySr3"),
            TrainModelVariant.EXPRESS to listOf("finlandIntercitySr3", "finlandIntercity", "finlandNightSr3", "finlandNight"),
            TrainModelVariant.COMMUTER to listOf("finlandIntercitySr3", "finlandIntercity"),
        ),
    )

    /** The train set keys [pack] offers [variant], the likeliest first; none for Taipei's. */
    fun trainSetKeys(pack: RegionalM3daPack, variant: TrainModelVariant): List<String> =
        TRAIN_SETS[pack]?.get(variant).orEmpty()

    private val CAB_ROLES = listOf("head", "single", "tail")
    private val MID_ROLES = listOf("car", "mid", "panto", "centre", "fourth")

    /**
     * Which of [meshNames] (a regional pack's) draw each variant: the first
     * of [trainSetKeys] whose set, far (`set-<key>Far-…`) or near
     * (`set-<key>-…`), has a cab (`head`, else `single` or `tail`); its middle
     * car is `car` (else `mid`, `panto`, `centre`, `fourth`, else the cab).
     * A variant none of whose sets is in the pack is left out (it keeps the
     * bundled model).
     */
    fun trainMeshes(pack: RegionalM3daPack, meshNames: Collection<String>): Map<TrainModelVariant, RegionalTrainMeshPair> {
        val names = meshNames as? Set<String> ?: meshNames.toHashSet()
        val out = LinkedHashMap<TrainModelVariant, RegionalTrainMeshPair>()
        for (variant in TrainModelVariant.entries) {
            for (key in trainSetKeys(pack, variant)) {
                val pair = pairOf(key + "Far", names) ?: pairOf(key, names) ?: continue
                out[variant] = pair
                break
            }
        }
        return out
    }

    /**
     * Decision 2227: resolves the cab and middle car mesh names of a specific
     * `Map3DTrainSet` [setKey] in [meshNames], preferring its far set
     * (`set-<setKey>Far-…`) over its near set (`set-<setKey>-…`), with the
     * same cab/middle fallbacks as [trainMeshes]. Works dynamically for any
     * train set key encoded in a regional `.m3da` pack.
     */
    fun trainMeshPair(setKey: String, meshNames: Collection<String>): RegionalTrainMeshPair? {
        if (setKey.isEmpty()) return null
        val names = meshNames as? Set<String> ?: meshNames.toHashSet()
        return pairOf(setKey + "Far", names) ?: pairOf(setKey, names)
    }

    /**
     * Decision 2464: the meshes a line wearing [setKey] is drawn with, far before near as
     * [trainMeshPair]; the tail only where the set has a head too, as iOS turns the head round without one.
     */
    fun wornTrainMeshes(setKey: String, meshNames: Collection<String>): WornTrainModels.Names? {
        if (setKey.isEmpty()) return null
        val names = meshNames as? Set<String> ?: meshNames.toHashSet()
        val key = listOf(setKey + "Far", setKey).firstOrNull { pairOf(it, names) != null } ?: return null
        val pair = pairOf(key, names) ?: return null
        val tail = "set-$key-tail".takeIf { it in names && it != pair.cab }
        return WornTrainModels.Names(pair.cab, pair.mid.takeIf { it != pair.cab }, tail)
    }

    /**
     * Decision 2464: every pack to look in for a chosen appearance, [region]'s own and its supplement
     * first: a line may wear another region's train.
     */
    fun wornTrainSources(
        region: WorldRegionInfo?,
        packRoot: File?,
        installed: InstalledSceneAssets? = null,
        externalRootFor: (RegionalM3daPack) -> File? = { null },
    ): List<RegionalPackSource?> =
        (listOfNotNull(packFor(region), supplementaryPackFor(region)) + RegionalM3daPack.entries).distinct()
            .map { sourceFor(it, packRoot, installed, externalRootFor) }

    /**
     * Decision 2227: every base `Map3DTrainSet` key present in [meshNames]
     * (stripping any trailing `"Far"` suffix), preserving discovery order so
     * newly auto-derived regional train sets can be inspected dynamically.
     */
    fun availableTrainSetKeys(meshNames: Collection<String>): Set<String> {
        val out = LinkedHashSet<String>()
        for (name in meshNames) {
            if (!name.startsWith("set-")) continue
            val dash = name.lastIndexOf('-')
            if (dash <= 4) continue
            val rawKey = name.substring(4, dash)
            if (rawKey.isEmpty()) continue
            out.add(if (rawKey.endsWith("Far") && rawKey.length > 3) rawKey.dropLast(3) else rawKey)
        }
        return out
    }

    /** Every mesh name [trainMeshes] may pick for [pack], to read no other mesh's bytes. */
    fun isTrainMeshOf(pack: RegionalM3daPack, name: String): Boolean {
        if (!name.startsWith("set-")) return false
        val sets = TRAIN_SETS[pack] ?: return false
        return sets.values.any { keys ->
            keys.any { key -> name.startsWith("set-$key-") || name.startsWith("set-${key}Far-") }
        }
    }

    private fun pairOf(setKey: String, names: Set<String>): RegionalTrainMeshPair? {
        val cab = CAB_ROLES.firstNotNullOfOrNull { role -> "set-$setKey-$role".takeIf { it in names } } ?: return null
        val mid = MID_ROLES.firstNotNullOfOrNull { role -> "set-$setKey-$role".takeIf { it in names } } ?: cab
        return RegionalTrainMeshPair(cab, mid)
    }

    /**
     * The train meshes of [source]'s pack, read where it lies ([Scene3DAsset.loadPack]),
     * only those [trainMeshes] picks; empty for a bundled, unavailable or
     * unreadable pack, or one with none of its region's trains. Decision 2227:
     * scans record headers first ([Scene3DAsset.meshTriangles]) so only the
     * selected cab/mid meshes allocate direct buffers even as regional packs
     * carry every auto-derived train set. Runs off the main thread; never throws.
     */
    fun loadTrainMeshes(source: RegionalPackSource?): RegionalTrainMeshes? {
        val whole = source as? RegionalPackSource.Whole ?: return null
        val pack = whole.pack
        val headerNames = runCatching { whole.meshTriangles().keys }.getOrNull() ?: return null
        val picks = trainMeshes(pack, headerNames)
        if (picks.isEmpty()) return null
        val wanted = HashSet<String>(picks.size * 2)
        for (pair in picks.values) {
            wanted.add(pair.cab)
            wanted.add(pair.mid)
        }
        val meshes = runCatching {
            whole.loadMeshes { name -> name in wanted }
        }.getOrNull() ?: return null
        val byVariant = LinkedHashMap<TrainModelVariant, Pair<PackedMesh3D, PackedMesh3D>>()
        for ((variant, pair) in picks) {
            val cab = meshes[pair.cab] ?: continue
            val mid = meshes[pair.mid] ?: continue
            byVariant[variant] = cab to mid
        }
        return if (byVariant.isEmpty()) null else RegionalTrainMeshes(pack, byVariant)
    }
}

/** Decision 1721: a regional pack's train meshes, read and ready to upload, by variant. */
internal class RegionalTrainMeshes(
    val pack: RegionalM3daPack,
    val byVariant: Map<TrainModelVariant, Pair<PackedMesh3D, PackedMesh3D>>,
)
