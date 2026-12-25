package io.github.a91453.railwaygame

/*
 * Decision 2174 (iOS decisions 50 and 969): where a real place's map lies on
 * the Earth. What was still missing here of GameCore's
 * `World/GeoAnchor.swift`: the anchor itself and its range are decision
 * 2119's [GeoAnchor] (`MultiRegionDemandODSpec.kt`), not declared again.
 *
 * A record for the map's background, nothing more: no rule reads it, and the
 * world stays in world coordinates. Whole ten-millionths of a degree, so a
 * save reads back to the same anchor everywhere. Change iOS first: the tests
 * read the Swift source.
 */
internal object GeoAnchorEngine {
    /** `{"latitude", "longitude"}`. */
    fun toJson(anchor: GeoAnchor): JsonValue = MultiRegionJson.obj(
        "latitude" to MultiRegionJson.number(anchor.latitude),
        "longitude" to MultiRegionJson.number(anchor.longitude),
    )

    /** Reads an anchor, refusing a latitude or longitude out of range. */
    fun fromJson(json: JsonValue): GeoAnchor {
        val members = MultiRegionJsonObject(json)
        return GeoAnchor.create(members.long("latitude"), members.long("longitude")) ?: throw MultiRegionDecodingException(
            "A latitude is within ±90° and a longitude from −180° up to 180°, in ten-millionths of a degree.",
        )
    }

    /**
     * [world] laid over the Earth with its middle at [anchor], or a blank map
     * again with `null`. Nothing else changes. The anchor is the middle of the
     * whole world from now on: a map that grew ([MapGrowthEngine.growMap])
     * forgets where its anchor was.
     */
    fun setGeoAnchor(world: MapRulesWorld, anchor: GeoAnchor?): MapRulesWorld = world.copy(geoAnchor = anchor, geoAnchorBounds = null)
}
