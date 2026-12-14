import GameCore

// Decision 1493 (MAP3D-CORRIDOR-LANDSCAPE-SPEC): the rules of
// ``Map3DCorridorLandscapeSpec`` as functions: a field outline quantized to
// a low-polygon parcel, its tone in the month's patchwork, a chunk's bytes
// and triangles and the mode they allow, the clearances that keep fields,
// trees and piers off the line and out of the river's channel, and the
// checker the whole specification has to pass. Integer arithmetic
// throughout but for a parcel's inset, which rounds back to centimetres.

/// Decision 1493: a point on the ground, in centimetres (x east, z north).
public struct Map3DCorridorPoint: Codable, Hashable, Sendable {
    public var x: Int
    public var z: Int

    public init(x: Int, z: Int) {
        self.x = x
        self.z = z
    }
}

/// Decision 1493: a field parcel kept for drawing: its outline
/// (counter-clockwise, at most the rules' corners), the outline inset by
/// the bund, and its seed.
public struct Map3DCorridorParcel: Codable, Hashable, Sendable {
    public var seed: UInt64
    public var outline: [Map3DCorridorPoint]
    public var inset: [Map3DCorridorPoint]
    public var insetCentimetres: Int
    public var areaSquareMetres: Int

    public init(seed: UInt64, outline: [Map3DCorridorPoint], inset: [Map3DCorridorPoint], insetCentimetres: Int, areaSquareMetres: Int) {
        self.seed = seed
        self.outline = outline
        self.inset = inset
        self.insetCentimetres = insetCentimetres
        self.areaSquareMetres = areaSquareMetres
    }
}

/// Decision 1493: what became of a field outline.
public enum Map3DCorridorParcelOutcome: Hashable, Sendable {
    case kept(Map3DCorridorParcel)
    /// Smaller than the rules' least area: noise.
    case tooSmall(areaSquareMetres: Int)
    /// Fewer than three distinct corners, or no area.
    case degenerate
    /// Too thin for its bund: the inset turned inside out.
    case collapsedByInset

    public var parcel: Map3DCorridorParcel? {
        if case let .kept(parcel) = self { return parcel }
        return nil
    }
}

/// Decision 1493: a chunk's estimated bytes and triangles, and how it may
/// be drawn.
public struct Map3DCorridorChunkEstimate: Codable, Hashable, Sendable {
    public var parcelCount: Int
    public var vertexCount: Int
    public var encodedBytes: Int
    public var nearTriangles: Int
    public var farTriangles: Int
    public var mode: Map3DCorridorChunkMode
}

/// Decision 1493: what stands beside the line.
public enum Map3DCorridorPlanting: Hashable, Sendable {
    /// A field parcel; the distance given is its nearest edge's.
    case parcel
    /// A tree; the distance given is its trunk's.
    case tree(kind: Map3DCorridorTreeKind, heightCentimetres: Int, crownRadiusCentimetres: Int)
}

/// Decision 1493: whether something may stand where it was asked to.
public enum Map3DCorridorClearanceVerdict: String, CaseIterable, Codable, Hashable, Sendable {
    case allowed
    /// Within the setback of a line on the ground.
    case tooCloseToLine
    /// A tree tall enough to grow into the deck's underside.
    case wouldPierceDeck
    /// On a pier's footprint.
    case onPierFootprint
}

extension Map3DCorridorBiome {
    /// Whether the biome is one of Taiwan's.
    public var isTaiwan: Bool {
        switch self {
        case .taiwanWesternPlain, .taiwanEastRiftValley: true
        case .tokaidoFujiTeaHills, .tokaidoNobiKansaiUrban, .sanyoSetoInlandTunnel, .kyushuVolcanicValley: false
        }
    }
}

public enum Map3DCorridorLandscapeEngine {
    // MARK: Hashing

    /// SplitMix64's finaliser: the same on every platform.
    public static func mix(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    static let toneSalt: UInt64 = 0x746F_6E65
    static let insetSalt: UInt64 = 0x6275_6E64

    /// The seed of the `index`th parcel of chunk (`column`, `row`).
    public static func parcelSeed(column: Int, row: Int, index: Int) -> UInt64 {
        let c = mix(UInt64(bitPattern: Int64(column)))
        let r = mix(UInt64(bitPattern: Int64(row)) ^ 0x5265_6769_6F6E)
        return mix(c ^ (r &* 31) ^ UInt64(bitPattern: Int64(index)))
    }

    // MARK: Seasonal tones

    /// The tone of the parcel `seed` in `month` under `calendar`. The
    /// parcel's draw depends on its seed alone, so a field planted early
    /// stays early through the year, and only the month's weights move it.
    public static func tone(seed: UInt64, month: Int, calendar: Map3DCorridorCropCalendar) -> Map3DCorridorParcelTone {
        let draw = Int(mix(seed ^ toneSalt) % 100)
        var running = 0
        let weights = calendar.weights(month: month)
        for (index, weight) in weights.enumerated() {
            running += weight
            if draw < running, let tone = Map3DCorridorParcelTone(rawValue: index) { return tone }
        }
        // Only for a table whose weights do not reach 100 (the checker's).
        let last = weights.lastIndex { $0 > 0 } ?? Map3DCorridorParcelTone.ploughedSoil.rawValue
        return Map3DCorridorParcelTone(rawValue: last) ?? .ploughedSoil
    }

    /// How many of `seeds` take each tone (index 0...7) in `month`.
    public static func toneCounts(seeds: [UInt64], month: Int, calendar: Map3DCorridorCropCalendar) -> [Int] {
        var counts = Array(repeating: 0, count: Map3DCorridorParcelTone.allCases.count)
        for seed in seeds { counts[tone(seed: seed, month: month, calendar: calendar).rawValue] += 1 }
        return counts
    }

    // MARK: Parcels

    /// Twice the signed area of `points` (positive counter-clockwise), in cm².
    public static func doubledArea(_ points: [Map3DCorridorPoint]) -> Int {
        guard points.count >= 3 else { return 0 }
        var sum = 0
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            sum += a.x * b.z - b.x * a.z
        }
        return sum
    }

    /// Twice the area of the triangle a corner makes with its neighbours.
    static func cornerWeight(_ points: [Map3DCorridorPoint], _ i: Int) -> Int {
        let n = points.count
        let p = points[(i + n - 1) % n], v = points[i], q = points[(i + 1) % n]
        return abs((v.x - p.x) * (q.z - v.z) - (v.z - p.z) * (q.x - v.x))
    }

    /// `points` with repeated corners (and a closing copy of the first) removed.
    static func distinctCorners(_ points: [Map3DCorridorPoint]) -> [Map3DCorridorPoint] {
        var result: [Map3DCorridorPoint] = []
        for point in points where result.last != point { result.append(point) }
        while result.count > 1, result.first == result.last { result.removeLast() }
        return result
    }

    /// Corners on a straight edge removed, then the corners that add the
    /// least area (Visvalingam's rule; the first of equals) until at most
    /// `maximumVertices` are left.
    public static func simplify(_ points: [Map3DCorridorPoint], maximumVertices: Int) -> [Map3DCorridorPoint] {
        var result = points
        var straight = true
        while straight, result.count > 3 {
            straight = false
            if let i = result.indices.first(where: { cornerWeight(result, $0) == 0 }) {
                result.remove(at: i)
                straight = true
            }
        }
        let cap = max(3, maximumVertices)
        while result.count > cap {
            var best = 0, bestWeight = Int.max
            for i in result.indices {
                let weight = cornerWeight(result, i)
                if weight < bestWeight { best = i; bestWeight = weight }
            }
            result.remove(at: best)
        }
        return result
    }

    /// The parcel `seed`'s bund width, within the rules' range.
    public static func insetCentimetres(seed: UInt64, rules: Map3DCorridorParcelRules) -> Int {
        let low = min(rules.minimumInsetCentimetres, rules.maximumInsetCentimetres)
        let high = max(rules.minimumInsetCentimetres, rules.maximumInsetCentimetres)
        return low + Int(mix(seed ^ insetSalt) % UInt64(high - low + 1))
    }

    /// The counter-clockwise `points` moved in by `distance`, each corner
    /// along its mitre (at most `miterLimit` times the distance); `nil` when
    /// an edge turns round or the parcel has no area left.
    public static func inset(_ points: [Map3DCorridorPoint], by distance: Int, miterLimit: Int) -> [Map3DCorridorPoint]? {
        let n = points.count
        guard n >= 3, distance >= 0 else { return nil }
        let d = Double(distance), limit = Double(max(1, miterLimit)) * d
        var moved: [Map3DCorridorPoint] = []
        moved.reserveCapacity(n)
        for i in 0..<n {
            let p = points[(i + n - 1) % n], v = points[i], q = points[(i + 1) % n]
            let e1 = (x: Double(v.x - p.x), z: Double(v.z - p.z)), e2 = (x: Double(q.x - v.x), z: Double(q.z - v.z))
            let l1 = (e1.x * e1.x + e1.z * e1.z).squareRoot(), l2 = (e2.x * e2.x + e2.z * e2.z).squareRoot()
            guard l1 > 0, l2 > 0 else { return nil }
            let n1 = (x: -e1.z / l1, z: e1.x / l1), n2 = (x: -e2.z / l2, z: e2.x / l2)
            let denominator = 1 + n1.x * n2.x + n1.z * n2.z
            guard denominator > 1e-6 else { return nil }
            var offset = (x: (n1.x + n2.x) * d / denominator, z: (n1.z + n2.z) * d / denominator)
            let length = (offset.x * offset.x + offset.z * offset.z).squareRoot()
            if length > limit { offset = (x: offset.x * limit / length, z: offset.z * limit / length) }
            moved.append(Map3DCorridorPoint(x: v.x + Int((offset.x).rounded()), z: v.z + Int((offset.z).rounded())))
        }
        guard doubledArea(moved) > 0 else { return nil }
        for i in 0..<n {
            let a = points[i], b = points[(i + 1) % n], c = moved[i], e = moved[(i + 1) % n]
            if (b.x - a.x) * (e.x - c.x) + (b.z - a.z) * (e.z - c.z) <= 0 { return nil }
        }
        return moved
    }

    /// The field outline `points` quantized under `rules`: noise dropped,
    /// turned counter-clockwise, simplified to the rules' corners, and inset
    /// by the seed's bund.
    public static func quantize(_ points: [Map3DCorridorPoint], seed: UInt64, rules: Map3DCorridorParcelRules) -> Map3DCorridorParcelOutcome {
        var corners = distinctCorners(points)
        guard corners.count >= 3 else { return .degenerate }
        var doubled = doubledArea(corners)
        guard doubled != 0 else { return .degenerate }
        if doubled < 0 {
            corners.reverse()
            doubled = -doubled
        }
        let floor = 2 * rules.minimumAreaSquareMetres * 10_000
        guard doubled >= floor else { return .tooSmall(areaSquareMetres: doubled / 20_000) }
        corners = simplify(corners, maximumVertices: rules.maximumVertices)
        doubled = doubledArea(corners)
        guard doubled > 0 else { return .degenerate }
        guard doubled >= floor else { return .tooSmall(areaSquareMetres: doubled / 20_000) }
        let bund = insetCentimetres(seed: seed, rules: rules)
        guard let inner = inset(corners, by: bund, miterLimit: rules.miterLimit) else { return .collapsedByInset }
        return .kept(Map3DCorridorParcel(seed: seed, outline: corners, inset: inner, insetCentimetres: bund, areaSquareMetres: doubled / 20_000))
    }

    // MARK: Chunk budget

    /// A chunk of `parcelCount` parcels with `vertexCount` corners in all:
    /// bytes = chunk header + parcels × parcel header + corners × 4 (two
    /// Int16, the first absolute, the rest deltas); near triangles = each
    /// parcel's cap (corners − 2) and its bund ring (2 × corners), so
    /// 3 × corners − 2 × parcels; far triangles the caps alone,
    /// corners − 2 × parcels.
    public static func estimate(parcelCount: Int, vertexCount: Int, budget: Map3DCorridorChunkBudget) -> Map3DCorridorChunkEstimate {
        let parcels = max(0, parcelCount)
        let vertices = max(3 * parcels, vertexCount)
        let bytes = budget.chunkHeaderBytes + parcels * budget.parcelHeaderBytes + vertices * budget.vertexBytes
        let near = 3 * vertices - 2 * parcels
        let far = vertices - 2 * parcels
        let mode: Map3DCorridorChunkMode
        if bytes > budget.byteBudget || near > budget.nearTriangleBudget {
            mode = .drapeOnly
        } else if far > budget.farTriangleBudget {
            mode = .meshNearDrapeFar
        } else {
            mode = .meshParcels
        }
        return Map3DCorridorChunkEstimate(parcelCount: parcels, vertexCount: vertices, encodedBytes: bytes, nearTriangles: near, farTriangles: far, mode: mode)
    }

    /// As ``estimate(parcelCount:vertexCount:budget:)`` with every parcel
    /// at `averageVertices` corners (3...16).
    public static func estimate(parcelCount: Int, averageVertices: Int, budget: Map3DCorridorChunkBudget) -> Map3DCorridorChunkEstimate {
        let corners = min(Map3DCorridorParcelRules.ceilingVertices, max(3, averageVertices))
        return estimate(parcelCount: parcelCount, vertexCount: max(0, parcelCount) * corners, budget: budget)
    }

    /// As ``estimate(parcelCount:vertexCount:budget:)`` for `parcels`.
    public static func estimate(parcels: [Map3DCorridorParcel], budget: Map3DCorridorChunkBudget) -> Map3DCorridorChunkEstimate {
        estimate(parcelCount: parcels.count, vertexCount: parcels.reduce(0) { $0 + $1.outline.count }, budget: budget)
    }

    // MARK: Clearances

    /// Whether `planting` may stand `lateralCentimetres` from the centre
    /// line of a line built as `form`, under a deck whose underside is
    /// `deckSoffitCentimetres` up, `pierDistanceCentimetres` from the
    /// nearest pier's centre (`nil`: no pier near).
    public static func verdict(
        for planting: Map3DCorridorPlanting, lateralCentimetres: Int, form: Map3DCorridorTrackForm,
        deckSoffitCentimetres: Int = 0, pierDistanceCentimetres: Int? = nil, clearance: Map3DCorridorClearance
    ) -> Map3DCorridorClearanceVerdict {
        let lateral = abs(lateralCentimetres)
        switch form {
        case .tunnel:
            return .allowed
        case .atGrade, .embankment, .cutting:
            switch planting {
            case .parcel:
                return lateral >= clearance.atGradeSetbackCentimetres ? .allowed : .tooCloseToLine
            case let .tree(_, _, crown):
                return lateral - max(0, crown) >= clearance.atGradeSetbackCentimetres ? .allowed : .tooCloseToLine
            }
        case .viaduct, .bridge:
            if let pier = pierDistanceCentimetres, abs(pier) < clearance.pierClearRadiusCentimetres { return .onPierFootprint }
            switch planting {
            case .parcel:
                return .allowed
            case let .tree(_, height, crown):
                if lateral - max(0, crown) >= clearance.viaductTallTreeSetbackCentimetres { return .allowed }
                return height + clearance.underDeckHeadroomCentimetres <= deckSoffitCentimetres ? .allowed : .wouldPierceDeck
            }
        }
    }

    /// Whether a pier may stand `atCentimetres` from the left bank of
    /// `river`: off the revetments' berms and out of the low-water channel.
    public static func pierAllowed(atCentimetres x: Int, river: Map3DCorridorRiverSection, clearance: Map3DCorridorClearance) -> Bool {
        guard x >= clearance.revetmentBermCentimetres, x <= river.widthCentimetres - clearance.revetmentBermCentimetres else { return false }
        let from = river.mainChannelFromCentimetres - clearance.channelMarginCentimetres
        let to = river.mainChannelToCentimetres + clearance.channelMarginCentimetres
        return x < from || x > to
    }

    /// The piers of a bridge across `river` every `spacingCentimetres`
    /// from the left berm, the first after the channel at its margin.
    public static func piers(across river: Map3DCorridorRiverSection, spacingCentimetres: Int, clearance: Map3DCorridorClearance) -> [Int] {
        guard spacingCentimetres > 0 else { return [] }
        let last = river.widthCentimetres - clearance.revetmentBermCentimetres
        let afterChannel = river.mainChannelToCentimetres + clearance.channelMarginCentimetres + 1
        var result: [Int] = []
        var x = clearance.revetmentBermCentimetres
        while x <= last {
            if pierAllowed(atCentimetres: x, river: river, clearance: clearance) {
                result.append(x)
                x += spacingCentimetres
            } else if x < afterChannel {
                x = afterChannel
            } else {
                break
            }
        }
        return result
    }

    /// The longest span between the banks and `piers`.
    public static func longestSpan(piers: [Int], river: Map3DCorridorRiverSection) -> Int {
        let stops = [0] + piers.sorted() + [river.widthCentimetres]
        return zip(stops, stops.dropFirst()).map { $1 - $0 }.max() ?? river.widthCentimetres
    }
}

// MARK: - Checker

/// Decision 1493: what is wrong with a specification; empty for a good one.
public enum Map3DCorridorLandscapeChecker {
    public static func problems(_ spec: Map3DCorridorLandscapeSpec) -> [String] {
        var problems: [String] = []
        let p = spec.parcels
        if p.minimumAreaSquareMetres < Map3DCorridorParcelRules.floorAreaSquareMetres {
            problems.append("parcels: least area \(p.minimumAreaSquareMetres) m² under \(Map3DCorridorParcelRules.floorAreaSquareMetres)")
        }
        if !(3...Map3DCorridorParcelRules.ceilingVertices).contains(p.maximumVertices) {
            problems.append("parcels: \(p.maximumVertices) corners outside 3...\(Map3DCorridorParcelRules.ceilingVertices)")
        }
        let range = Map3DCorridorParcelRules.insetRangeCentimetres
        if p.minimumInsetCentimetres > p.maximumInsetCentimetres || !range.contains(p.minimumInsetCentimetres) || !range.contains(p.maximumInsetCentimetres) {
            problems.append("parcels: inset \(p.minimumInsetCentimetres)...\(p.maximumInsetCentimetres) cm outside \(range)")
        }
        if !(1...4).contains(p.miterLimit) { problems.append("parcels: mitre limit \(p.miterLimit) outside 1...4") }

        let b = spec.budget
        if b.chunkSideMetres <= 0 || b.chunkSideMetres * 10 > Int(Int16.max) {
            problems.append("budget: chunk side \(b.chunkSideMetres) m does not fit Int16 decimetres")
        }
        if b.vertexBytes != 4 { problems.append("budget: a corner is two Int16, not \(b.vertexBytes) bytes") }
        if b.farTriangleBudget <= 0 || b.nearTriangleBudget <= b.farTriangleBudget {
            problems.append("budget: near \(b.nearTriangleBudget) must exceed far \(b.farTriangleBudget) > 0")
        }
        if b.byteBudget <= b.chunkHeaderBytes || b.parcelHeaderBytes <= 0 { problems.append("budget: bytes") }

        let c = spec.clearance
        if c.viaductTallTreeSetbackCentimetres < Map3DCorridorClearance.floorViaductTallTreeSetbackCentimetres {
            problems.append("clearance: viaduct setback \(c.viaductTallTreeSetbackCentimetres) cm under \(Map3DCorridorClearance.floorViaductTallTreeSetbackCentimetres)")
        }
        if c.atGradeSetbackCentimetres < Map3DCorridorClearance.floorAtGradeSetbackCentimetres {
            problems.append("clearance: at-grade setback \(c.atGradeSetbackCentimetres) cm under \(Map3DCorridorClearance.floorAtGradeSetbackCentimetres)")
        }
        if c.underDeckHeadroomCentimetres <= 0 || c.pierClearRadiusCentimetres <= 0 || c.revetmentBermCentimetres <= 0 || c.channelMarginCentimetres < 0 {
            problems.append("clearance: headroom, pier radius and berm must be positive")
        }

        for calendar in Map3DCorridorCropCalendar.allCases {
            problems += calendarProblems(calendar.rawValue, calendar.monthWeights)
        }
        problems += layerProblems()

        for biome in Map3DCorridorBiome.allCases {
            let count = spec.biomes.filter { $0.biome == biome }.count
            if count != 1 { problems.append("\(biome.rawValue): \(count) profiles") }
        }
        for profile in spec.biomes { problems += profileProblems(profile) }
        return problems
    }

    /// A calendar's problems: 12 months of 8 weights, each 0...100 and
    /// summing to 100, at least two tones a month and none over 90, and
    /// every tone in some month.
    public static func calendarProblems(_ name: String, _ table: [[Int]]) -> [String] {
        var problems: [String] = []
        if table.count != 12 { problems.append("\(name): \(table.count) months") }
        let tones = Map3DCorridorParcelTone.allCases.count
        var used = Set<Int>()
        for (index, row) in table.enumerated() {
            let month = index + 1
            if row.count != tones { problems.append("\(name) month \(month): \(row.count) tones"); continue }
            if row.contains(where: { !(0...100).contains($0) }) { problems.append("\(name) month \(month): a weight outside 0...100") }
            if row.reduce(0, +) != 100 { problems.append("\(name) month \(month): sums to \(row.reduce(0, +))") }
            if row.filter({ $0 > 0 }).count < 2 { problems.append("\(name) month \(month): one tone only") }
            if (row.max() ?? 0) > 90 { problems.append("\(name) month \(month): one tone over 90") }
            for (tone, weight) in row.enumerated() where weight > 0 { used.insert(tone) }
        }
        if table.count == 12, used.count != tones { problems.append("\(name): tones \(Set(0..<tones).subtracting(used).sorted()) never used") }
        return problems
    }

    /// The flat layers lie in draw order, each at least the least gap
    /// above the one before; the solid ones follow them.
    public static func layerProblems() -> [String] {
        var problems: [String] = []
        let layers = Map3DCorridorLayer.allCases
        let flat = layers.filter(\.isFlat)
        for (a, b) in zip(flat, flat.dropFirst()) where b.liftCentimetres - a.liftCentimetres < Map3DCorridorLayer.minimumFlatGapCentimetres {
            problems.append("layers: \(b) not above \(a)")
        }
        if let lastFlat = flat.last, let firstSolid = layers.first(where: { !$0.isFlat }), firstSolid.rawValue < lastFlat.rawValue {
            problems.append("layers: \(firstSolid) drawn before \(lastFlat)")
        }
        return problems
    }

    public static func profileProblems(_ profile: Map3DCorridorBiomeProfile) -> [String] {
        var problems: [String] = []
        let name = profile.biome.rawValue
        if profile.cover.total != 100 { problems.append("\(name): cover sums to \(profile.cover.total)") }
        if profile.trees.total != 100 { problems.append("\(name): trees sum to \(profile.trees.total)") }
        let shares = [profile.cover.field, profile.cover.orchard, profile.cover.forest, profile.cover.urban, profile.cover.river]
            + Map3DCorridorTreeKind.allCases.map { profile.trees.share(of: $0) }
        if shares.contains(where: { $0 < 0 }) { problems.append("\(name): a negative share") }
        if profile.regions.isEmpty { problems.append("\(name): no region") }
        if profile.biome.isTaiwan {
            if profile.regions.contains(where: { $0 != .taiwan }) { problems.append("\(name): a region outside Taiwan") }
            if profile.calendar != .taiwanDoubleRice { problems.append("\(name): Taiwan grows two crops") }
        } else {
            if profile.regions.contains(where: { !$0.isJapanRegion }) { problems.append("\(name): a region outside Japan") }
            if profile.calendar != .japanSingleRice { problems.append("\(name): Japan grows one crop") }
        }
        if !(0...100).contains(profile.terracedFieldPercent) { problems.append("\(name): terraces outside 0...100") }
        if !(500...6000).contains(profile.pierSpacingCentimetres) { problems.append("\(name): pier spacing outside 5...60 m") }
        if profile.viaductPercent < 0 || profile.tunnelPercent < 0 || profile.viaductPercent + profile.tunnelPercent > 100 {
            problems.append("\(name): viaduct and tunnel over 100")
        }
        if profile.noiseBarrier == .noBarrier ? profile.barrierHeightCentimetres != 0 : !(100...400).contains(profile.barrierHeightCentimetres) {
            problems.append("\(name): barrier \(profile.noiseBarrier.rawValue) at \(profile.barrierHeightCentimetres) cm")
        }
        if !(0...100).contains(profile.riverSandbarPercent) { problems.append("\(name): sandbar outside 0...100") }
        if profile.hillReliefMetres < 0 || profile.windbreakSpacingMetres < 0 { problems.append("\(name): negative relief or windbreak") }
        if profile.orchardCrop == .tea, profile.trees.teaRow < 5 { problems.append("\(name): tea orchards with no tea rows") }
        return problems
    }
}
