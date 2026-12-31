package io.github.a91453.railwaygame

/*
 * Decision 2040: the Android copy of iOS's decision 1508
 * (Sources/GamePresentation/Map3DNightTunnelFacadeSpec.swift), an integer
 * reference contract for the 3D map after dark, value by value the same:
 *
 * 1. the city's and the trains' light in three tiers (day, dusk, night) with a
 *    25‰ hysteresis band;
 * 2. a train's windows through a tunnel portal, car by car, on a fixed-point
 *    Hermite curve;
 * 3. a residential tower's facade chosen by an FNV-1a 64-bit hash of where it
 *    stands, with a fall-back to a box proxy when a tile's budget is tight.
 *
 * Shares are in permille (0..1000), lengths in millimetres, budgets in vertices
 * and draws. Swift's `Int` is `Int` here: no limit below is above 10⁹, and the
 * engine adds up in `Long`. No renderer reads any of it, on iOS or here.
 * Map3DNightTunnelFacadeEngineTest reads the Swift file and holds every table
 * and constant to it, so change the two together.
 */

/** Where a number in the contract comes from. */
internal enum class Map3DNightTunnelFacadeBasis(val rawValue: String) {
    /** An exact formula (a partition, a curve, a hash, a rounding rule). */
    EXACT_MATH("exactMath"),

    /** A value taken over from an earlier decision (721, 817, 1096). */
    ALIGNED_DECISION("alignedDecision"),

    /** A value decision 1508 chose and no device has measured yet. */
    GAME_DEFAULT("gameDefault"),
}

/** The three lighting tiers. */
internal enum class Map3DNightTunnelFacadeTier(val rawValue: String) {
    DAY("day"),
    DUSK("dusk"),
    NIGHT("night");

    /** 0 for day, 1 for dusk, 2 for night. */
    val index: Int get() = ordinal

    companion object {
        /** The tier of an index, or `null` outside 0..2. */
        fun fromIndex(index: Int): Map3DNightTunnelFacadeTier? = entries.getOrNull(index)
    }
}

/** What one tier lights, all in permille. */
internal data class Map3DNightTunnelFacadeTierProfile(
    val tier: Map3DNightTunnelFacadeTier,
    /** The lowest ambient-lights share of the tier. */
    val lowerPermille: Int,
    /** One past its highest (1001 for night, whose band ends at 1000). */
    val upperExclusivePermille: Int,
    /** The share of the day's light left on the city. */
    val cityAmbientDimPermille: Int,
    /** The share of a residential tower's windows lit warm. */
    val residentialLitSharePermille: Int,
    /** The share of an office's curtain-wall bays lit. */
    val commercialLitSharePermille: Int,
    /** A train's saloon windows, before any tunnel. */
    val trainSaloonLightPermille: Int,
    /** The leading car's headlamps (0 = off). */
    val headlampPermille: Int,
    /** The trailing car's tail lamps (0 = off). */
    val taillampPermille: Int,
    /** A platform's lamp pools on the ground. */
    val platformPoolPermille: Int,
    /** The ballast's own light. */
    val ballastLitPermille: Int,
) {
    val headlampOn: Boolean get() = headlampPermille > 0
    val taillampOn: Boolean get() = taillampPermille > 0
}

/** The four regions a residential facade is chosen for. */
internal enum class Map3DNightTunnelFacadeRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN_KANSAI("japanKansai"),
    JAPAN_KANTO("japanKanto"),
    HONG_KONG("hongKong");

    /** 0..3 in declaration order (the standard cases' first input). */
    val index: Int get() = ordinal

    companion object {
        fun fromIndex(index: Int): Map3DNightTunnelFacadeRegion? = entries.getOrNull(index)
    }
}

/** The six facade slots a residential building may take. */
internal enum class Map3DNightTunnelFacadeSlot(val rawValue: String) {
    /** A grid of windows. */
    GRID("grid"),

    /** Balconies with full-height glass doors. */
    BALCONIES("balconies"),

    /** Dense windows with bay windows. */
    HONG_KONG("hongKong"),

    /** A plastered walk-up of a few floors. */
    WALKUP_PLASTER("walkupPlaster"),

    /** A low brick block. */
    BRICK_LOWRISE("brickLowrise"),

    /** Ribbon windows of a mixed-use block. */
    RIBBON("ribbon"),
}

/** One slot's floors, storey, bay pitch and cost. */
internal data class Map3DNightTunnelFacadeSlotSpec(
    val slot: Map3DNightTunnelFacadeSlot,
    /** The fewest and most floors a building may have to take it. */
    val minFloors: Int,
    val maxFloors: Int,
    /** Its storey before the region's offset and the hashed jitter. */
    val baseStoreyMillimetres: Int,
    /** The narrowest and widest window pitch on a broad wall. */
    val minBayPitchMillimetres: Int,
    val maxBayPitchMillimetres: Int,
    /** What its full facade costs a tile. */
    val vertexCost: Int,
    val drawCost: Int,
    /** The share of its height the top window band takes, kept by a box proxy. */
    val topWindowBandPermille: Int,
)

/** One region's slot weights (in slot order, summing to 1000) and its storey offset. */
internal data class Map3DNightTunnelFacadeRegionSpec(
    val region: Map3DNightTunnelFacadeRegion,
    val storeyOffsetMillimetres: Int,
    val weightsPermille: List<Int>,
) {
    /** The weight of [slot]. */
    fun weight(slot: Map3DNightTunnelFacadeSlot): Int =
        if (slot.ordinal < weightsPermille.size) weightsPermille[slot.ordinal] else 0
}

/** What a scenario exercises. */
internal enum class Map3DNightTunnelFacadeFocus(val rawValue: String) {
    LIGHTING("lighting"),
    HYSTERESIS("hysteresis"),
    TUNNEL("tunnel"),
    FACADE("facade"),
    BUDGET("budget"),
    REJECTION("rejection"),
}

/** One of the twelve representative scenarios. */
internal data class Map3DNightTunnelFacadeScenario(
    val id: String,
    val region: Map3DNightTunnelFacadeRegion,
    val focus: Map3DNightTunnelFacadeFocus,
    val ambientLightsPermille: Int,
    val summary: String,
)

/** How a standard case's integer inputs are read. */
internal enum class Map3DNightTunnelFacadeCaseKind(val rawValue: String) {
    /** `[ambient, previousTierIndex or -1]`. */
    TIER("tier"),

    /** `[ambient, ambient, …]`, the first with no previous tier. */
    TIER_SEQUENCE("tierSequence"),

    /** `[pathLength, tunnelStart, tunnelEnd, position, position, …]`. */
    POINT("point"),

    /** `[ambient, previousTierIndex or -1, pathLength, tunnelStart, tunnelEnd, headPosition, cars, carLength, gap]`. */
    TRAIN("train"),

    /** `[regionIndex, x, z, floors, width, depth]`. */
    FACADE("facade"),

    /** `[regionIndex, x, z, floors, width, depth, remainingVertices, remainingDraws]`. */
    BUDGET("budget"),
}

/** One of the sixteen standard cases; [expected] is the engine's line, the same on both platforms. */
internal data class Map3DNightTunnelFacadeCase(
    val id: String,
    val scenarioID: String,
    val kind: Map3DNightTunnelFacadeCaseKind,
    val inputs: List<Int>,
    val expected: String,
)

/** A number's key, its basis and its value as written. */
internal data class Map3DNightTunnelFacadeBasisEntry(
    val key: String,
    val basis: Map3DNightTunnelFacadeBasis,
    val value: String,
)

/**
 * The contract's tables. Each constant has the Swift one's name in capitals
 * (`duskFromPermille` is [DUSK_FROM_PERMILLE]): the test finds it by that.
 */
internal object Map3DNightTunnelFacadeRegistry {
    /** iOS's decision, which the hashed text starts with too. */
    const val DECISION = 1508
    const val CONTRACT_ID = "MAP3D-NIGHT-TUNNEL-PROCEDURAL-FACADE-SPEC"

    // Tiered lighting

    /** Where dusk and night begin (ambient lights, permille). */
    const val DUSK_FROM_PERMILLE = 200
    const val NIGHT_FROM_PERMILLE = 700

    /** A tier is left downwards only once the ambient share is this much below where it began. */
    const val HYSTERESIS_PERMILLE = 25

    val TIER_PROFILES: List<Map3DNightTunnelFacadeTierProfile> = listOf(
        Map3DNightTunnelFacadeTierProfile(tier = Map3DNightTunnelFacadeTier.DAY, lowerPermille = 0, upperExclusivePermille = 200, cityAmbientDimPermille = 1000, residentialLitSharePermille = 0, commercialLitSharePermille = 120, trainSaloonLightPermille = 0, headlampPermille = 0, taillampPermille = 0, platformPoolPermille = 0, ballastLitPermille = 0),
        Map3DNightTunnelFacadeTierProfile(tier = Map3DNightTunnelFacadeTier.DUSK, lowerPermille = 200, upperExclusivePermille = 700, cityAmbientDimPermille = 720, residentialLitSharePermille = 380, commercialLitSharePermille = 560, trainSaloonLightPermille = 620, headlampPermille = 800, taillampPermille = 800, platformPoolPermille = 350, ballastLitPermille = 150),
        Map3DNightTunnelFacadeTierProfile(tier = Map3DNightTunnelFacadeTier.NIGHT, lowerPermille = 700, upperExclusivePermille = 1001, cityAmbientDimPermille = 420, residentialLitSharePermille = 640, commercialLitSharePermille = 300, trainSaloonLightPermille = 1000, headlampPermille = 1000, taillampPermille = 1000, platformPoolPermille = 600, ballastLitPermille = 300),
    )

    // Tunnel window light curve

    /** Decision 1096's portal ramp: 6 m either side, and the whole of it. */
    const val PORTAL_RAMP_HALF_SPAN_MILLIMETRES = 6_000
    const val PORTAL_RAMP_SPAN_MILLIMETRES = 12_000

    /** How far a portal is looked for. */
    const val PORTAL_SEARCH_RADIUS_MILLIMETRES = 8_000

    /** The light of a car wholly inside. */
    const val TUNNEL_FLOOR_PERMILLE = 940

    /** The tunnel light an end lamp comes on at. */
    const val LAMP_THRESHOLD_PERMILLE = 50

    /** The back / middle / front weights of a car. */
    const val CAR_BACK_WEIGHT_PERMILLE = 250
    const val CAR_MID_WEIGHT_PERMILLE = 500
    const val CAR_FRONT_WEIGHT_PERMILLE = 250

    // Residential facade

    /** FNV-1a 64-bit. */
    const val FNV_OFFSET_BASIS: ULong = 0xcbf2_9ce4_8422_2325uL
    const val FNV_PRIME: ULong = 0x0000_0100_0000_01b3uL

    /** A footprint's centre is snapped to this grid before hashing. */
    const val QUANTUM_MILLIMETRES = 500

    /** The hashed storey jitter: one of these steps either way. */
    const val STOREY_JITTER_STEP_MILLIMETRES = 50
    const val STOREY_JITTER_STEPS = 2

    /** Window pitches are whole steps of this. */
    const val BAY_PITCH_STEP_MILLIMETRES = 100

    /** Decision 817's narrow side, and how much wider its bays may be. */
    const val NARROW_SHARE_PERMILLE = 600
    val SIDE_BAY_MULTIPLIERS_PERMILLE: List<Int> = listOf(1000, 1500, 2000)

    /** Base colours a facade (or its proxy) picks from. */
    const val PALETTE_COUNT = 8

    /** The windows the standard cases count lit at the night share. */
    const val LIT_SAMPLE_WINDOWS = 100

    val SLOT_SPECS: List<Map3DNightTunnelFacadeSlotSpec> = listOf(
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.GRID, minFloors = 4, maxFloors = 120, baseStoreyMillimetres = 3100, minBayPitchMillimetres = 2800, maxBayPitchMillimetres = 3600, vertexCost = 48, drawCost = 1, topWindowBandPermille = 120),
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.BALCONIES, minFloors = 6, maxFloors = 60, baseStoreyMillimetres = 3200, minBayPitchMillimetres = 3000, maxBayPitchMillimetres = 4000, vertexCost = 192, drawCost = 2, topWindowBandPermille = 150),
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.HONG_KONG, minFloors = 12, maxFloors = 120, baseStoreyMillimetres = 2950, minBayPitchMillimetres = 2400, maxBayPitchMillimetres = 3000, vertexCost = 168, drawCost = 2, topWindowBandPermille = 100),
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.WALKUP_PLASTER, minFloors = 1, maxFloors = 7, baseStoreyMillimetres = 3000, minBayPitchMillimetres = 2000, maxBayPitchMillimetres = 3200, vertexCost = 72, drawCost = 1, topWindowBandPermille = 200),
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.BRICK_LOWRISE, minFloors = 1, maxFloors = 5, baseStoreyMillimetres = 2900, minBayPitchMillimetres = 2200, maxBayPitchMillimetres = 3000, vertexCost = 72, drawCost = 1, topWindowBandPermille = 220),
        Map3DNightTunnelFacadeSlotSpec(slot = Map3DNightTunnelFacadeSlot.RIBBON, minFloors = 3, maxFloors = 40, baseStoreyMillimetres = 3800, minBayPitchMillimetres = 3600, maxBayPitchMillimetres = 4800, vertexCost = 96, drawCost = 1, topWindowBandPermille = 180),
    )

    val REGION_SPECS: List<Map3DNightTunnelFacadeRegionSpec> = listOf(
        Map3DNightTunnelFacadeRegionSpec(region = Map3DNightTunnelFacadeRegion.TAIWAN, storeyOffsetMillimetres = 50, weightsPermille = listOf(220, 260, 0, 300, 120, 100)),
        Map3DNightTunnelFacadeRegionSpec(region = Map3DNightTunnelFacadeRegion.JAPAN_KANSAI, storeyOffsetMillimetres = 0, weightsPermille = listOf(260, 300, 0, 180, 60, 200)),
        Map3DNightTunnelFacadeRegionSpec(region = Map3DNightTunnelFacadeRegion.JAPAN_KANTO, storeyOffsetMillimetres = 0, weightsPermille = listOf(280, 320, 0, 140, 40, 220)),
        Map3DNightTunnelFacadeRegionSpec(region = Map3DNightTunnelFacadeRegion.HONG_KONG, storeyOffsetMillimetres = -50, weightsPermille = listOf(150, 150, 550, 80, 0, 70)),
    )

    // Budget

    /** A facade falls back to a box proxy when, after it, fewer than these would be left in the tile. */
    const val DEGRADE_VERTEX_FLOOR = 4_096
    const val DEGRADE_DRAW_FLOOR = 8

    /** What a box proxy costs. */
    const val PROXY_VERTEX_COST = 24
    const val PROXY_DRAW_COST = 1

    // Input limits

    const val MAX_PATH_LENGTH_MILLIMETRES = 1_000_000_000
    const val MAX_CARS = 32
    val CAR_LENGTH_RANGE_MILLIMETRES: IntRange = 1_000..40_000
    val CAR_GAP_RANGE_MILLIMETRES: IntRange = 0..2_000
    const val MAX_COORDINATE_MAGNITUDE_MILLIMETRES = 1_000_000_000
    val FLOORS_RANGE: IntRange = 1..120
    val FOOTPRINT_RANGE_MILLIMETRES: IntRange = 2_000..300_000

    // Scenarios and standard cases

    val SCENARIOS: List<Map3DNightTunnelFacadeScenario> = listOf(
        Map3DNightTunnelFacadeScenario(id = "S01-day-mountain-long-tunnel", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.TUNNEL, ambientLightsPermille = 80, summary = "A daytime train enters a long mountain tunnel; its cars light one after another."),
        Map3DNightTunnelFacadeScenario(id = "S02-dusk-river-tunnel-exit", region = Map3DNightTunnelFacadeRegion.JAPAN_KANSAI, focus = Map3DNightTunnelFacadeFocus.TUNNEL, ambientLightsPermille = 420, summary = "At dusk a train leaves the tunnel under a river; its cars fall back to the dusk saloon light."),
        Map3DNightTunnelFacadeScenario(id = "S03-night-hsr-metro-arrival", region = Map3DNightTunnelFacadeRegion.JAPAN_KANTO, focus = Map3DNightTunnelFacadeFocus.TUNNEL, ambientLightsPermille = 900, summary = "At night a high-speed or metro train runs out of its tunnel into the station; the windows stay at full light."),
        Map3DNightTunnelFacadeScenario(id = "S04-dusk-200-hysteresis", region = Map3DNightTunnelFacadeRegion.JAPAN_KANSAI, focus = Map3DNightTunnelFacadeFocus.HYSTERESIS, ambientLightsPermille = 200, summary = "Ambient lights wander round 200 and 700 permille; the tier does not flicker."),
        Map3DNightTunnelFacadeScenario(id = "S05-tier-band-boundaries", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.LIGHTING, ambientLightsPermille = 700, summary = "The three bands' edges: 0, 200, 700 and 1000 permille."),
        Map3DNightTunnelFacadeScenario(id = "S06-portal-curve-symmetry", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.TUNNEL, ambientLightsPermille = 0, summary = "One portal sampled -6 m to +6 m: the curve is 0, 500 and 1000 and symmetric."),
        Map3DNightTunnelFacadeScenario(id = "S07-taiwan-residential-hash", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.FACADE, ambientLightsPermille = 1000, summary = "A Taiwan residential tower keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id = "S08-kansai-residential-hash", region = Map3DNightTunnelFacadeRegion.JAPAN_KANSAI, focus = Map3DNightTunnelFacadeFocus.FACADE, ambientLightsPermille = 1000, summary = "A low Kansai block keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id = "S09-kanto-residential-hash", region = Map3DNightTunnelFacadeRegion.JAPAN_KANTO, focus = Map3DNightTunnelFacadeFocus.FACADE, ambientLightsPermille = 1000, summary = "A Kanto mid-rise keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id = "S10-hongkong-residential-hash", region = Map3DNightTunnelFacadeRegion.HONG_KONG, focus = Map3DNightTunnelFacadeFocus.FACADE, ambientLightsPermille = 1000, summary = "A Hong Kong tower keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id = "S11-tight-budget-box-proxy", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.BUDGET, ambientLightsPermille = 1000, summary = "A tile with little budget left draws a box proxy with the same colour and top band."),
        Map3DNightTunnelFacadeScenario(id = "S12-reject-out-of-range-input", region = Map3DNightTunnelFacadeRegion.TAIWAN, focus = Map3DNightTunnelFacadeFocus.REJECTION, ambientLightsPermille = 0, summary = "Negative floors and other out-of-range input are refused, not clamped."),
    )

    val STANDARD_CASES: List<Map3DNightTunnelFacadeCase> = listOf(
        Map3DNightTunnelFacadeCase(id = "C01", scenarioID = "S05-tier-band-boundaries", kind = Map3DNightTunnelFacadeCaseKind.TIER, inputs = listOf(0, -1), expected = "tier=day;dim=1000;residential=0;commercial=120;saloon=0;headlamp=0;taillamp=0;platform=0;ballast=0"),
        Map3DNightTunnelFacadeCase(id = "C02", scenarioID = "S05-tier-band-boundaries", kind = Map3DNightTunnelFacadeCaseKind.TIER, inputs = listOf(200, 0), expected = "tier=dusk;dim=720;residential=380;commercial=560;saloon=620;headlamp=800;taillamp=800;platform=350;ballast=150"),
        Map3DNightTunnelFacadeCase(id = "C03", scenarioID = "S05-tier-band-boundaries", kind = Map3DNightTunnelFacadeCaseKind.TIER, inputs = listOf(700, 1), expected = "tier=night;dim=420;residential=640;commercial=300;saloon=1000;headlamp=1000;taillamp=1000;platform=600;ballast=300"),
        Map3DNightTunnelFacadeCase(id = "C04", scenarioID = "S05-tier-band-boundaries", kind = Map3DNightTunnelFacadeCaseKind.TIER, inputs = listOf(690, 2), expected = "tier=night;dim=420;residential=640;commercial=300;saloon=1000;headlamp=1000;taillamp=1000;platform=600;ballast=300"),
        Map3DNightTunnelFacadeCase(id = "C05", scenarioID = "S04-dusk-200-hysteresis", kind = Map3DNightTunnelFacadeCaseKind.TIER_SEQUENCE, inputs = listOf(190, 200, 199, 180, 176, 175, 174, 690, 700, 676, 675, 674), expected = "tiers=day,dusk,dusk,dusk,dusk,dusk,day,dusk,night,night,night,dusk"),
        Map3DNightTunnelFacadeCase(id = "C06", scenarioID = "S06-portal-curve-symmetry", kind = Map3DNightTunnelFacadeCaseKind.POINT, inputs = listOf(100000, 40000, 90000, 34000, 37000, 40000, 43000, 46000), expected = "immersion=0,156,500,844,1000"),
        Map3DNightTunnelFacadeCase(id = "C07", scenarioID = "S06-portal-curve-symmetry", kind = Map3DNightTunnelFacadeCaseKind.POINT, inputs = listOf(100000, 40000, 90000, 33000, 34001, 39999, 40001, 84000, 87000, 90000, 96000, 99000), expected = "immersion=0,0,500,500,1000,844,500,0,0"),
        Map3DNightTunnelFacadeCase(id = "C08", scenarioID = "S01-day-mountain-long-tunnel", kind = Map3DNightTunnelFacadeCaseKind.TRAIN, inputs = listOf(80, -1, 2000000, 500000, 1500000, 506000, 6, 20000, 500), expected = "tier=day;immersion=287,0,0,0,0,0;window=269,0,0,0,0,0;headlamp=269;taillamp=0"),
        Map3DNightTunnelFacadeCase(id = "C09", scenarioID = "S02-dusk-river-tunnel-exit", kind = Map3DNightTunnelFacadeCaseKind.TRAIN, inputs = listOf(420, 1, 600000, 100000, 300000, 310000, 4, 18000, 600), expected = "tier=dusk;immersion=438,1000,1000,1000;window=620,940,940,940;headlamp=800;taillamp=940"),
        Map3DNightTunnelFacadeCase(id = "C10", scenarioID = "S03-night-hsr-metro-arrival", kind = Map3DNightTunnelFacadeCaseKind.TRAIN, inputs = listOf(900, 2, 400000, 0, 250000, 262000, 6, 20000, 300), expected = "tier=night;immersion=380,1000,1000,1000,1000,1000;window=1000,1000,1000,1000,1000,1000;headlamp=1000;taillamp=1000"),
        Map3DNightTunnelFacadeCase(id = "C11", scenarioID = "S07-taiwan-residential-hash", kind = Map3DNightTunnelFacadeCaseKind.FACADE, inputs = listOf(0, 123456, -78901, 12, 24000, 16000), expected = "slot=balconies;qx=123500;qz=-79000;aspect=666;hash=a9946ea214f20c2a;storey=3200;height=38400;pitch=3800;side=1000;seed=2845077154;color=1;band=150;lit=65"),
        Map3DNightTunnelFacadeCase(id = "C12", scenarioID = "S08-kansai-residential-hash", kind = Map3DNightTunnelFacadeCaseKind.FACADE, inputs = listOf(1, -3456789, 2345678, 4, 9000, 14000), expected = "slot=walkupPlaster;qx=-3457000;qz=2345500;aspect=642;hash=a93e90076a14392d;storey=3050;height=12200;pitch=2000;side=1000;seed=2839449607;color=1;band=200;lit=68"),
        Map3DNightTunnelFacadeCase(id = "C13", scenarioID = "S09-kanto-residential-hash", kind = Map3DNightTunnelFacadeCaseKind.FACADE, inputs = listOf(2, 987654, 12345, 18, 30000, 12000), expected = "slot=balconies;qx=987500;qz=12500;aspect=400;hash=0695d386b918dd22;storey=3300;height=59400;pitch=4000;side=1000;seed=110482310;color=6;band=150;lit=64"),
        Map3DNightTunnelFacadeCase(id = "C14", scenarioID = "S10-hongkong-residential-hash", kind = Map3DNightTunnelFacadeCaseKind.FACADE, inputs = listOf(3, -55555, -66666, 40, 22000, 20000), expected = "slot=hongKong;qx=-55500;qz=-66500;aspect=909;hash=5c8e4ef6f1f5d1cc;storey=3000;height=120000;pitch=2500;side=1000;seed=1552830198;color=4;band=100;lit=66"),
        Map3DNightTunnelFacadeCase(id = "C15", scenarioID = "S11-tight-budget-box-proxy", kind = Map3DNightTunnelFacadeCaseKind.BUDGET, inputs = listOf(0, 5000, 5000, 14, 20000, 18000, 4100, 12), expected = "slot=grid;proxy=1;vertices=24;draws=1;color=6;band=120"),
        Map3DNightTunnelFacadeCase(id = "C16", scenarioID = "S12-reject-out-of-range-input", kind = Map3DNightTunnelFacadeCaseKind.FACADE, inputs = listOf(0, 0, 0, -3, 12000, 12000), expected = "error=floorsOutOfRange"),
    )

    // Basis of every number

    val BASIS_ENTRIES: List<Map3DNightTunnelFacadeBasisEntry> = listOf(
        Map3DNightTunnelFacadeBasisEntry(key = "tier.partition", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "day 0..<200, dusk 200..<700, night 700...1000"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.hysteresisRule", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "rise at once; fall only when tier(ambient + 25) is lower"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.hermite", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "1000*u^2*(3S-2u)/S^3, S = 12000, half up"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.composition", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "max(ambientFloor, immersion*940/1000)"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.fnv1a64", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "offset 0xcbf29ce484222325, prime 0x100000001b3"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.slotPick", basis = Map3DNightTunnelFacadeBasis.EXACT_MATH, value = "hash mod the eligible weights' sum, slot order"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.portalRampHalfSpan", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "6000 mm (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.portalSearchRadius", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "8000 mm (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.floor", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "940 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.lampThreshold", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "50 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tunnel.carWeights", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "250/500/250 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.night.cityAmbientDim", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "420 permille (decision 721 dim)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.night.ballastLit", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "300 permille (decision 721 trackLit)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.night.platformPool", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "600 permille (decision 721 platformPool)"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.narrowShare", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "600 permille (decision 817)"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.sideBayMultipliers", basis = Map3DNightTunnelFacadeBasis.ALIGNED_DECISION, value = "1000/1500/2000 permille (decision 817)"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.thresholds", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "200 and 700 permille"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.hysteresis", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "25 permille"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.day.profile", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "dim 1000, commercial 120, the rest 0"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.dusk.profile", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "dim 720, residential 380, commercial 560, saloon 620, lamps 800, platform 350, ballast 150"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.night.litShares", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "residential 640, commercial 300"),
        Map3DNightTunnelFacadeBasisEntry(key = "tier.night.trainLight", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "saloon 1000, headlamp 1000, taillamp 1000"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.regionWeights", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "four regions' six weights"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.slotFloors", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "each slot's floor range"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.storeys", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "slot base, region offset, jitter +-2 x 50 mm"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.bayPitch", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "each slot's pitch range in 100 mm steps"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.topWindowBand", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "each slot's top band share"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.quantum", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "500 mm"),
        Map3DNightTunnelFacadeBasisEntry(key = "facade.palette", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "8 base colours"),
        Map3DNightTunnelFacadeBasisEntry(key = "budget.slotCosts", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "each slot's vertices and draws"),
        Map3DNightTunnelFacadeBasisEntry(key = "budget.degradeFloors", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "4096 vertices, 8 draws"),
        Map3DNightTunnelFacadeBasisEntry(key = "budget.proxyCost", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "24 vertices, 1 draw"),
        Map3DNightTunnelFacadeBasisEntry(key = "input.limits", basis = Map3DNightTunnelFacadeBasis.GAME_DEFAULT, value = "path 1 000 km, 32 cars, floors 1...120, footprint 2...300 m, coordinates +-1 000 km"),
    )

    /** The numbers no device has measured yet. */
    val pendingKeys: List<String>
        get() = BASIS_ENTRIES.filter { it.basis == Map3DNightTunnelFacadeBasis.GAME_DEFAULT }.map { it.key }

    fun profile(tier: Map3DNightTunnelFacadeTier): Map3DNightTunnelFacadeTierProfile = TIER_PROFILES[tier.index]

    /** The tables are in their enums' order, which the test holds. */
    fun slotSpec(slot: Map3DNightTunnelFacadeSlot): Map3DNightTunnelFacadeSlotSpec = SLOT_SPECS[slot.ordinal]

    fun regionSpec(region: Map3DNightTunnelFacadeRegion): Map3DNightTunnelFacadeRegionSpec = REGION_SPECS[region.ordinal]
}
