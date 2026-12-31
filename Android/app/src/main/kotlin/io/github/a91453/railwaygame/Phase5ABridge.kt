package io.github.a91453.railwaygame

/**
 * Decision 1283 (Android Phase 5A bridge): a followed train's state, as
 * [GameCoreNative.trainFollow] writes it, for the 3D map's follow camera.
 * Positions are scene metres from `rg_world_scene_origin` (x east, y up, z
 * south), as [GameCoreNative.trains3d]'s; indices are -1 for none.
 */
data class TrainFollowState(
    val trainId: Long,
    val sceneX: Double,
    val sceneY: Double,
    val sceneZ: Double,
    val yawRadians: Double,
    val bearingDegrees: Double,
    val speedKmh: Double,
    val state: Int,
    val lineIndex: Int,
    val currentStationIndex: Int,
    val nextStationIndex: Int,
    /** Game seconds (as [GameCoreNative.seconds]) it is due at the next station, -1 for none. */
    val nextArrivalSeconds: Long,
    /** Seconds late, 0 or more; -1 for a train without a service. */
    val latenessSeconds: Long,
    val cars: Int,
    val carPitchMetres: Double,
    val isWaitingAtStation: Boolean,
    /**
     * Decision 1980: how many turnouts it has crossed since it was followed. Only ever
     * grows for one train, and starts at 0 again for another, or for the same one
     * followed anew; 0 where it was not counted.
     */
    val turnoutsCrossed: Int = 0,
    /** Decision 2455: whether it can be driven by hand (`rg_can_manual_drive`), of the followed train alone. */
    val canDriveByHand: Boolean = false,
) {
    /** On its way to a station (bit 1 of [state]). */
    val isTravelling: Boolean get() = (state and 1) != 0
    /** Running empty (bit 2 of [state]). */
    val isDeadheading: Boolean get() = (state and 2) != 0

    /** Whole minutes until it is due at the next station at game second [now]; `null` for none. */
    fun minutesToNextStation(now: Long): Long? =
        if (nextArrivalSeconds < 0) null else maxOf(0L, nextArrivalSeconds - now) / 60L

    companion object {
        /** Where [GameCoreNative.trainFollow] writes the turnouts crossed (decision 1980). */
        private const val TURNOUTS_FIELD = 16

        /**
         * The count at [TURNOUTS_FIELD]: 0 when it was not written (a buffer of
         * [GameCoreNative.TRAIN_FOLLOW_STRIDE]) or is no count.
         */
        private fun turnouts(fields: DoubleArray, written: Int): Int {
            if (written <= TURNOUTS_FIELD || fields.size <= TURNOUTS_FIELD) return 0
            val count = fields[TURNOUTS_FIELD]
            return if (count >= 0.0 && count <= Int.MAX_VALUE.toDouble()) count.toInt() else 0
        }

        /**
         * The state from the first [written] of [fields]; `null` when not all of
         * [GameCoreNative.TRAIN_FOLLOW_STRIDE] were written.
         */
        fun fromFields(fields: DoubleArray, written: Int = fields.size): TrainFollowState? {
            if (written < GameCoreNative.TRAIN_FOLLOW_STRIDE || fields.size < GameCoreNative.TRAIN_FOLLOW_STRIDE) return null
            return TrainFollowState(
                trainId = fields[0].toLong(),
                sceneX = fields[1],
                sceneY = fields[2],
                sceneZ = fields[3],
                yawRadians = fields[4],
                bearingDegrees = fields[5],
                speedKmh = fields[6],
                state = fields[7].toInt(),
                lineIndex = fields[8].toInt(),
                currentStationIndex = fields[9].toInt(),
                nextStationIndex = fields[10].toInt(),
                nextArrivalSeconds = fields[11].toLong(),
                latenessSeconds = fields[12].toLong(),
                cars = fields[13].toInt(),
                carPitchMetres = fields[14],
                isWaitingAtStation = fields[15] != 0.0,
                turnoutsCrossed = turnouts(fields, written),
            )
        }
    }
}

/**
 * Decision 1283: the world's region ([GameCoreNative.region]): its id as
 * GameCore's `RegionID` names it (`taiwan`, `hongKong`, `rovaniemi`,
 * `fukuoka`, `jp-kansai`), or `null` for a map of no region (a blank one).
 */
data class WorldRegionInfo(
    val regionId: String?,
    val isJapan: Boolean,
    val isOpenForGameplay: Boolean,
    /** World units, 1/64 m. */
    val boundsWidth: Long,
    val boundsHeight: Long,
    /** Ten-millionths of a degree; 0 for a blank map. */
    val anchorLatitudeE7: Long,
    val anchorLongitudeE7: Long,
    val portalCount: Int,
    val neighbourCount: Int,
) {
    companion object {
        fun from(fields: LongArray, id: ByteArray?): WorldRegionInfo? {
            if (fields.size < GameCoreNative.REGION_INFO_STRIDE) return null
            val name = id?.toString(Charsets.UTF_8)?.takeIf { it.isNotEmpty() }
            return WorldRegionInfo(
                regionId = if (fields[0] != 0L) name else null,
                isJapan = fields[1] != 0L,
                isOpenForGameplay = fields[2] != 0L,
                boundsWidth = fields[3],
                boundsHeight = fields[4],
                anchorLatitudeE7 = fields[5],
                anchorLongitudeE7 = fields[6],
                portalCount = fields[7].toInt(),
                neighbourCount = fields[8].toInt(),
            )
        }
    }
}

/** Decision 1283: a border portal of the world's region ([GameCoreNative.regionPortal]). */
data class RegionPortalInfo(
    val portalId: String,
    val toRegionId: String,
    val latitude: Double,
    val longitude: Double,
    val sceneX: Double,
    val sceneZ: Double,
    /** Degrees clockwise from north, for a train leaving the region through it. */
    val headingLeavingDegrees: Double,
    val handoverSpeedKmh: Double,
    val inTunnel: Boolean,
    val onMap: Boolean,
) {
    companion object {
        /** From [fields] and the `"id\u0000toRegion"` bytes; `null` for anything else. */
        fun from(fields: DoubleArray, names: ByteArray?): RegionPortalInfo? {
            if (names == null || fields.size < GameCoreNative.REGION_PORTAL_STRIDE) return null
            val split = names.indexOf(0.toByte())
            if (split <= 0) return null
            return RegionPortalInfo(
                portalId = names.copyOfRange(0, split).toString(Charsets.UTF_8),
                toRegionId = names.copyOfRange(split + 1, names.size).toString(Charsets.UTF_8),
                latitude = fields[0],
                longitude = fields[1],
                sceneX = fields[2],
                sceneZ = fields[3],
                headingLeavingDegrees = fields[4],
                handoverSpeedKmh = fields[5],
                inTunnel = fields[6] != 0.0,
                onMap = fields[7] != 0.0,
            )
        }
    }
}
