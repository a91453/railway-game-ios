package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of Phase 4.5 Stage S4, ARCHITECTURE decision 30,
 * and decision 51): a station's platform along an edge of the track network,
 * `Sources/GameCore/Railway/TrackPlatform.swift`, rule for rule.
 *
 * Pure values, exact 64-bit integers. Where Swift traps on integer overflow
 * (`end - start`), this throws [ArithmeticException]. GameCore stays the one
 * authority for a running game; nothing in the app reads this yet. Interop
 * helpers connect with decision 2153's [EmptyRunPlatPlatform]. Change iOS
 * first: the tests lock the Swift source.
 */

/**
 * A station's platform along a stretch of an edge of the track network: from
 * [start] to [end] along [edge], measured from its `from` node
 * (`TrackPlatform`, decision 30).
 */
internal data class TrackPlatform(
    /** The station it serves (`StationID`). */
    val station: Long,
    val edge: TrackEdgeID,
    val start: Long,
    val end: Long,
) : Comparable<TrackPlatform>, MultiRegionEncodable {
    /** How long the platform is, in world units of chainage (`TrackPlatform.length`). */
    val length: Long
        get() = Math.subtractExact(end, start)

    /**
     * Along the track: by edge, then by where they start, end, and station
     * (`TrackPlatform.<`).
     */
    override fun compareTo(other: TrackPlatform): Int =
        compareValuesBy(this, other, TrackPlatform::edge, TrackPlatform::start, TrackPlatform::end, TrackPlatform::station)

    /** Whether the two stretches share more than a point (`TrackPlatform.overlaps(_:)`). */
    fun overlaps(other: TrackPlatform): Boolean =
        edge == other.edge && start < other.end && other.start < end

    /** Encodes `{"edge", "end", "start", "station"}` (sorted keys), the edge by its number. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "edge" to MultiRegionJson.number(edge.number),
        "start" to MultiRegionJson.number(start),
        "end" to MultiRegionJson.number(end),
    )

    /** Converts to decision 2153's [EmptyRunPlatPlatform]. */
    fun toEmptyRunPlat(): EmptyRunPlatPlatform =
        EmptyRunPlatPlatform(station = station, edge = edge.number, start = start, end = end)

    companion object {
        /** Converts from decision 2153's [EmptyRunPlatPlatform]. */
        fun fromEmptyRunPlat(platform: EmptyRunPlatPlatform): TrackPlatform =
            TrackPlatform(
                station = platform.station,
                edge = TrackEdgeID(platform.edge),
                start = platform.start,
                end = platform.end,
            )

        /**
         * Decodes `{"station", "edge", "start", "end"}`, the edge by its
         * number starting at 1 (`TrackPlatform.init(from:)`). Whether the
         * station exists and the stretch fits the edge is checked by the world
         * decoder.
         */
        fun fromJson(json: JsonValue): TrackPlatform {
            val members = MultiRegionJsonObject(json)
            val station = members.long("station")
            val number = members.long("edge")
            if (number < 1L) {
                throw MultiRegionDecodingException("A platform's edge number starts at 1.")
            }
            return TrackPlatform(
                station = station,
                edge = TrackEdgeID.edge(number),
                start = members.long("start"),
                end = members.long("end"),
            )
        }

        fun fromJson(text: String): TrackPlatform = fromJson(MultiRegionJson.parse(text))
    }
}
