package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of Stages I to F3d, ARCHITECTURE decisions 48,
 * 51 and 54): the legacy tile-grid constants, cell record, and pre-version-6
 * legacy map bounds reader of `Sources/GameCore/World/LegacyGrid.swift` (and
 * the `GameWorld.LegacyMap` decoder that consumes it), rule for rule.
 *
 * Pure values, whole numbers only: nothing in the game uses a tile grid any
 * longer; these constants and decoders exist solely so saves from before
 * version 6 migrate cleanly to world bounds (`TILE_LENGTH` units a tile) and
 * hand-made saves carrying grid content are refused with Swift's reason. All
 * new types live inside [LegacyGridEngine] to guarantee zero top-level symbol
 * collisions. GameCore stays the sole authority; change iOS first (tests lock
 * the Swift source).
 */

/** Legacy tile-grid constants and decoders (`LegacyGrid.swift`). */
internal object LegacyGridEngine {
    /**
     * A tile's width in world units, as a save before version 6 gives the map's
     * size in tiles (`LegacyGrid.tileLength`).
     */
    const val TILE_LENGTH: Long = 1_024L

    /**
     * The most tiles a side of a map could have: a new game's 16 km
     * (`LegacyGrid.maximumTiles`, Stage E1).
     */
    const val MAXIMUM_TILES: Int = 1_024

    /**
     * A tile's coordinates, `{"x", "y"}`, as an old save wrote them
     * (`LegacyGrid.Cell`).
     *
     * Swift's `Int` is 64-bit, so both coordinates are stored as `Long`.
     */
    data class Cell(
        val x: Long,
        val y: Long,
    ) : MultiRegionEncodable {
        constructor(x: Int, y: Int) : this(x.toLong(), y.toLong())

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "x" to MultiRegionJson.number(x),
            "y" to MultiRegionJson.number(y),
        )

        companion object {
            /** Decodes `{"x", "y"}`, matching Swift's synthesized `Decodable`. */
            fun fromJson(json: JsonValue): Cell {
                val container = MultiRegionJsonObject(json)
                return Cell(
                    x = container.long("x"),
                    y = container.long("y"),
                )
            }

            fun fromJson(text: String): Cell = fromJson(MultiRegionJson.parse(text))
        }
    }

    /**
     * Converts a pre-version-6 map's tile dimensions into [CatalogWorldBounds],
     * or `null` if either side is outside `1..MAXIMUM_TILES`.
     */
    fun boundsFromTileSize(widthTiles: Long, heightTiles: Long): CatalogWorldBounds? {
        if (widthTiles !in 1L..MAXIMUM_TILES.toLong() || heightTiles !in 1L..MAXIMUM_TILES.toLong()) {
            return null
        }
        return CatalogWorldBounds(
            width = widthTiles * TILE_LENGTH,
            height = heightTiles * TILE_LENGTH,
        )
    }

    /**
     * Decodes a pre-version-6 legacy `"map"` object (`GameWorld.LegacyMap`)
     * into [CatalogWorldBounds], enforcing Swift's exact validation rules:
     * - `width` and `height` each in `1..MAXIMUM_TILES`;
     * - exactly one of `"occupied"` (versions 2–5) or `"tiles"` (version 1);
     * - every tile must be `{"empty": {...}}`; grid kinds (`"track"`,
     *   `"turnout"`, `"crossing"`, `"station"`) are refused with Stage F3c's
     *   reason;
     * - any `"occupied"` entry is refused (off-map or empty-listed-as-occupied);
     * - `"tiles"` length must equal `width * height`.
     */
    fun decodeLegacyMapBounds(json: JsonValue): CatalogWorldBounds {
        val container = MultiRegionJsonObject(json)
        val width = container.long("width")
        val height = container.long("height")
        val sides = 1L..MAXIMUM_TILES.toLong()
        if (width !in sides || height !in sides) {
            throw MultiRegionDecodingException("${width}x${height} is not a size a map can have.")
        }
        val hasOccupied = "occupied" in container.keys
        val hasTiles = "tiles" in container.keys
        when {
            hasOccupied && !hasTiles -> {
                // Swift decodes the full `[Occupied]` array before inspecting `.first`.
                val entries = container.list("occupied") { item ->
                    val entry = MultiRegionJsonObject(item)
                    val x = entry.long("x")
                    val y = entry.long("y")
                    validateLegacyTile(entry.value("tile"))
                    Cell(x = x, y = y)
                }
                entries.firstOrNull()?.let { first ->
                    if (first.x !in 0L until width || first.y !in 0L until height) {
                        throw MultiRegionDecodingException(
                            "Tile (${first.x}, ${first.y}) lies off the ${width}x${height} map.",
                        )
                    }
                    throw MultiRegionDecodingException(
                        "Tile (${first.x}, ${first.y}) is listed as occupied but empty.",
                    )
                }
            }

            !hasOccupied && hasTiles -> {
                val tiles = container.list("tiles") { item ->
                    validateLegacyTile(item)
                    Unit
                }
                if (tiles.size.toLong() != width * height) {
                    throw MultiRegionDecodingException(
                        "Tile count ${tiles.size} does not match a valid ${width}x${height} map.",
                    )
                }
            }

            hasOccupied && hasTiles -> {
                throw MultiRegionDecodingException("A map has its occupied tiles or every tile, not both.")
            }

            else -> {
                throw MultiRegionDecodingException("A map needs its occupied tiles.")
            }
        }
        return CatalogWorldBounds(
            width = width * TILE_LENGTH,
            height = height * TILE_LENGTH,
        )
    }

    fun decodeLegacyMapBounds(text: String): CatalogWorldBounds =
        decodeLegacyMapBounds(MultiRegionJson.parse(text))

    private fun validateLegacyTile(json: JsonValue) {
        val container = MultiRegionJsonObject(json)
        if (container.keys.size != 1) {
            throw MultiRegionDecodingException("A tile is exactly one kind.")
        }
        when (val kind = container.keys.first()) {
            "empty" -> {
                // Matches Swift's `container.nestedContainer(keyedBy: Key.self, forKey: kind)`:
                // accepts any JSON object and refuses non-objects.
                MultiRegionJsonObject(container.value(kind))
            }

            "track", "turnout", "crossing", "station" -> {
                throw MultiRegionDecodingException(
                    "A map with grid track or a station on a tile (\"$kind\") is no longer supported: " +
                        "the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
            }

            else -> {
                throw MultiRegionDecodingException("$kind is not a kind of tile.")
            }
        }
    }
}
