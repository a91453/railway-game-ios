package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2040: the Android copy of iOS's decision 1508 engine
 * (Sources/GamePresentation/Map3DNightTunnelFacadeEngine.swift): the same
 * integers from the same inputs, bit for bit. No floating point, no state, no
 * random number. An input out of range is refused, never clamped.
 *
 * What a frame would ask again and again makes no garbage: a tier, a point's or
 * a car's immersion, and a whole train through trainLightInto. A facade is
 * hashed without building its text, and makes its one result.
 */

/** Why an input is refused. Nothing is clamped silently. */
internal enum class Map3DNightTunnelFacadeError(val rawValue: String) {
    AMBIENT_OUT_OF_RANGE("ambientOutOfRange"),
    PREVIOUS_TIER_OUT_OF_RANGE("previousTierOutOfRange"),
    PATH_LENGTH_OUT_OF_RANGE("pathLengthOutOfRange"),
    TUNNEL_INTERVAL_INVALID("tunnelIntervalInvalid"),
    POSITION_OUT_OF_RANGE("positionOutOfRange"),
    CONSIST_INVALID("consistInvalid"),
    REGION_UNKNOWN("regionUnknown"),
    COORDINATE_OUT_OF_RANGE("coordinateOutOfRange"),
    FLOORS_OUT_OF_RANGE("floorsOutOfRange"),
    FOOTPRINT_OUT_OF_RANGE("footprintOutOfRange"),
    BUDGET_NEGATIVE("budgetNegative"),
    CASE_INPUT_MALFORMED("caseInputMalformed"),
}

/** Swift throws the error itself; here it travels in this. */
internal class Map3DNightTunnelFacadeException(val error: Map3DNightTunnelFacadeError) :
    IllegalArgumentException(error.rawValue)

/** One tunnel along a path, `[start, end)` millimetres. */
internal data class Map3DNightTunnelFacadeTunnelInterval(val startMillimetres: Int, val endMillimetres: Int)

/** A tunnel's mouth; [entersTunnel] when the tunnel lies at larger positions. */
internal data class Map3DNightTunnelFacadePortal(val position: Int, val entersTunnel: Boolean)

/**
 * A path with its tunnels, checked when made. A tunnel that starts at 0 or ends
 * at the path's end has no portal there.
 */
internal class Map3DNightTunnelFacadeTrackPath(
    val lengthMillimetres: Int,
    tunnels: List<Map3DNightTunnelFacadeTunnelInterval>,
) {
    val tunnels: List<Map3DNightTunnelFacadeTunnelInterval> = tunnels.toList()

    /** Worked out once: every sample of every car looks through them. */
    val portals: List<Map3DNightTunnelFacadePortal>

    init {
        if (lengthMillimetres !in 1..Map3DNightTunnelFacadeRegistry.MAX_PATH_LENGTH_MILLIMETRES) {
            throw Map3DNightTunnelFacadeException(Map3DNightTunnelFacadeError.PATH_LENGTH_OUT_OF_RANGE)
        }
        var previousEnd = -1
        for (tunnel in this.tunnels) {
            if (tunnel.startMillimetres < 0 || tunnel.startMillimetres >= tunnel.endMillimetres ||
                tunnel.endMillimetres > lengthMillimetres || tunnel.startMillimetres <= previousEnd
            ) {
                throw Map3DNightTunnelFacadeException(Map3DNightTunnelFacadeError.TUNNEL_INTERVAL_INVALID)
            }
            previousEnd = tunnel.endMillimetres
        }
        portals = buildList {
            for (tunnel in this@Map3DNightTunnelFacadeTrackPath.tunnels) {
                if (tunnel.startMillimetres > 0) add(Map3DNightTunnelFacadePortal(tunnel.startMillimetres, true))
                if (tunnel.endMillimetres < lengthMillimetres) add(Map3DNightTunnelFacadePortal(tunnel.endMillimetres, false))
            }
        }
    }

    /** Whether [position] is inside a tunnel. */
    fun isTunnel(position: Int): Boolean {
        for (i in tunnels.indices) {
            val tunnel = tunnels[i]
            if (position >= tunnel.startMillimetres && position < tunnel.endMillimetres) return true
        }
        return false
    }

    override fun equals(other: Any?): Boolean = other is Map3DNightTunnelFacadeTrackPath &&
        lengthMillimetres == other.lengthMillimetres && tunnels == other.tunnels

    override fun hashCode(): Int = 31 * lengthMillimetres + tunnels.hashCode()
}

/** A train's cars through the portal ramp, leading car first. */
internal data class Map3DNightTunnelFacadeTrainLight(
    val tier: Map3DNightTunnelFacadeTier,
    val carImmersionPermille: List<Int>,
    val windowPermille: List<Int>,
    val headlampPermille: Int,
    val taillampPermille: Int,
)

/**
 * The same as [Map3DNightTunnelFacadeTrainLight], kept and filled again each
 * frame by [Map3DNightTunnelFacadeEngine.trainLightInto]. Only the first [cars]
 * of each array are this train's.
 */
internal class Map3DNightTunnelFacadeTrainLightBuffer {
    var tier: Map3DNightTunnelFacadeTier = Map3DNightTunnelFacadeTier.DAY
        internal set
    var cars: Int = 0
        internal set
    val carImmersionPermille = IntArray(Map3DNightTunnelFacadeRegistry.MAX_CARS)
    val windowPermille = IntArray(Map3DNightTunnelFacadeRegistry.MAX_CARS)
    var headlampPermille: Int = 0
        internal set
    var taillampPermille: Int = 0
        internal set
}

/** One residential building's footprint. */
internal data class Map3DNightTunnelFacadeFootprint(
    val region: Map3DNightTunnelFacadeRegion,
    val centreXMillimetres: Int,
    val centreZMillimetres: Int,
    val floors: Int,
    val widthMillimetres: Int,
    val depthMillimetres: Int,
)

/** The facade chosen for a building. */
internal data class Map3DNightTunnelFacadeSelection(
    val slot: Map3DNightTunnelFacadeSlot,
    val quantizedXMillimetres: Int,
    val quantizedZMillimetres: Int,
    val aspectPermille: Int,
    val hash: ULong,
    val storeyMillimetres: Int,
    val heightMillimetres: Int,
    val bayPitchMillimetres: Int,
    val sideBayMultiplierPermille: Int,
    val litSeed: UInt,
    val baseColorIndex: Int,
    val topWindowBandPermille: Int,
)

/** Whether a tile draws the facade whole or as a box, and what that costs. */
internal data class Map3DNightTunnelFacadeBudgetDecision(
    val selection: Map3DNightTunnelFacadeSelection,
    val degradeToBoxProxy: Boolean,
    val vertices: Int,
    val draws: Int,
    /** Kept from the selection, not hashed again. */
    val baseColorIndex: Int,
    val topWindowBandPermille: Int,
)

internal object Map3DNightTunnelFacadeEngine {
    private fun refuse(error: Map3DNightTunnelFacadeError): Nothing = throw Map3DNightTunnelFacadeException(error)

    // Integer helpers

    /** Floor division for a positive divisor. */
    fun floorDivide(a: Long, b: Long): Long {
        val q = a / b
        return if (a % b != 0L && a < 0) q - 1 else q
    }

    private fun mix(hash: ULong, byte: Int): ULong =
        (hash xor (byte and 0xff).toULong()) * Map3DNightTunnelFacadeRegistry.FNV_PRIME

    /** FNV-1a 64-bit of [bytes]. */
    fun fnv1a64(bytes: ByteArray): ULong {
        var hash = Map3DNightTunnelFacadeRegistry.FNV_OFFSET_BASIS
        for (byte in bytes) hash = mix(hash, byte.toInt())
        return hash
    }

    /** FNV-1a 64-bit of [text]'s UTF-8. */
    fun fnv1a64(text: String): ULong = fnv1a64(text.encodeToByteArray())

    /** Goes on hashing with [text], which is ASCII. */
    private fun mixAscii(hash: ULong, text: String): ULong {
        var h = hash
        for (i in text.indices) h = mix(h, text[i].code)
        return h
    }

    /** Goes on hashing with [value] written in decimal. */
    private fun mixDecimal(hash: ULong, value: Long): ULong {
        var h = hash
        var rest = value
        if (rest < 0) {
            h = mix(h, '-'.code)
            rest = -rest
        }
        var unit = 1L
        while (rest / unit >= 10) unit *= 10
        while (unit > 0) {
            h = mix(h, '0'.code + (rest / unit % 10).toInt())
            unit /= 10
        }
        return h
    }

    private fun hex16(value: ULong): String = value.toString(16).padStart(16, '0')

    // Tiered lighting

    /**
     * The tier of a share in 0..1000 with no history; above 1000 (only reached
     * as `ambient + hysteresis`) it is night.
     */
    fun rawTier(ambientPermille: Int): Map3DNightTunnelFacadeTier = when {
        ambientPermille >= Map3DNightTunnelFacadeRegistry.NIGHT_FROM_PERMILLE -> Map3DNightTunnelFacadeTier.NIGHT
        ambientPermille >= Map3DNightTunnelFacadeRegistry.DUSK_FROM_PERMILLE -> Map3DNightTunnelFacadeTier.DUSK
        else -> Map3DNightTunnelFacadeTier.DAY
    }

    /** `null` when [ambient] is out of range. */
    private fun tierOrNull(ambient: Int, previous: Map3DNightTunnelFacadeTier?): Map3DNightTunnelFacadeTier? {
        if (ambient !in 0..1000) return null
        val raw = rawTier(ambient)
        if (previous == null || raw.index > previous.index) return raw
        val held = rawTier(ambient + Map3DNightTunnelFacadeRegistry.HYSTERESIS_PERMILLE)
        return if (held.index < previous.index) held else previous
    }

    /**
     * The tier for [ambientLightsPermille] given the tier before it: a higher
     * tier is taken as soon as its band is reached, a lower one only once the
     * share is the hysteresis below where the current tier began.
     */
    fun tier(ambientLightsPermille: Int, previous: Map3DNightTunnelFacadeTier?): Map3DNightTunnelFacadeTier =
        tierOrNull(ambientLightsPermille, previous) ?: refuse(Map3DNightTunnelFacadeError.AMBIENT_OUT_OF_RANGE)

    /** A sequence of tiers, the first with no history. */
    fun tiers(ambients: List<Int>): List<Map3DNightTunnelFacadeTier> {
        var previous: Map3DNightTunnelFacadeTier? = null
        return ambients.map { ambient -> tier(ambient, previous).also { previous = it } }
    }

    // Tunnel window light curve

    /**
     * The portal ramp at a signed depth (positive inside the tunnel):
     * `3t² − 2t³` with `t = u / S`, `u = clamp(depth + 6000, 0, 12000)`,
     * `S = 12000`, as `1000·u²·(3S − 2u) / S³` rounded half up. Exact in 64 bits
     * and symmetric: `ramp(d) + ramp(−d) == 1000` for every millimetre.
     */
    fun hermitePermille(signedDepthMillimetres: Int): Int {
        val span = Map3DNightTunnelFacadeRegistry.PORTAL_RAMP_SPAN_MILLIMETRES.toLong()
        val u = min(max(signedDepthMillimetres.toLong() + Map3DNightTunnelFacadeRegistry.PORTAL_RAMP_HALF_SPAN_MILLIMETRES, 0L), span)
        val numerator = 1000 * u * u * (3 * span - 2 * u)
        val denominator = span * span * span
        return ((2 * numerator + denominator) / (2 * denominator)).toInt()
    }

    /**
     * A point's immersion (0 outside, 1000 inside, 500 at a portal) from the
     * nearest portal within the search radius.
     */
    fun pointImmersion(position: Int, path: Map3DNightTunnelFacadeTrackPath): Int {
        if (position < 0 || position > path.lengthMillimetres) refuse(Map3DNightTunnelFacadeError.POSITION_OUT_OF_RANGE)
        var nearest: Map3DNightTunnelFacadePortal? = null
        var nearestGap = 0
        val portals = path.portals
        for (i in portals.indices) {
            val portal = portals[i]
            val gap = abs(position - portal.position)
            if (gap > Map3DNightTunnelFacadeRegistry.PORTAL_SEARCH_RADIUS_MILLIMETRES) continue
            if (nearest == null || gap < nearestGap) {
                nearest = portal
                nearestGap = gap
            }
        }
        if (nearest == null) return if (path.isTunnel(position)) 1000 else 0
        return hermitePermille(if (nearest.entersTunnel) position - nearest.position else nearest.position - position)
    }

    /** A car's immersion: its back, middle and front weighted 250/500/250, rounded half up. */
    fun carImmersion(back: Int, mid: Int, front: Int, path: Map3DNightTunnelFacadeTrackPath): Int {
        val weighted = Map3DNightTunnelFacadeRegistry.CAR_BACK_WEIGHT_PERMILLE * pointImmersion(back, path) +
            Map3DNightTunnelFacadeRegistry.CAR_MID_WEIGHT_PERMILLE * pointImmersion(mid, path) +
            Map3DNightTunnelFacadeRegistry.CAR_FRONT_WEIGHT_PERMILLE * pointImmersion(front, path)
        return (weighted + 500) / 1000
    }

    /** The light a tunnel alone gives a car: `immersion × 940 / 1000`. */
    fun tunnelLightPermille(immersion: Int): Int = immersion * Map3DNightTunnelFacadeRegistry.TUNNEL_FLOOR_PERMILLE / 1000

    /** `max(ambientFloor, immersion × 940 / 1000)`. */
    fun effectiveTrainWindowPermille(ambientFloorPermille: Int, tunnelImmersionPermille: Int): Int =
        max(ambientFloorPermille, tunnelLightPermille(tunnelImmersionPermille))

    /** An end lamp: the tier's own, or the tunnel's light once it reaches the lamp threshold, whichever is more. */
    fun lampPermille(tierLampPermille: Int, tunnelImmersionPermille: Int): Int {
        val tunnel = tunnelLightPermille(tunnelImmersionPermille)
        return max(tierLampPermille, if (tunnel >= Map3DNightTunnelFacadeRegistry.LAMP_THRESHOLD_PERMILLE) tunnel else 0)
    }

    /**
     * [trainLight] into [out], which a caller keeps from frame to frame. Gives
     * back why the input is refused, with [out] as it was, or `null` when done.
     */
    fun trainLightInto(
        ambientLightsPermille: Int,
        previous: Map3DNightTunnelFacadeTier?,
        path: Map3DNightTunnelFacadeTrackPath,
        headMillimetres: Int,
        cars: Int,
        carLengthMillimetres: Int,
        gapMillimetres: Int,
        out: Map3DNightTunnelFacadeTrainLightBuffer,
    ): Map3DNightTunnelFacadeError? {
        val tier = tierOrNull(ambientLightsPermille, previous) ?: return Map3DNightTunnelFacadeError.AMBIENT_OUT_OF_RANGE
        if (cars !in 1..Map3DNightTunnelFacadeRegistry.MAX_CARS ||
            carLengthMillimetres !in Map3DNightTunnelFacadeRegistry.CAR_LENGTH_RANGE_MILLIMETRES ||
            gapMillimetres !in Map3DNightTunnelFacadeRegistry.CAR_GAP_RANGE_MILLIMETRES
        ) {
            return Map3DNightTunnelFacadeError.CONSIST_INVALID
        }
        // The first car's front and the last one's back hold every car between them.
        val pitch = carLengthMillimetres + gapMillimetres
        val lastBack = headMillimetres.toLong() - (cars - 1) * pitch - carLengthMillimetres
        if (lastBack < 0 || headMillimetres > path.lengthMillimetres) return Map3DNightTunnelFacadeError.POSITION_OUT_OF_RANGE

        val profile = Map3DNightTunnelFacadeRegistry.profile(tier)
        for (car in 0 until cars) {
            val front = headMillimetres - car * pitch
            val back = front - carLengthMillimetres
            val immersion = carImmersion(back, back + carLengthMillimetres / 2, front, path)
            out.carImmersionPermille[car] = immersion
            out.windowPermille[car] = effectiveTrainWindowPermille(profile.trainSaloonLightPermille, immersion)
        }
        out.tier = tier
        out.cars = cars
        out.headlampPermille = lampPermille(profile.headlampPermille, out.carImmersionPermille[0])
        out.taillampPermille = lampPermille(profile.taillampPermille, out.carImmersionPermille[cars - 1])
        return null
    }

    /**
     * A train whose leading car's front is at [headMillimetres], running towards
     * larger positions, [cars] cars of [carLengthMillimetres] with
     * [gapMillimetres] between.
     */
    fun trainLight(
        ambientLightsPermille: Int,
        previous: Map3DNightTunnelFacadeTier?,
        path: Map3DNightTunnelFacadeTrackPath,
        headMillimetres: Int,
        cars: Int,
        carLengthMillimetres: Int,
        gapMillimetres: Int,
    ): Map3DNightTunnelFacadeTrainLight {
        val out = Map3DNightTunnelFacadeTrainLightBuffer()
        trainLightInto(ambientLightsPermille, previous, path, headMillimetres, cars, carLengthMillimetres, gapMillimetres, out)
            ?.let { refuse(it) }
        return Map3DNightTunnelFacadeTrainLight(
            tier = out.tier,
            carImmersionPermille = out.carImmersionPermille.take(cars),
            windowPermille = out.windowPermille.take(cars),
            headlampPermille = out.headlampPermille,
            taillampPermille = out.taillampPermille,
        )
    }

    // Residential facade

    /** Snaps a coordinate to the nearest point of the 500 mm grid (half up). */
    fun quantize(millimetres: Int): Int {
        val q = Map3DNightTunnelFacadeRegistry.QUANTUM_MILLIMETRES.toLong()
        return (floorDivide(millimetres + q / 2, q) * q).toInt()
    }

    /**
     * The text hashed for a footprint; the same building gives the same text
     * whatever order a scene builds it in.
     */
    fun hashKey(region: Map3DNightTunnelFacadeRegion, quantizedX: Int, quantizedZ: Int, floors: Int, aspectPermille: Int): String =
        "1508|${region.rawValue}|$quantizedX|$quantizedZ|$floors|$aspectPermille"

    /** [fnv1a64] of [hashKey], without making the text. */
    fun footprintHash(region: Map3DNightTunnelFacadeRegion, quantizedX: Int, quantizedZ: Int, floors: Int, aspectPermille: Int): ULong {
        var h = mixAscii(Map3DNightTunnelFacadeRegistry.FNV_OFFSET_BASIS, "1508|")
        h = mix(mixAscii(h, region.rawValue), '|'.code)
        h = mix(mixDecimal(h, quantizedX.toLong()), '|'.code)
        h = mix(mixDecimal(h, quantizedZ.toLong()), '|'.code)
        h = mix(mixDecimal(h, floors.toLong()), '|'.code)
        return mixDecimal(h, aspectPermille.toLong())
    }

    private fun slotWeight(
        spec: Map3DNightTunnelFacadeSlotSpec,
        region: Map3DNightTunnelFacadeRegionSpec,
        floors: Int,
    ): Int = if (floors >= spec.minFloors && floors <= spec.maxFloors) region.weight(spec.slot) else 0

    fun selectFacade(footprint: Map3DNightTunnelFacadeFootprint): Map3DNightTunnelFacadeSelection {
        val limit = Map3DNightTunnelFacadeRegistry.MAX_COORDINATE_MAGNITUDE_MILLIMETRES
        if (footprint.centreXMillimetres !in -limit..limit || footprint.centreZMillimetres !in -limit..limit) {
            refuse(Map3DNightTunnelFacadeError.COORDINATE_OUT_OF_RANGE)
        }
        if (footprint.floors !in Map3DNightTunnelFacadeRegistry.FLOORS_RANGE) refuse(Map3DNightTunnelFacadeError.FLOORS_OUT_OF_RANGE)
        if (footprint.widthMillimetres !in Map3DNightTunnelFacadeRegistry.FOOTPRINT_RANGE_MILLIMETRES ||
            footprint.depthMillimetres !in Map3DNightTunnelFacadeRegistry.FOOTPRINT_RANGE_MILLIMETRES
        ) {
            refuse(Map3DNightTunnelFacadeError.FOOTPRINT_OUT_OF_RANGE)
        }
        val qx = quantize(footprint.centreXMillimetres)
        val qz = quantize(footprint.centreZMillimetres)
        val shorter = min(footprint.widthMillimetres, footprint.depthMillimetres)
        val longer = max(footprint.widthMillimetres, footprint.depthMillimetres)
        val aspect = shorter * 1000 / longer
        val hash = footprintHash(footprint.region, qx, qz, footprint.floors, aspect)

        val region = Map3DNightTunnelFacadeRegistry.regionSpec(footprint.region)
        val slots = Map3DNightTunnelFacadeRegistry.SLOT_SPECS
        var total = 0
        for (i in slots.indices) total += slotWeight(slots[i], region, footprint.floors)
        if (total <= 0) refuse(Map3DNightTunnelFacadeError.FLOORS_OUT_OF_RANGE)
        var pick = (hash % total.toULong()).toInt()
        var chosenIndex = 0
        while (true) {
            val weight = slotWeight(slots[chosenIndex], region, footprint.floors)
            if (pick < weight) break
            pick -= weight
            chosenIndex++
        }
        val chosen = slots[chosenIndex]

        val jitterChoices = (2 * Map3DNightTunnelFacadeRegistry.STOREY_JITTER_STEPS + 1).toULong()
        val jitter = (((hash shr 16) % jitterChoices).toInt() - Map3DNightTunnelFacadeRegistry.STOREY_JITTER_STEPS) *
            Map3DNightTunnelFacadeRegistry.STOREY_JITTER_STEP_MILLIMETRES
        val storey = chosen.baseStoreyMillimetres + region.storeyOffsetMillimetres + jitter
        val pitchStep = Map3DNightTunnelFacadeRegistry.BAY_PITCH_STEP_MILLIMETRES
        val pitchSteps = (chosen.maxBayPitchMillimetres - chosen.minBayPitchMillimetres) / pitchStep + 1
        val multipliers = Map3DNightTunnelFacadeRegistry.SIDE_BAY_MULTIPLIERS_PERMILLE
        return Map3DNightTunnelFacadeSelection(
            slot = chosen.slot,
            quantizedXMillimetres = qx,
            quantizedZMillimetres = qz,
            aspectPermille = aspect,
            hash = hash,
            storeyMillimetres = storey,
            heightMillimetres = storey * footprint.floors,
            bayPitchMillimetres = chosen.minBayPitchMillimetres + ((hash shr 24) % pitchSteps.toULong()).toInt() * pitchStep,
            sideBayMultiplierPermille = if (aspect < Map3DNightTunnelFacadeRegistry.NARROW_SHARE_PERMILLE) {
                multipliers[((hash shr 40) % multipliers.size.toULong()).toInt()]
            } else {
                multipliers[0]
            },
            litSeed = (hash shr 32).toUInt(),
            baseColorIndex = ((hash shr 56) % Map3DNightTunnelFacadeRegistry.PALETTE_COUNT.toULong()).toInt(),
            topWindowBandPermille = chosen.topWindowBandPermille,
        )
    }

    /**
     * How many of a facade's first [windows] windows are lit at [sharePermille]:
     * window `i` is lit when the hash of `lit|seed|i` modulo 1000 is below the
     * share, so a higher share lights a superset.
     */
    fun litWindowCount(seed: UInt, windows: Int, sharePermille: Int): Int {
        val share = max(0, sharePermille).toULong()
        val prefix = mix(mixDecimal(mixAscii(Map3DNightTunnelFacadeRegistry.FNV_OFFSET_BASIS, "lit|"), seed.toLong()), '|'.code)
        var lit = 0
        for (window in 0 until windows) {
            if (mixDecimal(prefix, window.toLong()) % 1000uL < share) lit++
        }
        return lit
    }

    /**
     * Whether a selection fits the tile's remaining budget or falls back to a
     * box proxy, keeping its colour and top band without hashing again.
     */
    fun budgetDecision(
        selection: Map3DNightTunnelFacadeSelection,
        remainingVertices: Int,
        remainingDraws: Int,
    ): Map3DNightTunnelFacadeBudgetDecision {
        if (remainingVertices < 0 || remainingDraws < 0) refuse(Map3DNightTunnelFacadeError.BUDGET_NEGATIVE)
        val spec = Map3DNightTunnelFacadeRegistry.slotSpec(selection.slot)
        val degrade = remainingVertices < Map3DNightTunnelFacadeRegistry.DEGRADE_VERTEX_FLOOR + spec.vertexCost ||
            remainingDraws < Map3DNightTunnelFacadeRegistry.DEGRADE_DRAW_FLOOR + spec.drawCost
        return Map3DNightTunnelFacadeBudgetDecision(
            selection = selection,
            degradeToBoxProxy = degrade,
            vertices = if (degrade) Map3DNightTunnelFacadeRegistry.PROXY_VERTEX_COST else spec.vertexCost,
            draws = if (degrade) Map3DNightTunnelFacadeRegistry.PROXY_DRAW_COST else spec.drawCost,
            baseColorIndex = selection.baseColorIndex,
            topWindowBandPermille = selection.topWindowBandPermille,
        )
    }

    // Standard cases

    /** A standard case's canonical line (or `error=<reason>`). */
    fun evaluate(standardCase: Map3DNightTunnelFacadeCase): String = try {
        canonicalLine(standardCase.kind, standardCase.inputs)
    } catch (refused: Map3DNightTunnelFacadeException) {
        "error=${refused.error.rawValue}"
    }

    private fun previousTier(index: Int): Map3DNightTunnelFacadeTier? = if (index == -1) {
        null
    } else {
        Map3DNightTunnelFacadeTier.fromIndex(index) ?: refuse(Map3DNightTunnelFacadeError.PREVIOUS_TIER_OUT_OF_RANGE)
    }

    private fun footprint(inputs: List<Int>) = Map3DNightTunnelFacadeFootprint(
        region = Map3DNightTunnelFacadeRegion.fromIndex(inputs[0]) ?: refuse(Map3DNightTunnelFacadeError.REGION_UNKNOWN),
        centreXMillimetres = inputs[1],
        centreZMillimetres = inputs[2],
        floors = inputs[3],
        widthMillimetres = inputs[4],
        depthMillimetres = inputs[5],
    )

    private fun oneTunnelPath(length: Int, start: Int, end: Int) =
        Map3DNightTunnelFacadeTrackPath(length, listOf(Map3DNightTunnelFacadeTunnelInterval(start, end)))

    private fun wellFormed(condition: Boolean) {
        if (!condition) refuse(Map3DNightTunnelFacadeError.CASE_INPUT_MALFORMED)
    }

    private fun canonicalLine(kind: Map3DNightTunnelFacadeCaseKind, inputs: List<Int>): String = when (kind) {
        Map3DNightTunnelFacadeCaseKind.TIER -> {
            wellFormed(inputs.size == 2)
            val p = Map3DNightTunnelFacadeRegistry.profile(tier(inputs[0], previousTier(inputs[1])))
            "tier=${p.tier.rawValue};dim=${p.cityAmbientDimPermille};residential=${p.residentialLitSharePermille};" +
                "commercial=${p.commercialLitSharePermille};saloon=${p.trainSaloonLightPermille};" +
                "headlamp=${p.headlampPermille};taillamp=${p.taillampPermille};platform=${p.platformPoolPermille};" +
                "ballast=${p.ballastLitPermille}"
        }
        Map3DNightTunnelFacadeCaseKind.TIER_SEQUENCE -> {
            wellFormed(inputs.isNotEmpty())
            "tiers=" + tiers(inputs).joinToString(",") { it.rawValue }
        }
        Map3DNightTunnelFacadeCaseKind.POINT -> {
            wellFormed(inputs.size >= 4)
            val path = oneTunnelPath(inputs[0], inputs[1], inputs[2])
            "immersion=" + inputs.drop(3).joinToString(",") { pointImmersion(it, path).toString() }
        }
        Map3DNightTunnelFacadeCaseKind.TRAIN -> {
            wellFormed(inputs.size == 9)
            val path = oneTunnelPath(inputs[2], inputs[3], inputs[4])
            val light = trainLight(inputs[0], previousTier(inputs[1]), path, inputs[5], inputs[6], inputs[7], inputs[8])
            "tier=${light.tier.rawValue};immersion=${light.carImmersionPermille.joinToString(",")};" +
                "window=${light.windowPermille.joinToString(",")};headlamp=${light.headlampPermille};taillamp=${light.taillampPermille}"
        }
        Map3DNightTunnelFacadeCaseKind.FACADE -> {
            wellFormed(inputs.size == 6)
            val s = selectFacade(footprint(inputs))
            val lit = litWindowCount(
                s.litSeed,
                Map3DNightTunnelFacadeRegistry.LIT_SAMPLE_WINDOWS,
                Map3DNightTunnelFacadeRegistry.profile(Map3DNightTunnelFacadeTier.NIGHT).residentialLitSharePermille,
            )
            "slot=${s.slot.rawValue};qx=${s.quantizedXMillimetres};qz=${s.quantizedZMillimetres};" +
                "aspect=${s.aspectPermille};hash=${hex16(s.hash)};storey=${s.storeyMillimetres};" +
                "height=${s.heightMillimetres};pitch=${s.bayPitchMillimetres};side=${s.sideBayMultiplierPermille};" +
                "seed=${s.litSeed};color=${s.baseColorIndex};band=${s.topWindowBandPermille};lit=$lit"
        }
        Map3DNightTunnelFacadeCaseKind.BUDGET -> {
            wellFormed(inputs.size == 8)
            val s = selectFacade(footprint(inputs))
            val d = budgetDecision(s, inputs[6], inputs[7])
            "slot=${s.slot.rawValue};proxy=${if (d.degradeToBoxProxy) 1 else 0};vertices=${d.vertices};draws=${d.draws};" +
                "color=${d.baseColorIndex};band=${d.topWindowBandPermille}"
        }
    }
}
