package io.github.a91453.railwaygame

/*
 * Decision 2174 (iOS decisions 54 and 88): the world's extent, a rectangle of
 * the plan from its north-west corner. What was still missing here of
 * GameCore's `World/WorldBounds.swift`: the rectangle itself, its longest side
 * and a new game's size are decision 2126's [CatalogWorldBounds]
 * (`EventVenueCatalog.kt`), not declared again. That type throws when it is
 * made with a side no world has; [create] says so as GameCore does.
 *
 * Change iOS first: the tests read the Swift source.
 */
internal object WorldBoundsEngine {
    /** The largest world: 524.288 km a side. */
    val MAXIMUM = CatalogWorldBounds(CatalogWorldBounds.MAXIMUM_SIDE, CatalogWorldBounds.MAXIMUM_SIDE)

    /** Whether a side may be [side] world units: `1..`[CatalogWorldBounds.MAXIMUM_SIDE]. */
    fun isValidSide(side: Long): Boolean = side in 1L..CatalogWorldBounds.MAXIMUM_SIDE

    /** A world [width] units east to west and [height] north to south, refused with [GameError.InvalidMapSize]. */
    fun create(width: Long, height: Long): GameErrorOutcome<CatalogWorldBounds> =
        if (isValidSide(width) && isValidSide(height)) {
            GameErrorOutcome.Done(CatalogWorldBounds(width, height))
        } else {
            GameErrorOutcome.Refused(GameError.InvalidMapSize(width, height))
        }

    /** Whether [point] lies in the world: `0 <= x < width` and `0 <= y < height`. */
    fun contains(bounds: CatalogWorldBounds, point: CatalogPlanPoint): Boolean = LandBlocksEngine.contains(bounds, point)

    /** `{"width", "height"}` in world units. */
    fun toJson(bounds: CatalogWorldBounds): JsonValue = MultiRegionJson.obj(
        "width" to MultiRegionJson.number(bounds.width),
        "height" to MultiRegionJson.number(bounds.height),
    )

    /** Reads a world's size, refusing a side outside `1..`[CatalogWorldBounds.MAXIMUM_SIDE]. */
    fun fromJson(json: JsonValue): CatalogWorldBounds {
        val members = MultiRegionJsonObject(json)
        val width = members.long("width")
        val height = members.long("height")
        return when (val made = create(width, height)) {
            is GameErrorOutcome.Done -> made.value
            is GameErrorOutcome.Refused -> throw MultiRegionDecodingException(
                "A world $width by $height units is not one a world can be: each side is 1 to ${CatalogWorldBounds.MAXIMUM_SIDE}.",
            )
        }
    }
}
