package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2142 (iOS decision 139): the city's demand valves for homes, shops
 * and workplaces. A 1:1 port of GameCore's `City/CityDemand.swift`.
 *
 * A city keeps the mix it started with (shop jobs and work jobs per million
 * residents). When it drifts from that mix, the use it is short of is in
 * demand and the one it has too much of is not, scaled by `GAIN` (10×) in
 * thousandths from -1000 to 1000.
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as immutable inputs and returns as new values. GameCore remains the
 * one authority for a world's state; nothing in the app reads this yet.
 * Where Swift traps on integer overflow this throws [ArithmeticException].
 * Change iOS first: the tests read the Swift sources directly.
 */

/**
 * What a cell of land is used for (iOS `LandUse`, decisions 72 and 91).
 * Kept under its exact iOS raw names for JSON interoperability.
 */
internal enum class CityLandUse(override val rawValue: String) : MultiRegionRawValue {
    /** Homes. */
    RESIDENTIAL("residential"),

    /** Shops. */
    COMMERCIAL("commercial"),

    /** Offices. */
    OFFICE("office"),

    /** Factories and warehouses: jobs, commuting as offices do. */
    INDUSTRIAL("industrial"),

    /** Schools, hospitals and public offices. */
    CIVIC("civic"),

    /** Sights, resorts and amusements. */
    LEISURE("leisure"),

    /** Farms: a few homes and jobs spread thin. */
    AGRICULTURAL("agricultural"),

    /** Parks: no one lives or works there, and land round them is worth more. */
    PARK("park"),
}

/** A cell of land's place: its row and column, ordered by row then column (iOS `CellPosition`). */
internal data class CityCellPosition(
    val row: Int,
    val column: Int,
) : Comparable<CityCellPosition> {
    override fun compareTo(other: CityCellPosition): Int =
        if (row != other.row) row.compareTo(other.row) else column.compareTo(other.column)
}

/** One cell of land with residents and/or jobs, or a park (iOS `LandCell`). */
internal data class CityLandCell(
    val row: Int,
    val column: Int,
    val use: CityLandUse,
    val residents: Long,
    val jobs: Long,
    val coverage: Long? = null,
) {
    val position: CityCellPosition get() = CityCellPosition(row = row, column = column)

    /** This cell with [residents], [jobs], and optionally [use], keeping [coverage]. */
    fun with(use: CityLandUse? = null, residents: Long, jobs: Long): CityLandCell = CityLandCell(
        row = row,
        column = column,
        use = use ?: this.use,
        residents = residents,
        jobs = jobs,
        coverage = coverage,
    )
}

/**
 * A city's mix: its shop jobs and its jobs in work for every million residents
 * (iOS `CityMix`, decision 139).
 */
internal data class CityMix(
    val shopJobs: Long,
    val workJobs: Long,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "shopJobs" to MultiRegionJson.number(shopJobs),
        "workJobs" to MultiRegionJson.number(workJobs),
    )

    companion object {
        /**
         * Decodes a mix, refusing a negative count or one past
         * [CityDemand.MAXIMUM_MIX].
         */
        fun fromJson(json: JsonValue): CityMix {
            val members = MultiRegionJsonObject(json)
            val shopJobs = members.long("shopJobs")
            val workJobs = members.long("workJobs")
            if (shopJobs !in 0L..CityDemand.MAXIMUM_MIX || workJobs !in 0L..CityDemand.MAXIMUM_MIX) {
                throw MultiRegionDecodingException("A city's mix is out of range.")
            }
            return CityMix(shopJobs = shopJobs, workJobs = workJobs)
        }

        /**
         * [cells]'s mix: its shop jobs (the jobs of homes, shops and parks) and
         * its jobs in work (offices, factories and farms), each times a million
         * over its residents; `null` for land with no one living on it.
         */
        fun of(cells: List<CityLandCell>): CityMix? {
            var residents = 0L
            var shops = 0L
            var work = 0L
            for (cell in cells) {
                residents = Math.addExact(residents, cell.residents)
                when (CityDemand.Kind.of(cell.use)) {
                    CityDemand.Kind.SHOPS -> shops = Math.addExact(shops, cell.jobs)
                    CityDemand.Kind.WORK -> work = Math.addExact(work, cell.jobs)
                    CityDemand.Kind.HOMES, null -> Unit
                }
            }
            if (residents <= 0L) return null
            return CityMix(
                shopJobs = minOf(CityDemand.MAXIMUM_MIX, Math.multiplyExact(shops, CityDemand.PER_RESIDENTS) / residents),
                workJobs = minOf(CityDemand.MAXIMUM_MIX, Math.multiplyExact(work, CityDemand.PER_RESIDENTS) / residents),
            )
        }
    }
}

/** The city's demand (iOS `CityDemand`, decision 139): the mix it keeps, once it has one. */
internal data class CityDemand(
    /** The mix the city keeps, or `null` until its land had residents. */
    val baseline: CityMix? = null,
) : MultiRegionEncodable {
    /** The three kinds the valves are for. */
    enum class Kind {
        HOMES,
        SHOPS,
        WORK,
        ;

        companion object {
            /**
             * The kind of a cell of [use], for its jobs: homes, shops and parks
             * hold shop jobs; offices, factories and farms hold work. Schools,
             * public offices and sights have none.
             */
            fun of(use: CityLandUse): Kind? = when (use) {
                CityLandUse.RESIDENTIAL, CityLandUse.COMMERCIAL, CityLandUse.PARK -> SHOPS
                CityLandUse.OFFICE, CityLandUse.INDUSTRIAL, CityLandUse.AGRICULTURAL -> WORK
                CityLandUse.CIVIC, CityLandUse.LEISURE -> null
            }
        }
    }

    /** The demand for each kind, in thousandths from -1000 to 1000. */
    data class Levels(
        val homes: Long,
        val shops: Long,
        val work: Long,
    ) {
        /** The demand for [kind]. */
        operator fun get(kind: Kind): Long = when (kind) {
            Kind.HOMES -> homes
            Kind.SHOPS -> shops
            Kind.WORK -> work
        }

        /**
         * The demand for what a cell of [use] is built for: homes for homes,
         * shops for shops and offices and factories for work; `null` for the
         * uses the valves leave alone.
         */
        fun level(of: CityLandUse): Long? = when (of) {
            CityLandUse.RESIDENTIAL -> homes
            CityLandUse.COMMERCIAL -> shops
            CityLandUse.OFFICE, CityLandUse.INDUSTRIAL -> work
            CityLandUse.AGRICULTURAL, CityLandUse.CIVIC, CityLandUse.LEISURE, CityLandUse.PARK -> null
        }

        companion object {
            val NONE = Levels(homes = 0L, shops = 0L, work = 0L)
        }
    }

    /** The demand of a city whose mix is [now]: none without a baseline or residents. */
    fun levels(now: CityMix?): Levels {
        val base = baseline ?: return Levels.NONE
        if (now == null) return Levels.NONE
        fun drift(wanted: Long, actual: Long): Long {
            val larger = maxOf(wanted, actual)
            if (larger <= 0L) return 0L
            val diff = Math.subtractExact(wanted, actual)
            val numerator = Math.multiplyExact(Math.multiplyExact(GAIN, 1_000L), diff)
            return maxOf(-1_000L, minOf(1_000L, numerator / larger))
        }
        return Levels(
            homes = drift(Math.addExact(now.shopJobs, now.workJobs), Math.addExact(base.shopJobs, base.workJobs)),
            shops = drift(base.shopJobs, now.shopJobs),
            work = drift(base.workJobs, now.workJobs),
        )
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "baseline" to baseline?.toJson(),
    )

    companion object {
        /** The mixes are per this many residents. */
        const val PER_RESIDENTS: Long = 1_000_000L

        /**
         * The largest mix: a million jobs of each kind a resident, far past any
         * city; [CityMix.of] stops there, and a save holds no more.
         */
        const val MAXIMUM_MIX: Long = 1_000_000L * PER_RESIDENTS

        /** How many times its drift a demand is: a tenth too few is full demand. */
        const val GAIN: Long = 10L

        /**
         * [amount] as a demand of [level] scales it: times `1000 + level`
         * thousandths, rounded half up.
         */
        fun scaled(amount: Long, by: Long): Long =
            Math.addExact(Math.multiplyExact(amount, Math.addExact(1_000L, by)), 500L) / 1_000L

        fun fromJson(json: JsonValue): CityDemand {
            val members = MultiRegionJsonObject(json)
            val baseline = members.optional("baseline")?.let(CityMix::fromJson)
            return CityDemand(baseline = baseline)
        }
    }
}

/** Pure-value counterparts of `GameWorld`'s city demand commands, queries and derivation rules. */
internal object CityDemandEngine {
    /**
     * Turns the city's demand on or off (decision 139). On, the city keeps the
     * mix [land] has now, or with no one living on it yet, waits for the first
     * midnight with residents; off, returns `null`. No-op if already in the
     * requested state.
     */
    fun setCityDemand(current: CityDemand?, enabled: Boolean, land: List<CityLandCell>): CityDemand? {
        if (enabled == (current != null)) return current
        return if (enabled) CityDemand(baseline = CityMix.of(land)) else null
    }

    /** The city's demand for homes, shops and work now: none with valves off or before a baseline exists. */
    fun cityDemandLevels(demand: CityDemand?, land: List<CityLandCell>): CityDemand.Levels {
        if (demand == null) return CityDemand.Levels.NONE
        return demand.levels(now = CityMix.of(land))
    }

    /**
     * Takes [land]'s mix as the city's when it has none yet and the land has
     * residents (decision 139), or, with [replacing], whenever the land was
     * replaced.
     */
    fun settleCityMix(current: CityDemand?, land: List<CityLandCell>, replacing: Boolean = false): CityDemand? {
        if (current == null || (!replacing && current.baseline != null)) return current
        return current.copy(baseline = CityMix.of(land))
    }

    /**
     * Counts [fresh], land read in on demand (decision 88), in the mix kept:
     * reading land in is not the city growing, so the land already read, where
     * [overResidents] live, keeps the demand it had. Each kind's jobs kept for
     * those residents and the fresh land's jobs, for a million of everyone, at
     * most [CityDemand.MAXIMUM_MIX].
     */
    fun keepCityMix(current: CityDemand?, fresh: List<CityLandCell>, overResidents: Long): CityDemand? {
        val baseline = current?.baseline ?: return current
        var people = overResidents
        var shops = 0L
        var work = 0L
        for (cell in fresh) {
            people = Math.addExact(people, cell.residents)
            when (CityDemand.Kind.of(cell.use)) {
                CityDemand.Kind.SHOPS -> shops = Math.addExact(shops, cell.jobs)
                CityDemand.Kind.WORK -> work = Math.addExact(work, cell.jobs)
                CityDemand.Kind.HOMES, null -> Unit
            }
        }
        if (!(people > overResidents || shops > 0L || work > 0L) || people <= 0L) return current
        val per = CityDemand.PER_RESIDENTS
        val bigPer = BigInteger.valueOf(per)
        val bigResidents = BigInteger.valueOf(overResidents)
        val bigPeople = BigInteger.valueOf(people)
        // Jobs and mixes stay inside signed 64-bit integers, but intermediate
        // products require 128-bit full width, matching Swift's
        // `multipliedFullWidth` / `dividingFullWidth`.
        fun mix(keeping: Long, adding: Long): Long {
            val keptJobs = BigInteger.valueOf(keeping).multiply(bigResidents).divide(bigPer).longValueExact()
            val total = Math.addExact(keptJobs, adding)
            if (total / people >= CityDemand.MAXIMUM_MIX / per) return CityDemand.MAXIMUM_MIX
            return BigInteger.valueOf(total).multiply(bigPer).divide(bigPeople).longValueExact()
        }
        return current.copy(
            baseline = CityMix(
                shopJobs = mix(keeping = baseline.shopJobs, adding = shops),
                workJobs = mix(keeping = baseline.workJobs, adding = work),
            ),
        )
    }
}
