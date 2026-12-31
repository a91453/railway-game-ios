import GameCore

// Decision 1366 (QUAD-TRACK-PHASE2B-D6): shared pure-Swift static 3D scene
// specification, registry, and geometric solvers for four-track corridors.
//
// Depends strictly on `GameCore` (zero Foundation, UIKit, Metal, ICU, or C math
// imports) so both iOS (`GamePresentation`) and Android (`GameCoreC`) evaluate
// the exact same deck widths, rail centrelines, outer barriers, 32 m two-leg
// piers with lower-track clearance avoidance, grade-separation splits
// (`3+1`/`2+2`), and explicit island/side platform open/closed face geometry.

/// 3D point/vector in right-handed scene metres (`x` east, `y` up, `z` south).
public struct QuadSceneVec3: Hashable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float

    public init(_ x: Float, _ y: Float, _ z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static func + (lhs: QuadSceneVec3, rhs: QuadSceneVec3) -> QuadSceneVec3 {
        QuadSceneVec3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z)
    }

    public static func - (lhs: QuadSceneVec3, rhs: QuadSceneVec3) -> QuadSceneVec3 {
        QuadSceneVec3(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z)
    }

    public static func * (lhs: QuadSceneVec3, rhs: Float) -> QuadSceneVec3 {
        QuadSceneVec3(lhs.x * rhs, lhs.y * rhs, lhs.z * rhs)
    }

    public var length: Float {
        (x * x + y * y + z * z).squareRoot()
    }

    public var horizontalLength: Float {
        (x * x + z * z).squareRoot()
    }

    public var normalizedHorizontal: QuadSceneVec3? {
        let len = horizontalLength
        guard len > 1e-6 else { return nil }
        return QuadSceneVec3(x / len, 0, z / len)
    }

    /// Right-hand horizontal perpendicular in `(x east, y up, z south)`: `(-z, 0, x)`.
    public var horizontalRight: QuadSceneVec3 {
        QuadSceneVec3(-z, 0, x)
    }

    public func dotHorizontal(_ other: QuadSceneVec3) -> Float {
        x * other.x + z * other.z
    }
}

/// Outer edge protection along a co-structured quad-track viaduct.
public enum QuadSceneBarrier: Hashable, Sendable {
    /// Standard railway concrete parapet: 0.9 m high, 0.35 m wide.
    case parapet
    /// Urban opaque sound barrier: 2.0 m high, 0.35 m wide, panelled every 4.0 m.
    case noiseBarrier

    public var height: Float {
        switch self {
        case .parapet: return Float(Map3DTrackLayout.parapetHeightMetres)
        case .noiseBarrier: return Float(Map3DTrackLayout.noiseBarrierHeightMetres)
        }
    }

    public var width: Float {
        Float(Map3DTrackLayout.parapetWidthMetres)
    }

    public static var panelSpacing: Float {
        Float(Map3DTrackLayout.noiseBarrierPanelSpacingMetres)
    }
}

/// Boarding rule for one face of an explicit quad-track platform.
public enum QuadSceneBoardRule: Hashable, Sendable {
    /// Open for regular passenger boarding (yellow tactile edge strip).
    case open
    /// Permanently fenced off (1.15 m steel safety fence, zero yellow strip).
    case closed
    /// Peak-only face (fenced unless `active` is explicitly true).
    case peakOnly(active: Bool = false)

    public var isBoardingOpen: Bool {
        switch self {
        case .open: return true
        case .closed: return false
        case .peakOnly(let active): return active
        }
    }
}

/// Explicit specification of one track-facing edge on a quad-track platform.
public struct QuadScenePlatformFace: Hashable, Sendable {
    public let faceID: String
    public let edge: TrackEdgeID
    public let boardRule: QuadSceneBoardRule
    /// Signed lateral direction from this track toward the platform slab (`+1` right, `-1` left).
    public let railSide: Float
    /// Conventional railway platform edge setback from track centreline (default 1.6 m).
    public let edgeClearance: Float
    /// Extra lateral retreat on tight curves (metres).
    public let curveExtraClearance: Float
    /// Platform top height above rail top (default 1.15 m).
    public let platformHeight: Float
    /// Optional explicit longitudinal range along `edge` in metres; when `nil`,
    /// resolved from matching ``TrackPlatform`` on `(station, edge)` or projected
    /// from the opposing open face on a closed island face.
    public let chainageRange: ClosedRange<Double>?

    public init(
        faceID: String,
        edge: TrackEdgeID,
        boardRule: QuadSceneBoardRule = .open,
        railSide: Float = 1,
        edgeClearance: Float = Float(Map3DTrackLayout.platformEdgeClearanceMetres),
        curveExtraClearance: Float = 0,
        platformHeight: Float = Float(Map3DTrackLayout.platformHeightMetres),
        chainageRange: ClosedRange<Double>? = nil
    ) {
        self.faceID = faceID
        self.edge = edge
        self.boardRule = boardRule
        self.railSide = railSide >= 0 ? 1 : -1
        self.edgeClearance = edgeClearance
        self.curveExtraClearance = max(0, curveExtraClearance)
        self.platformHeight = platformHeight
        self.chainageRange = chainageRange
    }

    public var effectiveEdgeClearance: Float { edgeClearance + curveExtraClearance }
}

/// Explicit quad-track island (two opposing faces) or side platform (one face).
public struct QuadScenePlatform: Hashable, Sendable {
    public let station: StationID
    public let level: Int
    public let islandID: String
    public let structure: TrackStructure
    public let faces: [QuadScenePlatformFace]

    public init(
        station: StationID,
        level: Int = 0,
        islandID: String,
        structure: TrackStructure,
        faces: [QuadScenePlatformFace]
    ) {
        self.station = station
        self.level = level
        self.islandID = islandID
        self.structure = structure
        self.faces = faces
    }

    public var isIsland: Bool { faces.count >= 2 }

    public var edges: Set<TrackEdgeID> { Set(faces.map(\.edge)) }
}

/// Platform-neutral static 3D layout specification for one four-track corridor
/// shared by iOS (`GamePresentation`) and Android (`GameCoreC`).
public struct QuadSceneLayoutSpec: Hashable, Sendable {
    public struct TrackSlot: Hashable, Sendable {
        public let track: QuadTrackRole
        public let edges: [TrackEdgeID]

        public init(track: QuadTrackRole, edges: [TrackEdgeID]) {
            self.track = track
            self.edges = edges
        }
    }

    public let id: String
    public let order: QuadTrackOrder
    public let section: QuadSection
    public let gauge: RailGauge
    public let barrier: QuadSceneBarrier
    public let tracks: [TrackSlot]
    public let urbanBarrierEdges: Set<TrackEdgeID>
    public let slabTrack: Bool
    public let slabEdges: Set<TrackEdgeID>
    public let auxiliaryEdges: Set<TrackEdgeID>
    public let platforms: [QuadScenePlatform]
    public let overheadEnabled: Bool

    public init(
        id: String,
        order: QuadTrackOrder = .directional(.outer),
        section: QuadSection = .through,
        gauge: RailGauge = .cape,
        barrier: QuadSceneBarrier = .parapet,
        tracks: [TrackSlot],
        urbanBarrierEdges: Set<TrackEdgeID> = [],
        slabTrack: Bool = false,
        slabEdges: Set<TrackEdgeID> = [],
        auxiliaryEdges: Set<TrackEdgeID> = [],
        platforms: [QuadScenePlatform] = [],
        overheadEnabled: Bool = true
    ) {
        self.id = id
        self.order = order
        self.section = section
        self.gauge = gauge
        self.barrier = barrier
        self.tracks = tracks
        self.urbanBarrierEdges = urbanBarrierEdges
        self.slabTrack = slabTrack
        self.slabEdges = slabEdges
        self.auxiliaryEdges = auxiliaryEdges
        self.platforms = platforms
        self.overheadEnabled = overheadEnabled
    }

    /// Baseline minimum co-level four-track deck width in metres
    /// (`Q-L >= 20`, `Q-I >= 26`, `Q-II >= 32`, `Q-III >= 38`).
    public var baselineDeckWidth: Float {
        let deck = Map3DTrackLayout.quad(section).deck
        return Float(deck.upperBound - deck.lowerBound)
    }

    /// Distance from track centreline to each steel rail centreline (metres).
    public var railHalfSpanMetres: Float {
        Float(Map3DTrackLayout.railHalfSpan(gauge: gauge))
    }

    /// All main-track edge IDs belonging to this corridor.
    public var allEdges: Set<TrackEdgeID> {
        var result = Set<TrackEdgeID>()
        for slot in tracks { result.formUnion(slot.edges) }
        return result
    }

    /// All main and auxiliary edge IDs belonging to this corridor.
    public var allOwnedEdges: Set<TrackEdgeID> {
        allEdges.union(auxiliaryEdges)
    }

    /// All stations covered by explicit platform specs in this corridor.
    public var coveredStations: Set<StationID> {
        Set(platforms.map(\.station))
    }

    public func barrierKind(for edge: TrackEdgeID) -> QuadSceneBarrier {
        urbanBarrierEdges.contains(edge) ? .noiseBarrier : barrier
    }

    public func isSlab(edge: TrackEdgeID) -> Bool {
        slabTrack || slabEdges.contains(edge)
    }
}

/// Explicit opt-in registry for shared quad-track static scene specs.
///
/// Empty by default so every existing double/single-track world and demo save
/// bypasses quad-track geometry in O(1) with signature `0` and bit-for-bit
/// identical output.
public enum QuadSceneLayoutRegistry {
    @TaskLocal public static var injected: [QuadSceneLayoutSpec] = []

    /// Active specs whose track or auxiliary edges exist in `world`.
    /// O(1) empty return when no specs are registered.
    public static func activeSpecs(in world: GameWorld) -> [QuadSceneLayoutSpec] {
        let specs = injected
        guard !specs.isEmpty else { return [] }
        let existing = Set(world.network.edges.map(\.id))
        return specs.filter { spec in
            spec.tracks.contains { slot in slot.edges.contains(where: existing.contains) }
                || spec.auxiliaryEdges.contains(where: existing.contains)
        }
    }

    /// Deterministic 64-bit FNV-1a signature for `world`'s active quad groups,
    /// including member edge topology/splits, covered station platforms and
    /// which covered stations are signal stations.
    ///
    /// Strictly `0` for non-quad worlds (O(1) fast path); guaranteed non-zero
    /// when at least one quad spec is active in `world`.
    public static func signature(in world: GameWorld) -> UInt64 {
        let specs = activeSpecs(in: world)
        guard !specs.isEmpty else { return 0 }
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            h = (h ^ value) &* 0x0000_0100_0000_01B3
        }
        mix(UInt64(specs.count))
        var ownedEdges = Set<TrackEdgeID>()
        var coveredStations = Set<StationID>()
        for spec in specs {
            mix(fingerprint(of: spec))
            ownedEdges.formUnion(spec.allOwnedEdges)
            coveredStations.formUnion(spec.coveredStations)
        }
        // Mix live edge topology (handles splits, endpoint moves, elevation/structure edits).
        let edgesByID = Dictionary(uniqueKeysWithValues: world.network.edges.map { ($0.id, $0) })
        let sortedOwned = ownedEdges.sorted()
        mix(UInt64(sortedOwned.count))
        for edgeID in sortedOwned {
            switch edgeID {
            case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
            }
            if let edge = edgesByID[edgeID] {
                mix(1)
                mix(UInt64(bitPattern: edge.length))
                if let fromNode = world.network.node(edge.from) {
                    mix(UInt64(bitPattern: fromNode.position.x))
                    mix(UInt64(bitPattern: fromNode.position.y))
                    mix(UInt64(bitPattern: fromNode.position.z))
                }
                if let toNode = world.network.node(edge.to) {
                    mix(UInt64(bitPattern: toNode.position.x))
                    mix(UInt64(bitPattern: toNode.position.y))
                    mix(UInt64(bitPattern: toNode.position.z))
                }
                mix(UInt64(edge.sectionSpans.count))
                for span in edge.sectionSpans {
                    mix(UInt64(bitPattern: span.start))
                    mix(UInt64(bitPattern: span.end))
                    switch span.kind {
                    case .surface: mix(101)
                    case .embankment: mix(102)
                    case .cutting: mix(103)
                    case .viaduct: mix(104)
                    case .bridge: mix(105)
                    case .tunnel: mix(106)
                    }
                }
            } else {
                mix(0)
            }
        }
        // Mix live TrackPlatforms touching covered stations or owned edges.
        let relevantPlatforms = world.network.platforms
            .filter { ownedEdges.contains($0.edge) || coveredStations.contains($0.station) }
            .sorted()
        mix(UInt64(relevantPlatforms.count))
        for plat in relevantPlatforms {
            mix(UInt64(bitPattern: Int64(plat.station.rawValue)))
            switch plat.edge {
            case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
            }
            mix(UInt64(bitPattern: plat.start))
            mix(UInt64(bitPattern: plat.end))
        }
        // Decision 2205: a signal station has no platform to draw.
        for station in world.stations where station.isSignal && coveredStations.contains(station.id) {
            mix(UInt64(bitPattern: Int64(station.id.rawValue)))
        }
        return h == 0 ? 1 : h
    }

    /// Deterministic 64-bit FNV-1a fingerprint of a single `QuadSceneLayoutSpec`.
    public static func fingerprint(of spec: QuadSceneLayoutSpec) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            h = (h ^ value) &* 0x0000_0100_0000_01B3
        }
        for byte in spec.id.utf8 { mix(UInt64(byte)) }
        mix(0xFF)
        switch spec.section {
        case .through: mix(1)
        case .singleIsland: mix(2)
        case .twinIslands: mix(3)
        case .tripleIslands: mix(4)
        }
        switch spec.order {
        case .directional(.outer): mix(11)
        case .directional(.inner): mix(12)
        case .byLine(left: .express): mix(13)
        case .byLine(left: .local): mix(14)
        }
        mix(UInt64(spec.gauge.millimetres))
        switch spec.barrier {
        case .parapet: mix(31)
        case .noiseBarrier: mix(32)
        }
        mix(UInt64(spec.tracks.count))
        for slot in spec.tracks {
            mix(slot.track.lane == .express ? 1 : 0)
            mix(slot.track.up ? 1 : 0)
            mix(UInt64(slot.edges.count))
            for edge in slot.edges {
                switch edge {
                case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
                }
            }
        }
        let urban = spec.urbanBarrierEdges.sorted()
        mix(UInt64(urban.count))
        for edge in urban {
            switch edge {
            case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
            }
        }
        mix(spec.slabTrack ? 41 : 40)
        mix(spec.overheadEnabled ? 51 : 50)
        let slabs = spec.slabEdges.sorted()
        mix(UInt64(slabs.count))
        for edge in slabs {
            switch edge {
            case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
            }
        }
        let aux = spec.auxiliaryEdges.sorted()
        mix(UInt64(aux.count))
        for edge in aux {
            switch edge {
            case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
            }
        }
        mix(UInt64(spec.platforms.count))
        for platform in spec.platforms {
            mix(UInt64(bitPattern: Int64(platform.station.rawValue)))
            mix(UInt64(bitPattern: Int64(platform.level)))
            switch platform.structure {
            case .surface: mix(61)
            case .elevated: mix(62)
            case .bridge: mix(63)
            case .tunnel: mix(64)
            case .automatic: mix(65)
            }
            for byte in platform.islandID.utf8 { mix(UInt64(byte)) }
            mix(0xFE)
            mix(UInt64(platform.faces.count))
            for face in platform.faces {
                for byte in face.faceID.utf8 { mix(UInt64(byte)) }
                mix(0xFD)
                switch face.edge {
                case .edge(let n): mix(UInt64(bitPattern: Int64(n)))
                }
                mix(face.boardRule.isBoardingOpen ? 1 : 0)
                mix(face.railSide >= 0 ? 1 : 0)
                mix(UInt64(face.effectiveEdgeClearance.bitPattern))
                mix(UInt64(face.platformHeight.bitPattern))
                if let range = face.chainageRange {
                    mix(1)
                    mix(range.lowerBound.bitPattern)
                    mix(range.upperBound.bitPattern)
                } else {
                    mix(0)
                }
            }
        }
        return h
    }
}

// MARK: - Track Sampling Helper

/// Samples a `GameCore.TrackGeometry` sub-range into scene-metre points
/// (`x` east, `y` up = rail top, `z` south) preserving all geometry vertices
/// and subdividing intervals longer than `maxStepMetres`.
public enum QuadSceneTrackSampler {
    public static func sample(
        _ geometry: TrackGeometry,
        from rawStart: Int64,
        to rawEnd: Int64,
        originX: Double,
        originY: Double,
        railLift: Float = Float(Map3DTrackLayout.railLiftMetres),
        maxStepMetres: Double = 16.0
    ) -> [QuadSceneVec3] {
        let start = max(Int64(0), min(geometry.length, rawStart))
        let end = max(start, min(geometry.length, rawEnd))
        guard end > start else { return [] }
        let unit = Double(WorldCoordinate.unitsPerMetre)
        let maxStepUnits = max(1, Int64((maxStepMetres * unit).rounded()))

        var chainages: [Int64] = [start]
        for d in geometry.distances where d > start && d < end {
            chainages.append(d)
        }
        chainages.append(end)

        var dense: [Int64] = []
        dense.reserveCapacity(chainages.count * 2)
        for idx in chainages.indices {
            if idx > 0 {
                let prev = chainages[idx - 1]
                let curr = chainages[idx]
                let span = curr - prev
                if span > maxStepUnits {
                    let parts = Int((Double(span) / Double(maxStepUnits)).rounded(.up))
                    for step in 1..<parts {
                        dense.append(prev + (span * Int64(step)) / Int64(parts))
                    }
                }
            }
            dense.append(chainages[idx])
        }

        var result: [QuadSceneVec3] = []
        result.reserveCapacity(dense.count)
        for d in dense {
            let pos = geometry.location(at: d).position
            let pt = QuadSceneVec3(
                Float((Double(pos.x) - originX) / unit),
                Float(Double(pos.z) / unit) + railLift,
                Float((Double(pos.y) - originY) / unit)
            )
            if let last = result.last, (pt - last).length < 1e-4 { continue }
            result.append(pt)
        }
        return result
    }
}

// MARK: - Shared Co-Structured Deck, Outer Barrier & 32 m Pier Solver

/// One elevated member track span belonging to a quad-track group.
public struct QuadSceneSpan: Sendable {
    public let groupID: String
    public let slotIndex: Int
    public let edgeID: TrackEdgeID
    public let points: [QuadSceneVec3]
    public let grounds: [Float]
    public let kind: TrackSectionKind
    public let barrier: QuadSceneBarrier

    public init(
        groupID: String,
        slotIndex: Int,
        edgeID: TrackEdgeID,
        points: [QuadSceneVec3],
        grounds: [Float],
        kind: TrackSectionKind,
        barrier: QuadSceneBarrier
    ) {
        self.groupID = groupID
        self.slotIndex = slotIndex
        self.edgeID = edgeID
        self.points = points
        self.grounds = grounds
        self.kind = kind
        self.barrier = barrier
    }
}

/// One cross-sectional slice of a co-structured or detached elevated deck run.
public struct QuadSceneDeckSection: Hashable, Sendable {
    public let s: Float
    public let spine: QuadSceneVec3
    public let forward: QuadSceneVec3
    public let right: QuadSceneVec3
    public let leftEdge: Float
    public let rightEdge: Float
    public let deckMid: Float
    public let deckWidth: Float
    public let railY: Float
    public let ground: Float
    public let trackOffsets: [Float]
    public let girderOffsets: [Float]
    public let barrier: QuadSceneBarrier
}

/// One shared pier row (two legs for 3–4 track wide decks, one leg for 1–2
/// track detached decks, or a two-leg portal frame straddling a lower track).
public struct QuadScenePierRow: Hashable, Sendable {
    public let s: Float
    public let forward: QuadSceneVec3
    public let right: QuadSceneVec3
    public let topY: Float
    public let capFootY: Float
    public let capCenter: QuadSceneVec3
    public let capWidth: Float
    public let capAlong: Float
    public let capDepth: Float
    public let legFeet: [QuadSceneVec3]
    public let pierAlong: Float
    public let pierAcross: Float
    public let isPortal: Bool
}

/// One continuous elevated deck run (co-level 4-track deck, or detached `3+1` /
/// `2+2` split deck) solved purely in scene metres.
public struct QuadSceneDeckRun: Sendable {
    public let groupID: String
    public let slotIndices: [Int]
    public let kind: TrackSectionKind
    public let sections: [QuadSceneDeckSection]
    public let barrier: QuadSceneBarrier
    public let girderCount: Int
    public let piers: [QuadScenePierRow]
    public let isDetached: Bool

    public var minDeckWidth: Float { sections.map(\.deckWidth).min() ?? 0 }
    public var maxDeckWidth: Float { sections.map(\.deckWidth).max() ?? 0 }
}

/// Pure-Swift co-structured wide deck, barrier and 32 m pier solver shared
/// across platforms.
public enum QuadSceneDeckSolver {
    private struct Sample {
        let point: QuadSceneVec3
        let ground: Float
        let barrier: QuadSceneBarrier
    }

    private struct Chain {
        let groupID: String
        let slotIndex: Int
        let kind: TrackSectionKind
        var samples: [Sample]

        var minX: Float { samples.map(\.point.x).min() ?? 0 }
        var maxX: Float { samples.map(\.point.x).max() ?? 0 }
        var minZ: Float { samples.map(\.point.z).min() ?? 0 }
        var maxZ: Float { samples.map(\.point.z).max() ?? 0 }

        var horizontalLength: Float {
            var total: Float = 0
            for idx in 1..<samples.count {
                total += (samples[idx].point - samples[idx - 1].point).horizontalLength
            }
            return total
        }

        func overlaps(_ other: Chain, margin: Float) -> Bool {
            maxX + margin >= other.minX && minX - margin <= other.maxX
                && maxZ + margin >= other.minZ && minZ - margin <= other.maxZ
        }
    }

    private struct CrossTrack {
        let slotIndex: Int
        let point: QuadSceneVec3
        let offset: Float
        let ground: Float
        let barrier: QuadSceneBarrier
    }

    private struct StationSlice {
        let s: Float
        let origin: QuadSceneVec3
        let forward: QuadSceneVec3
        let right: QuadSceneVec3
        let tracks: [Int: CrossTrack]
    }

    /// Solves all co-structured and grade-separated deck runs, outer barriers,
    /// and 32 m clearance-aware piers for `spans`.
    public static func solveRuns(
        spans: [QuadSceneSpan],
        baselineWidths: [String: Float],
        lowerTracks: [[QuadSceneVec3]],
        groundHeight: (Float, Float) -> Float
    ) -> [QuadSceneDeckRun] {
        guard !spans.isEmpty else { return [] }
        var groupOrder: [String] = []
        var byGroup: [String: [QuadSceneSpan]] = [:]
        for span in spans {
            if byGroup[span.groupID] == nil { groupOrder.append(span.groupID) }
            byGroup[span.groupID, default: []].append(span)
        }
        var runs: [QuadSceneDeckRun] = []
        for groupID in groupOrder {
            guard let groupSpans = byGroup[groupID], !groupSpans.isEmpty else { continue }
            let baseline = baselineWidths[groupID] ?? 20.0
            let chains = stitchChains(groupSpans)
            let clusters = clusterChains(chains)
            for cluster in clusters {
                runs.append(contentsOf: solveCluster(
                    cluster,
                    baselineWidth: baseline,
                    lowerTracks: lowerTracks,
                    groundHeight: groundHeight
                ))
            }
        }
        return runs
    }

    private static func stitchChains(_ spans: [QuadSceneSpan]) -> [Chain] {
        struct Key: Hashable {
            let slotIndex: Int
            let kind: TrackSectionKind
        }
        var keyOrder: [Key] = []
        var grouped: [Key: [QuadSceneSpan]] = [:]
        for span in spans where span.points.count > 1 && span.points.count == span.grounds.count {
            let key = Key(slotIndex: span.slotIndex, kind: span.kind)
            if grouped[key] == nil { keyOrder.append(key) }
            grouped[key, default: []].append(span)
        }
        var chains: [Chain] = []
        let eps: Float = 0.25
        for key in keyOrder {
            guard let list = grouped[key], !list.isEmpty else { continue }
            var remaining = list.map { span in
                zip(span.points, span.grounds).map { Sample(point: $0, ground: $1, barrier: span.barrier) }
            }
            let groupID = list[0].groupID
            while !remaining.isEmpty {
                var current = remaining.removeFirst()
                var extended = true
                while extended {
                    extended = false
                    for idx in remaining.indices {
                        let cand = remaining[idx]
                        guard let cFirst = cand.first?.point, let cLast = cand.last?.point,
                              let curFirst = current.first?.point, let curLast = current.last?.point else { continue }
                        if (cFirst - curLast).length < eps {
                            current.append(contentsOf: cand.dropFirst())
                            remaining.remove(at: idx)
                            extended = true
                            break
                        } else if (cLast - curLast).length < eps {
                            current.append(contentsOf: cand.reversed().dropFirst())
                            remaining.remove(at: idx)
                            extended = true
                            break
                        } else if (cLast - curFirst).length < eps {
                            current = Array(cand.dropLast()) + current
                            remaining.remove(at: idx)
                            extended = true
                            break
                        } else if (cFirst - curFirst).length < eps {
                            current = Array(cand.reversed().dropLast()) + current
                            remaining.remove(at: idx)
                            extended = true
                            break
                        }
                    }
                }
                if current.count > 1 {
                    chains.append(Chain(groupID: groupID, slotIndex: key.slotIndex, kind: key.kind, samples: current))
                }
            }
        }
        return chains
    }

    private static func clusterChains(_ chains: [Chain]) -> [[Chain]] {
        guard !chains.isEmpty else { return [] }
        var visited = [Bool](repeating: false, count: chains.count)
        var clusters: [[Chain]] = []
        let reach: Float = 40
        for start in chains.indices where !visited[start] {
            var queue = [start]
            visited[start] = true
            var cluster: [Chain] = []
            while !queue.isEmpty {
                let idx = queue.removeFirst()
                let base = chains[idx]
                cluster.append(base)
                for other in chains.indices where !visited[other] {
                    let cand = chains[other]
                    if cand.kind == base.kind, base.overlaps(cand, margin: reach) {
                        visited[other] = true
                        queue.append(other)
                    }
                }
            }
            cluster.sort { $0.slotIndex < $1.slotIndex }
            clusters.append(cluster)
        }
        return clusters
    }

    private static func solveCluster(
        _ rawCluster: [Chain],
        baselineWidth: Float,
        lowerTracks: [[QuadSceneVec3]],
        groundHeight: (Float, Float) -> Float
    ) -> [QuadSceneDeckRun] {
        guard let first = rawCluster.first else { return [] }
        let groupID = first.groupID
        let kind = first.kind

        let spineIndex = rawCluster.indices.max { a, b in
            let la = rawCluster[a].horizontalLength, lb = rawCluster[b].horizontalLength
            return la != lb ? la < lb : rawCluster[a].slotIndex > rawCluster[b].slotIndex
        } ?? 0
        let spineChain = rawCluster[spineIndex]
        guard let refStart = spineChain.samples.first?.point,
              let refEnd = spineChain.samples.last?.point,
              let refDir = (refEnd - refStart).normalizedHorizontal else { return [] }

        var chains = rawCluster
        for idx in chains.indices {
            guard let a = chains[idx].samples.first?.point,
                  let b = chains[idx].samples.last?.point else { continue }
            if (b - a).dotHorizontal(refDir) < 0 {
                chains[idx].samples.reverse()
            }
        }

        let spinePts = chains[spineIndex].samples.map(\.point)
        let spineDist = horizontalDistances(along: spinePts)
        let totalLength = spineDist.last ?? 0
        guard totalLength > 0.1 else { return [] }

        var rawStations = spineDist
        for chain in chains {
            for sample in chain.samples {
                if let projected = projectOntoPolyline(sample.point, polyline: spinePts, distances: spineDist) {
                    rawStations.append(min(max(projected, 0), totalLength))
                }
            }
        }
        rawStations.sort()
        var stations: [Float] = []
        for s in rawStations {
            if let last = stations.last, s - last < 0.25 { continue }
            stations.append(s)
        }
        if let last = stations.last, totalLength - last > 0.05 { stations.append(totalLength) }

        let maxStep: Float = 16.0
        var sampledStations: [Float] = []
        for idx in stations.indices {
            if idx > 0 {
                let prev = stations[idx - 1], curr = stations[idx], span = curr - prev
                if span > maxStep {
                    let count = Int((span / maxStep).rounded(.up))
                    for step in 1..<count {
                        sampledStations.append(prev + span * Float(step) / Float(count))
                    }
                }
            }
            sampledStations.append(stations[idx])
        }
        guard sampledStations.count >= 2 else { return [] }

        let slices: [StationSlice] = sampledStations.compactMap { s in
            guard let frame = samplePolyline(spinePts, distances: spineDist, at: s) else { return nil }
            let right = frame.forward.horizontalRight
            var tracks: [Int: CrossTrack] = [:]
            for chain in chains {
                if let hit = intersectTransverse(chain: chain, origin: frame.point, forward: frame.forward, right: right) {
                    tracks[chain.slotIndex] = hit
                }
            }
            return StationSlice(s: s, origin: frame.point, forward: frame.forward, right: right, tracks: tracks)
        }
        guard slices.count >= 2 else { return [] }

        var intervalClusters: [[[Int]]] = []
        intervalClusters.reserveCapacity(slices.count - 1)
        for idx in 0..<(slices.count - 1) {
            let a = slices[idx], b = slices[idx + 1]
            let sharedSlots = a.tracks.keys.filter { b.tracks[$0] != nil }.sorted()
            if sharedSlots.isEmpty {
                intervalClusters.append([])
            } else {
                intervalClusters.append(coLevelClusters(slots: sharedSlots, sliceA: a, sliceB: b))
            }
        }

        struct RunSpan {
            let slots: [Int]
            let startSlice: Int
            let endSlice: Int
        }
        var active: [[Int]: Int] = [:]
        var completed: [RunSpan] = []
        for interval in intervalClusters.indices {
            let currentSet = Set(intervalClusters[interval])
            for (slots, start) in active where !currentSet.contains(slots) {
                completed.append(RunSpan(slots: slots, startSlice: start, endSlice: interval))
                active.removeValue(forKey: slots)
            }
            for slots in intervalClusters[interval] where active[slots] == nil {
                active[slots] = interval
            }
        }
        let lastSlice = slices.count - 1
        for (slots, start) in active {
            completed.append(RunSpan(slots: slots, startSlice: start, endSlice: lastSlice))
        }
        completed.sort { lhs, rhs in
            if lhs.startSlice != rhs.startSlice { return lhs.startSlice < rhs.startSlice }
            return lhs.slots.lexicographicallyPrecedes(rhs.slots)
        }

        let shoulder = Float(Map3DTrackLayout.deckShoulderMetres)
        var built: [QuadSceneDeckRun] = []
        for run in completed where run.endSlice > run.startSlice {
            let sections: [QuadSceneDeckSection] = (run.startSlice...run.endSlice).compactMap { idx in
                let slice = slices[idx]
                let members = run.slots.compactMap { slice.tracks[$0] }.sorted { $0.offset < $1.offset }
                guard members.count == run.slots.count, let leftmost = members.first, let rightmost = members.last else { return nil }
                var leftEdge = leftmost.offset - shoulder
                var rightEdge = rightmost.offset + shoulder
                if members.count == 4 {
                    let rawWidth = rightEdge - leftEdge
                    if rawWidth < baselineWidth {
                        let expand = (baselineWidth - rawWidth) * 0.5
                        leftEdge -= expand
                        rightEdge += expand
                    }
                }
                let deckMid = (leftEdge + rightEdge) * 0.5
                let deckWidth = rightEdge - leftEdge
                let railY = members.map(\.point.y).min() ?? slice.origin.y
                let avgGround = members.map(\.ground).reduce(0, +) / Float(members.count)
                let barrier: QuadSceneBarrier = members.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
                let offsets = members.map(\.offset)
                let girderOffsets: [Float] = if offsets.count >= 3 {
                    [girderOffset(of: offsets, pair: 0), girderOffset(of: offsets, pair: 1)]
                } else {
                    [deckMid]
                }
                return QuadSceneDeckSection(
                    s: slice.s,
                    spine: QuadSceneVec3(slice.origin.x, railY, slice.origin.z),
                    forward: slice.forward,
                    right: slice.right,
                    leftEdge: leftEdge,
                    rightEdge: rightEdge,
                    deckMid: deckMid,
                    deckWidth: deckWidth,
                    railY: railY,
                    ground: avgGround,
                    trackOffsets: offsets,
                    girderOffsets: girderOffsets,
                    barrier: barrier
                )
            }
            guard sections.count >= 2 else { continue }
            let isDetached = run.slots.count < 4
            let girderCount = sections[0].trackOffsets.count >= 3 ? 2 : 1
            let runBarrier: QuadSceneBarrier = sections.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
            let piers = solvePiers(
                sections: sections,
                isDetached: isDetached,
                lowerTracks: lowerTracks,
                groundHeight: groundHeight
            )
            built.append(QuadSceneDeckRun(
                groupID: groupID,
                slotIndices: run.slots,
                kind: kind,
                sections: sections,
                barrier: runBarrier,
                girderCount: girderCount,
                piers: piers,
                isDetached: isDetached
            ))
        }
        return built
    }

    private static func coLevelClusters(
        slots: [Int],
        sliceA: StationSlice,
        sliceB: StationSlice
    ) -> [[Int]] {
        let coLevelTol = Float(Map3DTrackLayout.coLevelToleranceMetres)
        let maxGap = Float(Map3DTrackLayout.maxAdjacentGapMetres)
        var parent = Array(slots.indices)
        func find(_ x: Int) -> Int {
            var v = x
            while parent[v] != v {
                parent[v] = parent[parent[v]]
                v = parent[v]
            }
            return v
        }
        func unite(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }
        for i in slots.indices {
            guard let a1 = sliceA.tracks[slots[i]], let b1 = sliceB.tracks[slots[i]] else { continue }
            for j in (i + 1)..<slots.count {
                guard let a2 = sliceA.tracks[slots[j]], let b2 = sliceB.tracks[slots[j]] else { continue }
                if abs(a1.point.y - a2.point.y) <= coLevelTol,
                   abs(b1.point.y - b2.point.y) <= coLevelTol {
                    unite(i, j)
                }
            }
        }
        var heightGroups: [Int: [Int]] = [:]
        var groupKeys: [Int] = []
        for i in slots.indices {
            let root = find(i)
            if heightGroups[root] == nil { groupKeys.append(root) }
            heightGroups[root, default: []].append(slots[i])
        }
        var result: [[Int]] = []
        for root in groupKeys {
            guard let members = heightGroups[root] else { continue }
            let ordered = members.sorted { lhs, rhs in
                let la = ((sliceA.tracks[lhs]?.offset ?? 0) + (sliceB.tracks[lhs]?.offset ?? 0)) * 0.5
                let lb = ((sliceA.tracks[rhs]?.offset ?? 0) + (sliceB.tracks[rhs]?.offset ?? 0)) * 0.5
                return la != lb ? la < lb : lhs < rhs
            }
            var current = [ordered[0]]
            for idx in 1..<ordered.count {
                let prev = ordered[idx - 1], curr = ordered[idx]
                let prevD = ((sliceA.tracks[prev]?.offset ?? 0) + (sliceB.tracks[prev]?.offset ?? 0)) * 0.5
                let currD = ((sliceA.tracks[curr]?.offset ?? 0) + (sliceB.tracks[curr]?.offset ?? 0)) * 0.5
                if abs(currD - prevD) <= maxGap {
                    current.append(curr)
                } else {
                    result.append(current.sorted())
                    current = [curr]
                }
            }
            result.append(current.sorted())
        }
        return result.sorted { $0.lexicographicallyPrecedes($1) }
    }

    private static func solvePiers(
        sections: [QuadSceneDeckSection],
        isDetached: Bool,
        lowerTracks: [[QuadSceneVec3]],
        groundHeight: (Float, Float) -> Float
    ) -> [QuadScenePierRow] {
        guard let first = sections.first, let last = sections.last, last.s > first.s else { return [] }
        let span = Float(Map3DTrackLayout.pierSpanMetres)
        let bedDrop = Float(Map3DTrackLayout.bedDropMetres)
        let girderDepth = Float(Map3DTrackLayout.girderDepthMetres)
        let pierAlong = Float(Map3DTrackLayout.pierAlongMetres)
        let pierAcross = Float(Map3DTrackLayout.pierAcrossMetres)
        let capDepth = Float(Map3DTrackLayout.pierCapDepthMetres)
        let capAlong = Float(Map3DTrackLayout.pierCapAlongMetres)
        let lowerClearance = Float(Map3DTrackLayout.lowerTrackClearanceMetres)

        var candidateS: [Float] = []
        let firstPhase = max(span * 0.5, ((first.s - span * 0.5) / span).rounded(.up) * span + span * 0.5)
        var s = firstPhase
        while s < last.s - 2 {
            if s > first.s + 2 { candidateS.append(s) }
            s += span
        }
        if candidateS.isEmpty, last.s - first.s >= 8 {
            candidateS.append((first.s + last.s) * 0.5)
        }
        guard !candidateS.isEmpty else { return [] }

        func isLegBlocked(_ foot: QuadSceneVec3, railY: Float) -> Bool {
            for track in lowerTracks where track.count > 1 {
                for idx in 1..<track.count {
                    let a = track[idx - 1], b = track[idx]
                    guard max(a.y, b.y) < railY - 1.0 else { continue }
                    if horizontalDistance(foot, toSegment: a, b) < lowerClearance {
                        return true
                    }
                }
            }
            return false
        }

        func legOffsets(for sec: QuadSceneDeckSection) -> [Float] {
            if sec.trackOffsets.count >= 3 {
                return [
                    girderOffset(of: sec.trackOffsets, pair: 0),
                    girderOffset(of: sec.trackOffsets, pair: 1),
                ]
            }
            return [sec.deckMid]
        }

        func allLegsClear(_ sec: QuadSceneDeckSection, offsets: [Float]) -> Bool {
            for off in offsets {
                let foot = QuadSceneVec3(sec.spine.x + sec.right.x * off, sec.ground, sec.spine.z + sec.right.z * off)
                if isLegBlocked(foot, railY: sec.railY) { return false }
            }
            return true
        }

        var rows: [QuadScenePierRow] = []
        for targetS in candidateS {
            guard var sec = interpolateSection(sections, at: targetS) else { continue }
            var topY = sec.railY - bedDrop - girderDepth
            var chosenOffsets = legOffsets(for: sec)
            var clear = allLegsClear(sec, offsets: chosenOffsets)

            if !clear {
                let maxSlide = span * 0.3
                var delta: Float = 2.0
                slideSearch: while delta <= maxSlide {
                    defer { delta += 2.0 }
                    for sign in [Float(1), -1] {
                        let shiftedS = targetS + sign * delta
                        guard shiftedS >= first.s + 1, shiftedS <= last.s - 1,
                              let cand = interpolateSection(sections, at: shiftedS) else { continue }
                        let candOffsets = legOffsets(for: cand)
                        if allLegsClear(cand, offsets: candOffsets) {
                            sec = cand
                            topY = cand.railY - bedDrop - girderDepth
                            chosenOffsets = candOffsets
                            clear = true
                            break slideSearch
                        }
                    }
                }
            }

            var portalUsed = false
            if !clear, isDetached {
                var out: Float = lowerClearance + 0.5
                while out <= 10.0 {
                    let leftOff = sec.deckMid - out
                    let rightOff = sec.deckMid + out
                    if allLegsClear(sec, offsets: [leftOff, rightOff]) {
                        chosenOffsets = [leftOff, rightOff]
                        clear = true
                        portalUsed = true
                        break
                    }
                    out += 0.5
                }
            }
            guard clear else { continue }

            let capFootY = topY - capDepth
            let feet: [QuadSceneVec3] = chosenOffsets.map { off in
                let fx = sec.spine.x + sec.right.x * off
                let fz = sec.spine.z + sec.right.z * off
                let fy = groundHeight(fx, fz)
                return QuadSceneVec3(fx, fy, fz)
            }
            guard let maxFoot = feet.map(\.y).max(), topY - maxFoot > 0.5 else { continue }

            let minOff = chosenOffsets.min() ?? sec.deckMid
            let maxOff = chosenOffsets.max() ?? sec.deckMid
            let capCenterOff = (minOff + maxOff) * 0.5
            let capWidth: Float = if portalUsed {
                (maxOff - minOff) + pierAcross
            } else if chosenOffsets.count >= 2 {
                min(sec.deckWidth, (maxOff - minOff) + pierAcross + 2.8)
            } else {
                min(sec.deckWidth, max(5.0, pierAcross + 2.8))
            }
            let capCenter = QuadSceneVec3(
                sec.spine.x + sec.right.x * capCenterOff,
                capFootY,
                sec.spine.z + sec.right.z * capCenterOff
            )
            rows.append(QuadScenePierRow(
                s: sec.s,
                forward: sec.forward,
                right: sec.right,
                topY: topY,
                capFootY: capFootY,
                capCenter: capCenter,
                capWidth: capWidth,
                capAlong: max(capAlong, pierAlong),
                capDepth: capDepth,
                legFeet: feet,
                pierAlong: pierAlong,
                pierAcross: pierAcross,
                isPortal: portalUsed
            ))
        }
        return rows
    }

    public static func interpolateSection(_ sections: [QuadSceneDeckSection], at s: Float) -> QuadSceneDeckSection? {
        guard let first = sections.first, let last = sections.last else { return nil }
        if s <= first.s { return first }
        if s >= last.s { return last }
        var idx = 1
        while idx < sections.count - 1, sections[idx].s < s { idx += 1 }
        let a = sections[idx - 1], b = sections[idx]
        let span = b.s - a.s
        let t = span > 1e-5 ? min(max((s - a.s) / span, 0), 1) : 0
        let forward = (a.forward * (1 - t) + b.forward * t).normalizedHorizontal ?? a.forward
        let right = forward.horizontalRight
        let offsets = zip(a.trackOffsets, b.trackOffsets).map { $0 + ($1 - $0) * t }
        let gOffsets = zip(a.girderOffsets, b.girderOffsets).map { $0 + ($1 - $0) * t }
        return QuadSceneDeckSection(
            s: s,
            spine: a.spine + (b.spine - a.spine) * t,
            forward: forward,
            right: right,
            leftEdge: a.leftEdge + (b.leftEdge - a.leftEdge) * t,
            rightEdge: a.rightEdge + (b.rightEdge - a.rightEdge) * t,
            deckMid: a.deckMid + (b.deckMid - a.deckMid) * t,
            deckWidth: a.deckWidth + (b.deckWidth - a.deckWidth) * t,
            railY: a.railY + (b.railY - a.railY) * t,
            ground: a.ground + (b.ground - a.ground) * t,
            trackOffsets: offsets,
            girderOffsets: gOffsets,
            barrier: (a.barrier == .noiseBarrier || b.barrier == .noiseBarrier) ? .noiseBarrier : .parapet
        )
    }

    private static func girderOffset(of trackOffsets: [Float], pair: Int) -> Float {
        guard !trackOffsets.isEmpty else { return 0 }
        let count = trackOffsets.count
        if count >= 4 {
            return pair == 0
                ? (trackOffsets[0] + trackOffsets[1]) * 0.5
                : (trackOffsets[count - 2] + trackOffsets[count - 1]) * 0.5
        }
        if count == 3 {
            return pair == 0 ? (trackOffsets[0] + trackOffsets[1]) * 0.5 : trackOffsets[2]
        }
        return ((trackOffsets.first ?? 0) + (trackOffsets.last ?? 0)) * 0.5
    }

    static func horizontalDistances(along polyline: [QuadSceneVec3]) -> [Float] {
        guard !polyline.isEmpty else { return [] }
        var dists: [Float] = [0]
        dists.reserveCapacity(polyline.count)
        for idx in 1..<polyline.count {
            dists.append(dists[idx - 1] + (polyline[idx] - polyline[idx - 1]).horizontalLength)
        }
        return dists
    }

    static func projectOntoPolyline(_ p: QuadSceneVec3, polyline: [QuadSceneVec3], distances: [Float]) -> Float? {
        guard polyline.count > 1 else { return nil }
        var bestDistSq = Float.infinity
        var bestS: Float = 0
        for idx in 1..<polyline.count {
            let a = polyline[idx - 1], b = polyline[idx]
            let dx = b.x - a.x, dz = b.z - a.z
            let lenSq = dx * dx + dz * dz
            guard lenSq > 1e-6 else { continue }
            let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
            let qx = a.x + dx * t - p.x, qz = a.z + dz * t - p.z
            let distSq = qx * qx + qz * qz
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestS = distances[idx - 1] + (distances[idx] - distances[idx - 1]) * t
            }
        }
        return bestDistSq.isFinite ? bestS : nil
    }

    static func samplePolyline(
        _ polyline: [QuadSceneVec3],
        distances: [Float],
        at s: Float
    ) -> (point: QuadSceneVec3, forward: QuadSceneVec3)? {
        guard polyline.count > 1, let last = distances.last else { return nil }
        let clamped = min(max(s, 0), last)
        var idx = 1
        while idx < polyline.count - 1, distances[idx] < clamped { idx += 1 }
        let a = polyline[idx - 1], b = polyline[idx]
        let span = distances[idx] - distances[idx - 1]
        let t = span > 1e-5 ? min(max((clamped - distances[idx - 1]) / span, 0), 1) : 0
        guard let forward = (b - a).normalizedHorizontal else { return nil }
        return (a + (b - a) * t, forward)
    }

    private static func intersectTransverse(
        chain: Chain,
        origin: QuadSceneVec3,
        forward: QuadSceneVec3,
        right: QuadSceneVec3
    ) -> CrossTrack? {
        let samples = chain.samples
        guard samples.count > 1 else { return nil }
        var best: (lateral: Float, hit: CrossTrack)?
        let maxLateral: Float = 45
        for idx in 1..<samples.count {
            let a = samples[idx - 1], b = samples[idx]
            let da = (a.point - origin).dotHorizontal(forward)
            let db = (b.point - origin).dotHorizontal(forward)
            let t: Float
            if (da <= 0 && db >= 0) || (da >= 0 && db <= 0) {
                let denom = db - da
                t = abs(denom) > 1e-6 ? min(max(-da / denom, 0), 1) : 0
            } else if idx == 1, abs(da) <= 0.25 {
                t = 0
            } else if idx == samples.count - 1, abs(db) <= 0.25 {
                t = 1
            } else {
                continue
            }
            let pt = a.point + (b.point - a.point) * t
            let off = (pt - origin).dotHorizontal(right)
            let absOff = abs(off)
            guard absOff <= maxLateral else { continue }
            if best == nil || absOff < best!.lateral {
                let g = a.ground + (b.ground - a.ground) * t
                let bar: QuadSceneBarrier = (a.barrier == .noiseBarrier || b.barrier == .noiseBarrier) ? .noiseBarrier : .parapet
                best = (absOff, CrossTrack(slotIndex: chain.slotIndex, point: pt, offset: off, ground: g, barrier: bar))
            }
        }
        return best?.hit
    }

    static func horizontalDistance(_ p: QuadSceneVec3, toSegment a: QuadSceneVec3, _ b: QuadSceneVec3) -> Float {
        let dx = b.x - a.x, dz = b.z - a.z
        let lenSq = dx * dx + dz * dz
        guard lenSq > 1e-6 else { return (p - a).horizontalLength }
        let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
        let qx = a.x + dx * t - p.x, qz = a.z + dz * t - p.z
        return (qx * qx + qz * qz).squareRoot()
    }
}

// MARK: - Shared Explicit Quad-Track Island / Side Platform Solver

/// Trackside edge specification along one solved platform segment: either an
/// open boarding face (yellow tactile edge strip) or a closed face (1.15 m
/// steel safety fence, zero yellow strip).
public struct QuadScenePlatformFaceEdge: Sendable {
    public let faceID: String
    public let edge: TrackEdgeID
    public let line: [QuadSceneVec3]
    /// Lateral offset from `line` along its right vector to the yellow strip
    /// or fence centreline (metres).
    public let offset: Float
    public let isOpen: Bool
    public let edgeClearance: Float
    public let platformHeight: Float
}

/// One solved explicit quad-track island or side platform slab segment
/// (split cleanly at unequal face-length boundaries).
public struct QuadScenePlatformSegment: Sendable {
    public let station: StationID
    public let level: Int
    public let islandID: String
    public let structure: TrackStructure
    public let isIsland: Bool
    public let startMetres: Float
    public let endMetres: Float
    public let spine: [QuadSceneVec3]
    public let widths: [Float]
    public let slabOffsets: [Float]
    public let platformHeight: Float
    public let slabDepth: Float
    public let openEdges: [QuadScenePlatformFaceEdge]
    public let closedFences: [QuadScenePlatformFaceEdge]

    public var minWidth: Float { widths.min() ?? 0 }
    public var maxWidth: Float { widths.max() ?? 0 }
}

/// Pure-Swift explicit island/side platform geometry solver shared across iOS
/// and Android.
public enum QuadScenePlatformSolver {
    private struct PlatformKey: Hashable {
        let station: StationID
        let edge: TrackEdgeID
    }

    private struct SlabDedupeKey: Hashable {
        let station: StationID
        let level: Int
        let islandID: String
        let startMillimetres: Int
        let endMillimetres: Int
    }

    public static func solvePlatforms(
        specs: [QuadSceneLayoutSpec],
        world: GameWorld,
        originX: Double,
        originY: Double,
        railLift: Float = Float(Map3DTrackLayout.railLiftMetres)
    ) -> [QuadScenePlatformSegment] {
        let allPlatforms = specs.flatMap(\.platforms)
        guard !allPlatforms.isEmpty else { return [] }

        let signalStations = Set(world.stations.filter(\.isSignal).map(\.id))
        var trackPlatformsByKey: [PlatformKey: TrackPlatform] = [:]
        for tp in world.network.platforms {
            let key = PlatformKey(station: tp.station, edge: tp.edge)
            if trackPlatformsByKey[key] == nil { trackPlatformsByKey[key] = tp }
        }

        var seen = Set<SlabDedupeKey>()
        var result: [QuadScenePlatformSegment] = []

        for platform in allPlatforms {
            guard !signalStations.contains(platform.station), platform.structure != .tunnel else { continue }
            if platform.faces.count >= 2 {
                result.append(contentsOf: solveIsland(
                    platform,
                    faceA: platform.faces[0],
                    faceB: platform.faces[1],
                    world: world,
                    trackPlatforms: trackPlatformsByKey,
                    originX: originX,
                    originY: originY,
                    railLift: railLift,
                    seen: &seen
                ))
            } else if let face = platform.faces.first {
                if let seg = solveSide(
                    platform,
                    face: face,
                    world: world,
                    trackPlatforms: trackPlatformsByKey,
                    originX: originX,
                    originY: originY,
                    railLift: railLift,
                    seen: &seen
                ) {
                    result.append(seg)
                }
            }
        }
        return result
    }

    private static func resolveFullLine(
        edge: TrackEdgeID,
        world: GameWorld,
        originX: Double,
        originY: Double,
        railLift: Float
    ) -> [QuadSceneVec3]? {
        guard let geom = world.trackGeometry(of: edge), geom.length > 0 else { return nil }
        let pts = QuadSceneTrackSampler.sample(geom, from: 0, to: geom.length, originX: originX, originY: originY, railLift: railLift)
        return pts.count > 1 ? pts : nil
    }

    private static func resolveFaceLine(
        face: QuadScenePlatformFace,
        station: StationID,
        world: GameWorld,
        trackPlatforms: [PlatformKey: TrackPlatform],
        originX: Double,
        originY: Double,
        railLift: Float
    ) -> [QuadSceneVec3]? {
        guard let geom = world.trackGeometry(of: face.edge), geom.length > 0 else { return nil }
        let unit = Double(WorldCoordinate.unitsPerMetre)
        if let range = face.chainageRange {
            let start = max(Int64(0), min(geom.length, Int64((range.lowerBound * unit).rounded())))
            let end = max(Int64(0), min(geom.length, Int64((range.upperBound * unit).rounded())))
            guard end > start else { return nil }
            let pts = QuadSceneTrackSampler.sample(geom, from: start, to: end, originX: originX, originY: originY, railLift: railLift)
            return pts.count > 1 ? pts : nil
        }
        if let tp = trackPlatforms[PlatformKey(station: station, edge: face.edge)] {
            let pts = QuadSceneTrackSampler.sample(geom, from: tp.start, to: tp.end, originX: originX, originY: originY, railLift: railLift)
            return pts.count > 1 ? pts : nil
        }
        return nil
    }

    private static func transversePoint(
        on line: [QuadSceneVec3],
        origin: QuadSceneVec3,
        forward: QuadSceneVec3,
        right: QuadSceneVec3
    ) -> QuadSceneVec3? {
        guard line.count > 1 else { return nil }
        var best: (absOff: Float, pt: QuadSceneVec3)?
        for idx in 1..<line.count {
            let a = line[idx - 1], b = line[idx]
            let da = (a - origin).dotHorizontal(forward)
            let db = (b - origin).dotHorizontal(forward)
            let t: Float
            if (da <= 0 && db >= 0) || (da >= 0 && db <= 0) {
                let denom = db - da
                t = abs(denom) > 1e-6 ? min(max(-da / denom, 0), 1) : 0
            } else if idx == 1, abs(da) <= 0.25 {
                t = 0
            } else if idx == line.count - 1, abs(db) <= 0.25 {
                t = 1
            } else {
                continue
            }
            let pt = a + (b - a) * t
            let absOff = abs((pt - origin).dotHorizontal(right))
            if best == nil || absOff < best!.absOff {
                best = (absOff, pt)
            }
        }
        return best?.pt
    }

    private static func stationsBetween(_ s0: Float, _ s1: Float, vertices: [Float], maxStep: Float) -> [Float] {
        var raw: [Float] = [s0]
        for v in vertices where v > s0 + 0.1 && v < s1 - 0.1 {
            raw.append(v)
        }
        raw.append(s1)
        var dense: [Float] = []
        for idx in raw.indices {
            if idx > 0 {
                let prev = raw[idx - 1], curr = raw[idx], span = curr - prev
                if span > maxStep {
                    let count = Int((span / maxStep).rounded(.up))
                    for step in 1..<count {
                        dense.append(prev + span * Float(step) / Float(count))
                    }
                }
            }
            dense.append(raw[idx])
        }
        return dense
    }

    private static func solveIsland(
        _ island: QuadScenePlatform,
        faceA: QuadScenePlatformFace,
        faceB: QuadScenePlatformFace,
        world: GameWorld,
        trackPlatforms: [PlatformKey: TrackPlatform],
        originX: Double,
        originY: Double,
        railLift: Float,
        seen: inout Set<SlabDedupeKey>
    ) -> [QuadScenePlatformSegment] {
        guard let fullA = resolveFullLine(edge: faceA.edge, world: world, originX: originX, originY: originY, railLift: railLift),
              var fullB = resolveFullLine(edge: faceB.edge, world: world, originX: originX, originY: originY, railLift: railLift),
              let refStart = fullA.first, let refEnd = fullA.last,
              let refDir = (refEnd - refStart).normalizedHorizontal else { return [] }

        if let b0 = fullB.first, let b1 = fullB.last, (b1 - b0).dotHorizontal(refDir) < 0 {
            fullB.reverse()
        }

        let explicitA = resolveFaceLine(face: faceA, station: island.station, world: world, trackPlatforms: trackPlatforms, originX: originX, originY: originY, railLift: railLift)
        let explicitB = resolveFaceLine(face: faceB, station: island.station, world: world, trackPlatforms: trackPlatforms, originX: originX, originY: originY, railLift: railLift)
        guard explicitA != nil || explicitB != nil else { return [] }

        let distA = QuadSceneDeckSolver.horizontalDistances(along: fullA)
        guard (distA.last ?? 0) > 0.5 else { return [] }

        func projectedRange(of line: [QuadSceneVec3]?) -> ClosedRange<Float>? {
            guard let line, let first = line.first, let last = line.last,
                  let s0 = QuadSceneDeckSolver.projectOntoPolyline(first, polyline: fullA, distances: distA),
                  let s1 = QuadSceneDeckSolver.projectOntoPolyline(last, polyline: fullA, distances: distA) else { return nil }
            let low = min(s0, s1), high = max(s0, s1)
            return high - low > 0.5 ? low...high : nil
        }

        var rangeA = projectedRange(of: explicitA)
        var rangeB = projectedRange(of: explicitB)
        if rangeA == nil { rangeA = rangeB }
        if rangeB == nil { rangeB = rangeA }
        guard let rA = rangeA, let rB = rangeB else { return [] }

        let rawBreaks = [rA.lowerBound, rA.upperBound, rB.lowerBound, rB.upperBound].sorted()
        var breaks: [Float] = []
        for s in rawBreaks {
            if let last = breaks.last, s - last < 0.25 { continue }
            breaks.append(s)
        }
        guard breaks.count >= 2 else { return [] }

        let clearA = faceA.effectiveEdgeClearance
        let clearB = faceB.effectiveEdgeClearance
        let platformH = min(faceA.platformHeight, faceB.platformHeight)
        let bedDrop = Float(Map3DTrackLayout.bedDropMetres)
        let narrowest = Float(Map3DTrackLayout.narrowestPlatformMetres)
        let yellowInset = Float(Map3DTrackLayout.platformYellowStripInsetMetres)
        let fenceInset = Float(Map3DTrackLayout.closedFenceInsetMetres)

        var segments: [QuadScenePlatformSegment] = []
        for segIdx in 0..<(breaks.count - 1) {
            let s0 = breaks[segIdx], s1 = breaks[segIdx + 1]
            guard s1 - s0 > 0.5 else { continue }
            let midS = (s0 + s1) * 0.5
            let aActive = midS >= rA.lowerBound - 0.1 && midS <= rA.upperBound + 0.1
            let bActive = midS >= rB.lowerBound - 0.1 && midS <= rB.upperBound + 0.1
            guard aActive || bActive else { continue }

            let key = SlabDedupeKey(
                station: island.station,
                level: island.level,
                islandID: island.islandID,
                startMillimetres: Int((s0 * 1_000).rounded()),
                endMillimetres: Int((s1 * 1_000).rounded())
            )
            guard seen.insert(key).inserted else { continue }

            let sampleS = stationsBetween(s0, s1, vertices: distA, maxStep: 16.0)
            var lineA: [QuadSceneVec3] = []
            var lineB: [QuadSceneVec3] = []
            var spine: [QuadSceneVec3] = []
            var widths: [Float] = []
            var signAtoB = faceA.railSide

            for s in sampleS {
                guard let frameA = QuadSceneDeckSolver.samplePolyline(fullA, distances: distA, at: s) else { continue }
                let rightA = frameA.forward.horizontalRight
                guard let hitB = transversePoint(on: fullB, origin: frameA.point, forward: frameA.forward, right: rightA) else { continue }
                let lateral = (hitB - frameA.point).dotHorizontal(rightA)
                let w = abs(lateral) - clearA - clearB
                guard w >= narrowest else { continue }
                signAtoB = lateral >= 0 ? 1 : -1
                let edgeA = frameA.point + rightA * (signAtoB * clearA)
                let edgeB = hitB - rightA * (signAtoB * clearB)
                let midY = min(frameA.point.y, hitB.y)
                lineA.append(frameA.point)
                lineB.append(hitB)
                spine.append(QuadSceneVec3((edgeA.x + edgeB.x) * 0.5, midY, (edgeA.z + edgeB.z) * 0.5))
                widths.append(w)
            }
            guard spine.count >= 2 else { continue }

            var openEdges: [QuadScenePlatformFaceEdge] = []
            var closedFences: [QuadScenePlatformFaceEdge] = []

            if aActive, faceA.boardRule.isBoardingOpen {
                openEdges.append(QuadScenePlatformFaceEdge(
                    faceID: faceA.faceID,
                    edge: faceA.edge,
                    line: lineA,
                    offset: signAtoB * (clearA + yellowInset),
                    isOpen: true,
                    edgeClearance: clearA,
                    platformHeight: platformH
                ))
            } else {
                closedFences.append(QuadScenePlatformFaceEdge(
                    faceID: faceA.faceID,
                    edge: faceA.edge,
                    line: lineA,
                    offset: signAtoB * (clearA + fenceInset),
                    isOpen: false,
                    edgeClearance: clearA,
                    platformHeight: platformH
                ))
            }

            if bActive, faceB.boardRule.isBoardingOpen {
                openEdges.append(QuadScenePlatformFaceEdge(
                    faceID: faceB.faceID,
                    edge: faceB.edge,
                    line: lineB,
                    offset: -signAtoB * (clearB + yellowInset),
                    isOpen: true,
                    edgeClearance: clearB,
                    platformHeight: platformH
                ))
            } else {
                closedFences.append(QuadScenePlatformFaceEdge(
                    faceID: faceB.faceID,
                    edge: faceB.edge,
                    line: lineB,
                    offset: -signAtoB * (clearB + fenceInset),
                    isOpen: false,
                    edgeClearance: clearB,
                    platformHeight: platformH
                ))
            }

            segments.append(QuadScenePlatformSegment(
                station: island.station,
                level: island.level,
                islandID: island.islandID,
                structure: island.structure,
                isIsland: true,
                startMetres: s0,
                endMetres: s1,
                spine: spine,
                widths: widths,
                slabOffsets: Array(repeating: 0, count: spine.count),
                platformHeight: platformH,
                slabDepth: platformH + bedDrop,
                openEdges: openEdges,
                closedFences: closedFences
            ))
        }
        return segments
    }

    private static func solveSide(
        _ island: QuadScenePlatform,
        face: QuadScenePlatformFace,
        world: GameWorld,
        trackPlatforms: [PlatformKey: TrackPlatform],
        originX: Double,
        originY: Double,
        railLift: Float,
        seen: inout Set<SlabDedupeKey>
    ) -> QuadScenePlatformSegment? {
        guard let line = resolveFaceLine(face: face, station: island.station, world: world, trackPlatforms: trackPlatforms, originX: originX, originY: originY, railLift: railLift),
              line.count >= 2 else { return nil }
        let dists = QuadSceneDeckSolver.horizontalDistances(along: line)
        let length = dists.last ?? 0
        guard length > 0.5 else { return nil }

        let key = SlabDedupeKey(
            station: island.station,
            level: island.level,
            islandID: island.islandID,
            startMillimetres: 0,
            endMillimetres: Int((length * 1_000).rounded())
        )
        guard seen.insert(key).inserted else { return nil }

        let clear = face.effectiveEdgeClearance
        let platformH = face.platformHeight
        let width = Float(Map3DTrackLayout.sidePlatformWidthMetres)
        let side = face.railSide
        let slabOffset = side * (clear + width * 0.5)
        let bedDrop = Float(Map3DTrackLayout.bedDropMetres)
        let yellowInset = Float(Map3DTrackLayout.platformYellowStripInsetMetres)
        let fenceInset = Float(Map3DTrackLayout.closedFenceInsetMetres)

        var openEdges: [QuadScenePlatformFaceEdge] = []
        var closedFences: [QuadScenePlatformFaceEdge] = []
        if face.boardRule.isBoardingOpen {
            openEdges.append(QuadScenePlatformFaceEdge(
                faceID: face.faceID,
                edge: face.edge,
                line: line,
                offset: side * (clear + yellowInset),
                isOpen: true,
                edgeClearance: clear,
                platformHeight: platformH
            ))
        } else {
            closedFences.append(QuadScenePlatformFaceEdge(
                faceID: face.faceID,
                edge: face.edge,
                line: line,
                offset: side * (clear + fenceInset),
                isOpen: false,
                edgeClearance: clear,
                platformHeight: platformH
            ))
        }

        return QuadScenePlatformSegment(
            station: island.station,
            level: island.level,
            islandID: island.islandID,
            structure: island.structure,
            isIsland: false,
            startMetres: 0,
            endMetres: length,
            spine: line,
            widths: Array(repeating: width, count: line.count),
            slabOffsets: Array(repeating: slabOffset, count: line.count),
            platformHeight: platformH,
            slabDepth: platformH + bedDrop,
            openEdges: openEdges,
            closedFences: closedFences
        )
    }
}
