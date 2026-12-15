import Foundation

// Decision 1508 (MAP3D-NIGHT-TUNNEL-PROCEDURAL-FACADE-SPEC): an integer
// reference contract for three things the 3D map already does in floating
// point, so they can be pinned value by value on every platform:
//
// 1. the city's and the trains' light in three tiers (day, dusk, night)
//    with a 25‰ hysteresis band, after decision 721 (`Map3DNight`);
// 2. a train's windows through a tunnel portal, car by car, on a
//    fixed-point Hermite curve, after decision 1096
//    (`Map3DTrainTunnelLighting`);
// 3. a residential tower's facade chosen by an FNV-1a 64-bit hash of where
//    it stands, after decision 817 (`Map3DFacadeVariety`), with a
//    deterministic fall-back to a box proxy when a tile's budget is tight.
//
// Every value is an integer: shares in permille (0...1000), lengths in
// millimetres, budgets in vertices and draws. Nothing here is read by the
// renderer yet; `Map3DShaders.metal`, `Map3DNight.swift`,
// `Map3DTrainTunnelLighting.swift` and `Map3DFacadeVariety.swift` are
// unchanged. ``Map3DNightTunnelFacadeEngine`` evaluates the contract and
// `tools/map3d-preview/night_tunnel_facade_audit.py` recomputes the
// sixteen standard cases from the same formulas.

/// Decision 1508: where a number in the contract comes from.
public enum Map3DNightTunnelFacadeBasis: String, Sendable, Equatable, Codable, CaseIterable {
    /// An exact formula (a partition, a curve, a hash, a rounding rule).
    case exactMath
    /// A value taken over from an earlier decision (721, 817, 1096).
    case alignedDecision
    /// A value this decision chose and no device has measured yet; each is
    /// listed by the audit's `--pending`.
    case gameDefault
}

/// Decision 1508: the three lighting tiers.
public enum Map3DNightTunnelFacadeTier: String, Sendable, Equatable, Codable, CaseIterable {
    case day
    case dusk
    case night

    /// 0 for day, 1 for dusk, 2 for night.
    public var index: Int {
        switch self {
        case .day: 0
        case .dusk: 1
        case .night: 2
        }
    }

    /// The tier of an index, or `nil` outside 0...2.
    public init?(index: Int) {
        switch index {
        case 0: self = .day
        case 1: self = .dusk
        case 2: self = .night
        default: return nil
        }
    }
}

/// Decision 1508: what one tier lights, all in permille.
public struct Map3DNightTunnelFacadeTierProfile: Sendable, Equatable, Codable {
    public var tier: Map3DNightTunnelFacadeTier
    /// The lowest ambient-lights share of the tier.
    public var lowerPermille: Int
    /// One past its highest (1001 for night, whose band ends at 1000).
    public var upperExclusivePermille: Int
    /// The share of the day's light left on the city.
    public var cityAmbientDimPermille: Int
    /// The share of a residential tower's windows lit warm.
    public var residentialLitSharePermille: Int
    /// The share of an office's curtain-wall bays lit.
    public var commercialLitSharePermille: Int
    /// A train's saloon windows, before any tunnel.
    public var trainSaloonLightPermille: Int
    /// The leading car's headlamps (0 = off).
    public var headlampPermille: Int
    /// The trailing car's tail lamps (0 = off).
    public var taillampPermille: Int
    /// A platform's lamp pools on the ground.
    public var platformPoolPermille: Int
    /// The ballast's own light.
    public var ballastLitPermille: Int

    public var headlampOn: Bool { headlampPermille > 0 }
    public var taillampOn: Bool { taillampPermille > 0 }

    public init(tier: Map3DNightTunnelFacadeTier, lowerPermille: Int, upperExclusivePermille: Int,
                cityAmbientDimPermille: Int, residentialLitSharePermille: Int, commercialLitSharePermille: Int,
                trainSaloonLightPermille: Int, headlampPermille: Int, taillampPermille: Int,
                platformPoolPermille: Int, ballastLitPermille: Int) {
        self.tier = tier
        self.lowerPermille = lowerPermille
        self.upperExclusivePermille = upperExclusivePermille
        self.cityAmbientDimPermille = cityAmbientDimPermille
        self.residentialLitSharePermille = residentialLitSharePermille
        self.commercialLitSharePermille = commercialLitSharePermille
        self.trainSaloonLightPermille = trainSaloonLightPermille
        self.headlampPermille = headlampPermille
        self.taillampPermille = taillampPermille
        self.platformPoolPermille = platformPoolPermille
        self.ballastLitPermille = ballastLitPermille
    }
}

/// Decision 1508: the four regions a residential facade is chosen for.
public enum Map3DNightTunnelFacadeRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan
    case japanKansai
    case japanKanto
    case hongKong

    /// 0...3 in declaration order (the standard cases' first input).
    public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public init?(index: Int) {
        guard Self.allCases.indices.contains(index) else { return nil }
        self = Self.allCases[index]
    }
}

/// Decision 1508: the six facade slots a residential building may take.
public enum Map3DNightTunnelFacadeSlot: String, Sendable, Equatable, Codable, CaseIterable {
    /// A grid of windows (decision 817's `grid`).
    case grid
    /// Balconies with full-height glass doors (decision 817's `balconies`).
    case balconies
    /// Dense windows with bay windows (decision 817's `hongKong`).
    case hongKong
    /// A plastered walk-up of a few floors.
    case walkupPlaster
    /// A low brick block.
    case brickLowrise
    /// Ribbon windows of a mixed-use block (decision 817's `ribbon`).
    case ribbon
}

/// Decision 1508: one slot's floors, storey, bay pitch and cost.
public struct Map3DNightTunnelFacadeSlotSpec: Sendable, Equatable, Codable {
    public var slot: Map3DNightTunnelFacadeSlot
    /// The fewest and most floors a building may have to take it.
    public var minFloors: Int
    public var maxFloors: Int
    /// Its storey before the region's offset and the hashed jitter.
    public var baseStoreyMillimetres: Int
    /// The narrowest and widest window pitch on a broad wall (steps of
    /// ``Map3DNightTunnelFacadeRegistry/bayPitchStepMillimetres``).
    public var minBayPitchMillimetres: Int
    public var maxBayPitchMillimetres: Int
    /// What its full facade costs a tile.
    public var vertexCost: Int
    public var drawCost: Int
    /// The share of its height the top window band takes, kept by a box
    /// proxy.
    public var topWindowBandPermille: Int

    public init(slot: Map3DNightTunnelFacadeSlot, minFloors: Int, maxFloors: Int, baseStoreyMillimetres: Int,
                minBayPitchMillimetres: Int, maxBayPitchMillimetres: Int, vertexCost: Int, drawCost: Int,
                topWindowBandPermille: Int) {
        self.slot = slot
        self.minFloors = minFloors
        self.maxFloors = maxFloors
        self.baseStoreyMillimetres = baseStoreyMillimetres
        self.minBayPitchMillimetres = minBayPitchMillimetres
        self.maxBayPitchMillimetres = maxBayPitchMillimetres
        self.vertexCost = vertexCost
        self.drawCost = drawCost
        self.topWindowBandPermille = topWindowBandPermille
    }
}

/// Decision 1508: one region's slot weights (in
/// ``Map3DNightTunnelFacadeSlot/allCases`` order, summing to 1000) and its
/// storey offset.
public struct Map3DNightTunnelFacadeRegionSpec: Sendable, Equatable, Codable {
    public var region: Map3DNightTunnelFacadeRegion
    public var storeyOffsetMillimetres: Int
    public var weightsPermille: [Int]

    public init(region: Map3DNightTunnelFacadeRegion, storeyOffsetMillimetres: Int, weightsPermille: [Int]) {
        self.region = region
        self.storeyOffsetMillimetres = storeyOffsetMillimetres
        self.weightsPermille = weightsPermille
    }

    /// The weight of `slot`.
    public func weight(_ slot: Map3DNightTunnelFacadeSlot) -> Int {
        guard let i = Map3DNightTunnelFacadeSlot.allCases.firstIndex(of: slot), weightsPermille.indices.contains(i) else { return 0 }
        return weightsPermille[i]
    }
}

/// Decision 1508: what a scenario exercises.
public enum Map3DNightTunnelFacadeFocus: String, Sendable, Equatable, Codable, CaseIterable {
    case lighting
    case hysteresis
    case tunnel
    case facade
    case budget
    case rejection
}

/// Decision 1508: one of the twelve representative scenarios.
public struct Map3DNightTunnelFacadeScenario: Sendable, Equatable, Codable {
    public var id: String
    public var region: Map3DNightTunnelFacadeRegion
    public var focus: Map3DNightTunnelFacadeFocus
    public var ambientLightsPermille: Int
    public var summary: String

    public init(id: String, region: Map3DNightTunnelFacadeRegion, focus: Map3DNightTunnelFacadeFocus,
                ambientLightsPermille: Int, summary: String) {
        self.id = id
        self.region = region
        self.focus = focus
        self.ambientLightsPermille = ambientLightsPermille
        self.summary = summary
    }
}

/// Decision 1508: how a standard case's integer inputs are read.
public enum Map3DNightTunnelFacadeCaseKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// `[ambient, previousTierIndex or -1]`.
    case tier
    /// `[ambient, ambient, …]`, the first with no previous tier.
    case tierSequence
    /// `[pathLength, tunnelStart, tunnelEnd, position, position, …]`.
    case point
    /// `[ambient, previousTierIndex or -1, pathLength, tunnelStart, tunnelEnd,
    /// headPosition, cars, carLength, gap]`.
    case train
    /// `[regionIndex, x, z, floors, width, depth]`.
    case facade
    /// `[regionIndex, x, z, floors, width, depth, remainingVertices,
    /// remainingDraws]`.
    case budget
}

/// Decision 1508: one of the sixteen standard cases; `expected` is the
/// engine's canonical line, which the audit recomputes character for
/// character.
public struct Map3DNightTunnelFacadeCase: Sendable, Equatable, Codable {
    public var id: String
    public var scenarioID: String
    public var kind: Map3DNightTunnelFacadeCaseKind
    public var inputs: [Int]
    public var expected: String

    public init(id: String, scenarioID: String, kind: Map3DNightTunnelFacadeCaseKind, inputs: [Int], expected: String) {
        self.id = id
        self.scenarioID = scenarioID
        self.kind = kind
        self.inputs = inputs
        self.expected = expected
    }
}

/// Decision 1508: a number's key, its basis and its value as written.
public struct Map3DNightTunnelFacadeBasisEntry: Sendable, Equatable, Codable {
    public var key: String
    public var basis: Map3DNightTunnelFacadeBasis
    public var value: String

    public init(key: String, basis: Map3DNightTunnelFacadeBasis, value: String) {
        self.key = key
        self.basis = basis
        self.value = value
    }
}

/// Decision 1508: the contract's tables.
public enum Map3DNightTunnelFacadeRegistry {
    public static let decision = 1508
    public static let contractID = "MAP3D-NIGHT-TUNNEL-PROCEDURAL-FACADE-SPEC"

    // MARK: Tiered lighting

    /// Where dusk and night begin (ambient lights, permille).
    public static let duskFromPermille = 200
    public static let nightFromPermille = 700
    /// A tier is left downwards only once the ambient share is this much
    /// below where it began.
    public static let hysteresisPermille = 25

    public static let tierProfiles: [Map3DNightTunnelFacadeTierProfile] = [
        Map3DNightTunnelFacadeTierProfile(tier: .day, lowerPermille: 0, upperExclusivePermille: 200, cityAmbientDimPermille: 1000, residentialLitSharePermille: 0, commercialLitSharePermille: 120, trainSaloonLightPermille: 0, headlampPermille: 0, taillampPermille: 0, platformPoolPermille: 0, ballastLitPermille: 0),
        Map3DNightTunnelFacadeTierProfile(tier: .dusk, lowerPermille: 200, upperExclusivePermille: 700, cityAmbientDimPermille: 720, residentialLitSharePermille: 380, commercialLitSharePermille: 560, trainSaloonLightPermille: 620, headlampPermille: 800, taillampPermille: 800, platformPoolPermille: 350, ballastLitPermille: 150),
        Map3DNightTunnelFacadeTierProfile(tier: .night, lowerPermille: 700, upperExclusivePermille: 1001, cityAmbientDimPermille: 420, residentialLitSharePermille: 640, commercialLitSharePermille: 300, trainSaloonLightPermille: 1000, headlampPermille: 1000, taillampPermille: 1000, platformPoolPermille: 600, ballastLitPermille: 300),
    ]

    // MARK: Tunnel window light curve

    /// Decision 1096's `portalRampHalfSpan` (6 m) and the whole ramp.
    public static let portalRampHalfSpanMillimetres = 6_000
    public static let portalRampSpanMillimetres = 12_000
    /// Decision 1096's `portalSearchRadius` (8 m).
    public static let portalSearchRadiusMillimetres = 8_000
    /// Decision 1096's `tunnelLightingFloor` (0.94).
    public static let tunnelFloorPermille = 940
    /// Decision 1096's `lampThreshold` (0.05).
    public static let lampThresholdPermille = 50
    /// Decision 1096's back / middle / front weights of a car.
    public static let carBackWeightPermille = 250
    public static let carMidWeightPermille = 500
    public static let carFrontWeightPermille = 250

    // MARK: Residential facade

    /// FNV-1a 64-bit.
    public static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3
    /// A footprint's centre is snapped to this grid before hashing.
    public static let quantumMillimetres = 500
    /// The hashed storey jitter: one of these steps either way.
    public static let storeyJitterStepMillimetres = 50
    public static let storeyJitterSteps = 2
    /// Window pitches are whole steps of this.
    public static let bayPitchStepMillimetres = 100
    /// Decision 817's `narrowShare` (0.6) and `sideBays` (1, 1.5, 2).
    public static let narrowSharePermille = 600
    public static let sideBayMultipliersPermille = [1000, 1500, 2000]
    /// Base colours a facade (or its proxy) picks from.
    public static let paletteCount = 8
    /// The windows the standard cases count lit at the night share.
    public static let litSampleWindows = 100

    public static let slotSpecs: [Map3DNightTunnelFacadeSlotSpec] = [
        Map3DNightTunnelFacadeSlotSpec(slot: .grid, minFloors: 4, maxFloors: 120, baseStoreyMillimetres: 3100, minBayPitchMillimetres: 2800, maxBayPitchMillimetres: 3600, vertexCost: 48, drawCost: 1, topWindowBandPermille: 120),
        Map3DNightTunnelFacadeSlotSpec(slot: .balconies, minFloors: 6, maxFloors: 60, baseStoreyMillimetres: 3200, minBayPitchMillimetres: 3000, maxBayPitchMillimetres: 4000, vertexCost: 192, drawCost: 2, topWindowBandPermille: 150),
        Map3DNightTunnelFacadeSlotSpec(slot: .hongKong, minFloors: 12, maxFloors: 120, baseStoreyMillimetres: 2950, minBayPitchMillimetres: 2400, maxBayPitchMillimetres: 3000, vertexCost: 168, drawCost: 2, topWindowBandPermille: 100),
        Map3DNightTunnelFacadeSlotSpec(slot: .walkupPlaster, minFloors: 1, maxFloors: 7, baseStoreyMillimetres: 3000, minBayPitchMillimetres: 2000, maxBayPitchMillimetres: 3200, vertexCost: 72, drawCost: 1, topWindowBandPermille: 200),
        Map3DNightTunnelFacadeSlotSpec(slot: .brickLowrise, minFloors: 1, maxFloors: 5, baseStoreyMillimetres: 2900, minBayPitchMillimetres: 2200, maxBayPitchMillimetres: 3000, vertexCost: 72, drawCost: 1, topWindowBandPermille: 220),
        Map3DNightTunnelFacadeSlotSpec(slot: .ribbon, minFloors: 3, maxFloors: 40, baseStoreyMillimetres: 3800, minBayPitchMillimetres: 3600, maxBayPitchMillimetres: 4800, vertexCost: 96, drawCost: 1, topWindowBandPermille: 180),
    ]

    public static let regionSpecs: [Map3DNightTunnelFacadeRegionSpec] = [
        Map3DNightTunnelFacadeRegionSpec(region: .taiwan, storeyOffsetMillimetres: 50, weightsPermille: [220, 260, 0, 300, 120, 100]),
        Map3DNightTunnelFacadeRegionSpec(region: .japanKansai, storeyOffsetMillimetres: 0, weightsPermille: [260, 300, 0, 180, 60, 200]),
        Map3DNightTunnelFacadeRegionSpec(region: .japanKanto, storeyOffsetMillimetres: 0, weightsPermille: [280, 320, 0, 140, 40, 220]),
        Map3DNightTunnelFacadeRegionSpec(region: .hongKong, storeyOffsetMillimetres: -50, weightsPermille: [150, 150, 550, 80, 0, 70]),
    ]

    // MARK: Budget

    /// A facade falls back to a box proxy when, after it, fewer than these
    /// vertices or draws would be left in the tile.
    public static let degradeVertexFloor = 4_096
    public static let degradeDrawFloor = 8
    /// What a box proxy costs.
    public static let proxyVertexCost = 24
    public static let proxyDrawCost = 1

    // MARK: Input limits

    public static let maxPathLengthMillimetres = 1_000_000_000
    public static let maxCars = 32
    public static let carLengthRangeMillimetres = 1_000...40_000
    public static let carGapRangeMillimetres = 0...2_000
    public static let maxCoordinateMagnitudeMillimetres = 1_000_000_000
    public static let floorsRange = 1...120
    public static let footprintRangeMillimetres = 2_000...300_000

    // MARK: Scenarios and standard cases

    public static let scenarios: [Map3DNightTunnelFacadeScenario] = [
        Map3DNightTunnelFacadeScenario(id: "S01-day-mountain-long-tunnel", region: .taiwan, focus: .tunnel, ambientLightsPermille: 80, summary: "A daytime train enters a long mountain tunnel; its cars light one after another."),
        Map3DNightTunnelFacadeScenario(id: "S02-dusk-river-tunnel-exit", region: .japanKansai, focus: .tunnel, ambientLightsPermille: 420, summary: "At dusk a train leaves the tunnel under a river; its cars fall back to the dusk saloon light."),
        Map3DNightTunnelFacadeScenario(id: "S03-night-hsr-metro-arrival", region: .japanKanto, focus: .tunnel, ambientLightsPermille: 900, summary: "At night a high-speed or metro train runs out of its tunnel into the station; the windows stay at full light."),
        Map3DNightTunnelFacadeScenario(id: "S04-dusk-200-hysteresis", region: .japanKansai, focus: .hysteresis, ambientLightsPermille: 200, summary: "Ambient lights wander round 200 and 700 permille; the tier does not flicker."),
        Map3DNightTunnelFacadeScenario(id: "S05-tier-band-boundaries", region: .taiwan, focus: .lighting, ambientLightsPermille: 700, summary: "The three bands' edges: 0, 200, 700 and 1000 permille."),
        Map3DNightTunnelFacadeScenario(id: "S06-portal-curve-symmetry", region: .taiwan, focus: .tunnel, ambientLightsPermille: 0, summary: "One portal sampled -6 m to +6 m: the curve is 0, 500 and 1000 and symmetric."),
        Map3DNightTunnelFacadeScenario(id: "S07-taiwan-residential-hash", region: .taiwan, focus: .facade, ambientLightsPermille: 1000, summary: "A Taiwan residential tower keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id: "S08-kansai-residential-hash", region: .japanKansai, focus: .facade, ambientLightsPermille: 1000, summary: "A low Kansai block keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id: "S09-kanto-residential-hash", region: .japanKanto, focus: .facade, ambientLightsPermille: 1000, summary: "A Kanto mid-rise keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id: "S10-hongkong-residential-hash", region: .hongKong, focus: .facade, ambientLightsPermille: 1000, summary: "A Hong Kong tower keeps its facade wherever the scene lists it."),
        Map3DNightTunnelFacadeScenario(id: "S11-tight-budget-box-proxy", region: .taiwan, focus: .budget, ambientLightsPermille: 1000, summary: "A tile with little budget left draws a box proxy with the same colour and top band."),
        Map3DNightTunnelFacadeScenario(id: "S12-reject-out-of-range-input", region: .taiwan, focus: .rejection, ambientLightsPermille: 0, summary: "Negative floors and other out-of-range input are refused, not clamped."),
    ]

    public static let standardCases: [Map3DNightTunnelFacadeCase] = [
        Map3DNightTunnelFacadeCase(id: "C01", scenarioID: "S05-tier-band-boundaries", kind: .tier, inputs: [0, -1], expected: "tier=day;dim=1000;residential=0;commercial=120;saloon=0;headlamp=0;taillamp=0;platform=0;ballast=0"),
        Map3DNightTunnelFacadeCase(id: "C02", scenarioID: "S05-tier-band-boundaries", kind: .tier, inputs: [200, 0], expected: "tier=dusk;dim=720;residential=380;commercial=560;saloon=620;headlamp=800;taillamp=800;platform=350;ballast=150"),
        Map3DNightTunnelFacadeCase(id: "C03", scenarioID: "S05-tier-band-boundaries", kind: .tier, inputs: [700, 1], expected: "tier=night;dim=420;residential=640;commercial=300;saloon=1000;headlamp=1000;taillamp=1000;platform=600;ballast=300"),
        Map3DNightTunnelFacadeCase(id: "C04", scenarioID: "S05-tier-band-boundaries", kind: .tier, inputs: [690, 2], expected: "tier=night;dim=420;residential=640;commercial=300;saloon=1000;headlamp=1000;taillamp=1000;platform=600;ballast=300"),
        Map3DNightTunnelFacadeCase(id: "C05", scenarioID: "S04-dusk-200-hysteresis", kind: .tierSequence, inputs: [190, 200, 199, 180, 176, 175, 174, 690, 700, 676, 675, 674], expected: "tiers=day,dusk,dusk,dusk,dusk,dusk,day,dusk,night,night,night,dusk"),
        Map3DNightTunnelFacadeCase(id: "C06", scenarioID: "S06-portal-curve-symmetry", kind: .point, inputs: [100000, 40000, 90000, 34000, 37000, 40000, 43000, 46000], expected: "immersion=0,156,500,844,1000"),
        Map3DNightTunnelFacadeCase(id: "C07", scenarioID: "S06-portal-curve-symmetry", kind: .point, inputs: [100000, 40000, 90000, 33000, 34001, 39999, 40001, 84000, 87000, 90000, 96000, 99000], expected: "immersion=0,0,500,500,1000,844,500,0,0"),
        Map3DNightTunnelFacadeCase(id: "C08", scenarioID: "S01-day-mountain-long-tunnel", kind: .train, inputs: [80, -1, 2000000, 500000, 1500000, 506000, 6, 20000, 500], expected: "tier=day;immersion=287,0,0,0,0,0;window=269,0,0,0,0,0;headlamp=269;taillamp=0"),
        Map3DNightTunnelFacadeCase(id: "C09", scenarioID: "S02-dusk-river-tunnel-exit", kind: .train, inputs: [420, 1, 600000, 100000, 300000, 310000, 4, 18000, 600], expected: "tier=dusk;immersion=438,1000,1000,1000;window=620,940,940,940;headlamp=800;taillamp=940"),
        Map3DNightTunnelFacadeCase(id: "C10", scenarioID: "S03-night-hsr-metro-arrival", kind: .train, inputs: [900, 2, 400000, 0, 250000, 262000, 6, 20000, 300], expected: "tier=night;immersion=380,1000,1000,1000,1000,1000;window=1000,1000,1000,1000,1000,1000;headlamp=1000;taillamp=1000"),
        Map3DNightTunnelFacadeCase(id: "C11", scenarioID: "S07-taiwan-residential-hash", kind: .facade, inputs: [0, 123456, -78901, 12, 24000, 16000], expected: "slot=balconies;qx=123500;qz=-79000;aspect=666;hash=a9946ea214f20c2a;storey=3200;height=38400;pitch=3800;side=1000;seed=2845077154;color=1;band=150;lit=65"),
        Map3DNightTunnelFacadeCase(id: "C12", scenarioID: "S08-kansai-residential-hash", kind: .facade, inputs: [1, -3456789, 2345678, 4, 9000, 14000], expected: "slot=walkupPlaster;qx=-3457000;qz=2345500;aspect=642;hash=a93e90076a14392d;storey=3050;height=12200;pitch=2000;side=1000;seed=2839449607;color=1;band=200;lit=68"),
        Map3DNightTunnelFacadeCase(id: "C13", scenarioID: "S09-kanto-residential-hash", kind: .facade, inputs: [2, 987654, 12345, 18, 30000, 12000], expected: "slot=balconies;qx=987500;qz=12500;aspect=400;hash=0695d386b918dd22;storey=3300;height=59400;pitch=4000;side=1000;seed=110482310;color=6;band=150;lit=64"),
        Map3DNightTunnelFacadeCase(id: "C14", scenarioID: "S10-hongkong-residential-hash", kind: .facade, inputs: [3, -55555, -66666, 40, 22000, 20000], expected: "slot=hongKong;qx=-55500;qz=-66500;aspect=909;hash=5c8e4ef6f1f5d1cc;storey=3000;height=120000;pitch=2500;side=1000;seed=1552830198;color=4;band=100;lit=66"),
        Map3DNightTunnelFacadeCase(id: "C15", scenarioID: "S11-tight-budget-box-proxy", kind: .budget, inputs: [0, 5000, 5000, 14, 20000, 18000, 4100, 12], expected: "slot=grid;proxy=1;vertices=24;draws=1;color=6;band=120"),
        Map3DNightTunnelFacadeCase(id: "C16", scenarioID: "S12-reject-out-of-range-input", kind: .facade, inputs: [0, 0, 0, -3, 12000, 12000], expected: "error=floorsOutOfRange"),
    ]

    // MARK: Basis of every number

    public static let basisEntries: [Map3DNightTunnelFacadeBasisEntry] = [
        Map3DNightTunnelFacadeBasisEntry(key: "tier.partition", basis: .exactMath, value: "day 0..<200, dusk 200..<700, night 700...1000"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.hysteresisRule", basis: .exactMath, value: "rise at once; fall only when tier(ambient + 25) is lower"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.hermite", basis: .exactMath, value: "1000*u^2*(3S-2u)/S^3, S = 12000, half up"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.composition", basis: .exactMath, value: "max(ambientFloor, immersion*940/1000)"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.fnv1a64", basis: .exactMath, value: "offset 0xcbf29ce484222325, prime 0x100000001b3"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.slotPick", basis: .exactMath, value: "hash mod the eligible weights' sum, slot order"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.portalRampHalfSpan", basis: .alignedDecision, value: "6000 mm (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.portalSearchRadius", basis: .alignedDecision, value: "8000 mm (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.floor", basis: .alignedDecision, value: "940 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.lampThreshold", basis: .alignedDecision, value: "50 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tunnel.carWeights", basis: .alignedDecision, value: "250/500/250 permille (decision 1096)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.night.cityAmbientDim", basis: .alignedDecision, value: "420 permille (decision 721 dim)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.night.ballastLit", basis: .alignedDecision, value: "300 permille (decision 721 trackLit)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.night.platformPool", basis: .alignedDecision, value: "600 permille (decision 721 platformPool)"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.narrowShare", basis: .alignedDecision, value: "600 permille (decision 817)"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.sideBayMultipliers", basis: .alignedDecision, value: "1000/1500/2000 permille (decision 817)"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.thresholds", basis: .gameDefault, value: "200 and 700 permille"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.hysteresis", basis: .gameDefault, value: "25 permille"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.day.profile", basis: .gameDefault, value: "dim 1000, commercial 120, the rest 0"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.dusk.profile", basis: .gameDefault, value: "dim 720, residential 380, commercial 560, saloon 620, lamps 800, platform 350, ballast 150"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.night.litShares", basis: .gameDefault, value: "residential 640, commercial 300"),
        Map3DNightTunnelFacadeBasisEntry(key: "tier.night.trainLight", basis: .gameDefault, value: "saloon 1000, headlamp 1000, taillamp 1000"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.regionWeights", basis: .gameDefault, value: "four regions' six weights"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.slotFloors", basis: .gameDefault, value: "each slot's floor range"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.storeys", basis: .gameDefault, value: "slot base, region offset, jitter +-2 x 50 mm"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.bayPitch", basis: .gameDefault, value: "each slot's pitch range in 100 mm steps"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.topWindowBand", basis: .gameDefault, value: "each slot's top band share"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.quantum", basis: .gameDefault, value: "500 mm"),
        Map3DNightTunnelFacadeBasisEntry(key: "facade.palette", basis: .gameDefault, value: "8 base colours"),
        Map3DNightTunnelFacadeBasisEntry(key: "budget.slotCosts", basis: .gameDefault, value: "each slot's vertices and draws"),
        Map3DNightTunnelFacadeBasisEntry(key: "budget.degradeFloors", basis: .gameDefault, value: "4096 vertices, 8 draws"),
        Map3DNightTunnelFacadeBasisEntry(key: "budget.proxyCost", basis: .gameDefault, value: "24 vertices, 1 draw"),
        Map3DNightTunnelFacadeBasisEntry(key: "input.limits", basis: .gameDefault, value: "path 1 000 km, 32 cars, floors 1...120, footprint 2...300 m, coordinates +-1 000 km"),
    ]

    /// The numbers no device has measured yet.
    public static var pendingKeys: [String] {
        basisEntries.filter { $0.basis == .gameDefault }.map(\.key)
    }

    public static func profile(_ tier: Map3DNightTunnelFacadeTier) -> Map3DNightTunnelFacadeTierProfile {
        tierProfiles[tier.index]
    }

    public static func slotSpec(_ slot: Map3DNightTunnelFacadeSlot) -> Map3DNightTunnelFacadeSlotSpec {
        slotSpecs.first { $0.slot == slot } ?? slotSpecs[0]
    }

    public static func regionSpec(_ region: Map3DNightTunnelFacadeRegion) -> Map3DNightTunnelFacadeRegionSpec {
        regionSpecs.first { $0.region == region } ?? regionSpecs[0]
    }
}
