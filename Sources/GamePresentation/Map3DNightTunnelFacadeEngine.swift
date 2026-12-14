import Foundation

// Decision 1508: the integer engine of ``Map3DNightTunnelFacadeRegistry``.
// Every division here has a non-negative numerator and a positive
// denominator (or goes through `floorDivide`), so Swift's truncation and
// Python's floor division agree and the audit can recompute each value.

/// Decision 1508: why an input is refused. Nothing is clamped silently.
public enum Map3DNightTunnelFacadeError: String, Error, Sendable, Equatable, Codable, CaseIterable {
    case ambientOutOfRange
    case previousTierOutOfRange
    case pathLengthOutOfRange
    case tunnelIntervalInvalid
    case positionOutOfRange
    case consistInvalid
    case regionUnknown
    case coordinateOutOfRange
    case floorsOutOfRange
    case footprintOutOfRange
    case budgetNegative
    case caseInputMalformed
}

/// Decision 1508: one tunnel along a path, `[start, end)` millimetres.
public struct Map3DNightTunnelFacadeTunnelInterval: Sendable, Equatable, Codable {
    public var startMillimetres: Int
    public var endMillimetres: Int

    public init(startMillimetres: Int, endMillimetres: Int) {
        self.startMillimetres = startMillimetres
        self.endMillimetres = endMillimetres
    }
}

/// Decision 1508: a path with its tunnels, checked when made. A tunnel
/// that starts at 0 or ends at the path's end has no portal there (as
/// decision 1096's search stops at the path's ends).
public struct Map3DNightTunnelFacadeTrackPath: Sendable, Equatable, Codable {
    public let lengthMillimetres: Int
    public let tunnels: [Map3DNightTunnelFacadeTunnelInterval]

    public init(lengthMillimetres: Int, tunnels: [Map3DNightTunnelFacadeTunnelInterval]) throws(Map3DNightTunnelFacadeError) {
        guard lengthMillimetres >= 1, lengthMillimetres <= Map3DNightTunnelFacadeRegistry.maxPathLengthMillimetres else {
            throw .pathLengthOutOfRange
        }
        var previousEnd = -1
        for tunnel in tunnels {
            guard tunnel.startMillimetres >= 0, tunnel.startMillimetres < tunnel.endMillimetres,
                  tunnel.endMillimetres <= lengthMillimetres, tunnel.startMillimetres > previousEnd else {
                throw .tunnelIntervalInvalid
            }
            previousEnd = tunnel.endMillimetres
        }
        self.lengthMillimetres = lengthMillimetres
        self.tunnels = tunnels
    }

    /// Whether `position` is inside a tunnel.
    public func isTunnel(_ position: Int) -> Bool {
        tunnels.contains { position >= $0.startMillimetres && position < $0.endMillimetres }
    }

    /// The portals: each `(position, entersTunnel)`, entering when the
    /// tunnel lies at larger positions.
    public var portals: [(position: Int, entersTunnel: Bool)] {
        var result: [(position: Int, entersTunnel: Bool)] = []
        for tunnel in tunnels {
            if tunnel.startMillimetres > 0 { result.append((tunnel.startMillimetres, true)) }
            if tunnel.endMillimetres < lengthMillimetres { result.append((tunnel.endMillimetres, false)) }
        }
        return result
    }
}

/// Decision 1508: a train's cars through the portal ramp.
public struct Map3DNightTunnelFacadeTrainLight: Sendable, Equatable, Codable {
    public var tier: Map3DNightTunnelFacadeTier
    /// Leading car first.
    public var carImmersionPermille: [Int]
    public var windowPermille: [Int]
    public var headlampPermille: Int
    public var taillampPermille: Int
}

/// Decision 1508: one building's facade.
public struct Map3DNightTunnelFacadeFootprint: Sendable, Equatable, Codable {
    public var region: Map3DNightTunnelFacadeRegion
    public var centreXMillimetres: Int
    public var centreZMillimetres: Int
    public var floors: Int
    public var widthMillimetres: Int
    public var depthMillimetres: Int

    public init(region: Map3DNightTunnelFacadeRegion, centreXMillimetres: Int, centreZMillimetres: Int, floors: Int,
                widthMillimetres: Int, depthMillimetres: Int) {
        self.region = region
        self.centreXMillimetres = centreXMillimetres
        self.centreZMillimetres = centreZMillimetres
        self.floors = floors
        self.widthMillimetres = widthMillimetres
        self.depthMillimetres = depthMillimetres
    }
}

public struct Map3DNightTunnelFacadeSelection: Sendable, Equatable, Codable {
    public var slot: Map3DNightTunnelFacadeSlot
    public var quantizedXMillimetres: Int
    public var quantizedZMillimetres: Int
    public var aspectPermille: Int
    public var hash: UInt64
    public var storeyMillimetres: Int
    public var heightMillimetres: Int
    public var bayPitchMillimetres: Int
    public var sideBayMultiplierPermille: Int
    public var litSeed: UInt32
    public var baseColorIndex: Int
    public var topWindowBandPermille: Int
}

public struct Map3DNightTunnelFacadeBudgetDecision: Sendable, Equatable, Codable {
    public var selection: Map3DNightTunnelFacadeSelection
    public var degradeToBoxProxy: Bool
    public var vertices: Int
    public var draws: Int
    /// Kept from the selection, not hashed again.
    public var baseColorIndex: Int
    public var topWindowBandPermille: Int
}

public enum Map3DNightTunnelFacadeEngine {
    typealias Registry = Map3DNightTunnelFacadeRegistry

    // MARK: Integer helpers

    /// Floor division (Python's `//`) for a positive divisor.
    public static func floorDivide(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && a < 0) ? q - 1 : q
    }

    /// FNV-1a 64-bit of `bytes`.
    public static func fnv1a64<S: Sequence>(_ bytes: S) -> UInt64 where S.Element == UInt8 {
        var hash = Registry.fnvOffsetBasis
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* Registry.fnvPrime
        }
        return hash
    }

    /// FNV-1a 64-bit of `text`'s UTF-8.
    public static func fnv1a64(_ text: String) -> UInt64 { fnv1a64(Array(text.utf8)) }

    static func hex16(_ value: UInt64) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }

    // MARK: Tiered lighting

    /// The tier of a share in 0...1000 with no history; above 1000 (only
    /// reached as `ambient + hysteresis`) it is night.
    public static func rawTier(_ ambientPermille: Int) -> Map3DNightTunnelFacadeTier {
        if ambientPermille >= Registry.nightFromPermille { return .night }
        if ambientPermille >= Registry.duskFromPermille { return .dusk }
        return .day
    }

    /// The tier for `ambientLightsPermille` given the tier before it: a
    /// higher tier is taken as soon as its band is reached, a lower one
    /// only once the share is ``Map3DNightTunnelFacadeRegistry/hysteresisPermille``
    /// below where the current tier began.
    public static func tier(ambientLightsPermille ambient: Int,
                            previous: Map3DNightTunnelFacadeTier?) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeTier {
        guard (0...1000).contains(ambient) else { throw .ambientOutOfRange }
        let raw = rawTier(ambient)
        guard let previous else { return raw }
        if raw.index > previous.index { return raw }
        let held = rawTier(ambient + Registry.hysteresisPermille)
        if held.index < previous.index { return held }
        return previous
    }

    /// A sequence of tiers, the first with no history.
    public static func tiers(_ ambients: [Int]) throws(Map3DNightTunnelFacadeError) -> [Map3DNightTunnelFacadeTier] {
        var result: [Map3DNightTunnelFacadeTier] = []
        var previous: Map3DNightTunnelFacadeTier?
        for ambient in ambients {
            let next = try tier(ambientLightsPermille: ambient, previous: previous)
            result.append(next)
            previous = next
        }
        return result
    }

    // MARK: Tunnel window light curve

    /// The portal ramp at a signed depth (positive inside the tunnel):
    /// `3t² − 2t³` with `t = u / S`, `u = clamp(depth + 6000, 0, 12000)`,
    /// `S = 12000`, as `1000·u²·(3S − 2u) / S³` rounded half up. Exact in
    /// 64-bit integers (the numerator is at most about 5.2·10¹⁵) and
    /// symmetric: `ramp(d) + ramp(−d) == 1000` for every millimetre.
    public static func hermitePermille(signedDepthMillimetres depth: Int) -> Int {
        let span = Int64(Registry.portalRampSpanMillimetres)
        let u = min(max(Int64(depth) + Int64(Registry.portalRampHalfSpanMillimetres), 0), span)
        let numerator = 1000 * u * u * (3 * span - 2 * u)
        let denominator = span * span * span
        return Int((2 * numerator + denominator) / (2 * denominator))
    }

    /// A point's immersion (0 outside, 1000 inside, 500 at a portal) from
    /// the nearest portal within the search radius.
    public static func pointImmersion(at position: Int,
                                      path: Map3DNightTunnelFacadeTrackPath) throws(Map3DNightTunnelFacadeError) -> Int {
        guard position >= 0, position <= path.lengthMillimetres else { throw .positionOutOfRange }
        var nearest: (gap: Int, position: Int, entersTunnel: Bool)?
        for portal in path.portals {
            let gap = abs(position - portal.position)
            guard gap <= Registry.portalSearchRadiusMillimetres else { continue }
            if nearest.map({ gap < $0.gap }) ?? true { nearest = (gap, portal.position, portal.entersTunnel) }
        }
        guard let portal = nearest else { return path.isTunnel(position) ? 1000 : 0 }
        let depth = portal.entersTunnel ? position - portal.position : portal.position - position
        return hermitePermille(signedDepthMillimetres: depth)
    }

    /// A car's immersion: its back, middle and front weighted 250/500/250,
    /// rounded half up.
    public static func carImmersion(back: Int, mid: Int, front: Int,
                                    path: Map3DNightTunnelFacadeTrackPath) throws(Map3DNightTunnelFacadeError) -> Int {
        let a = try pointImmersion(at: back, path: path)
        let m = try pointImmersion(at: mid, path: path)
        let b = try pointImmersion(at: front, path: path)
        let weighted = Registry.carBackWeightPermille * a + Registry.carMidWeightPermille * m + Registry.carFrontWeightPermille * b
        return (weighted + 500) / 1000
    }

    /// The light a tunnel alone gives a car: `immersion × 940 / 1000`.
    public static func tunnelLightPermille(immersion: Int) -> Int {
        immersion * Registry.tunnelFloorPermille / 1000
    }

    /// `max(ambientFloor, immersion × 940 / 1000)`.
    public static func effectiveTrainWindowPermille(ambientFloorPermille: Int, tunnelImmersionPermille: Int) -> Int {
        max(ambientFloorPermille, tunnelLightPermille(immersion: tunnelImmersionPermille))
    }

    /// An end lamp: the tier's own, or the tunnel's light once it reaches
    /// the lamp threshold, whichever is more.
    public static func lampPermille(tierLampPermille: Int, tunnelImmersionPermille: Int) -> Int {
        let tunnel = tunnelLightPermille(immersion: tunnelImmersionPermille)
        return max(tierLampPermille, tunnel >= Registry.lampThresholdPermille ? tunnel : 0)
    }

    /// A train whose leading car's front is at `head`, running towards
    /// larger positions, `cars` cars of `carLength` with `gap` between.
    public static func trainLight(ambientLightsPermille: Int, previous: Map3DNightTunnelFacadeTier?,
                                  path: Map3DNightTunnelFacadeTrackPath, headMillimetres head: Int, cars: Int,
                                  carLengthMillimetres carLength: Int,
                                  gapMillimetres gap: Int) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeTrainLight {
        let lightingTier = try tier(ambientLightsPermille: ambientLightsPermille, previous: previous)
        guard (1...Registry.maxCars).contains(cars), Registry.carLengthRangeMillimetres.contains(carLength),
              Registry.carGapRangeMillimetres.contains(gap) else { throw .consistInvalid }
        let profile = Registry.profile(lightingTier)
        var immersions: [Int] = []
        for car in 0..<cars {
            let front = head - car * (carLength + gap)
            let back = front - carLength
            guard back >= 0, front <= path.lengthMillimetres else { throw .positionOutOfRange }
            immersions.append(try carImmersion(back: back, mid: back + carLength / 2, front: front, path: path))
        }
        let windows = immersions.map {
            effectiveTrainWindowPermille(ambientFloorPermille: profile.trainSaloonLightPermille, tunnelImmersionPermille: $0)
        }
        return Map3DNightTunnelFacadeTrainLight(
            tier: lightingTier, carImmersionPermille: immersions, windowPermille: windows,
            headlampPermille: lampPermille(tierLampPermille: profile.headlampPermille, tunnelImmersionPermille: immersions[0]),
            taillampPermille: lampPermille(tierLampPermille: profile.taillampPermille, tunnelImmersionPermille: immersions[cars - 1]))
    }

    // MARK: Residential facade

    /// Snaps a coordinate to the nearest point of the 500 mm grid (half up).
    public static func quantize(_ millimetres: Int) -> Int {
        let q = Registry.quantumMillimetres
        return floorDivide(millimetres + q / 2, q) * q
    }

    /// The text hashed for a footprint; the same building gives the same
    /// text whatever order a scene builds it in.
    public static func hashKey(region: Map3DNightTunnelFacadeRegion, quantizedX: Int, quantizedZ: Int, floors: Int,
                               aspectPermille: Int) -> String {
        "1508|\(region.rawValue)|\(quantizedX)|\(quantizedZ)|\(floors)|\(aspectPermille)"
    }

    public static func selectFacade(_ footprint: Map3DNightTunnelFacadeFootprint) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeSelection {
        let limit = Registry.maxCoordinateMagnitudeMillimetres
        guard (-limit...limit).contains(footprint.centreXMillimetres), (-limit...limit).contains(footprint.centreZMillimetres) else {
            throw .coordinateOutOfRange
        }
        guard Registry.floorsRange.contains(footprint.floors) else { throw .floorsOutOfRange }
        guard Registry.footprintRangeMillimetres.contains(footprint.widthMillimetres),
              Registry.footprintRangeMillimetres.contains(footprint.depthMillimetres) else { throw .footprintOutOfRange }
        let qx = quantize(footprint.centreXMillimetres)
        let qz = quantize(footprint.centreZMillimetres)
        let shorter = min(footprint.widthMillimetres, footprint.depthMillimetres)
        let longer = max(footprint.widthMillimetres, footprint.depthMillimetres)
        let aspect = shorter * 1000 / longer
        let hash = fnv1a64(hashKey(region: footprint.region, quantizedX: qx, quantizedZ: qz, floors: footprint.floors,
                                   aspectPermille: aspect))
        let region = Registry.regionSpec(footprint.region)
        let eligible = Registry.slotSpecs.filter {
            region.weight($0.slot) > 0 && footprint.floors >= $0.minFloors && footprint.floors <= $0.maxFloors
        }
        let total = eligible.reduce(0) { $0 + region.weight($1.slot) }
        guard total > 0 else { throw .floorsOutOfRange }
        var pick = Int(hash % UInt64(total))
        var chosen = eligible[eligible.count - 1]
        for spec in eligible {
            let weight = region.weight(spec.slot)
            if pick < weight { chosen = spec; break }
            pick -= weight
        }
        let jitterChoices = UInt64(2 * Registry.storeyJitterSteps + 1)
        let jitter = (Int((hash >> 16) % jitterChoices) - Registry.storeyJitterSteps) * Registry.storeyJitterStepMillimetres
        let storey = chosen.baseStoreyMillimetres + region.storeyOffsetMillimetres + jitter
        let pitchSteps = (chosen.maxBayPitchMillimetres - chosen.minBayPitchMillimetres) / Registry.bayPitchStepMillimetres + 1
        let pitch = chosen.minBayPitchMillimetres + Int((hash >> 24) % UInt64(pitchSteps)) * Registry.bayPitchStepMillimetres
        let multipliers = Registry.sideBayMultipliersPermille
        let side = aspect < Registry.narrowSharePermille ? multipliers[Int((hash >> 40) % UInt64(multipliers.count))] : multipliers[0]
        return Map3DNightTunnelFacadeSelection(
            slot: chosen.slot, quantizedXMillimetres: qx, quantizedZMillimetres: qz, aspectPermille: aspect, hash: hash,
            storeyMillimetres: storey, heightMillimetres: storey * footprint.floors, bayPitchMillimetres: pitch,
            sideBayMultiplierPermille: side, litSeed: UInt32(truncatingIfNeeded: hash >> 32),
            baseColorIndex: Int((hash >> 56) % UInt64(Registry.paletteCount)),
            topWindowBandPermille: chosen.topWindowBandPermille)
    }

    /// How many of a facade's first `windows` windows are lit at
    /// `sharePermille`: window `i` is lit when the hash of `lit|seed|i`
    /// modulo 1000 is below the share, so a higher share lights a superset.
    public static func litWindowCount(seed: UInt32, windows: Int, sharePermille: Int) -> Int {
        guard windows > 0 else { return 0 }
        return (0..<windows).filter { fnv1a64("lit|\(seed)|\($0)") % 1000 < UInt64(max(0, sharePermille)) }.count
    }

    /// Whether a selection fits the tile's remaining budget or falls back
    /// to a box proxy, keeping its colour and top band without hashing again.
    public static func budgetDecision(_ selection: Map3DNightTunnelFacadeSelection, remainingVertices: Int,
                                      remainingDraws: Int) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeBudgetDecision {
        guard remainingVertices >= 0, remainingDraws >= 0 else { throw .budgetNegative }
        let spec = Registry.slotSpec(selection.slot)
        let degrade = remainingVertices < Registry.degradeVertexFloor + spec.vertexCost
            || remainingDraws < Registry.degradeDrawFloor + spec.drawCost
        return Map3DNightTunnelFacadeBudgetDecision(
            selection: selection, degradeToBoxProxy: degrade,
            vertices: degrade ? Registry.proxyVertexCost : spec.vertexCost,
            draws: degrade ? Registry.proxyDrawCost : spec.drawCost,
            baseColorIndex: selection.baseColorIndex, topWindowBandPermille: selection.topWindowBandPermille)
    }

    // MARK: Standard cases

    /// A standard case's canonical line (or `error=<reason>`).
    public static func evaluate(_ standardCase: Map3DNightTunnelFacadeCase) -> String {
        do throws(Map3DNightTunnelFacadeError) {
            return try canonicalLine(kind: standardCase.kind, inputs: standardCase.inputs)
        } catch {
            return "error=\(error.rawValue)"
        }
    }

    static func previousTier(_ index: Int) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeTier? {
        if index == -1 { return nil }
        guard let tier = Map3DNightTunnelFacadeTier(index: index) else { throw .previousTierOutOfRange }
        return tier
    }

    static func footprint(_ inputs: [Int]) throws(Map3DNightTunnelFacadeError) -> Map3DNightTunnelFacadeFootprint {
        guard let region = Map3DNightTunnelFacadeRegion(index: inputs[0]) else { throw .regionUnknown }
        return Map3DNightTunnelFacadeFootprint(region: region, centreXMillimetres: inputs[1], centreZMillimetres: inputs[2],
                                               floors: inputs[3], widthMillimetres: inputs[4], depthMillimetres: inputs[5])
    }

    static func joined(_ values: [Int]) -> String { values.map(String.init).joined(separator: ",") }

    static func canonicalLine(kind: Map3DNightTunnelFacadeCaseKind, inputs: [Int]) throws(Map3DNightTunnelFacadeError) -> String {
        switch kind {
        case .tier:
            guard inputs.count == 2 else { throw .caseInputMalformed }
            let p = Registry.profile(try tier(ambientLightsPermille: inputs[0], previous: try previousTier(inputs[1])))
            return "tier=\(p.tier.rawValue);dim=\(p.cityAmbientDimPermille);residential=\(p.residentialLitSharePermille);"
                + "commercial=\(p.commercialLitSharePermille);saloon=\(p.trainSaloonLightPermille);"
                + "headlamp=\(p.headlampPermille);taillamp=\(p.taillampPermille);platform=\(p.platformPoolPermille);"
                + "ballast=\(p.ballastLitPermille)"
        case .tierSequence:
            guard !inputs.isEmpty else { throw .caseInputMalformed }
            return "tiers=" + (try tiers(inputs)).map(\.rawValue).joined(separator: ",")
        case .point:
            guard inputs.count >= 4 else { throw .caseInputMalformed }
            let path = try Map3DNightTunnelFacadeTrackPath(
                lengthMillimetres: inputs[0],
                tunnels: [Map3DNightTunnelFacadeTunnelInterval(startMillimetres: inputs[1], endMillimetres: inputs[2])])
            var values: [Int] = []
            for position in inputs.dropFirst(3) { values.append(try pointImmersion(at: position, path: path)) }
            return "immersion=" + joined(values)
        case .train:
            guard inputs.count == 9 else { throw .caseInputMalformed }
            let path = try Map3DNightTunnelFacadeTrackPath(
                lengthMillimetres: inputs[2],
                tunnels: [Map3DNightTunnelFacadeTunnelInterval(startMillimetres: inputs[3], endMillimetres: inputs[4])])
            let light = try trainLight(ambientLightsPermille: inputs[0], previous: try previousTier(inputs[1]), path: path,
                                       headMillimetres: inputs[5], cars: inputs[6], carLengthMillimetres: inputs[7],
                                       gapMillimetres: inputs[8])
            return "tier=\(light.tier.rawValue);immersion=\(joined(light.carImmersionPermille));"
                + "window=\(joined(light.windowPermille));headlamp=\(light.headlampPermille);taillamp=\(light.taillampPermille)"
        case .facade:
            guard inputs.count == 6 else { throw .caseInputMalformed }
            let s = try selectFacade(try footprint(inputs))
            let lit = litWindowCount(seed: s.litSeed, windows: Registry.litSampleWindows,
                                     sharePermille: Registry.profile(.night).residentialLitSharePermille)
            return "slot=\(s.slot.rawValue);qx=\(s.quantizedXMillimetres);qz=\(s.quantizedZMillimetres);"
                + "aspect=\(s.aspectPermille);hash=\(hex16(s.hash));storey=\(s.storeyMillimetres);"
                + "height=\(s.heightMillimetres);pitch=\(s.bayPitchMillimetres);side=\(s.sideBayMultiplierPermille);"
                + "seed=\(s.litSeed);color=\(s.baseColorIndex);band=\(s.topWindowBandPermille);lit=\(lit)"
        case .budget:
            guard inputs.count == 8 else { throw .caseInputMalformed }
            let s = try selectFacade(try footprint(Array(inputs.prefix(6))))
            let d = try budgetDecision(s, remainingVertices: inputs[6], remainingDraws: inputs[7])
            return "slot=\(s.slot.rawValue);proxy=\(d.degradeToBoxProxy ? 1 : 0);vertices=\(d.vertices);draws=\(d.draws);"
                + "color=\(d.baseColorIndex);band=\(d.topWindowBandPermille)"
        }
    }
}
