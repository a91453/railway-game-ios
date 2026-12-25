package io.github.a91453.railwaygame

/*
 * Decision 2110: the Android 1:1 port of iOS decision 1485
 * (`Sources/GamePresentation/ShinkansenFleetDepotSpec.swift`,
 * SHINKANSEN-FLEET-DEPOT-OPERATIONS-SPEC): the Tokaido, Sanyo and Kyushu
 * Shinkansen's formations, which section and which border portal each may run
 * through, the depots along Tokyo–Hakata (and Kyushu's two) with their track
 * groups, and the overnight stabling balance between the last trains in
 * (23:00–24:00) and the first out (06:00–07:00).
 *
 * Reuses [Map3DCorridorRegion] (from `Map3DCorridorLandscapeSpec.kt`) for
 * GameCore's `RegionID` and [StyleJson] (from `TrainMapStyleRewriter.kt`) for
 * pure-Kotlin JSON round-trip without `org.json`. Nothing here lays track,
 * sells a line, changes a timetable, a map pack, a save or GameCore.
 *
 * A track count with only one public source is [ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE];
 * one with none is [ShinkansenTrackCountSource.PENDING] and has no number.
 * Neither is guessed: a group whose length or count is unknown takes no train
 * in [ShinkansenFleetDepotSpec.assignOvernightStabling].
 *
 * Change iOS first: `ShinkansenFleetDepotSpecTest` reads the Swift source,
 * GameCore's `MultiRegionContracts.swift`, the `Map3D*.swift` model keys, and
 * `tools/japan-corridor/shinkansen_fleet_depot_spec.json` and holds every
 * table, enum, invariant, and hash lock to them.
 */

/** Looks up a [Map3DCorridorRegion] (GameCore `RegionID`) by its wire name. */
internal fun shinkansenRegionFromRaw(raw: String): Map3DCorridorRegion? =
    Map3DCorridorRegion.entries.firstOrNull { it.rawValue == raw }

/**
 * Snapshot of GameCore's `BorderPortalSpec` (`MultiRegionContracts.swift`,
 * decision 1245) for the Shinkansen corridor's offline portal checks.
 */
internal data class ShinkansenBorderPortalSpec(
    val id: String,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val systemIDs: List<String>,
    val handoverSpeedLimitKmh: Int,
)

/**
 * Snapshot of GameCore's `BorderPortalCatalog.japan`
 * (`Sources/GameCore/World/MultiRegionContracts.swift`), verified row by row
 * against Swift in `ShinkansenFleetDepotSpecTest`.
 */
internal object ShinkansenBorderPortalCatalog {
    val ALL: List<ShinkansenBorderPortalSpec> = listOf(
        ShinkansenBorderPortalSpec(
            id = "portal-kanmon",
            fromRegion = Map3DCorridorRegion.FUKUOKA,
            toRegion = Map3DCorridorRegion.JP_SANYO,
            systemIDs = listOf("sanyoshinkansen"),
            handoverSpeedLimitKmh = 300,
        ),
        ShinkansenBorderPortalSpec(
            id = "portal-sanyo-kansai",
            fromRegion = Map3DCorridorRegion.JP_SANYO,
            toRegion = Map3DCorridorRegion.JP_KANSAI,
            systemIDs = listOf("sanyoshinkansen"),
            handoverSpeedLimitKmh = 275,
        ),
        ShinkansenBorderPortalSpec(
            id = "portal-tokaido-central",
            fromRegion = Map3DCorridorRegion.JP_KANSAI,
            toRegion = Map3DCorridorRegion.JP_NAGOYA,
            systemIDs = listOf("tokaidoshinkansen"),
            handoverSpeedLimitKmh = 285,
        ),
        ShinkansenBorderPortalSpec(
            id = "portal-tokaido-east",
            fromRegion = Map3DCorridorRegion.JP_NAGOYA,
            toRegion = Map3DCorridorRegion.JP_TOKYO,
            systemIDs = listOf("tokaidoshinkansen"),
            handoverSpeedLimitKmh = 285,
        ),
        ShinkansenBorderPortalSpec(
            id = "portal-hokuriku-south",
            fromRegion = Map3DCorridorRegion.JP_KANSAI,
            toRegion = Map3DCorridorRegion.JP_HOKURIKU,
            systemIDs = listOf("hokurikushinkansen"),
            handoverSpeedLimitKmh = 260,
        ),
    )

    fun portal(id: String, inPortals: List<ShinkansenBorderPortalSpec> = ALL): ShinkansenBorderPortalSpec? =
        inPortals.firstOrNull { it.id == id }
}

/** The four Shinkansen sections the corridor joins, west of Tokyo. */
internal enum class ShinkansenCorridorSection(val rawValue: String) {
    TOKAIDO("tokaido"),
    SANYO("sanyo"),
    KYUSHU("kyushu"),
    NISHI_KYUSHU("nishiKyushu"),
    ;

    companion object {
        fun fromRaw(raw: String): ShinkansenCorridorSection? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** How long a platform a formation of [cars] cars needs. */
internal data class ShinkansenPlatformRequirement(
    val cars: Int,
    val meters: Int,
)

/**
 * One section: the regions it runs through, its top speed, how many cars its
 * platforms take and which formation lengths may run on it.
 */
internal data class ShinkansenSectionSpec(
    val id: ShinkansenCorridorSection,
    val nameJA: String,
    /** The game's system (`TrackGauge.ofRealLine`'s names). */
    val systemID: String,
    /** The network within [systemID], where the system has more than one. */
    val network: String?,
    val endsJA: List<String>,
    val regions: List<Map3DCorridorRegion>,
    val maxKmh: Int,
    /** How many cars its platforms are built for. */
    val platformCars: Int,
    /** The formation lengths it may run; the Tokaido's only sixteen. */
    val allowedCars: List<Int>,
    /** The `BorderPortalCatalog` portals on it. */
    val portalIDs: List<String>,
)

/** A formation's top speed on one section. */
internal data class ShinkansenSectionSpeed(
    val section: ShinkansenCorridorSection,
    val kmh: Int,
)

/**
 * Which 3D model draws a formation: one the game has, or one still to be made
 * (with the model drawn for it until then, if any).
 */
internal sealed interface ShinkansenModelAssignment {
    /** The key the game draws it with today. */
    val drawnKey: String?

    data class InGame(val key: String) : ShinkansenModelAssignment {
        override val drawnKey: String get() = key
    }

    data class PendingNewModel(
        val proposedKey: String,
        val standInKey: String?,
    ) : ShinkansenModelAssignment {
        override val drawnKey: String? get() = standInKey
    }
}

/** One formation of the corridor. */
internal data class ShinkansenFormationSpec(
    val id: String,
    val series: String,
    val cars: Int,
    /** From coupler to coupler, in tenths of a metre. */
    val lengthDecimetres: Int,
    val topKmh: Int,
    /**
     * The sections it may run on, each with its top speed there; any other
     * section is closed to it.
     */
    val speeds: List<ShinkansenSectionSpeed>,
    val services: List<String>,
    val operatorsJA: List<String>,
    val model: ShinkansenModelAssignment,
) {
    fun speed(on: ShinkansenCorridorSection): Int? = speeds.firstOrNull { it.section == on }?.kmh
}

/** A border portal of `BorderPortalCatalog` as the corridor uses it. */
internal data class ShinkansenPortalRule(
    val portalID: String,
    val section: ShinkansenCorridorSection,
    val fromRegion: Map3DCorridorRegion,
    val toRegion: Map3DCorridorRegion,
    val handoverKmh: Int,
)

/** What a depot's track group is for. */
internal enum class ShinkansenTrackGroupKind(val rawValue: String) {
    ARRIVAL_DEPARTURE("arrivalDeparture"),
    STABLING("stabling"),

    /** Inspection tracks: never counted for the night. */
    INSPECTION("inspection"),
    ;

    companion object {
        fun fromRaw(raw: String): ShinkansenTrackGroupKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Where a track count comes from. */
internal enum class ShinkansenTrackCountSource(val rawValue: String) {
    PUBLIC_SINGLE_SOURCE("public-single-source"),
    PENDING("pending"),
    ;

    companion object {
        fun fromRaw(raw: String): ShinkansenTrackCountSource? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** A group of a depot's tracks of one length and use. */
internal data class ShinkansenTrackGroup(
    val id: String,
    val kind: ShinkansenTrackGroupKind,
    /** The longest formation one track takes; `null` while unknown. */
    val maxCars: Int?,
    /** How many tracks; `null` while unknown. */
    val tracks: Int?,
    val trackNumbers: List<Int>?,
    val source: ShinkansenTrackCountSource,
) {
    /** It may hold a train overnight at all. */
    val holdsTrains: Boolean get() = kind != ShinkansenTrackGroupKind.INSPECTION

    /** Its length and count are both known: trains can be placed on it. */
    val isPlaceable: Boolean get() = holdsTrains && maxCars != null && tracks != null

    /** It takes [cars]-car sets but how many tracks it has is not known. */
    fun isPendingCapacity(forCars: Int): Boolean =
        holdsTrains && maxCars != null && tracks == null && forCars <= maxCars
}

/** One depot and its track groups. */
internal data class ShinkansenDepotSpec(
    val id: String,
    val nameJA: String,
    val operatorJA: String,
    val region: Map3DCorridorRegion,
    /**
     * The sections its trains come from: a formation closed to all of them is
     * never stabled here.
     */
    val sections: List<ShinkansenCorridorSection>,
    val accessJA: String,
    val trackGroups: List<ShinkansenTrackGroup>,
)

/** A number of sets of one formation. */
internal data class ShinkansenStablingDemand(
    val formationID: String,
    val sets: Int,
)

/** Sets of one formation placed on one track group. */
internal data class ShinkansenStablingAssignment(
    val formationID: String,
    val trackGroupID: String,
    val sets: Int,
)

/** Where a depot's sets spend the night, in the order they were placed. */
internal data class ShinkansenStablingPlan(
    val depotID: String,
    val assignments: List<ShinkansenStablingAssignment>,
)

/** Why sets could not be placed. */
internal sealed interface ShinkansenStablingError {
    data class UnknownDepot(val depotID: String) : ShinkansenStablingError
    data class UnknownFormation(val formationID: String) : ShinkansenStablingError
    data class InvalidDemand(val formationID: String, val sets: Int) : ShinkansenStablingError
    data class FormationNotServed(val formationID: String, val depotID: String) : ShinkansenStablingError

    /** Every known track that takes the formation is full. */
    data class InsufficientCapacity(val formationID: String, val unplacedSets: Int) : ShinkansenStablingError

    /** The known tracks are full, but a group that takes it has no count yet. */
    data class CapacityPending(val formationID: String, val unplacedSets: Int) : ShinkansenStablingError
}

/** Outcome of [ShinkansenFleetDepotSpec.assignOvernightStabling]. */
internal sealed interface ShinkansenStablingResult {
    data class Success(val plan: ShinkansenStablingPlan) : ShinkansenStablingResult
    data class Failure(val error: ShinkansenStablingError) : ShinkansenStablingResult

    fun getOrThrow(): ShinkansenStablingPlan = when (this) {
        is Success -> plan
        is Failure -> throw IllegalStateException("Stabling failed: $error")
    }
}

/** Tracks a depot needs for sets of [cars] cars. */
internal data class ShinkansenTrackNeed(
    val cars: Int,
    val tracks: Int,
)

/** What the contract expects of a depot's night. */
internal enum class ShinkansenBalanceExpectation(val rawValue: String) {
    BALANCED("balanced"),
    PENDING("pending"),
    ;

    companion object {
        fun fromRaw(raw: String): ShinkansenBalanceExpectation? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * The sets one depot takes in at the end of the day and sends out at its start
 * (the game's own baseline, not the real operating count).
 */
internal data class ShinkansenOvernightBalance(
    val depotID: String,
    val expected: ShinkansenBalanceExpectation,
    val lastInbound: List<ShinkansenStablingDemand>,
    val firstOutbound: List<ShinkansenStablingDemand>,
)

/** What a depot's night comes to. */
internal sealed interface ShinkansenBalanceOutcome {
    /** Swift-style lowercase enum case description used by invariant diagnostics. */
    val swiftDescription: String

    data class Balanced(val plan: ShinkansenStablingPlan) : ShinkansenBalanceOutcome {
        override val swiftDescription: String get() = "balanced($plan)"
    }

    /**
     * Not decidable until the depot's track counts are known; it needs at least
     * these tracks.
     */
    data class Pending(val requiredMinimumTracks: List<ShinkansenTrackNeed>) : ShinkansenBalanceOutcome {
        override val swiftDescription: String get() = "pending(requiredMinimumTracks: $requiredMinimumTracks)"
    }

    /** The sets in and the sets out differ for this formation. */
    data class NotConserved(val formationID: String) : ShinkansenBalanceOutcome {
        override val swiftDescription: String get() = "notConserved(formationID: \"$formationID\")"
    }

    data class Failed(val error: ShinkansenStablingError) : ShinkansenBalanceOutcome {
        override val swiftDescription: String get() = "failed($error)"
    }
}

/** A window of the day, in minutes after midnight (`endMinute` may be 1440). */
internal data class ShinkansenServiceWindow(
    val startMinute: Int,
    val endMinute: Int,
)

/** Something the contract leaves open. */
internal data class ShinkansenPendingItem(
    val id: String,
    val scope: String,
)

/**
 * Decision 1485's contract: formations, sections, portals, depots and the
 * overnight balance, with the checks that hold them together.
 */
internal data class ShinkansenFleetDepotSpec(
    val gaugeMillimetres: Int,
    val platformRequirements: List<ShinkansenPlatformRequirement>,
    val tokaidoUniformCars: Int,
    val sections: List<ShinkansenSectionSpec>,
    val formations: List<ShinkansenFormationSpec>,
    val portals: List<ShinkansenPortalRule>,
    val depots: List<ShinkansenDepotSpec>,
    val lastInboundWindow: ShinkansenServiceWindow,
    val firstOutboundWindow: ShinkansenServiceWindow,
    val overnight: List<ShinkansenOvernightBalance>,
    val pendingItems: List<ShinkansenPendingItem>,
) {
    // Lookups

    fun section(id: ShinkansenCorridorSection): ShinkansenSectionSpec? =
        sections.firstOrNull { it.id == id }

    fun formation(id: String): ShinkansenFormationSpec? =
        formations.firstOrNull { it.id == id }

    fun depot(id: String): ShinkansenDepotSpec? =
        depots.firstOrNull { it.id == id }

    /** The track group named [id] and its depot. */
    fun trackGroup(id: String): Pair<ShinkansenDepotSpec, ShinkansenTrackGroup>? {
        for (depot in depots) {
            val group = depot.trackGroups.firstOrNull { it.id == id }
            if (group != null) return depot to group
        }
        return null
    }

    // Running

    /**
     * The formation may run on [section]: the section is listed for it and
     * takes its length.
     */
    fun canOperate(formationID: String, onSection: ShinkansenCorridorSection): Boolean {
        val formation = formation(formationID) ?: return false
        val spec = section(onSection) ?: return false
        if (formation.speed(onSection) == null) return false
        return formation.cars in spec.allowedCars && formation.cars <= spec.platformCars
    }

    /** The formation may run somewhere in [region]. */
    fun canOperate(formationID: String, inRegion: Map3DCorridorRegion): Boolean =
        maxSpeedKmh(formationID, inRegion) != null

    /**
     * Its top speed in [region]: the fastest of the sections there it may run
     * on, `null` when it may run on none.
     */
    fun maxSpeedKmh(formationID: String, inRegion: Map3DCorridorRegion): Int? {
        val formation = formation(formationID) ?: return null
        return sections
            .filter { inRegion in it.regions && canOperate(formationID, onSection = it.id) }
            .mapNotNull { formation.speed(it.id) }
            .maxOrNull()
    }

    /** The formation may pass the `BorderPortalCatalog` portal [portalID]. */
    fun canCross(
        formationID: String,
        portalID: String,
        portalCatalog: List<ShinkansenBorderPortalSpec> = ShinkansenBorderPortalCatalog.ALL,
    ): Boolean = handoverSpeedKmh(formationID, portalID, portalCatalog) != null

    /**
     * How fast it passes the portal: its own top speed on the portal's section,
     * no faster than the portal's handover limit; `null` when it may not pass.
     */
    fun handoverSpeedKmh(
        formationID: String,
        portalID: String,
        portalCatalog: List<ShinkansenBorderPortalSpec> = ShinkansenBorderPortalCatalog.ALL,
    ): Int? {
        val portal = ShinkansenBorderPortalCatalog.portal(portalID, portalCatalog) ?: return null
        val rule = portals.firstOrNull { it.portalID == portalID } ?: return null
        val section = section(rule.section) ?: return null
        if (section.systemID !in portal.systemIDs) return null
        if (portal.fromRegion !in section.regions || portal.toRegion !in section.regions) return null
        if (!canOperate(formationID, onSection = rule.section)) return null
        val kmh = formation(formationID)?.speed(rule.section) ?: return null
        return minOf(kmh, portal.handoverSpeedLimitKmh)
    }

    // Stabling

    /** The depot takes the formation at all: it runs on one of the depot's sections. */
    fun serves(depot: ShinkansenDepotSpec, formationID: String): Boolean =
        depot.sections.any { canOperate(formationID, onSection = it) }

    /**
     * The formation may spend the night on the track group [groupID]: the group
     * holds trains, its length is known and long enough, and its depot serves
     * the formation.
     */
    fun canStable(formationID: String, inTrackGroup: String): Boolean {
        val formation = formation(formationID) ?: return false
        val (depot, group) = trackGroup(inTrackGroup) ?: return false
        val maxCars = group.maxCars ?: return false
        if (!group.holdsTrains) return false
        return formation.cars <= maxCars && serves(depot, formationID)
    }

    /**
     * Places the sets on the depot's tracks, one set a track: the longest
     * formations first; each set on the shortest group that takes it (eight-car
     * sets on eight-car tracks before borrowing sixteen-car ones), groups of
     * one length in their order. A set never goes on a shorter track, on an
     * inspection track or on a group whose length or count is unknown.
     */
    fun assignOvernightStabling(
        demands: List<ShinkansenStablingDemand>,
        depotID: String,
    ): ShinkansenStablingResult {
        val depot = depot(depotID)
            ?: return ShinkansenStablingResult.Failure(ShinkansenStablingError.UnknownDepot(depotID))
        val sized = ArrayList<Pair<ShinkansenStablingDemand, Int>>(demands.size)
        for (demand in demands) {
            val formation = formation(demand.formationID)
                ?: return ShinkansenStablingResult.Failure(ShinkansenStablingError.UnknownFormation(demand.formationID))
            if (demand.sets < 0) {
                return ShinkansenStablingResult.Failure(
                    ShinkansenStablingError.InvalidDemand(demand.formationID, demand.sets),
                )
            }
            if (!serves(depot, demand.formationID)) {
                return ShinkansenStablingResult.Failure(
                    ShinkansenStablingError.FormationNotServed(demand.formationID, depotID),
                )
            }
            sized.add(demand to formation.cars)
        }
        // Stable sort: longest first, the given order within one length.
        val ordered = sized.withIndex()
            .sortedWith(compareByDescending<IndexedValue<Pair<ShinkansenStablingDemand, Int>>> { it.value.second }.thenBy { it.index })
            .map { it.value }
        val placeable = depot.trackGroups.withIndex()
            .filter { it.value.isPlaceable }
            .sortedWith(compareBy<IndexedValue<ShinkansenTrackGroup>> { it.value.maxCars ?: 0 }.thenBy { it.index })
            .map { it.value }
        val free = IntArray(placeable.size) { placeable[it].tracks ?: 0 }
        val assignments = ArrayList<ShinkansenStablingAssignment>()
        for ((demand, cars) in ordered) {
            var remaining = demand.sets
            for ((index, group) in placeable.withIndex()) {
                if (remaining <= 0 || cars > (group.maxCars ?: 0)) continue
                val taken = minOf(remaining, free[index])
                if (taken <= 0) continue
                free[index] -= taken
                remaining -= taken
                assignments.add(
                    ShinkansenStablingAssignment(
                        formationID = demand.formationID,
                        trackGroupID = group.id,
                        sets = taken,
                    ),
                )
            }
            if (remaining > 0) {
                val pending = depot.trackGroups.any { it.isPendingCapacity(forCars = cars) }
                val error = if (pending) {
                    ShinkansenStablingError.CapacityPending(demand.formationID, remaining)
                } else {
                    ShinkansenStablingError.InsufficientCapacity(demand.formationID, remaining)
                }
                return ShinkansenStablingResult.Failure(error)
            }
        }
        return ShinkansenStablingResult.Success(ShinkansenStablingPlan(depotID = depotID, assignments = assignments))
    }

    /** The tracks [demands] need, by length, longest first. */
    fun requiredMinimumTracks(demands: List<ShinkansenStablingDemand>): List<ShinkansenTrackNeed> {
        val byCars = LinkedHashMap<Int, Int>()
        for (demand in demands) {
            val cars = formation(demand.formationID)?.cars ?: continue
            byCars[cars] = (byCars[cars] ?: 0) + demand.sets
        }
        return byCars.keys.sortedDescending().mapNotNull { cars ->
            val tracks = byCars[cars] ?: 0
            if (tracks > 0) ShinkansenTrackNeed(cars = cars, tracks = tracks) else null
        }
    }

    /**
     * The depot's night: every formation's sets in equal its sets out, and the
     * morning's sets fit its tracks.
     */
    fun balance(night: ShinkansenOvernightBalance): ShinkansenBalanceOutcome {
        fun totals(demands: List<ShinkansenStablingDemand>): Map<String, Int> {
            val map = LinkedHashMap<String, Int>()
            for (d in demands) map[d.formationID] = (map[d.formationID] ?: 0) + d.sets
            return map
        }
        val inbound = totals(night.lastInbound)
        val outbound = totals(night.firstOutbound)
        val ids = (night.lastInbound + night.firstOutbound).map { it.formationID }
        for (id in ids) {
            if ((inbound[id] ?: 0) != (outbound[id] ?: 0)) {
                return ShinkansenBalanceOutcome.NotConserved(id)
            }
        }
        return when (val result = assignOvernightStabling(night.firstOutbound, night.depotID)) {
            is ShinkansenStablingResult.Success -> ShinkansenBalanceOutcome.Balanced(result.plan)
            is ShinkansenStablingResult.Failure -> when (result.error) {
                is ShinkansenStablingError.CapacityPending ->
                    ShinkansenBalanceOutcome.Pending(requiredMinimumTracks(night.firstOutbound))
                else -> ShinkansenBalanceOutcome.Failed(result.error)
            }
        }
    }

    // Invariants

    /** What is wrong with the contract; empty when nothing is. */
    fun validateAllInvariants(
        portalCatalog: List<ShinkansenBorderPortalSpec> = ShinkansenBorderPortalCatalog.ALL,
    ): List<String> {
        val problems = ArrayList<String>()
        fun unique(names: List<String>, what: String) {
            val seen = HashSet<String>()
            for (name in names) {
                if (!seen.add(name)) problems.add("$what $name appears twice")
            }
        }
        unique(sections.map { it.id.rawValue }, "section")
        unique(formations.map { it.id }, "formation")
        unique(depots.map { it.id }, "depot")
        unique(depots.flatMap { it.trackGroups }.map { it.id }, "track group")
        unique(portals.map { it.portalID }, "portal")
        unique(pendingItems.map { it.id }, "pending item")
        if (gaugeMillimetres != 1435) problems.add("gauge $gaugeMillimetres is not 1435")

        // Sections.
        for (id in ShinkansenCorridorSection.entries) {
            if (section(id) == null) problems.add("section ${id.rawValue} is missing")
        }
        for (section in sections) {
            if (section.regions.isEmpty()) problems.add("${section.id.rawValue} has no region")
            val wrong = section.allowedCars.firstOrNull { it > section.platformCars }
            if (wrong != null) {
                problems.add("${section.id.rawValue} allows $wrong cars on ${section.platformCars}-car platforms")
            }
            if (platformRequirements.none { it.cars == section.platformCars }) {
                problems.add("${section.id.rawValue}: no platform length for ${section.platformCars} cars")
            }
            for (portalID in section.portalIDs) {
                if (portals.none { it.portalID == portalID && it.section == section.id }) {
                    problems.add("${section.id.rawValue} lists $portalID without a rule")
                }
            }
        }
        val tokaido = section(ShinkansenCorridorSection.TOKAIDO)
        if (tokaido != null && tokaido.allowedCars != listOf(tokaidoUniformCars)) {
            problems.add("tokaido must run only $tokaidoUniformCars-car sets, allows ${tokaido.allowedCars}")
        }

        // Formations.
        for (formation in formations) {
            val name = formation.id
            val requirement = platformRequirements.firstOrNull { it.cars == formation.cars }
            if (requirement != null) {
                if (formation.lengthDecimetres > requirement.meters * 10) {
                    problems.add("$name is longer than its ${requirement.meters} m platform")
                }
            } else {
                problems.add("$name: no platform length for ${formation.cars} cars")
            }
            if (formation.speeds.isEmpty()) problems.add("$name runs on no section")
            unique(formation.speeds.map { "$name/${it.section.rawValue}" }, "speed")
            for (speed in formation.speeds) {
                val section = section(speed.section) ?: continue
                if (speed.kmh > formation.topKmh) problems.add("$name over its top speed on ${speed.section.rawValue}")
                if (speed.kmh > section.maxKmh) {
                    problems.add("$name over ${speed.section.rawValue}'s ${section.maxKmh} km/h")
                }
                if (!canOperate(name, onSection = speed.section)) {
                    problems.add("$name is listed on ${speed.section.rawValue} but does not fit it")
                }
            }
            when (val model = formation.model) {
                is ShinkansenModelAssignment.InGame -> {
                    if (model.key !in KNOWN_MODEL_KEYS) problems.add("$name: no model ${model.key}")
                }
                is ShinkansenModelAssignment.PendingNewModel -> {
                    if (model.proposedKey in KNOWN_MODEL_KEYS) problems.add("$name: ${model.proposedKey} already exists")
                    val standIn = model.standInKey
                    if (standIn != null && standIn !in KNOWN_MODEL_KEYS) problems.add("$name: no stand-in $standIn")
                    if (pendingItems.none { it.scope == name }) problems.add("$name: model not in pendingItems")
                }
            }
            if (formation.cars != tokaidoUniformCars && canOperate(name, onSection = ShinkansenCorridorSection.TOKAIDO)) {
                problems.add("$name (${formation.cars} cars) may run on the Tokaido")
            }
            if (depots.none { depot -> depot.trackGroups.any { canStable(name, inTrackGroup = it.id) } }) {
                problems.add("$name has no depot track that takes it")
            }
        }

        // Portals, against GameCore's catalog.
        for (rule in portals) {
            val portal = ShinkansenBorderPortalCatalog.portal(rule.portalID, portalCatalog)
            if (portal == null) {
                problems.add("${rule.portalID} is not in BorderPortalCatalog")
                continue
            }
            if (portal.fromRegion != rule.fromRegion || portal.toRegion != rule.toRegion) {
                problems.add("${rule.portalID} joins other regions in BorderPortalCatalog")
            }
            if (portal.handoverSpeedLimitKmh != rule.handoverKmh) {
                problems.add("${rule.portalID} hands over at ${portal.handoverSpeedLimitKmh} km/h in BorderPortalCatalog")
            }
            val section = section(rule.section)
            if (section != null) {
                if (section.systemID !in portal.systemIDs) {
                    problems.add("${rule.portalID} is not on ${section.systemID}")
                }
                if (rule.fromRegion !in section.regions || rule.toRegion !in section.regions) {
                    problems.add("${rule.portalID} leaves ${rule.section.rawValue}'s regions")
                }
                if (rule.portalID !in section.portalIDs) {
                    problems.add("${rule.section.rawValue} does not list ${rule.portalID}")
                }
            }
        }
        val systems = sections.map { it.systemID }.toSet()
        for (portal in portalCatalog) {
            if (portal.systemIDs.any { it in systems } && portals.none { it.portalID == portal.id }) {
                problems.add("${portal.id} has no rule")
            }
        }

        // Depots.
        val regions = CORRIDOR_REGIONS.toSet()
        for (region in CORRIDOR_REGIONS) {
            if (depots.none { it.region == region }) problems.add("${region.rawValue} has no depot")
        }
        for (depot in depots) {
            if (depot.region !in regions) problems.add("${depot.id} is outside the corridor")
            if (depot.sections.none { section(it)?.regions?.contains(depot.region) == true }) {
                problems.add("${depot.id} is in ${depot.region.rawValue}, off its sections")
            }
            val longest = depot.sections.mapNotNull { section(it)?.platformCars }.maxOrNull() ?: 0
            for (group in depot.trackGroups) {
                if (group.maxCars != null && group.maxCars > longest) {
                    problems.add("${group.id} takes ${group.maxCars} cars, longer than its sections run")
                }
                if (group.trackNumbers != null && group.trackNumbers.size != group.tracks) {
                    problems.add("${group.id} numbers ${group.trackNumbers.size} tracks, counts ${group.tracks?.toString() ?: "none"}")
                }
                if ((group.tracks == null) != (group.source == ShinkansenTrackCountSource.PENDING)) {
                    problems.add("${group.id}: a count must be pending exactly when it is unknown")
                }
                if (group.holdsTrains && (group.maxCars == null || group.tracks == null) &&
                    pendingItems.none { it.scope == group.id }
                ) {
                    problems.add("${group.id} is unknown but not in pendingItems")
                }
            }
        }

        // The night.
        if (lastInboundWindow.startMinute !in 0..1440 ||
            lastInboundWindow.endMinute > 1440 ||
            lastInboundWindow.startMinute >= lastInboundWindow.endMinute ||
            firstOutboundWindow.startMinute >= firstOutboundWindow.endMinute ||
            firstOutboundWindow.endMinute > lastInboundWindow.startMinute
        ) {
            problems.add("the last-in and first-out windows are out of order")
        }
        unique(overnight.map { it.depotID }, "overnight depot")
        for (night in overnight) {
            if (depot(night.depotID) == null) {
                problems.add("overnight names no depot ${night.depotID}")
                continue
            }
            val outcome = balance(night)
            val ok = (outcome is ShinkansenBalanceOutcome.Balanced && night.expected == ShinkansenBalanceExpectation.BALANCED) ||
                (outcome is ShinkansenBalanceOutcome.Pending && night.expected == ShinkansenBalanceExpectation.PENDING)
            if (!ok) {
                problems.add("${night.depotID} is ${outcome.swiftDescription}, expected ${night.expected.rawValue}")
            }
        }
        return problems
    }

    /** Deterministic sorted-key JSON encoding (reuses [StyleJson]). */
    fun encodeToJson(): String = StyleJson.write(toJsonMap())

    private fun toJsonMap(): Map<String, Any?> = sortedObj(
        "depots" to depots.map { depot ->
            sortedObj(
                "accessJA" to depot.accessJA,
                "id" to depot.id,
                "nameJA" to depot.nameJA,
                "operatorJA" to depot.operatorJA,
                "region" to depot.region.rawValue,
                "sections" to depot.sections.map { it.rawValue },
                "trackGroups" to depot.trackGroups.map { g ->
                    sortedObj(
                        "id" to g.id,
                        "kind" to g.kind.rawValue,
                        "maxCars" to g.maxCars,
                        "source" to g.source.rawValue,
                        "trackNumbers" to g.trackNumbers,
                        "tracks" to g.tracks,
                    )
                },
            )
        },
        "firstOutboundWindow" to sortedObj(
            "endMinute" to firstOutboundWindow.endMinute,
            "startMinute" to firstOutboundWindow.startMinute,
        ),
        "formations" to formations.map { f ->
            sortedObj(
                "cars" to f.cars,
                "id" to f.id,
                "lengthDecimetres" to f.lengthDecimetres,
                "model" to when (val m = f.model) {
                    is ShinkansenModelAssignment.InGame -> sortedObj("inGame" to sortedObj("key" to m.key))
                    is ShinkansenModelAssignment.PendingNewModel -> sortedObj(
                        "pendingNewModel" to sortedObj("proposedKey" to m.proposedKey, "standInKey" to m.standInKey),
                    )
                },
                "operatorsJA" to f.operatorsJA,
                "series" to f.series,
                "services" to f.services,
                "speeds" to f.speeds.map { sortedObj("kmh" to it.kmh, "section" to it.section.rawValue) },
                "topKmh" to f.topKmh,
            )
        },
        "gaugeMillimetres" to gaugeMillimetres,
        "lastInboundWindow" to sortedObj(
            "endMinute" to lastInboundWindow.endMinute,
            "startMinute" to lastInboundWindow.startMinute,
        ),
        "overnight" to overnight.map { n ->
            sortedObj(
                "depotID" to n.depotID,
                "expected" to n.expected.rawValue,
                "firstOutbound" to n.firstOutbound.map { sortedObj("formationID" to it.formationID, "sets" to it.sets) },
                "lastInbound" to n.lastInbound.map { sortedObj("formationID" to it.formationID, "sets" to it.sets) },
            )
        },
        "pendingItems" to pendingItems.map { sortedObj("id" to it.id, "scope" to it.scope) },
        "platformRequirements" to platformRequirements.map { sortedObj("cars" to it.cars, "meters" to it.meters) },
        "portals" to portals.map { p ->
            sortedObj(
                "fromRegion" to p.fromRegion.rawValue,
                "handoverKmh" to p.handoverKmh,
                "portalID" to p.portalID,
                "section" to p.section.rawValue,
                "toRegion" to p.toRegion.rawValue,
            )
        },
        "sections" to sections.map { s ->
            sortedObj(
                "allowedCars" to s.allowedCars,
                "endsJA" to s.endsJA,
                "id" to s.id.rawValue,
                "maxKmh" to s.maxKmh,
                "nameJA" to s.nameJA,
                "network" to s.network,
                "platformCars" to s.platformCars,
                "portalIDs" to s.portalIDs,
                "regions" to s.regions.map { it.rawValue },
                "systemID" to s.systemID,
            )
        },
        "tokaidoUniformCars" to tokaidoUniformCars,
    )

    companion object {
        /** Every 3D model key the contract may name as drawn today. */
        val KNOWN_MODEL_KEYS: Set<String> = setOf(
            "n700s",
            "n700a",
            "kyushuN700",
            "shinkansen500",
            "n700sKamome",
            "kyushu800",
            "series700",
        )

        /** The regions of the corridor. */
        val CORRIDOR_REGIONS: List<Map3DCorridorRegion> = listOf(
            Map3DCorridorRegion.JP_TOKYO,
            Map3DCorridorRegion.JP_NAGOYA,
            Map3DCorridorRegion.JP_KANSAI,
            Map3DCorridorRegion.JP_SANYO,
            Map3DCorridorRegion.FUKUOKA,
        )

        /** Decision 1485's contract, as `tools/japan-corridor/shinkansen_fleet_depot_spec.json` has it. */
        val STANDARD: ShinkansenFleetDepotSpec = ShinkansenFleetDepotSpec(
            gaugeMillimetres = 1435,
            platformRequirements = listOf(
                ShinkansenPlatformRequirement(6, 160),
                ShinkansenPlatformRequirement(8, 210),
                ShinkansenPlatformRequirement(16, 410),
            ),
            tokaidoUniformCars = 16,
            sections = listOf(
                ShinkansenSectionSpec(
                    id = ShinkansenCorridorSection.TOKAIDO,
                    nameJA = "東海道新幹線",
                    systemID = "tokaidoshinkansen",
                    network = null,
                    endsJA = listOf("東京", "新大阪"),
                    regions = listOf(
                        Map3DCorridorRegion.JP_TOKYO,
                        Map3DCorridorRegion.JP_NAGOYA,
                        Map3DCorridorRegion.JP_KANSAI,
                    ),
                    maxKmh = 285,
                    platformCars = 16,
                    allowedCars = listOf(16),
                    portalIDs = listOf("portal-tokaido-east", "portal-tokaido-central"),
                ),
                ShinkansenSectionSpec(
                    id = ShinkansenCorridorSection.SANYO,
                    nameJA = "山陽新幹線",
                    systemID = "sanyoshinkansen",
                    network = null,
                    endsJA = listOf("新大阪", "博多"),
                    regions = listOf(
                        Map3DCorridorRegion.JP_KANSAI,
                        Map3DCorridorRegion.JP_SANYO,
                        Map3DCorridorRegion.FUKUOKA,
                    ),
                    maxKmh = 300,
                    platformCars = 16,
                    allowedCars = listOf(8, 16),
                    portalIDs = listOf("portal-sanyo-kansai", "portal-kanmon"),
                ),
                ShinkansenSectionSpec(
                    id = ShinkansenCorridorSection.KYUSHU,
                    nameJA = "九州新幹線（鹿児島ルート）",
                    systemID = "kyushushinkansen",
                    network = "KS",
                    endsJA = listOf("博多", "鹿児島中央"),
                    regions = listOf(Map3DCorridorRegion.FUKUOKA),
                    maxKmh = 260,
                    platformCars = 8,
                    allowedCars = listOf(6, 8),
                    portalIDs = emptyList(),
                ),
                ShinkansenSectionSpec(
                    id = ShinkansenCorridorSection.NISHI_KYUSHU,
                    nameJA = "西九州新幹線",
                    systemID = "kyushushinkansen",
                    network = "NK",
                    endsJA = listOf("武雄温泉", "長崎"),
                    regions = listOf(Map3DCorridorRegion.FUKUOKA),
                    maxKmh = 260,
                    platformCars = 6,
                    allowedCars = listOf(6),
                    portalIDs = emptyList(),
                ),
            ),
            formations = listOf(
                ShinkansenFormationSpec(
                    id = "n700s-16",
                    series = "N700S",
                    cars = 16,
                    lengthDecimetres = 4047,
                    topKmh = 300,
                    speeds = listOf(
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.TOKAIDO, 285),
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.SANYO, 300),
                    ),
                    services = listOf("のぞみ", "ひかり", "こだま"),
                    operatorsJA = listOf("JR東海", "JR西日本"),
                    model = ShinkansenModelAssignment.InGame(key = "n700s"),
                ),
                ShinkansenFormationSpec(
                    id = "n700a-16",
                    series = "N700A",
                    cars = 16,
                    lengthDecimetres = 4047,
                    topKmh = 300,
                    speeds = listOf(
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.TOKAIDO, 285),
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.SANYO, 300),
                    ),
                    services = listOf("のぞみ", "ひかり", "こだま"),
                    operatorsJA = listOf("JR東海", "JR西日本"),
                    model = ShinkansenModelAssignment.InGame(key = "n700a"),
                ),
                ShinkansenFormationSpec(
                    id = "n700-7000-8000",
                    series = "N700 7000/8000",
                    cars = 8,
                    lengthDecimetres = 2047,
                    topKmh = 300,
                    speeds = listOf(
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.SANYO, 300),
                        ShinkansenSectionSpeed(ShinkansenCorridorSection.KYUSHU, 260),
                    ),
                    services = listOf("みずほ", "さくら", "つばめ"),
                    operatorsJA = listOf("JR西日本", "JR九州"),
                    model = ShinkansenModelAssignment.InGame(key = "kyushuN700"),
                ),
                ShinkansenFormationSpec(
                    id = "700-7000",
                    series = "700 7000",
                    cars = 8,
                    lengthDecimetres = 2047,
                    topKmh = 285,
                    speeds = listOf(ShinkansenSectionSpeed(ShinkansenCorridorSection.SANYO, 285)),
                    services = listOf("ひかりレールスター", "こだま"),
                    operatorsJA = listOf("JR西日本"),
                    model = ShinkansenModelAssignment.PendingNewModel(
                        proposedKey = "series700RailStar",
                        standInKey = "series700",
                    ),
                ),
                ShinkansenFormationSpec(
                    id = "500-v",
                    series = "500 V",
                    cars = 8,
                    lengthDecimetres = 2040,
                    topKmh = 285,
                    speeds = listOf(ShinkansenSectionSpeed(ShinkansenCorridorSection.SANYO, 285)),
                    services = listOf("こだま"),
                    operatorsJA = listOf("JR西日本"),
                    model = ShinkansenModelAssignment.InGame(key = "shinkansen500"),
                ),
                ShinkansenFormationSpec(
                    id = "n700s-8000-kamome",
                    series = "N700S 8000",
                    cars = 6,
                    lengthDecimetres = 1547,
                    topKmh = 260,
                    speeds = listOf(ShinkansenSectionSpeed(ShinkansenCorridorSection.NISHI_KYUSHU, 260)),
                    services = listOf("かもめ"),
                    operatorsJA = listOf("JR九州"),
                    model = ShinkansenModelAssignment.InGame(key = "n700sKamome"),
                ),
                ShinkansenFormationSpec(
                    id = "800-6",
                    series = "800",
                    cars = 6,
                    lengthDecimetres = 1547,
                    topKmh = 260,
                    speeds = listOf(ShinkansenSectionSpeed(ShinkansenCorridorSection.KYUSHU, 260)),
                    services = listOf("つばめ"),
                    operatorsJA = listOf("JR九州"),
                    model = ShinkansenModelAssignment.InGame(key = "kyushu800"),
                ),
            ),
            portals = listOf(
                ShinkansenPortalRule(
                    portalID = "portal-tokaido-east",
                    section = ShinkansenCorridorSection.TOKAIDO,
                    fromRegion = Map3DCorridorRegion.JP_NAGOYA,
                    toRegion = Map3DCorridorRegion.JP_TOKYO,
                    handoverKmh = 285,
                ),
                ShinkansenPortalRule(
                    portalID = "portal-tokaido-central",
                    section = ShinkansenCorridorSection.TOKAIDO,
                    fromRegion = Map3DCorridorRegion.JP_KANSAI,
                    toRegion = Map3DCorridorRegion.JP_NAGOYA,
                    handoverKmh = 285,
                ),
                ShinkansenPortalRule(
                    portalID = "portal-sanyo-kansai",
                    section = ShinkansenCorridorSection.SANYO,
                    fromRegion = Map3DCorridorRegion.JP_SANYO,
                    toRegion = Map3DCorridorRegion.JP_KANSAI,
                    handoverKmh = 275,
                ),
                ShinkansenPortalRule(
                    portalID = "portal-kanmon",
                    section = ShinkansenCorridorSection.SANYO,
                    fromRegion = Map3DCorridorRegion.FUKUOKA,
                    toRegion = Map3DCorridorRegion.JP_SANYO,
                    handoverKmh = 300,
                ),
            ),
            depots = listOf(
                ShinkansenDepotSpec(
                    id = "oi",
                    nameJA = "東京仕業検査車両所（大井車両基地）",
                    operatorJA = "JR東海",
                    region = Map3DCorridorRegion.JP_TOKYO,
                    sections = listOf(ShinkansenCorridorSection.TOKAIDO),
                    accessJA = "品川以南自本線分岐的回送線",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "oi-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = 16,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "nagoya-hibitsu",
                    nameJA = "名古屋車両所（日比津）",
                    operatorJA = "JR東海",
                    region = Map3DCorridorRegion.JP_NAGOYA,
                    sections = listOf(ShinkansenCorridorSection.TOKAIDO),
                    accessJA = "名古屋駅西側的回送線",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "nagoya-hibitsu-arrival",
                            kind = ShinkansenTrackGroupKind.ARRIVAL_DEPARTURE,
                            maxCars = 16,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "torikai",
                    nameJA = "鳥飼車両基地（大阪仕業検査車両所）",
                    operatorJA = "JR東海",
                    region = Map3DCorridorRegion.JP_KANSAI,
                    sections = listOf(ShinkansenCorridorSection.TOKAIDO),
                    accessJA = "新大阪駅東側的回送線",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "torikai-arrival",
                            kind = ShinkansenTrackGroupKind.ARRIVAL_DEPARTURE,
                            maxCars = 16,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                        ShinkansenTrackGroup(
                            id = "torikai-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = 16,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "okayama",
                    nameJA = "博多総合車両所 岡山支所",
                    operatorJA = "JR西日本",
                    region = Map3DCorridorRegion.JP_SANYO,
                    sections = listOf(ShinkansenCorridorSection.SANYO),
                    accessJA = "岡山駅西側（北長瀬）",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "okayama-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = null,
                            tracks = 14,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                        ShinkansenTrackGroup(
                            id = "okayama-inspection",
                            kind = ShinkansenTrackGroupKind.INSPECTION,
                            maxCars = null,
                            tracks = 2,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "hiroshima",
                    nameJA = "博多総合車両所 広島支所",
                    operatorJA = "JR西日本",
                    region = Map3DCorridorRegion.JP_SANYO,
                    sections = listOf(ShinkansenCorridorSection.SANYO),
                    accessJA = "広島駅東側（矢賀）分岐的單線入出庫線",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "hiroshima-arrival-8",
                            kind = ShinkansenTrackGroupKind.ARRIVAL_DEPARTURE,
                            maxCars = 8,
                            tracks = 6,
                            trackNumbers = listOf(12, 13, 14, 15, 16, 17),
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                        ShinkansenTrackGroup(
                            id = "hiroshima-arrival-16",
                            kind = ShinkansenTrackGroupKind.ARRIVAL_DEPARTURE,
                            maxCars = 16,
                            tracks = 3,
                            trackNumbers = listOf(18, 19, 20),
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                        ShinkansenTrackGroup(
                            id = "hiroshima-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = null,
                            tracks = 8,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                        ShinkansenTrackGroup(
                            id = "hiroshima-inspection",
                            kind = ShinkansenTrackGroupKind.INSPECTION,
                            maxCars = null,
                            tracks = 2,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "hakata",
                    nameJA = "博多総合車両所（本所）",
                    operatorJA = "JR西日本",
                    region = Map3DCorridorRegion.FUKUOKA,
                    sections = listOf(ShinkansenCorridorSection.SANYO),
                    accessJA = "博多南線（博多駅經回送線，所內設博多南駅）",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "hakata-arrival",
                            kind = ShinkansenTrackGroupKind.ARRIVAL_DEPARTURE,
                            maxCars = 16,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "kumamoto",
                    nameJA = "熊本総合車両所",
                    operatorJA = "JR九州",
                    region = Map3DCorridorRegion.FUKUOKA,
                    sections = listOf(ShinkansenCorridorSection.KYUSHU),
                    accessJA = "熊本駅以南",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "kumamoto-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = 8,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
                ShinkansenDepotSpec(
                    id = "omura",
                    nameJA = "大村車両基地",
                    operatorJA = "JR九州",
                    region = Map3DCorridorRegion.FUKUOKA,
                    sections = listOf(ShinkansenCorridorSection.NISHI_KYUSHU),
                    accessJA = "新大村駅附近",
                    trackGroups = listOf(
                        ShinkansenTrackGroup(
                            id = "omura-stabling",
                            kind = ShinkansenTrackGroupKind.STABLING,
                            maxCars = 6,
                            tracks = null,
                            trackNumbers = null,
                            source = ShinkansenTrackCountSource.PENDING,
                        ),
                    ),
                ),
            ),
            lastInboundWindow = ShinkansenServiceWindow(startMinute = 1380, endMinute = 1440),
            firstOutboundWindow = ShinkansenServiceWindow(startMinute = 360, endMinute = 420),
            overnight = listOf(
                ShinkansenOvernightBalance(
                    depotID = "oi",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(ShinkansenStablingDemand("n700s-16", 4), ShinkansenStablingDemand("n700a-16", 2)),
                    firstOutbound = listOf(ShinkansenStablingDemand("n700s-16", 4), ShinkansenStablingDemand("n700a-16", 2)),
                ),
                ShinkansenOvernightBalance(
                    depotID = "nagoya-hibitsu",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(ShinkansenStablingDemand("n700s-16", 1), ShinkansenStablingDemand("n700a-16", 1)),
                    firstOutbound = listOf(ShinkansenStablingDemand("n700s-16", 1), ShinkansenStablingDemand("n700a-16", 1)),
                ),
                ShinkansenOvernightBalance(
                    depotID = "torikai",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(ShinkansenStablingDemand("n700s-16", 2), ShinkansenStablingDemand("n700a-16", 1)),
                    firstOutbound = listOf(ShinkansenStablingDemand("n700s-16", 2), ShinkansenStablingDemand("n700a-16", 1)),
                ),
                ShinkansenOvernightBalance(
                    depotID = "hiroshima",
                    expected = ShinkansenBalanceExpectation.BALANCED,
                    lastInbound = listOf(
                        ShinkansenStablingDemand("n700s-16", 1),
                        ShinkansenStablingDemand("n700a-16", 1),
                        ShinkansenStablingDemand("n700-7000-8000", 2),
                        ShinkansenStablingDemand("700-7000", 3),
                        ShinkansenStablingDemand("500-v", 2),
                    ),
                    firstOutbound = listOf(
                        ShinkansenStablingDemand("n700s-16", 1),
                        ShinkansenStablingDemand("n700a-16", 1),
                        ShinkansenStablingDemand("n700-7000-8000", 2),
                        ShinkansenStablingDemand("700-7000", 3),
                        ShinkansenStablingDemand("500-v", 2),
                    ),
                ),
                ShinkansenOvernightBalance(
                    depotID = "hakata",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(
                        ShinkansenStablingDemand("n700s-16", 2),
                        ShinkansenStablingDemand("n700-7000-8000", 3),
                    ),
                    firstOutbound = listOf(
                        ShinkansenStablingDemand("n700s-16", 2),
                        ShinkansenStablingDemand("n700-7000-8000", 3),
                    ),
                ),
                ShinkansenOvernightBalance(
                    depotID = "kumamoto",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(
                        ShinkansenStablingDemand("n700-7000-8000", 2),
                        ShinkansenStablingDemand("800-6", 2),
                    ),
                    firstOutbound = listOf(
                        ShinkansenStablingDemand("n700-7000-8000", 2),
                        ShinkansenStablingDemand("800-6", 2),
                    ),
                ),
                ShinkansenOvernightBalance(
                    depotID = "omura",
                    expected = ShinkansenBalanceExpectation.PENDING,
                    lastInbound = listOf(ShinkansenStablingDemand("n700s-8000-kamome", 2)),
                    firstOutbound = listOf(ShinkansenStablingDemand("n700s-8000-kamome", 2)),
                ),
            ),
            pendingItems = listOf(
                ShinkansenPendingItem(id = "depot-oi-tracks", scope = "oi-stabling"),
                ShinkansenPendingItem(id = "depot-nagoya-hibitsu-tracks", scope = "nagoya-hibitsu-arrival"),
                ShinkansenPendingItem(id = "depot-torikai-tracks", scope = "torikai-arrival"),
                ShinkansenPendingItem(id = "depot-torikai-stabling-tracks", scope = "torikai-stabling"),
                ShinkansenPendingItem(id = "depot-hakata-tracks", scope = "hakata-arrival"),
                ShinkansenPendingItem(id = "depot-kumamoto-tracks", scope = "kumamoto-stabling"),
                ShinkansenPendingItem(id = "depot-omura-tracks", scope = "omura-stabling"),
                ShinkansenPendingItem(id = "depot-okayama-length-split", scope = "okayama-stabling"),
                ShinkansenPendingItem(id = "depot-okayama-second-source", scope = "okayama"),
                ShinkansenPendingItem(id = "depot-hiroshima-second-source", scope = "hiroshima"),
                ShinkansenPendingItem(id = "depot-hiroshima-stabling-length", scope = "hiroshima-stabling"),
                ShinkansenPendingItem(id = "shin-osaka-jr-west-overnight", scope = "jp-kansai"),
                ShinkansenPendingItem(id = "nishi-kyushu-platform-length", scope = "nishiKyushu"),
                ShinkansenPendingItem(id = "model-700-7000", scope = "700-7000"),
                ShinkansenPendingItem(id = "overnight-baseline", scope = "overnight"),
                ShinkansenPendingItem(id = "regions-not-open", scope = "jp-tokyo jp-nagoya jp-kansai jp-sanyo"),
            ),
        )

        /** Decodes a [ShinkansenFleetDepotSpec] produced by [encodeToJson]. */
        fun decodeFromJson(json: String): ShinkansenFleetDepotSpec {
            val root = shinkansenObj(StyleJson.parse(json), "ShinkansenFleetDepotSpec")

            fun parseSectionId(raw: String): ShinkansenCorridorSection =
                ShinkansenCorridorSection.fromRaw(raw) ?: throw IllegalArgumentException("Unknown section: $raw")

            fun parseRegion(raw: String): Map3DCorridorRegion =
                shinkansenRegionFromRaw(raw) ?: throw IllegalArgumentException("Unknown region: $raw")

            fun parseDemands(list: List<Any?>): List<ShinkansenStablingDemand> = list.map { entry ->
                val map = shinkansenObj(entry, "ShinkansenStablingDemand")
                ShinkansenStablingDemand(shinkansenStr(map, "formationID"), shinkansenInt(map, "sets"))
            }

            return ShinkansenFleetDepotSpec(
                gaugeMillimetres = shinkansenInt(root, "gaugeMillimetres"),
                platformRequirements = shinkansenList(root, "platformRequirements").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenPlatformRequirement")
                    ShinkansenPlatformRequirement(shinkansenInt(map, "cars"), shinkansenInt(map, "meters"))
                },
                tokaidoUniformCars = shinkansenInt(root, "tokaidoUniformCars"),
                sections = shinkansenList(root, "sections").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenSectionSpec")
                    ShinkansenSectionSpec(
                        id = parseSectionId(shinkansenStr(map, "id")),
                        nameJA = shinkansenStr(map, "nameJA"),
                        systemID = shinkansenStr(map, "systemID"),
                        network = shinkansenOptStr(map, "network"),
                        endsJA = shinkansenStrList(map, "endsJA"),
                        regions = shinkansenStrList(map, "regions").map(::parseRegion),
                        maxKmh = shinkansenInt(map, "maxKmh"),
                        platformCars = shinkansenInt(map, "platformCars"),
                        allowedCars = shinkansenIntList(map, "allowedCars"),
                        portalIDs = shinkansenStrList(map, "portalIDs"),
                    )
                },
                formations = shinkansenList(root, "formations").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenFormationSpec")
                    val modelMap = shinkansenObj(map["model"], "ShinkansenModelAssignment")
                    val model = when {
                        "inGame" in modelMap -> {
                            val inner = shinkansenObj(modelMap["inGame"], "inGame")
                            ShinkansenModelAssignment.InGame(shinkansenStr(inner, "key"))
                        }
                        "pendingNewModel" in modelMap -> {
                            val inner = shinkansenObj(modelMap["pendingNewModel"], "pendingNewModel")
                            ShinkansenModelAssignment.PendingNewModel(
                                proposedKey = shinkansenStr(inner, "proposedKey"),
                                standInKey = shinkansenOptStr(inner, "standInKey"),
                            )
                        }
                        else -> throw IllegalArgumentException("Unknown model assignment: $modelMap")
                    }
                    ShinkansenFormationSpec(
                        id = shinkansenStr(map, "id"),
                        series = shinkansenStr(map, "series"),
                        cars = shinkansenInt(map, "cars"),
                        lengthDecimetres = shinkansenInt(map, "lengthDecimetres"),
                        topKmh = shinkansenInt(map, "topKmh"),
                        speeds = shinkansenList(map, "speeds").map { sp ->
                            val sm = shinkansenObj(sp, "ShinkansenSectionSpeed")
                            ShinkansenSectionSpeed(parseSectionId(shinkansenStr(sm, "section")), shinkansenInt(sm, "kmh"))
                        },
                        services = shinkansenStrList(map, "services"),
                        operatorsJA = shinkansenStrList(map, "operatorsJA"),
                        model = model,
                    )
                },
                portals = shinkansenList(root, "portals").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenPortalRule")
                    ShinkansenPortalRule(
                        portalID = shinkansenStr(map, "portalID"),
                        section = parseSectionId(shinkansenStr(map, "section")),
                        fromRegion = parseRegion(shinkansenStr(map, "fromRegion")),
                        toRegion = parseRegion(shinkansenStr(map, "toRegion")),
                        handoverKmh = shinkansenInt(map, "handoverKmh"),
                    )
                },
                depots = shinkansenList(root, "depots").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenDepotSpec")
                    ShinkansenDepotSpec(
                        id = shinkansenStr(map, "id"),
                        nameJA = shinkansenStr(map, "nameJA"),
                        operatorJA = shinkansenStr(map, "operatorJA"),
                        region = parseRegion(shinkansenStr(map, "region")),
                        sections = shinkansenStrList(map, "sections").map(::parseSectionId),
                        accessJA = shinkansenStr(map, "accessJA"),
                        trackGroups = shinkansenList(map, "trackGroups").map { g ->
                            val gm = shinkansenObj(g, "ShinkansenTrackGroup")
                            val kindRaw = shinkansenStr(gm, "kind")
                            val sourceRaw = shinkansenStr(gm, "source")
                            ShinkansenTrackGroup(
                                id = shinkansenStr(gm, "id"),
                                kind = ShinkansenTrackGroupKind.fromRaw(kindRaw)
                                    ?: throw IllegalArgumentException("Unknown kind: $kindRaw"),
                                maxCars = shinkansenOptInt(gm, "maxCars"),
                                tracks = shinkansenOptInt(gm, "tracks"),
                                trackNumbers = shinkansenOptIntList(gm, "trackNumbers"),
                                source = ShinkansenTrackCountSource.fromRaw(sourceRaw)
                                    ?: throw IllegalArgumentException("Unknown source: $sourceRaw"),
                            )
                        },
                    )
                },
                lastInboundWindow = shinkansenObj(root["lastInboundWindow"], "lastInboundWindow").let {
                    ShinkansenServiceWindow(shinkansenInt(it, "startMinute"), shinkansenInt(it, "endMinute"))
                },
                firstOutboundWindow = shinkansenObj(root["firstOutboundWindow"], "firstOutboundWindow").let {
                    ShinkansenServiceWindow(shinkansenInt(it, "startMinute"), shinkansenInt(it, "endMinute"))
                },
                overnight = shinkansenList(root, "overnight").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenOvernightBalance")
                    val expRaw = shinkansenStr(map, "expected")
                    ShinkansenOvernightBalance(
                        depotID = shinkansenStr(map, "depotID"),
                        expected = ShinkansenBalanceExpectation.fromRaw(expRaw)
                            ?: throw IllegalArgumentException("Unknown expectation: $expRaw"),
                        lastInbound = parseDemands(shinkansenList(map, "lastInbound")),
                        firstOutbound = parseDemands(shinkansenList(map, "firstOutbound")),
                    )
                },
                pendingItems = shinkansenList(root, "pendingItems").map { entry ->
                    val map = shinkansenObj(entry, "ShinkansenPendingItem")
                    ShinkansenPendingItem(shinkansenStr(map, "id"), shinkansenStr(map, "scope"))
                },
            )
        }

        fun encodePlanToJson(plan: ShinkansenStablingPlan): String = StyleJson.write(planToMap(plan))

        fun decodePlanFromJson(json: String): ShinkansenStablingPlan =
            mapToPlan(shinkansenObj(StyleJson.parse(json), "ShinkansenStablingPlan"))

        fun encodeOutcomesToJson(outcomes: List<ShinkansenBalanceOutcome>): String =
            StyleJson.write(outcomes.map(::outcomeToMap))

        fun decodeOutcomesFromJson(json: String): List<ShinkansenBalanceOutcome> {
            val list = StyleJson.parse(json) as? List<*>
                ?: throw IllegalArgumentException("Expected JSON array for outcomes")
            return list.map { mapToOutcome(shinkansenObj(it, "ShinkansenBalanceOutcome")) }
        }

        private fun planToMap(plan: ShinkansenStablingPlan): Map<String, Any?> = sortedObj(
            "assignments" to plan.assignments.map { a ->
                sortedObj("formationID" to a.formationID, "sets" to a.sets, "trackGroupID" to a.trackGroupID)
            },
            "depotID" to plan.depotID,
        )

        private fun mapToPlan(map: Map<String, Any?>): ShinkansenStablingPlan = ShinkansenStablingPlan(
            depotID = shinkansenStr(map, "depotID"),
            assignments = shinkansenList(map, "assignments").map { entry ->
                val am = shinkansenObj(entry, "ShinkansenStablingAssignment")
                ShinkansenStablingAssignment(
                    formationID = shinkansenStr(am, "formationID"),
                    trackGroupID = shinkansenStr(am, "trackGroupID"),
                    sets = shinkansenInt(am, "sets"),
                )
            },
        )

        private fun errorToMap(error: ShinkansenStablingError): Map<String, Any?> = when (error) {
            is ShinkansenStablingError.UnknownDepot -> sortedObj("unknownDepot" to sortedObj("depotID" to error.depotID))
            is ShinkansenStablingError.UnknownFormation ->
                sortedObj("unknownFormation" to sortedObj("formationID" to error.formationID))
            is ShinkansenStablingError.InvalidDemand ->
                sortedObj("invalidDemand" to sortedObj("formationID" to error.formationID, "sets" to error.sets))
            is ShinkansenStablingError.FormationNotServed ->
                sortedObj("formationNotServed" to sortedObj("depotID" to error.depotID, "formationID" to error.formationID))
            is ShinkansenStablingError.InsufficientCapacity ->
                sortedObj(
                    "insufficientCapacity" to sortedObj(
                        "formationID" to error.formationID,
                        "unplacedSets" to error.unplacedSets,
                    ),
                )
            is ShinkansenStablingError.CapacityPending ->
                sortedObj(
                    "capacityPending" to sortedObj(
                        "formationID" to error.formationID,
                        "unplacedSets" to error.unplacedSets,
                    ),
                )
        }

        private fun mapToError(map: Map<String, Any?>): ShinkansenStablingError = when {
            "unknownDepot" in map -> {
                val inner = shinkansenObj(map["unknownDepot"], "unknownDepot")
                ShinkansenStablingError.UnknownDepot(shinkansenStr(inner, "depotID"))
            }
            "unknownFormation" in map -> {
                val inner = shinkansenObj(map["unknownFormation"], "unknownFormation")
                ShinkansenStablingError.UnknownFormation(shinkansenStr(inner, "formationID"))
            }
            "invalidDemand" in map -> {
                val inner = shinkansenObj(map["invalidDemand"], "invalidDemand")
                ShinkansenStablingError.InvalidDemand(shinkansenStr(inner, "formationID"), shinkansenInt(inner, "sets"))
            }
            "formationNotServed" in map -> {
                val inner = shinkansenObj(map["formationNotServed"], "formationNotServed")
                ShinkansenStablingError.FormationNotServed(
                    shinkansenStr(inner, "formationID"),
                    shinkansenStr(inner, "depotID"),
                )
            }
            "insufficientCapacity" in map -> {
                val inner = shinkansenObj(map["insufficientCapacity"], "insufficientCapacity")
                ShinkansenStablingError.InsufficientCapacity(
                    shinkansenStr(inner, "formationID"),
                    shinkansenInt(inner, "unplacedSets"),
                )
            }
            "capacityPending" in map -> {
                val inner = shinkansenObj(map["capacityPending"], "capacityPending")
                ShinkansenStablingError.CapacityPending(
                    shinkansenStr(inner, "formationID"),
                    shinkansenInt(inner, "unplacedSets"),
                )
            }
            else -> throw IllegalArgumentException("Unknown ShinkansenStablingError: $map")
        }

        private fun outcomeToMap(outcome: ShinkansenBalanceOutcome): Map<String, Any?> = when (outcome) {
            is ShinkansenBalanceOutcome.Balanced -> sortedObj("balanced" to sortedObj("_0" to planToMap(outcome.plan)))
            is ShinkansenBalanceOutcome.Pending -> sortedObj(
                "pending" to sortedObj(
                    "requiredMinimumTracks" to outcome.requiredMinimumTracks.map {
                        sortedObj("cars" to it.cars, "tracks" to it.tracks)
                    },
                ),
            )
            is ShinkansenBalanceOutcome.NotConserved ->
                sortedObj("notConserved" to sortedObj("formationID" to outcome.formationID))
            is ShinkansenBalanceOutcome.Failed -> sortedObj("failed" to sortedObj("_0" to errorToMap(outcome.error)))
        }

        private fun mapToOutcome(map: Map<String, Any?>): ShinkansenBalanceOutcome = when {
            "balanced" in map -> {
                val inner = shinkansenObj(map["balanced"], "balanced")
                ShinkansenBalanceOutcome.Balanced(mapToPlan(shinkansenObj(inner["_0"], "balanced._0")))
            }
            "pending" in map -> {
                val inner = shinkansenObj(map["pending"], "pending")
                ShinkansenBalanceOutcome.Pending(
                    shinkansenList(inner, "requiredMinimumTracks").map { entry ->
                        val nm = shinkansenObj(entry, "ShinkansenTrackNeed")
                        ShinkansenTrackNeed(shinkansenInt(nm, "cars"), shinkansenInt(nm, "tracks"))
                    },
                )
            }
            "notConserved" in map -> {
                val inner = shinkansenObj(map["notConserved"], "notConserved")
                ShinkansenBalanceOutcome.NotConserved(shinkansenStr(inner, "formationID"))
            }
            "failed" in map -> {
                val inner = shinkansenObj(map["failed"], "failed")
                ShinkansenBalanceOutcome.Failed(mapToError(shinkansenObj(inner["_0"], "failed._0")))
            }
            else -> throw IllegalArgumentException("Unknown ShinkansenBalanceOutcome: $map")
        }
    }
}

// StyleJson helpers (private to this file).

private fun sortedObj(vararg entries: Pair<String, Any?>): Map<String, Any?> {
    val map = LinkedHashMap<String, Any?>(entries.size)
    for ((k, v) in entries.sortedBy { it.first }) map[k] = v
    return map
}

@Suppress("UNCHECKED_CAST")
private fun shinkansenObj(value: Any?, label: String): Map<String, Any?> =
    value as? Map<String, Any?> ?: throw IllegalArgumentException("Expected JSON object for $label")

private fun shinkansenList(obj: Map<String, Any?>, key: String): List<Any?> =
    obj[key] as? List<*> ?: throw IllegalArgumentException("Expected JSON array for $key")

private fun shinkansenStr(obj: Map<String, Any?>, key: String): String =
    obj[key] as? String ?: throw IllegalArgumentException("Expected JSON string for $key")

private fun shinkansenOptStr(obj: Map<String, Any?>, key: String): String? =
    obj[key]?.let { it as? String ?: throw IllegalArgumentException("Expected optional JSON string for $key") }

private fun shinkansenStrList(obj: Map<String, Any?>, key: String): List<String> =
    shinkansenList(obj, key).map { it as? String ?: throw IllegalArgumentException("Expected string in $key") }

private fun shinkansenIntValue(value: Any?, label: String): Int = when (value) {
    is StyleJsonNumber -> value.text.toIntOrNull()
    is Number -> value.toInt()
    else -> null
} ?: throw IllegalArgumentException("Expected Int for $label")

private fun shinkansenInt(obj: Map<String, Any?>, key: String): Int =
    shinkansenIntValue(obj[key], key)

private fun shinkansenOptInt(obj: Map<String, Any?>, key: String): Int? =
    obj[key]?.let { shinkansenIntValue(it, key) }

private fun shinkansenIntList(obj: Map<String, Any?>, key: String): List<Int> =
    shinkansenList(obj, key).map { shinkansenIntValue(it, key) }

private fun shinkansenOptIntList(obj: Map<String, Any?>, key: String): List<Int>? =
    obj[key]?.let { raw ->
        val list = raw as? List<*> ?: throw IllegalArgumentException("Expected optional int list for $key")
        list.map { shinkansenIntValue(it, key) }
    }
