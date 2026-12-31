package io.github.a91453.railwaygame

/**
 * Decision 2507: the exploration missions ([ExplorationBounty], iOS's decision 1098) with what is
 * kept of them. iOS works them out of the game in play and the stamps alone; here a featured
 * station reached and a mission completed stay so on the device, on any map and in any game.
 */
internal object StationMissions {
    private val regions = mapOf(
        StationPassportRegion.TAIWAN to ExplorationBountyRegion.TAIWAN,
        StationPassportRegion.HONG_KONG to ExplorationBountyRegion.HONG_KONG,
        StationPassportRegion.KYUSHU_YAMAGUCHI to ExplorationBountyRegion.KYUSHU,
        StationPassportRegion.KANSAI to ExplorationBountyRegion.KANSAI,
        StationPassportRegion.ROVANIEMI to ExplorationBountyRegion.ROVANIEMI,
    )

    /** The country of the map GameCore calls [regionId], as [ExplorationBountyRegion.detect] asks for it; `null` for a made-up one. */
    fun countryCode(regionId: String?): String? = when (DistrictJournalPresenter.homeRegion(regionId)) {
        PassportRegionCode.TAIWAN -> "TW"
        PassportRegionCode.HONG_KONG -> "HK"
        PassportRegionCode.KYUSHU, PassportRegionCode.KANSAI -> "JP"
        PassportRegionCode.ROVANIEMI -> "FI"
        else -> null
    }

    /**
     * Every mission, those of the map in play first. A region's featured stations are looked for on
     * its own map and among its own stamps alone: Osaka's 住吉 is not Kobe's nor Fukuoka's.
     */
    fun progress(world: ExplorationBountyWorldSnapshot?, records: StationStampRecords): List<ExplorationBountyProgress> {
        val here = ExplorationBountyRegion.detect(world)
        val stamps = records.stamps.map { it.region to ExplorationBountyStamp(it.key, it.chinese, it.english, it.system) }
        // Counted by region too: two regions' stations of one name are two stamps.
        val all = stamps.map { (region, stamp) -> stamp.copy(key = "${region.rawValue}/${stamp.key}") }
        return ExplorationBounty.evaluate(world, all).map { live ->
            val mission = live.mission
            val held = records.missions[mission.id]
            val isDone = held?.completedAtEpochSec != null
            val featured = mission.requirement as? ExplorationBountyRequirement.Stations
                ?: return@map if (isDone) live.copy(completedCount = maxOf(live.completedCount, live.targetCount)) else live
            val own = ExplorationBounty.evaluate(
                mission, world.takeIf { mission.region == here }, stamps.mapNotNull { (region, stamp) -> stamp.takeIf { regions[region] == mission.region } },
            )
            val (reached, remaining) = featured.stops.partition { it.key in own.matchedStopKeys || it.key in held?.stops.orEmpty() }
            own.copy(
                completedCount = if (isDone) maxOf(reached.size, own.targetCount) else reached.size,
                matchedStopKeys = reached.map { it.key },
                remainingStops = remaining,
            )
        }
    }

    /** What is to be kept of the missions as they stand, those completed only now at [atEpochSec]. */
    fun reached(
        world: ExplorationBountyWorldSnapshot?,
        records: StationStampRecords,
        atEpochSec: Long,
    ): Map<String, StationMissionRecord> = progress(world, records).mapNotNull { mission ->
        val at = records.missions[mission.id]?.completedAtEpochSec ?: atEpochSec.takeIf { mission.isCompleted }
        val stops = mission.matchedStopKeys.toSet()
        if (at == null && stops.isEmpty()) null else mission.id to StationMissionRecord(stops, at)
    }.toMap()
}
