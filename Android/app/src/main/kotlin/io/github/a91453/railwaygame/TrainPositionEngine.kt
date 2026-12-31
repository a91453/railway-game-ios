package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of ARCHITECTURE decision 51 and Stage S3):
 * where a placed train stands on the track network, a 1:1 port of
 * `Sources/GameCore/Railway/TrainPosition.swift`.
 *
 * A placed train is always on a network edge, travelling it one way, `offset`
 * world units from where that traversal starts. Legacy grid positions
 * (`"atNode"`, `"onLink"`) are refused with Swift's reason; edge numbers below
 * 1 and negative offsets are refused rather than repaired.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** Where a placed train is on the track network (`TrainPosition`). */
internal sealed interface TrainPosition : MultiRegionEncodable {
    /**
     * Whether the position could lie on some network's track: an edge numbered
     * from 1 and an offset of 0 or more (`TrainPosition.isWellFormed`).
     */
    val isWellFormed: Boolean

    /**
     * On an edge of the track network, travelling it the way [traversal] goes,
     * [offset] world units from where the traversal starts.
     */
    data class OnEdge(
        val traversal: InterlockingTraversal,
        val offset: Long,
    ) : TrainPosition {
        override val isWellFormed: Boolean
            get() = traversal.edge >= 1L && offset >= 0L
    }

    override fun toJson(): JsonValue = when (this) {
        is OnEdge -> MultiRegionJson.obj(
            "onEdge" to MultiRegionJson.obj(
                "edge" to MultiRegionJson.number(traversal.edge),
                "direction" to MultiRegionJson.text(traversal.direction.rawValue),
                "offset" to MultiRegionJson.number(offset),
            ),
        )
    }

    companion object {
        private val CODING_KEYS: Set<String> = setOf("atNode", "onLink", "onEdge")

        /**
         * Decodes `{"onEdge": {"edge", "direction", "offset"}}`, refusing
         * legacy grid positions and malformed values, matching Swift's
         * `TrainPosition.init(from:)`.
         */
        fun fromJson(json: JsonValue): TrainPosition {
            val container = MultiRegionJsonObject(json)
            val knownKeys = container.keys.filter { it in CODING_KEYS }
            if (knownKeys.size != 1) {
                throw MultiRegionDecodingException("A train position needs exactly one key, \"onEdge\".")
            }
            return when (val kind = knownKeys.first()) {
                "atNode", "onLink" -> throw MultiRegionDecodingException(
                    "A train on the grid (\"$kind\") is no longer supported: the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )

                "onEdge" -> {
                    val edgeObj = MultiRegionJsonObject(container.value("onEdge"))
                    val edge = edgeObj.long("edge")
                    val directionText = edgeObj.text("direction")
                    val direction = InterlockingDirection.entries.firstOrNull { it.rawValue == directionText }
                        ?: throw MultiRegionDecodingException("\"$directionText\" is not a direction.")
                    val offset = edgeObj.long("offset")
                    val position = OnEdge(InterlockingTraversal(edge, direction), offset)
                    if (!position.isWellFormed) {
                        throw MultiRegionDecodingException("A position on the track network needs an edge from 1 and an offset of 0 or more.")
                    }
                    position
                }

                else -> throw MultiRegionDecodingException("A train position needs exactly one key, \"onEdge\".")
            }
        }

        fun fromJson(text: String): TrainPosition = fromJson(MultiRegionJson.parse(text))
    }
}
