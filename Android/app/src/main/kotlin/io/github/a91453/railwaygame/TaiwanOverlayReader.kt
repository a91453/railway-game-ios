package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * Decision 2089: Android port of iOS's `Sources/GamePresentation/TaiwanOverlayReader.swift`
 * (decisions 1573, 1596, 1787, 1851). Generic `TWX1` overlay container reader, writer,
 * L1–L5 data types, lookup queries, and memory-safety bounds. No real overlay data lives
 * in this repository; with no pack (or any failed signature/format check) every layer is
 * empty and the map stays unchanged.
 *
 * Layout, little-endian, version 1:
 *
 *     header   magic "TWX1", version u16, layer u8, flags u8 (0), chunk count u32
 *     index    per chunk: id u32 (strictly ascending), offset u32, length u32,
 *              compression u8 (0, stored), 3 reserved bytes (0)
 *     chunks   back to back in index order, the first right after the index:
 *              record count u32, then that many records
 *     trailer  SHA-256 (32 B) of every byte before it
 *
 * Every read is bounds-checked and every failure throws a [TaiwanOverlayError].
 */

/** Decision 2089 (iOS decisions 1573 / 1787): the five layers of the Taiwan overlay. */
enum class TaiwanOverlayLayer(val rawValue: Int, val swiftName: String) {
    /** L1: storeys for buildings whose height was only guessed or tagged. */
    HEIGHTS(1, "heights"),

    /** L2: buildings along the railway, station buildings among them. */
    RAIL_CORRIDOR(2, "railCorridor"),

    /** L3: city landmarks, each with a far version. */
    CITY_LANDMARKS(3, "cityLandmarks"),

    /** L4: names and places of sights, temples and schools. */
    PLACE_NAMES(4, "placeNames"),

    /** L5 (decision 1787): multi-tier road LOD polylines (L1–L4). */
    ROAD_LOD(5, "roadLOD");

    /**
     * The fewest bytes one record takes: bounds a declared record count before allocating
     * storage (decision 1851).
     */
    internal val minimumRecordBytes: Int
        get() = when (this) {
            HEIGHTS -> 9
            PLACE_NAMES -> 11
            // id (4), position (8), flags (1), palette count (1), one colour (4), glass mask (1),
            // two lengths (8), and the smallest mesh (vertex count 2 + 3 vertices 18 + tri count 2 + 1 tri 7).
            RAIL_CORRIDOR, CITY_LANDMARKS -> 4 + 8 + 1 + 1 + 4 + 1 + 4 + 4 + (2 + 18 + 2 + 7)
            // id (4), lodTier (1), roadClass (1), flags (1), vertexCount (2), and at least 2 vertices (2 * 8).
            ROAD_LOD -> 4 + 1 + 1 + 1 + 2 + TaiwanOverlaySpec.MINIMUM_ROAD_VERTICES * 8
        }

    companion object {
        fun fromRawValue(rawValue: Int): TaiwanOverlayLayer? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Decision 2089 (iOS decisions 1573 / 1787): why a `TWX1` container was refused. */
sealed class TaiwanOverlayError(message: String) : Exception(message) {
    /** The file is larger than [TaiwanOverlaySpec.MAXIMUM_BYTES]. */
    data class TooLarge(val byteCount: Int) : TaiwanOverlayError("tooLarge($byteCount)")

    /** The file ended where more was declared (at that byte). */
    data class Truncated(val at: Int) : TaiwanOverlayError("truncated(at: $at)")

    data object BadMagic : TaiwanOverlayError("badMagic")

    data class UnsupportedVersion(val version: Int) : TaiwanOverlayError("unsupportedVersion($version)")

    data class UnknownLayer(val rawLayer: Int) : TaiwanOverlayError("unknownLayer($rawLayer)")

    /** The caller asked for another layer. */
    data class WrongLayer(val found: TaiwanOverlayLayer) : TaiwanOverlayError("wrongLayer(${found.swiftName})")

    /** A reserved byte or flag bit is not zero (at that byte). */
    data class ReservedBits(val at: Int) : TaiwanOverlayError("reservedBits(at: $at)")

    data class UnsupportedCompression(val compression: Int) : TaiwanOverlayError("unsupportedCompression($compression)")

    /** A chunk's id is not above the one before it, or it does not start right where the one before it ended. */
    data class ChunkOutOfOrder(val chunk: Int) : TaiwanOverlayError("chunkOutOfOrder(chunk: $chunk)")

    /** Bytes left over: after the trailer, or inside a chunk after its records. */
    data class TrailingBytes(val extraBytes: Int) : TaiwanOverlayError("trailingBytes($extraBytes)")

    data object ChecksumMismatch : TaiwanOverlayError("checksumMismatch")

    data object BadSignature : TaiwanOverlayError("badSignature")

    data class BadRecord(val chunk: Int, val record: Int, val reason: Reason) :
        TaiwanOverlayError("badRecord(chunk: $chunk, record: $record, $reason)")

    sealed class Reason(val swiftName: String) {
        data object Coordinate : Reason("coordinate")
        data object Flags : Reason("flags")
        data object Storeys : Reason("storeys")
        data object KeyOrder : Reason("keyOrder")
        data object DuplicateRecordID : Reason("duplicateRecordID")

        /** Two station buildings for one station. */
        data object DuplicateStation : Reason("duplicateStation")
        data object PaletteSize : Reason("paletteSize")
        data class ColourNotAllowed(val colour: UInt) : Reason("colourNotAllowed")
        data object GlassMask : Reason("glassMask")
        data object EmptyMesh : Reason("emptyMesh")
        data object VertexIndex : Reason("vertexIndex")
        data object PaletteIndex : Reason("paletteIndex")
        data object MeshLength : Reason("meshLength")
        data object MissingFar : Reason("missingFar")

        /** The far version has more triangles than the near one. */
        data object FarNotSimpler : Reason("farNotSimpler")

        /** The far version reaches past the near one's plan. */
        data object FarWiderThanNear : Reason("farWiderThanNear")
        data object PlaceKind : Reason("placeKind")
        data object Name : Reason("name")

        /** L5 roadLOD: tier byte outside 1..4. */
        data object RoadLODTier : Reason("roadLODTier")

        /** L5 roadLOD: class byte outside 0..11. */
        data object RoadClass : Reason("roadClass")

        /** L5 roadLOD: vertex count outside 2..256. */
        data object VertexCount : Reason("vertexCount")
    }
}

/** Decision 2089 (iOS decisions 1573 / 1787): container constants, building palette allowlist, and key helpers. */
object TaiwanOverlaySpec {
    /** Container magic bytes `"TWX1"`. */
    val MAGIC: ByteArray
        get() = magicBytes.copyOf()

    private val magicBytes: ByteArray = byteArrayOf(0x54, 0x57, 0x58, 0x31)

    const val VERSION: Int = 1

    /** Maximum container size in bytes (12 MiB). */
    const val MAXIMUM_BYTES: Int = 12 * 1024 * 1024
    const val HEADER_BYTES: Int = 12
    const val INDEX_ENTRY_BYTES: Int = 16
    const val CHECKSUM_BYTES: Int = 32
    const val MAXIMUM_MATERIALS: Int = 6
    const val MAXIMUM_STOREYS: Int = 200
    const val MAXIMUM_NAME_BYTES: Int = 96

    /** Decision 1787: minimum and maximum vertices in one L5 road polyline. */
    const val MINIMUM_ROAD_VERTICES: Int = 2
    const val MAXIMUM_ROAD_VERTICES: Int = 256

    /**
     * Decision 1787: valid geographic bounds (1e-6°) for L5 Taiwan road polylines
     * (covers Taiwan, Penghu, Kinmen, Matsu and outlying islets).
     */
    val TAIWAN_LATITUDE_E6_RANGE: IntRange = 21_500_000..26_500_000
    val TAIWAN_LONGITUDE_E6_RANGE: IntRange = 118_000_000..122_500_000

    /** Packs `0xRRGGBB` into the 3D map's opaque vertex colour layout (`0xFF_BB_GG_RR`, matching iOS `Map3DColor.rgb`). */
    fun packRgb(hex: UInt): UInt {
        val red = (hex shr 16) and 0xFFu
        val green = (hex shr 8) and 0xFFu
        val blue = hex and 0xFFu
        return red or (green shl 8) or (blue shl 16) or (0xFFu shl 24)
    }

    /**
     * The building colours of iOS's `Map3DPalette` a mesh may use (flat low-poly palette,
     * no textures; decision 1573). Verified against `Map3DPalette.swift` and `TaiwanOverlayReader.swift`.
     */
    val allowedColours: Set<UInt> = linkedSetOf(
        // Direct building slots
        packRgb(0xCFCBC2u), // concrete
        packRgb(0xDDD2BEu), // limestoneWarm
        packRgb(0xC4C8D6u), // roof
        packRgb(0x4F5660u), // slateRoofTile
        packRgb(0xB56A4Cu), // terracottaTile
        packRgb(0xB07A62u), // redBrick
        packRgb(0x9E5846u), // heritageBrick
        packRgb(0x8A9099u), // steel
        packRgb(0x2B2F36u), // dark
        packRgb(0x7A93A6u), // paneSky
        // cityConcreteWalls = concreteWalls + weathered greys
        packRgb(0xC9CCD5u),
        packRgb(0xBFC3CEu),
        packRgb(0xD3D4DAu),
        packRgb(0xBBB2A9u),
        packRgb(0xDADCDDu),
        packRgb(0xA9B0B8u),
        // cityOfficeWalls = officeWalls + stone/cladding
        packRgb(0xAEBFCCu),
        packRgb(0xC2CCD4u),
        packRgb(0x9FB3C2u),
        packRgb(0xD9D4C8u),
        packRgb(0xDAE2E6u),
        packRgb(0x8A949Eu),
        // cityRoofs (roof already included above)
        packRgb(0x6C7279u),
        packRgb(0x5A4E4Au),
        packRgb(0x3C8A5Au),
        packRgb(0x2D68ACu),
        packRgb(0xB85A42u),
    )

    /**
     * The key a station building carries: FNV-1a (32-bit) of the station catalog's id
     * (`station-…`), so the pack names no station in words.
     */
    fun stationKey(catalogID: String): UInt {
        var hash = 0x811C9DC5u
        for (byte in catalogID.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toUInt()) * 0x01000193u
        }
        return hash
    }

    /** Decoded components of a canonical L5 `roadLOD` chunk ID. */
    data class RoadLODChunkKey(
        val tier: TaiwanOverlayRoadLODTier,
        val row: UShort,
        val column: UShort,
    )

    /**
     * Decision 1787: canonical spatial chunk ID for L5 `roadLOD` containers.
     * Bits 28..31 carry `tier` (1..4), bits 14..27 carry `row` (0..16383),
     * and bits 0..13 carry `column` (0..16383).
     */
    fun roadLODChunkID(tier: TaiwanOverlayRoadLODTier, row: UShort, column: UShort): UInt =
        (tier.rawValue.toUInt() shl 28) or
            ((row.toUInt() and 0x3FFFu) shl 14) or
            (column.toUInt() and 0x3FFFu)

    /**
     * Decision 1787: decodes a canonical L5 `roadLOD` chunk ID back into its LOD tier
     * and spatial grid cell, or `null` when bits 28..31 do not hold a valid [TaiwanOverlayRoadLODTier].
     */
    fun decodeRoadLODChunkID(id: UInt): RoadLODChunkKey? {
        val tier = TaiwanOverlayRoadLODTier.fromRawValue(((id shr 28) and 0x0Fu).toInt()) ?: return null
        val row = ((id shr 14) and 0x3FFFu).toUShort()
        val column = (id and 0x3FFFu).toUShort()
        return RoadLODChunkKey(tier = tier, row = row, column = column)
    }
}

// region Contents

/**
 * Where a footprint building's storeys came from, matching iOS `Map3DFootprints.StoreysFrom`
 * in exact order and raw values.
 */
enum class TaiwanOverlayStoreysFrom(val rawValue: Int, val swiftName: String) {
    /** Guessed from population density, footprint size and land use. */
    GUESS(0, "guess"),

    /** OpenStreetMap tags. */
    TAGS(1, "tags"),

    /** Municipal building map or PLATEAU measured heights. */
    CITY_MAP(2, "cityMap"),

    /** Official building permits or real-price registry records. */
    PERMITS(3, "permits"),

    /** National 3D buildings (NLSC). */
    NLSC(4, "nlsc"),

    /** Hong Kong Lands Department measured heights. */
    LANDSD(5, "landsd"),

    /** National Land Survey of Finland measured heights. */
    MML(6, "mml");

    companion object {
        fun fromRawValue(rawValue: Int): TaiwanOverlayStoreysFrom? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * L1: storeys by building key, for buildings whose storeys were only a guess or an
 * OpenStreetMap tag. Backed by primitive arrays to avoid boxing on large height layers.
 */
class TaiwanOverlayHeights internal constructor(
    private val rawKeys: LongArray,
    private val rawStoreys: ByteArray,
) {
    init {
        require(rawKeys.size == rawStoreys.size) {
            "Keys (${rawKeys.size}) and storeys (${rawStoreys.size}) must have the same size"
        }
    }

    constructor(keys: List<ULong>, storeys: List<Int>) : this(
        rawKeys = LongArray(keys.size) { keys[it].toLong() },
        rawStoreys = ByteArray(storeys.size) { storeys[it].toByte() },
    )

    val size: Int
        get() = rawKeys.size

    fun isEmpty(): Boolean = rawKeys.isEmpty()

    fun keyAt(index: Int): ULong = rawKeys[index].toULong()

    fun storeysAt(index: Int): Int = rawStoreys[index].toInt() and 0xFF

    /** Strictly ascending unsigned 64-bit building keys (read-only view over primitive backing storage). */
    val keys: List<ULong> = object : AbstractList<ULong>() {
        override val size: Int get() = rawKeys.size
        override fun get(index: Int): ULong = rawKeys[index].toULong()
    }

    /** Storeys (`1..200`) parallel to [keys] (read-only view over primitive backing storage). */
    val storeys: List<Int> = object : AbstractList<Int>() {
        override val size: Int get() = rawStoreys.size
        override fun get(index: Int): Int = rawStoreys[index].toInt() and 0xFF
    }

    /** Binary search on strictly ascending unsigned 64-bit keys. */
    fun storeysForKey(key: ULong): Int? {
        var low = 0
        var high = rawKeys.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (rawKeys[middle].toULong() < key) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return if (low < rawKeys.size && rawKeys[low].toULong() == key) {
            rawStoreys[low].toInt() and 0xFF
        } else {
            null
        }
    }

    /**
     * The storeys to draw for [key]: the layer's value when present and the building's own
     * height came only from [TaiwanOverlayStoreysFrom.GUESS] or [TaiwanOverlayStoreysFrom.TAGS];
     * otherwise [current]. Official or measured heights and building outlines are never touched.
     */
    fun storeysForKey(key: ULong, current: Int, from: TaiwanOverlayStoreysFrom): Int {
        if (!overrides(from)) return current
        return storeysForKey(key) ?: current
    }

    override fun equals(other: Any?): Boolean =
        this === other || (other is TaiwanOverlayHeights &&
            rawKeys.contentEquals(other.rawKeys) &&
            rawStoreys.contentEquals(other.rawStoreys))

    override fun hashCode(): Int = 31 * rawKeys.contentHashCode() + rawStoreys.contentHashCode()

    override fun toString(): String = "TaiwanOverlayHeights(size=$size)"

    companion object {
        /** A footprint tile's building key: z16 tile x and y and the building's index in the tile. */
        fun key(tileX: UShort, tileY: UShort, index: UInt): ULong =
            (tileX.toULong() shl 48) or (tileY.toULong() shl 32) or index.toULong()

        /** Whether L1 may replace storeys that came from [from]: only a guess or an OSM tag. */
        fun overrides(from: TaiwanOverlayStoreysFrom): Boolean =
            from == TaiwanOverlayStoreysFrom.GUESS || from == TaiwanOverlayStoreysFrom.TAGS
    }
}

/** L2 and L3: one building as flat-coloured meshes. */
class TaiwanOverlayMesh(
    val recordID: UInt,
    /** 1e-6°. */
    val latitudeE6: Int,
    /** 1e-6°. */
    val longitudeE6: Int,
    /** L2 only: the station this building stands for ([TaiwanOverlaySpec.stationKey]); `null` otherwise. */
    val stationKey: UInt? = null,
    /** Vertex colours, from [TaiwanOverlaySpec.allowedColours]. */
    val palette: List<UInt>,
    /** The palette indices drawn as curtain glass. */
    val glass: Set<Int> = emptySet(),
    near: ByteArray,
    /** `null`: draw the near mesh far away too (L2 only). */
    far: ByteArray? = null,
) {
    private val nearBytes: ByteArray = near.copyOf()
    private val farBytes: ByteArray? = far?.copyOf()

    val near: ByteArray
        get() = nearBytes.copyOf()

    val far: ByteArray?
        get() = farBytes?.copyOf()

    internal val nearSize: Int get() = nearBytes.size
    internal val farSize: Int get() = farBytes?.size ?: 0
    internal fun rawNear(): ByteArray = nearBytes
    internal fun rawFar(): ByteArray? = farBytes

    fun copy(
        recordID: UInt = this.recordID,
        latitudeE6: Int = this.latitudeE6,
        longitudeE6: Int = this.longitudeE6,
        stationKey: UInt? = this.stationKey,
        palette: List<UInt> = this.palette,
        glass: Set<Int> = this.glass,
        near: ByteArray = this.nearBytes,
        far: ByteArray? = this.farBytes,
    ): TaiwanOverlayMesh = TaiwanOverlayMesh(
        recordID = recordID,
        latitudeE6 = latitudeE6,
        longitudeE6 = longitudeE6,
        stationKey = stationKey,
        palette = palette,
        glass = glass,
        near = near,
        far = far,
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is TaiwanOverlayMesh) return false
        return recordID == other.recordID &&
            latitudeE6 == other.latitudeE6 &&
            longitudeE6 == other.longitudeE6 &&
            stationKey == other.stationKey &&
            palette == other.palette &&
            glass == other.glass &&
            nearBytes.contentEquals(other.nearBytes) &&
            (if (farBytes == null) other.farBytes == null else other.farBytes != null && farBytes.contentEquals(other.farBytes))
    }

    override fun hashCode(): Int {
        var result = recordID.hashCode()
        result = 31 * result + latitudeE6
        result = 31 * result + longitudeE6
        result = 31 * result + (stationKey?.hashCode() ?: 0)
        result = 31 * result + palette.hashCode()
        result = 31 * result + glass.hashCode()
        result = 31 * result + nearBytes.contentHashCode()
        result = 31 * result + (farBytes?.contentHashCode() ?: 0)
        return result
    }

    override fun toString(): String =
        "TaiwanOverlayMesh(recordID=$recordID, lat=$latitudeE6, lon=$longitudeE6, stationKey=$stationKey, " +
            "palette=${palette.size}, glass=$glass, near=${nearBytes.size}B, far=${farBytes?.size ?: 0}B)"
}

/** L4: a place's name and where it is. */
data class TaiwanOverlayPlace(
    val kind: Kind,
    val latitudeE6: Int,
    val longitudeE6: Int,
    val name: String,
) {
    enum class Kind(val rawValue: Int, val swiftName: String) {
        SIGHT(1, "sight"),
        TEMPLE(2, "temple"),
        SCHOOL(3, "school");

        companion object {
            fun fromRawValue(rawValue: Int): Kind? = entries.firstOrNull { it.rawValue == rawValue }
        }
    }
}

/** Decision 1787: multi-level road LOD tiers carried inside L5 `roadLOD`. */
enum class TaiwanOverlayRoadLODTier(val rawValue: Int, val swiftName: String) {
    /** L1: close-up detailed streets and lanes. */
    DETAIL(1, "detail"),

    /** L2: metropolitan arterials and collectors. */
    URBAN(2, "urban"),

    /** L3: intercity provincial and county highways. */
    REGIONAL(3, "regional"),

    /** L4: island-wide national freeways and expressway backbone. */
    ISLAND(4, "island");

    companion object {
        /** Camera height threshold (metres) at or above which only L4 (`ISLAND`) is active. */
        const val ISLAND_THRESHOLD_METRES: Double = 6_000.0

        /** Camera height threshold (metres) at or above which L3 (`REGIONAL`) becomes the finest tier. */
        const val REGIONAL_THRESHOLD_METRES: Double = 2_000.0

        /** Camera height threshold (metres) at or above which L2 (`URBAN`) becomes the finest tier. */
        const val URBAN_THRESHOLD_METRES: Double = 700.0

        fun fromRawValue(rawValue: Int): TaiwanOverlayRoadLODTier? = entries.firstOrNull { it.rawValue == rawValue }

        /** The finest LOD tier active for a camera at [cameraHeightMetres]. */
        fun tierForCameraHeightMetres(cameraHeightMetres: Double): TaiwanOverlayRoadLODTier = when {
            cameraHeightMetres >= ISLAND_THRESHOLD_METRES -> ISLAND
            cameraHeightMetres >= REGIONAL_THRESHOLD_METRES -> REGIONAL
            cameraHeightMetres >= URBAN_THRESHOLD_METRES -> URBAN
            else -> DETAIL
        }

        /**
         * The set of LOD tiers active for [cameraHeightMetres]. When [includeHigherBackbone] is
         * `true` (default), includes the selected tier and every coarser backbone tier above it.
         */
        fun activeTiers(
            cameraHeightMetres: Double,
            includeHigherBackbone: Boolean = true,
        ): Set<TaiwanOverlayRoadLODTier> {
            val finest = tierForCameraHeightMetres(cameraHeightMetres)
            if (!includeHigherBackbone) return setOf(finest)
            return entries.filterTo(linkedSetOf()) { it.rawValue >= finest.rawValue }
        }
    }
}

/** Decision 1787: road classification (`0..11`) for L5 `roadLOD` polylines. */
enum class TaiwanOverlayRoadClass(val rawValue: Int, val swiftName: String) {
    /** 0: National freeway. */
    FREEWAY(0, "freeway"),

    /** 1: Expressway. */
    EXPRESSWAY(1, "expressway"),

    /** 2: Provincial highway. */
    PROVINCIAL_HIGHWAY(2, "provincialHighway"),

    /** 3: County highway or major trunk arterial. */
    COUNTY_HIGHWAY(3, "countyHighway"),

    /** 4: Metropolitan major arterial. */
    URBAN_MAJOR(4, "urbanMajor"),

    /** 5: Metropolitan arterial. */
    URBAN_ARTERIAL(5, "urbanArterial"),

    /** 6: Metropolitan collector. */
    URBAN_COLLECTOR(6, "urbanCollector"),

    /** 7: Secondary major street. */
    SECONDARY_MAJOR(7, "secondaryMajor"),

    /** 8: Secondary street. */
    SECONDARY_STREET(8, "secondaryStreet"),

    /** 9: Local street. */
    LOCAL_STREET(9, "localStreet"),

    /** 10: Lane. */
    LANE(10, "lane"),

    /** 11: Alley. */
    ALLEY(11, "alley");

    companion object {
        fun fromRawValue(rawValue: Int): TaiwanOverlayRoadClass? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Decision 1787: one WGS-84 polyline vertex stored in 1e-6 degrees. */
data class TaiwanOverlayRoadPoint(
    val latitudeE6: Int,
    val longitudeE6: Int,
) {
    val latitude: Double get() = latitudeE6.toDouble() / 1e6
    val longitude: Double get() = longitudeE6.toDouble() / 1e6
}

/** Decision 1787: one L5 road LOD polyline segment. */
data class TaiwanOverlayRoadSegment(
    val recordID: UInt,
    val lodTier: TaiwanOverlayRoadLODTier,
    val roadClass: TaiwanOverlayRoadClass,
    val isElevated: Boolean = false,
    val points: List<TaiwanOverlayRoadPoint>,
) {
    data class BoundsE6(
        val minLatitudeE6: Int,
        val maxLatitudeE6: Int,
        val minLongitudeE6: Int,
        val maxLongitudeE6: Int,
    )

    /** Geographic bounding box of [points] in 1e-6 degrees, or `null` when empty. */
    val boundsE6: BoundsE6?
        get() {
            val first = points.firstOrNull() ?: return null
            var minLat = first.latitudeE6
            var maxLat = first.latitudeE6
            var minLon = first.longitudeE6
            var maxLon = first.longitudeE6
            for (i in 1 until points.size) {
                val point = points[i]
                if (point.latitudeE6 < minLat) minLat = point.latitudeE6
                if (point.latitudeE6 > maxLat) maxLat = point.latitudeE6
                if (point.longitudeE6 < minLon) minLon = point.longitudeE6
                if (point.longitudeE6 > maxLon) maxLon = point.longitudeE6
            }
            return BoundsE6(minLat, maxLat, minLon, maxLon)
        }

    companion object {
        /** Bit 0 of `flags`: road deck is elevated (viaduct / overpass). */
        const val ELEVATED_FLAG: Int = 1 shl 0

        /** Valid flag bits (bits 1..7 are reserved and must be 0). */
        const val ALLOWED_FLAGS_MASK: Int = ELEVATED_FLAG
    }
}

/** Decision 1787: WGS-84 geographic bounding box (degrees) for querying road LOD segments. */
@ConsistentCopyVisibility
data class TaiwanOverlayGeoBounds private constructor(
    val minLatitude: Double,
    val maxLatitude: Double,
    val minLongitude: Double,
    val maxLongitude: Double,
) {
    val minLatitudeE6: Int get() = clampToInt(floor(minLatitude * 1e6))
    val maxLatitudeE6: Int get() = clampToInt(ceil(maxLatitude * 1e6))
    val minLongitudeE6: Int get() = clampToInt(floor(minLongitude * 1e6))
    val maxLongitudeE6: Int get() = clampToInt(ceil(maxLongitude * 1e6))

    companion object {
        operator fun invoke(
            minLatitude: Double,
            maxLatitude: Double,
            minLongitude: Double,
            maxLongitude: Double,
        ): TaiwanOverlayGeoBounds = TaiwanOverlayGeoBounds(
            minLatitude = min(minLatitude, maxLatitude),
            maxLatitude = max(minLatitude, maxLatitude),
            minLongitude = min(minLongitude, maxLongitude),
            maxLongitude = max(minLongitude, maxLongitude),
        )

        private fun clampToInt(value: Double): Int =
            value.toLong().coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
    }
}

/** A parsed `TWX1` container. */
sealed class TaiwanOverlayPack {
    abstract val layer: TaiwanOverlayLayer

    data class Heights(val heights: TaiwanOverlayHeights) : TaiwanOverlayPack() {
        override val layer: TaiwanOverlayLayer get() = TaiwanOverlayLayer.HEIGHTS
    }

    data class RailCorridor(val meshes: List<TaiwanOverlayMesh>) : TaiwanOverlayPack() {
        override val layer: TaiwanOverlayLayer get() = TaiwanOverlayLayer.RAIL_CORRIDOR
    }

    data class CityLandmarks(val meshes: List<TaiwanOverlayMesh>) : TaiwanOverlayPack() {
        override val layer: TaiwanOverlayLayer get() = TaiwanOverlayLayer.CITY_LANDMARKS
    }

    data class PlaceNames(val places: List<TaiwanOverlayPlace>) : TaiwanOverlayPack() {
        override val layer: TaiwanOverlayLayer get() = TaiwanOverlayLayer.PLACE_NAMES
    }

    data class RoadLOD(val segments: List<TaiwanOverlayRoadSegment>) : TaiwanOverlayPack() {
        override val layer: TaiwanOverlayLayer get() = TaiwanOverlayLayer.ROAD_LOD
    }
}

// endregion

// region Queries

object TaiwanOverlayRailCorridor {
    /**
     * The meshes to draw: every building that is not a station, and each station building
     * whose station has no studio building in [studioStations].
     */
    fun drawable(meshes: List<TaiwanOverlayMesh>, studioStations: Set<UInt>): List<TaiwanOverlayMesh> =
        meshes.filter { mesh ->
            val key = mesh.stationKey ?: return@filter true
            key !in studioStations
        }
}

object TaiwanOverlayPlaces {
    /** The nearest place within [withinMetres] of ([latitude], [longitude]), if any. */
    fun nearest(
        places: List<TaiwanOverlayPlace>,
        latitude: Double,
        longitude: Double,
        withinMetres: Double,
    ): TaiwanOverlayPlace? {
        val metresPerDegree = 111_320.0
        val squeeze = cos(latitude * PI / 180.0)
        var bestPlace: TaiwanOverlayPlace? = null
        var bestDistance = Double.POSITIVE_INFINITY
        for (place in places) {
            val north = (place.latitudeE6.toDouble() / 1e6 - latitude) * metresPerDegree
            val east = (place.longitudeE6.toDouble() / 1e6 - longitude) * metresPerDegree * squeeze
            val distance = sqrt(north * north + east * east)
            if (distance <= withinMetres && distance < bestDistance) {
                bestPlace = place
                bestDistance = distance
            }
        }
        return bestPlace
    }
}

// endregion

// region Reader

/** A little-endian cursor that never reads past [end]. */
private class TaiwanOverlayCursor(
    private val bytes: ByteArray,
    var at: Int,
    val end: Int,
) {
    val remaining: Int get() = end - at

    fun take(count: Int): ByteArray {
        if (count < 0 || count > remaining) throw TaiwanOverlayError.Truncated(at = end)
        val slice = bytes.copyOfRange(at, at + count)
        at += count
        return slice
    }

    fun takeLong(count: Long): ByteArray {
        if (count < 0L || count > remaining.toLong()) throw TaiwanOverlayError.Truncated(at = end)
        return take(count.toInt())
    }

    fun u8(): Int {
        if (remaining < 1) throw TaiwanOverlayError.Truncated(at = end)
        return bytes[at++].toInt() and 0xFF
    }

    fun u16(): Int {
        if (remaining < 2) throw TaiwanOverlayError.Truncated(at = end)
        val b0 = bytes[at].toInt() and 0xFF
        val b1 = bytes[at + 1].toInt() and 0xFF
        at += 2
        return b0 or (b1 shl 8)
    }

    fun i16(): Short = u16().toShort()

    fun u32(): UInt {
        if (remaining < 4) throw TaiwanOverlayError.Truncated(at = end)
        val value = (bytes[at].toInt() and 0xFF) or
            ((bytes[at + 1].toInt() and 0xFF) shl 8) or
            ((bytes[at + 2].toInt() and 0xFF) shl 16) or
            ((bytes[at + 3].toInt() and 0xFF) shl 24)
        at += 4
        return value.toUInt()
    }

    fun i32(): Int = u32().toInt()

    fun u64(): ULong {
        if (remaining < 8) throw TaiwanOverlayError.Truncated(at = end)
        var value = 0UL
        for (shift in 0 until 8) {
            value = value or (bytes[at + shift].toUByte().toULong() shl (8 * shift))
        }
        at += 8
        return value
    }
}

object TaiwanOverlayReader {
    /**
     * The public Ed25519 keys a pack's signature may be made with. Empty until the owner's
     * key is added, so until then no pack loads.
     */
    val trustedKeys: List<ByteArray> = emptyList()

    /**
     * Reads a signed `TWX1` container: the detached Ed25519 [signature] over the whole file
     * must verify under one of [trustedKeys] before anything is parsed.
     */
    fun read(
        bytes: ByteArray,
        signature: ByteArray,
        trustedKeys: List<ByteArray> = TaiwanOverlayReader.trustedKeys,
        expecting: TaiwanOverlayLayer? = null,
    ): TaiwanOverlayPack {
        if (bytes.size > TaiwanOverlaySpec.MAXIMUM_BYTES) {
            throw TaiwanOverlayError.TooLarge(bytes.size)
        }
        val valid = trustedKeys.any { key ->
            TaiwanOverlayCrypto.ed25519Verify(signature = signature, message = bytes, publicKey = key)
        }
        if (!valid) {
            throw TaiwanOverlayError.BadSignature
        }
        return readUnsigned(bytes, expecting = expecting)
    }

    /**
     * Reads a container's structure and records without signature verification (for file checks
     * and tests). Matches iOS decision 1596: internal so callers reach packs through the signed
     * [read] entry point.
     */
    internal fun readUnsigned(bytes: ByteArray, expecting: TaiwanOverlayLayer? = null): TaiwanOverlayPack {
        if (bytes.size > TaiwanOverlaySpec.MAXIMUM_BYTES) {
            throw TaiwanOverlayError.TooLarge(bytes.size)
        }
        val header = TaiwanOverlayCursor(bytes, at = 0, end = bytes.size)
        if (!header.take(4).contentEquals(TaiwanOverlaySpec.MAGIC)) {
            throw TaiwanOverlayError.BadMagic
        }
        val version = header.u16()
        if (version != TaiwanOverlaySpec.VERSION) {
            throw TaiwanOverlayError.UnsupportedVersion(version)
        }
        val layerByte = header.u8()
        val found = TaiwanOverlayLayer.fromRawValue(layerByte)
            ?: throw TaiwanOverlayError.UnknownLayer(layerByte)
        if (expecting != null && expecting != found) {
            throw TaiwanOverlayError.WrongLayer(found)
        }
        if (header.u8() != 0) {
            throw TaiwanOverlayError.ReservedBits(at = 7)
        }
        val chunkCountLong = header.u32().toLong()
        if (chunkCountLong > (header.remaining / TaiwanOverlaySpec.INDEX_ENTRY_BYTES).toLong()) {
            throw TaiwanOverlayError.Truncated(at = bytes.size)
        }
        val chunkCount = chunkCountLong.toInt()

        val chunkStarts = IntArray(chunkCount)
        val chunkEnds = IntArray(chunkCount)
        var cursor = TaiwanOverlaySpec.HEADER_BYTES + chunkCount * TaiwanOverlaySpec.INDEX_ENTRY_BYTES
        var previousID: UInt? = null
        for (chunk in 0 until chunkCount) {
            val id = header.u32()
            val offsetLong = header.u32().toLong()
            val lengthLong = header.u32().toLong()
            val compression = header.u8()
            if (compression != 0) {
                throw TaiwanOverlayError.UnsupportedCompression(compression)
            }
            val reservedAt = header.at
            val reserved = header.take(3)
            if (reserved[0].toInt() != 0 || reserved[1].toInt() != 0 || reserved[2].toInt() != 0) {
                throw TaiwanOverlayError.ReservedBits(at = reservedAt)
            }
            if (previousID != null && id <= previousID) {
                throw TaiwanOverlayError.ChunkOutOfOrder(chunk = chunk)
            }
            if (offsetLong != cursor.toLong()) {
                throw TaiwanOverlayError.ChunkOutOfOrder(chunk = chunk)
            }
            if (lengthLong > (bytes.size - cursor).toLong()) {
                throw TaiwanOverlayError.Truncated(at = bytes.size)
            }
            val length = lengthLong.toInt()
            chunkStarts[chunk] = cursor
            chunkEnds[chunk] = cursor + length
            cursor += length
            previousID = id
        }

        val declared = cursor + TaiwanOverlaySpec.CHECKSUM_BYTES
        if (bytes.size < declared) {
            throw TaiwanOverlayError.Truncated(at = bytes.size)
        }
        if (bytes.size != declared) {
            throw TaiwanOverlayError.TrailingBytes(bytes.size - declared)
        }
        val digest = TaiwanOverlayCrypto.sha256(bytes, 0, cursor)
        for (i in 0 until TaiwanOverlaySpec.CHECKSUM_BYTES) {
            if (digest[i] != bytes[cursor + i]) {
                throw TaiwanOverlayError.ChecksumMismatch
            }
        }

        // Decision 1851: pre-size record storage once, bounded by what each chunk's bytes can hold.
        var capacity = 0
        for (chunk in 0 until chunkCount) {
            val start = chunkStarts[chunk]
            val end = chunkEnds[chunk]
            if (end - start >= 4) {
                val payload = TaiwanOverlayCursor(bytes, at = start, end = end)
                val declaredRecords = payload.u32().toLong()
                val maximumRecords = (payload.remaining / found.minimumRecordBytes).toLong()
                capacity += minOf(declaredRecords, maximumRecords).toInt()
            }
        }

        val records = RecordReader(layer = found, capacity = capacity)
        for (chunk in 0 until chunkCount) {
            val payload = TaiwanOverlayCursor(bytes, at = chunkStarts[chunk], end = chunkEnds[chunk])
            val countLong = payload.u32().toLong()
            if (countLong > (payload.remaining / found.minimumRecordBytes).toLong()) {
                throw TaiwanOverlayError.Truncated(at = chunkEnds[chunk])
            }
            val count = countLong.toInt()
            for (record in 0 until count) {
                records.read(payload, chunk = chunk, record = record)
            }
            if (payload.remaining != 0) {
                throw TaiwanOverlayError.TrailingBytes(payload.remaining)
            }
        }
        return records.toPack()
    }

    /** Collects one layer's records and enforces cross-record invariants. */
    private class RecordReader(
        private val layer: TaiwanOverlayLayer,
        capacity: Int,
    ) {
        private var heightKeys: LongArray =
            if (layer == TaiwanOverlayLayer.HEIGHTS) LongArray(capacity) else LongArray(0)
        private var heightStoreys: ByteArray =
            if (layer == TaiwanOverlayLayer.HEIGHTS) ByteArray(capacity) else ByteArray(0)
        private var heightCount: Int = 0

        private val meshes: ArrayList<TaiwanOverlayMesh> =
            if (layer == TaiwanOverlayLayer.RAIL_CORRIDOR || layer == TaiwanOverlayLayer.CITY_LANDMARKS) {
                ArrayList(capacity)
            } else {
                ArrayList(0)
            }
        private val places: ArrayList<TaiwanOverlayPlace> =
            if (layer == TaiwanOverlayLayer.PLACE_NAMES) ArrayList(capacity) else ArrayList(0)
        private val roadSegments: ArrayList<TaiwanOverlayRoadSegment> =
            if (layer == TaiwanOverlayLayer.ROAD_LOD) ArrayList(capacity) else ArrayList(0)
        private val recordIDs: HashSet<UInt> =
            if (layer == TaiwanOverlayLayer.RAIL_CORRIDOR ||
                layer == TaiwanOverlayLayer.CITY_LANDMARKS ||
                layer == TaiwanOverlayLayer.ROAD_LOD
            ) {
                HashSet(capacity)
            } else {
                HashSet(0)
            }
        private val stations: HashSet<UInt> = HashSet()

        fun toPack(): TaiwanOverlayPack = when (layer) {
            TaiwanOverlayLayer.HEIGHTS -> TaiwanOverlayPack.Heights(
                TaiwanOverlayHeights(
                    rawKeys = if (heightCount == heightKeys.size) heightKeys else heightKeys.copyOf(heightCount),
                    rawStoreys = if (heightCount == heightStoreys.size) heightStoreys else heightStoreys.copyOf(heightCount),
                ),
            )
            TaiwanOverlayLayer.RAIL_CORRIDOR -> TaiwanOverlayPack.RailCorridor(meshes)
            TaiwanOverlayLayer.CITY_LANDMARKS -> TaiwanOverlayPack.CityLandmarks(meshes)
            TaiwanOverlayLayer.PLACE_NAMES -> TaiwanOverlayPack.PlaceNames(places)
            TaiwanOverlayLayer.ROAD_LOD -> TaiwanOverlayPack.RoadLOD(roadSegments)
        }

        fun read(c: TaiwanOverlayCursor, chunk: Int, record: Int) {
            fun bad(reason: TaiwanOverlayError.Reason): TaiwanOverlayError =
                TaiwanOverlayError.BadRecord(chunk = chunk, record = record, reason = reason)

            when (layer) {
                TaiwanOverlayLayer.HEIGHTS -> {
                    val key = c.u64()
                    val value = c.u8()
                    if (value !in 1..TaiwanOverlaySpec.MAXIMUM_STOREYS) throw bad(TaiwanOverlayError.Reason.Storeys)
                    if (heightCount > 0 && key <= heightKeys[heightCount - 1].toULong()) {
                        throw bad(TaiwanOverlayError.Reason.KeyOrder)
                    }
                    if (heightCount == heightKeys.size) {
                        val nextCapacity = max(heightKeys.size * 2, 16)
                        heightKeys = heightKeys.copyOf(nextCapacity)
                        heightStoreys = heightStoreys.copyOf(nextCapacity)
                    }
                    heightKeys[heightCount] = key.toLong()
                    heightStoreys[heightCount] = value.toByte()
                    heightCount += 1
                }

                TaiwanOverlayLayer.PLACE_NAMES -> {
                    val latitude = c.i32()
                    val longitude = c.i32()
                    if (!validCoordinate(latitude, longitude)) throw bad(TaiwanOverlayError.Reason.Coordinate)
                    val kind = TaiwanOverlayPlace.Kind.fromRawValue(c.u8())
                        ?: throw bad(TaiwanOverlayError.Reason.PlaceKind)
                    val length = c.u8()
                    if (length !in 1..TaiwanOverlaySpec.MAXIMUM_NAME_BYTES) throw bad(TaiwanOverlayError.Reason.Name)
                    val raw = c.take(length)
                    val name = try {
                        raw.decodeToString(throwOnInvalidSequence = true)
                    } catch (_: CharacterCodingException) {
                        throw bad(TaiwanOverlayError.Reason.Name)
                    }
                    if (!name.encodeToByteArray().contentEquals(raw) ||
                        name.any { it.code < 0x20 || it.code == 0x7F }
                    ) {
                        throw bad(TaiwanOverlayError.Reason.Name)
                    }
                    places.add(TaiwanOverlayPlace(kind = kind, latitudeE6 = latitude, longitudeE6 = longitude, name = name))
                }

                TaiwanOverlayLayer.RAIL_CORRIDOR, TaiwanOverlayLayer.CITY_LANDMARKS -> {
                    val id = c.u32()
                    val latitude = c.i32()
                    val longitude = c.i32()
                    if (!validCoordinate(latitude, longitude)) throw bad(TaiwanOverlayError.Reason.Coordinate)
                    val flags = c.u8()
                    val isStation = (flags and 1) != 0
                    if ((flags and 0xFC) != 0 || (isStation && layer == TaiwanOverlayLayer.CITY_LANDMARKS)) {
                        throw bad(TaiwanOverlayError.Reason.Flags)
                    }
                    val stationKey = if (isStation) c.u32() else null
                    val paletteCount = c.u8()
                    if (paletteCount !in 1..TaiwanOverlaySpec.MAXIMUM_MATERIALS) {
                        throw bad(TaiwanOverlayError.Reason.PaletteSize)
                    }
                    val palette = ArrayList<UInt>(paletteCount)
                    repeat(paletteCount) {
                        val colour = c.u32()
                        if (colour !in TaiwanOverlaySpec.allowedColours) {
                            throw bad(TaiwanOverlayError.Reason.ColourNotAllowed(colour))
                        }
                        palette.add(colour)
                    }
                    val glassMask = c.u8()
                    val hasGlass = (flags and 0b10) != 0
                    if ((glassMask ushr paletteCount) != 0 || (glassMask != 0) != hasGlass) {
                        throw bad(TaiwanOverlayError.Reason.GlassMask)
                    }
                    val near = c.takeLong(c.u32().toLong())
                    val nearShape = shape(near, paletteCount = paletteCount, bad = ::bad)
                    val farLength = c.u32().toLong()
                    val far: ByteArray? = if (farLength > 0L) {
                        val farBytes = c.takeLong(farLength)
                        val farShape = shape(farBytes, paletteCount = paletteCount, bad = ::bad)
                        if (farShape.triangles > nearShape.triangles) {
                            throw bad(TaiwanOverlayError.Reason.FarNotSimpler)
                        }
                        if (farShape.minX < nearShape.minX ||
                            farShape.minY < nearShape.minY ||
                            farShape.maxX > nearShape.maxX ||
                            farShape.maxY > nearShape.maxY
                        ) {
                            throw bad(TaiwanOverlayError.Reason.FarWiderThanNear)
                        }
                        farBytes
                    } else if (layer == TaiwanOverlayLayer.CITY_LANDMARKS) {
                        throw bad(TaiwanOverlayError.Reason.MissingFar)
                    } else {
                        null
                    }
                    if (!recordIDs.add(id)) throw bad(TaiwanOverlayError.Reason.DuplicateRecordID)
                    if (stationKey != null && !stations.add(stationKey)) {
                        throw bad(TaiwanOverlayError.Reason.DuplicateStation)
                    }
                    val glass = buildSet {
                        for (index in 0 until paletteCount) {
                            if (((glassMask ushr index) and 1) != 0) add(index)
                        }
                    }
                    meshes.add(
                        TaiwanOverlayMesh(
                            recordID = id,
                            latitudeE6 = latitude,
                            longitudeE6 = longitude,
                            stationKey = stationKey,
                            palette = palette,
                            glass = glass,
                            near = near,
                            far = far,
                        ),
                    )
                }

                TaiwanOverlayLayer.ROAD_LOD -> {
                    val id = c.u32()
                    val tierByte = c.u8()
                    val lodTier = TaiwanOverlayRoadLODTier.fromRawValue(tierByte)
                        ?: throw bad(TaiwanOverlayError.Reason.RoadLODTier)
                    val classByte = c.u8()
                    val roadClass = TaiwanOverlayRoadClass.fromRawValue(classByte)
                        ?: throw bad(TaiwanOverlayError.Reason.RoadClass)
                    val flags = c.u8()
                    if ((flags and TaiwanOverlayRoadSegment.ALLOWED_FLAGS_MASK.inv()) != 0) {
                        throw bad(TaiwanOverlayError.Reason.Flags)
                    }
                    val vertexCount = c.u16()
                    if (vertexCount !in TaiwanOverlaySpec.MINIMUM_ROAD_VERTICES..TaiwanOverlaySpec.MAXIMUM_ROAD_VERTICES) {
                        throw bad(TaiwanOverlayError.Reason.VertexCount)
                    }
                    if (vertexCount > c.remaining / 8) {
                        throw TaiwanOverlayError.Truncated(at = c.end)
                    }
                    val points = ArrayList<TaiwanOverlayRoadPoint>(vertexCount)
                    repeat(vertexCount) {
                        val latitude = c.i32()
                        val longitude = c.i32()
                        if (!validTaiwanCoordinate(latitude, longitude)) {
                            throw bad(TaiwanOverlayError.Reason.Coordinate)
                        }
                        points.add(TaiwanOverlayRoadPoint(latitudeE6 = latitude, longitudeE6 = longitude))
                    }
                    if (!recordIDs.add(id)) throw bad(TaiwanOverlayError.Reason.DuplicateRecordID)
                    roadSegments.add(
                        TaiwanOverlayRoadSegment(
                            recordID = id,
                            lodTier = lodTier,
                            roadClass = roadClass,
                            isElevated = (flags and TaiwanOverlayRoadSegment.ELEVATED_FLAG) != 0,
                            points = points,
                        ),
                    )
                }
            }
        }

        private data class Shape(
            val triangles: Int,
            val minX: Int,
            val minY: Int,
            val maxX: Int,
            val maxY: Int,
        )

        companion object {
            fun validCoordinate(latitude: Int, longitude: Int): Boolean =
                latitude in -90_000_000..90_000_000 && longitude in -180_000_000..180_000_000

            fun validTaiwanCoordinate(latitude: Int, longitude: Int): Boolean =
                latitude in TaiwanOverlaySpec.TAIWAN_LATITUDE_E6_RANGE &&
                    longitude in TaiwanOverlaySpec.TAIWAN_LONGITUDE_E6_RANGE

            /** Validates a landmark-encoded mesh whole: every index in range and not a byte over. */
            private fun shape(
                bytes: ByteArray,
                paletteCount: Int,
                bad: (TaiwanOverlayError.Reason) -> TaiwanOverlayError,
            ): Shape {
                val c = TaiwanOverlayCursor(bytes, at = 0, end = bytes.size)
                return try {
                    val vertexCount = c.u16()
                    if (vertexCount < 3) throw bad(TaiwanOverlayError.Reason.EmptyMesh)
                    var minX = Short.MAX_VALUE.toInt()
                    var minY = Short.MAX_VALUE.toInt()
                    var maxX = Short.MIN_VALUE.toInt()
                    var maxY = Short.MIN_VALUE.toInt()
                    repeat(vertexCount) {
                        val x = c.i16().toInt()
                        val y = c.i16().toInt()
                        c.u16() // z (cm)
                        if (x < minX) minX = x
                        if (y < minY) minY = y
                        if (x > maxX) maxX = x
                        if (y > maxY) maxY = y
                    }
                    val triangles = c.u16()
                    if (triangles < 1) throw bad(TaiwanOverlayError.Reason.EmptyMesh)
                    repeat(triangles) {
                        repeat(3) {
                            if (c.u16() >= vertexCount) throw bad(TaiwanOverlayError.Reason.VertexIndex)
                        }
                        if (c.u8() >= paletteCount) throw bad(TaiwanOverlayError.Reason.PaletteIndex)
                    }
                    if (c.remaining != 0) throw bad(TaiwanOverlayError.Reason.MeshLength)
                    Shape(triangles = triangles, minX = minX, minY = minY, maxX = maxX, maxY = maxY)
                } catch (_: TaiwanOverlayError.Truncated) {
                    throw bad(TaiwanOverlayError.Reason.MeshLength)
                }
            }
        }
    }
}

// endregion

// region Writer

/** Writes `TWX1` containers byte-for-byte identically to iOS `TaiwanOverlayWriter` (used by tests and pack checks). */
object TaiwanOverlayWriter {
    data class MeshVertex(val x: Short, val y: Short, val z: UShort)
    data class MeshTriangle(val a: UShort, val b: UShort, val c: UShort, val paint: UByte)
    data class HeightEntry(val key: ULong, val storeys: UByte)

    class Chunk(val id: UInt, payload: ByteArray) {
        private val bytes: ByteArray = payload.copyOf()
        val payload: ByteArray get() = bytes.copyOf()
        internal fun rawPayload(): ByteArray = bytes

        override fun equals(other: Any?): Boolean =
            this === other || (other is Chunk && id == other.id && bytes.contentEquals(other.bytes))

        override fun hashCode(): Int = 31 * id.hashCode() + bytes.contentHashCode()
    }

    /** Encodes a landmark mesh: vertices in centimetres `(x, y, z)` and triangles `(a, b, c, paint)`. */
    fun mesh(vertices: List<MeshVertex>, triangles: List<MeshTriangle>): ByteArray {
        val out = ByteBufferWriter(2 + vertices.size * 6 + 2 + triangles.size * 7)
        out.putU16(vertices.size.coerceIn(0, 0xFFFF))
        for (v in vertices) {
            out.putU16(v.x.toInt() and 0xFFFF)
            out.putU16(v.y.toInt() and 0xFFFF)
            out.putU16(v.z.toInt() and 0xFFFF)
        }
        out.putU16(triangles.size.coerceIn(0, 0xFFFF))
        for (t in triangles) {
            out.putU16(t.a.toInt() and 0xFFFF)
            out.putU16(t.b.toInt() and 0xFFFF)
            out.putU16(t.c.toInt() and 0xFFFF)
            out.putU8(t.paint.toInt() and 0xFF)
        }
        return out.toByteArray()
    }

    fun heightsChunk(entries: List<HeightEntry>): ByteArray {
        val out = ByteBufferWriter(4 + entries.size * 9)
        out.putU32(entries.size.toUInt())
        for (entry in entries) {
            out.putU64(entry.key)
            out.putU8(entry.storeys.toInt() and 0xFF)
        }
        return out.toByteArray()
    }

    fun meshChunk(meshes: List<TaiwanOverlayMesh>): ByteArray {
        val out = ByteBufferWriter(4 + meshes.size * 64)
        out.putU32(meshes.size.toUInt())
        for (mesh in meshes) {
            out.putU32(mesh.recordID)
            out.putU32(mesh.latitudeE6.toUInt())
            out.putU32(mesh.longitudeE6.toUInt())
            val flags = (if (mesh.stationKey == null) 0 else 1) or (if (mesh.glass.isEmpty()) 0 else 2)
            out.putU8(flags)
            val key = mesh.stationKey
            if (key != null) out.putU32(key)
            out.putU8(mesh.palette.size.coerceIn(0, 0xFF))
            for (colour in mesh.palette) out.putU32(colour)
            var mask = 0
            for (index in mesh.glass) {
                if (index in 0..7) mask = mask or (1 shl index)
            }
            out.putU8(mask)
            val near = mesh.rawNear()
            out.putU32(near.size.toUInt())
            out.putBytes(near)
            val far = mesh.rawFar()
            out.putU32((far?.size ?: 0).toUInt())
            if (far != null) out.putBytes(far)
        }
        return out.toByteArray()
    }

    fun placesChunk(places: List<TaiwanOverlayPlace>): ByteArray {
        val out = ByteBufferWriter(4 + places.size * 32)
        out.putU32(places.size.toUInt())
        for (place in places) {
            out.putU32(place.latitudeE6.toUInt())
            out.putU32(place.longitudeE6.toUInt())
            out.putU8(place.kind.rawValue)
            val nameBytes = place.name.encodeToByteArray()
            out.putU8(nameBytes.size.coerceIn(0, 0xFF))
            out.putBytes(nameBytes)
        }
        return out.toByteArray()
    }

    /** Decision 1787: encodes one L5 `roadLOD` chunk payload (little-endian). */
    fun roadLODChunk(segments: List<TaiwanOverlayRoadSegment>): ByteArray {
        val out = ByteBufferWriter(4 + segments.size * 32)
        out.putU32(segments.size.toUInt())
        for (segment in segments) {
            out.putU32(segment.recordID)
            out.putU8(segment.lodTier.rawValue)
            out.putU8(segment.roadClass.rawValue)
            out.putU8(if (segment.isElevated) TaiwanOverlayRoadSegment.ELEVATED_FLAG else 0)
            out.putU16(segment.points.size.coerceIn(0, 0xFFFF))
            for (point in segment.points) {
                out.putU32(point.latitudeE6.toUInt())
                out.putU32(point.longitudeE6.toUInt())
            }
        }
        return out.toByteArray()
    }

    /** Writes a complete container: header, index, chunks in order, and SHA-256 trailer. */
    fun container(
        layer: TaiwanOverlayLayer,
        chunks: List<Chunk>,
        version: Int = TaiwanOverlaySpec.VERSION,
    ): ByteArray {
        val payloadBytes = chunks.sumOf { it.rawPayload().size }
        val bodySize = TaiwanOverlaySpec.HEADER_BYTES +
            chunks.size * TaiwanOverlaySpec.INDEX_ENTRY_BYTES +
            payloadBytes
        val out = ByteBufferWriter(bodySize + TaiwanOverlaySpec.CHECKSUM_BYTES)
        out.putBytes(TaiwanOverlaySpec.MAGIC)
        out.putU16(version)
        out.putU8(layer.rawValue)
        out.putU8(0)
        out.putU32(chunks.size.toUInt())
        var offset = TaiwanOverlaySpec.HEADER_BYTES + chunks.size * TaiwanOverlaySpec.INDEX_ENTRY_BYTES
        for (chunk in chunks) {
            val payload = chunk.rawPayload()
            out.putU32(chunk.id)
            out.putU32(offset.toUInt())
            out.putU32(payload.size.toUInt())
            out.putU8(0)
            out.putU8(0)
            out.putU8(0)
            out.putU8(0)
            offset += payload.size
        }
        for (chunk in chunks) {
            out.putBytes(chunk.rawPayload())
        }
        val body = out.toByteArray()
        val digest = TaiwanOverlayCrypto.sha256(body)
        return body + digest
    }

    private class ByteBufferWriter(initialCapacity: Int) {
        private var buffer = ByteArray(max(initialCapacity, 16))
        private var length = 0

        private fun ensure(extra: Int) {
            val needed = length + extra
            if (needed <= buffer.size) return
            var next = buffer.size
            while (next < needed && next <= Int.MAX_VALUE / 2) next *= 2
            if (next < needed) next = needed
            buffer = buffer.copyOf(next)
        }

        fun putU8(value: Int) {
            ensure(1)
            buffer[length++] = (value and 0xFF).toByte()
        }

        fun putU16(value: Int) {
            ensure(2)
            buffer[length++] = (value and 0xFF).toByte()
            buffer[length++] = ((value ushr 8) and 0xFF).toByte()
        }

        fun putU32(value: UInt) {
            ensure(4)
            val v = value.toInt()
            buffer[length++] = (v and 0xFF).toByte()
            buffer[length++] = ((v ushr 8) and 0xFF).toByte()
            buffer[length++] = ((v ushr 16) and 0xFF).toByte()
            buffer[length++] = ((v ushr 24) and 0xFF).toByte()
        }

        fun putU64(value: ULong) {
            ensure(8)
            var v = value
            for (i in 0 until 8) {
                buffer[length++] = (v and 0xFFuL).toByte()
                v = v shr 8
            }
        }

        fun putBytes(bytes: ByteArray) {
            if (bytes.isEmpty()) return
            ensure(bytes.size)
            bytes.copyInto(buffer, length)
            length += bytes.size
        }

        fun toByteArray(): ByteArray = buffer.copyOf(length)
    }
}

// endregion
