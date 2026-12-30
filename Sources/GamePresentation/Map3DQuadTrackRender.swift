import Foundation
import GameCore
import Map3DTrackLayout

// QUAD-TRACK-PHASE2B-D2-3D-RENDERING (decision 1346): bridges the
// metric cross-sections of decision 1334 (``Map3DTrackLayout``,
// ``QuadSection``, ``QuadTrackOrder``) and the four physical main tracks
// of decision 1336 (``QuadMainTracks``) into the native 3D scene builder.
//
// Invariants:
// - Explicit opt-in only: non-quad worlds (where ``Map3DQuadTrackGroups/injected``
//   is empty) return `nil` in O(1) and follow the exact pre-existing track
//   and viaduct code paths with zero difference in the D0 fixed-camera
//   frame ledger (decision 1338).
// - Eight rails on four tracks: each track keeps its own ballast bed and
//   two steel rails at its own gauge (1,067 mm Cape gauge -> +/- 0.6035 m).
// - Co-structured wide deck: co-level elevated tracks share one wide deck
//   slab (at least 20 m Q-L / 26 m Q-I / 32 m Q-II / 38 m Q-III), paired
//   girders, one deck shadow strip, shared two-leg piers with clearance
//   avoidance, and barriers/noise walls strictly on the two outermost
//   exposed edges (zero inner walls piercing between middle tracks).
// - Automatic grade-separation split: when one or more tracks climb or
//   drop away for a flyover (height delta > 0.5 m), the co-structured deck
//   ends cleanly with closed end caps and outputs separated decks (e.g.
//   3+1 or 2+2), each with its own outer barriers and piers clear of lower
//   tracks.
// - Train lateral offset is identically zero: trains running on physical
//   quad-track edges sample directly along their traversed edges without
//   applying any extra lane shift.

/// Outer edge protection along a co-structured quad-track viaduct
/// (decision 1346).
enum Map3DQuadBarrier: Hashable, Sendable {
    /// Standard railway concrete parapet: 0.9 m high, 0.35 m wide.
    case parapet
    /// Urban opaque sound barrier: 2.0 m high, 0.35 m wide, panelled
    /// every 4.0 m in corridor distance phase.
    case noiseBarrier

    static let noiseBarrierHeight: Float = 2.0
    static let panelSpacing: Float = 4.0

    var height: Float {
        switch self {
        case .parapet: Map3DViaduct.parapetHeight
        case .noiseBarrier: Self.noiseBarrierHeight
        }
    }

    var width: Float { Map3DViaduct.parapetWidth }

    var sceneBarrier: QuadSceneBarrier {
        switch self {
        case .parapet: .parapet
        case .noiseBarrier: .noiseBarrier
        }
    }

    init(from shared: QuadSceneBarrier) {
        switch shared {
        case .parapet: self = .parapet
        case .noiseBarrier: self = .noiseBarrier
        }
    }
}

/// Boarding rule for one face of a quad-track platform (decision 1352).
enum Map3DQuadBoardRule: Hashable, Sendable {
    /// Open for regular passenger boarding (yellow edge strip, door-side guide,
    /// waiting crowd, stop/name boards and platform props).
    case open
    /// Permanently fenced off (no boarding, no waiting crowd, no signs or
    /// door-side guide; draws only a safety fence along the closed face).
    case closed
    /// Peak-only face; until timed platform rules exist in GameCore,
    /// treated as fenced unless `active` is explicitly true.
    case peakOnly(active: Bool = false)

    var isBoardingOpen: Bool {
        switch self {
        case .open: true
        case .closed: false
        case .peakOnly(let active): active
        }
    }

    var sceneBoardRule: QuadSceneBoardRule {
        switch self {
        case .open: .open
        case .closed: .closed
        case .peakOnly(let active): .peakOnly(active: active)
        }
    }

    init(from shared: QuadSceneBoardRule) {
        switch shared {
        case .open: self = .open
        case .closed: self = .closed
        case .peakOnly(let active): self = .peakOnly(active: active)
        }
    }
}

/// Explicit specification of one track-facing edge on a quad-track island or
/// side platform (decision 1352).
struct Map3DQuadPlatformFace: Hashable, Sendable {
    let faceID: String
    let edge: TrackEdgeID
    let boardRule: Map3DQuadBoardRule
    /// Signed lateral direction from this track toward the platform slab
    /// (`+1` right of the track's forward direction, `-1` left); used for
    /// side platforms and as tie-breaker when tracks coincide.
    let railSide: Float
    /// Conventional railway platform edge clearance from track centreline
    /// (default 1.6 m; never promoted to Shinkansen 1.76 m by StationID).
    let edgeClearance: Float
    /// Extra lateral retreat on tight curves or wider stock (metres).
    let curveExtraClearance: Float
    /// Platform top height above rail top (default 1.15 m).
    let platformHeight: Float
    /// Optional explicit longitudinal range along `edge` in metres; when
    /// `nil`, derived from the matching ``TrackPlatform`` on `edge` at the
    /// island's station (or projected from the opposing open face for a
    /// closed face without a GameCore berth).
    let chainageRange: ClosedRange<Double>?

    init(
        faceID: String,
        edge: TrackEdgeID,
        boardRule: Map3DQuadBoardRule = .open,
        railSide: Float = 1,
        edgeClearance: Float = Map3DScene.Builder.platformEdge,
        curveExtraClearance: Float = 0,
        platformHeight: Float = Map3DScene.Builder.platformHeight,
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

    var effectiveEdgeClearance: Float { edgeClearance + curveExtraClearance }

    var scenePlatformFace: QuadScenePlatformFace {
        QuadScenePlatformFace(
            faceID: faceID,
            edge: edge,
            boardRule: boardRule.sceneBoardRule,
            railSide: railSide,
            edgeClearance: edgeClearance,
            curveExtraClearance: curveExtraClearance,
            platformHeight: platformHeight,
            chainageRange: chainageRange
        )
    }

    init(from shared: QuadScenePlatformFace) {
        self.init(
            faceID: shared.faceID,
            edge: shared.edge,
            boardRule: Map3DQuadBoardRule(from: shared.boardRule),
            railSide: shared.railSide,
            edgeClearance: shared.edgeClearance,
            curveExtraClearance: shared.curveExtraClearance,
            platformHeight: shared.platformHeight,
            chainageRange: shared.chainageRange
        )
    }
}

/// Explicit quad-track island (two opposing faces) or side platform (one face)
/// identified by `(station, level, islandID)` so each physical slab is drawn
/// exactly once without guessing from neighbouring track spacing
/// (decision 1352).
struct Map3DQuadIslandSpec: Hashable, Sendable {
    let station: StationID
    /// Vertical level index at multi-storey hubs (e.g. `0` surface JR-A,
    /// `1` elevated tier 0) so levels never cross-pair or share clearance.
    let level: Int
    let islandID: String
    let structure: TrackStructure
    let faces: [Map3DQuadPlatformFace]

    init(
        station: StationID,
        level: Int = 0,
        islandID: String,
        structure: TrackStructure,
        faces: [Map3DQuadPlatformFace]
    ) {
        self.station = station
        self.level = level
        self.islandID = islandID
        self.structure = structure
        self.faces = faces
    }

    var isIsland: Bool { faces.count >= 2 }

    var edges: Set<TrackEdgeID> { Set(faces.map(\.edge)) }

    var scenePlatform: QuadScenePlatform {
        QuadScenePlatform(
            station: station,
            level: level,
            islandID: islandID,
            structure: structure,
            faces: faces.map(\.scenePlatformFace)
        )
    }

    init(from shared: QuadScenePlatform) {
        self.init(
            station: shared.station,
            level: shared.level,
            islandID: shared.islandID,
            structure: shared.structure,
            faces: shared.faces.map(Map3DQuadPlatformFace.init(from:))
        )
    }
}

/// Explicit 3D rendering group binding four physical tracks to one
/// co-structured corridor (decisions 1346 & 1352).
struct Map3DQuadTrackGroup: Hashable, Sendable {
    /// One physical track slot inside a four-track group.
    struct TrackSlot: Hashable, Sendable {
        let track: QuadTrackLaying.Track
        let edges: [TrackEdgeID]
    }

    let id: String
    let order: QuadTrackOrder
    let section: QuadSection
    let gauge: RailGauge
    let viaduct: Map3DViaduct
    let barrier: Map3DQuadBarrier
    let tracks: [TrackSlot]
    /// Edges that use the 2.0 m urban noise barrier even when the group's
    /// default ``barrier`` is ``Map3DQuadBarrier/parapet``.
    let urbanBarrierEdges: Set<TrackEdgeID>
    /// Decision 1352: explicit conventional railway track bed kind for
    /// enabled quad-track members (`.ballast` or `.slab`, always with
    /// overhead catenary; never `.thirdRail` or `.wiredMetro`).
    let trackKind: Map3DTrackKind
    /// Decision 1352: specific member or auxiliary edges rendered on
    /// concrete slab track (`.slab`) with overhead catenary.
    let slabEdges: Set<TrackEdgeID>
    /// Decision 1352: stopping sidings, crossovers and turnbacks owned by
    /// this quad-track corridor that also receive explicit conventional
    /// ballast/slab + DC 1,500 V overhead catenary.
    let auxiliaryEdges: Set<TrackEdgeID>
    /// Decision 1352: explicit island and side platform specifications along
    /// this quad-track corridor.
    let islands: [Map3DQuadIslandSpec]
    /// Decision 1352: whether DC 1,500 V overhead catenary and shared portal
    /// gantries are generated for this group (default `true`).
    let overheadEnabled: Bool

    init(
        id: String,
        order: QuadTrackOrder = .directional(.outer),
        section: QuadSection = .through,
        gauge: RailGauge = .cape,
        viaduct: Map3DViaduct = .railway,
        barrier: Map3DQuadBarrier = .parapet,
        tracks: [TrackSlot],
        urbanBarrierEdges: Set<TrackEdgeID> = [],
        trackKind: Map3DTrackKind = .ballast,
        slabEdges: Set<TrackEdgeID> = [],
        auxiliaryEdges: Set<TrackEdgeID> = [],
        islands: [Map3DQuadIslandSpec] = [],
        overheadEnabled: Bool = true
    ) {
        self.id = id
        self.order = order
        self.section = section
        self.gauge = gauge
        self.viaduct = viaduct
        self.barrier = barrier
        self.tracks = tracks
        self.urbanBarrierEdges = urbanBarrierEdges
        self.trackKind = trackKind == .slab ? .slab : .ballast
        self.slabEdges = slabEdges
        self.auxiliaryEdges = auxiliaryEdges
        self.islands = islands
        self.overheadEnabled = overheadEnabled
    }

    /// Baseline minimum deck width (metres) for a co-level four-track deck
    /// from decision 1334's ``Map3DTrackLayout``.
    var baselineDeckWidth: Float {
        let deck = Map3DTrackLayout.quad(section).deck
        return Float(deck.upperBound - deck.lowerBound)
    }

    /// All main-track edge IDs owned by this group.
    var allEdges: Set<TrackEdgeID> {
        var result = Set<TrackEdgeID>()
        for slot in tracks { result.formUnion(slot.edges) }
        return result
    }

    /// All main and auxiliary (sidings, crossovers) edges owned by this group.
    var allOwnedEdges: Set<TrackEdgeID> {
        allEdges.union(auxiliaryEdges)
    }

    /// Explicit conventional railway track kind for a member or auxiliary
    /// edge (always `.ballast` or `.slab` with overhead line, never
    /// `.thirdRail`, `.rubber`, or `.wiredMetro`).
    func resolvedTrackKind(for edge: TrackEdgeID) -> Map3DTrackKind {
        if slabEdges.contains(edge) { return .slab }
        return trackKind == .slab ? .slab : .ballast
    }

    func barrierKind(for edge: TrackEdgeID) -> Map3DQuadBarrier {
        urbanBarrierEdges.contains(edge) ? .noiseBarrier : barrier
    }

    /// Decision 1366: platform-neutral layout spec for cross-platform sharing
    /// with Android (`GameCoreC`) via `QuadSceneLayoutRegistry`.
    var sceneLayoutSpec: QuadSceneLayoutSpec {
        QuadSceneLayoutSpec(
            id: id,
            order: order,
            section: section,
            gauge: gauge,
            barrier: barrier.sceneBarrier,
            tracks: tracks.map { QuadSceneLayoutSpec.TrackSlot(track: $0.track, edges: $0.edges) },
            urbanBarrierEdges: urbanBarrierEdges,
            slabTrack: trackKind == .slab,
            slabEdges: slabEdges,
            auxiliaryEdges: auxiliaryEdges,
            platforms: islands.map(\.scenePlatform),
            overheadEnabled: overheadEnabled
        )
    }

    init(from shared: QuadSceneLayoutSpec) {
        self.init(
            id: shared.id,
            order: shared.order,
            section: shared.section,
            gauge: shared.gauge,
            viaduct: .railway,
            barrier: Map3DQuadBarrier(from: shared.barrier),
            tracks: shared.tracks.map { TrackSlot(track: $0.track, edges: $0.edges) },
            urbanBarrierEdges: shared.urbanBarrierEdges,
            trackKind: shared.slabTrack ? .slab : .ballast,
            slabEdges: shared.slabEdges,
            auxiliaryEdges: shared.auxiliaryEdges,
            islands: shared.platforms.map(Map3DQuadIslandSpec.init(from:)),
            overheadEnabled: shared.overheadEnabled
        )
    }

    /// Creates a render group directly from decision 1336's
    /// ``QuadMainTracks`` and the edges built for each of its four tracks.
    static func from(
        mains: QuadMainTracks,
        edges: [[TrackEdgeID]],
        id: String,
        order: QuadTrackOrder = .directional(.outer),
        section: QuadSection = .through,
        gauge: RailGauge = .cape,
        viaduct: Map3DViaduct = .railway,
        barrier: Map3DQuadBarrier = .parapet,
        urbanBarrierEdges: Set<TrackEdgeID> = [],
        trackKind: Map3DTrackKind = .ballast,
        slabEdges: Set<TrackEdgeID> = [],
        auxiliaryEdges: Set<TrackEdgeID> = [],
        islands: [Map3DQuadIslandSpec] = [],
        overheadEnabled: Bool = true
    ) -> Map3DQuadTrackGroup? {
        guard mains.tracks.count == 4, edges.count == 4 else { return nil }
        let slots = zip(mains.tracks, edges).map { TrackSlot(track: $0, edges: $1) }
        return Map3DQuadTrackGroup(
            id: id,
            order: order,
            section: section,
            gauge: gauge,
            viaduct: viaduct,
            barrier: barrier,
            tracks: slots,
            urbanBarrierEdges: urbanBarrierEdges,
            trackKind: trackKind,
            slabEdges: slabEdges,
            auxiliaryEdges: auxiliaryEdges,
            islands: islands,
            overheadEnabled: overheadEnabled
        )
    }
}

/// Active quad-track render group registry (decision 1346).
///
/// Empty by default so every existing line and D0 baseline scene skips
/// quad-track indexing in O(1) without touching existing render paths.
enum Map3DQuadTrackGroups {
    /// Explicit render groups bound for a build or test via
    /// `Map3DQuadTrackGroups.$injected.withValue(...)`.
    @TaskLocal static var injected: [Map3DQuadTrackGroup] = []

    /// Active injected groups combining `Map3DQuadTrackGroups.injected` and
    /// cross-platform `QuadSceneLayoutRegistry.injected` (O(1) empty fast path).
    static var resolvedInjected: [Map3DQuadTrackGroup] {
        let local = injected
        let shared = QuadSceneLayoutRegistry.injected
        if local.isEmpty {
            return shared.isEmpty ? [] : shared.map(Map3DQuadTrackGroup.init(from:))
        }
        if shared.isEmpty { return local }
        let localIDs = Set(local.map(\.id))
        return local + shared.filter { !localIDs.contains($0.id) }.map(Map3DQuadTrackGroup.init(from:))
    }

    /// Lookup entry for a single edge belonging to a quad-track group.
    struct Member: Hashable, Sendable {
        let group: Map3DQuadTrackGroup
        let slotIndex: Int
        let track: QuadTrackLaying.Track
    }

    /// Fast per-build edge and platform index for active quad-track groups.
    struct Index: Sendable {
        let groups: [Map3DQuadTrackGroup]
        private let byEdge: [TrackEdgeID: Member]
        private let auxiliaryByEdge: [TrackEdgeID: Map3DQuadTrackGroup]
        let islands: [Map3DQuadIslandSpec]
        private let islandsByEdge: [TrackEdgeID: [Map3DQuadIslandSpec]]

        init(groups: [Map3DQuadTrackGroup]) {
            self.groups = groups
            var map: [TrackEdgeID: Member] = [:]
            var aux: [TrackEdgeID: Map3DQuadTrackGroup] = [:]
            var allIslands: [Map3DQuadIslandSpec] = []
            var byIslandEdge: [TrackEdgeID: [Map3DQuadIslandSpec]] = [:]
            for group in groups {
                for (slotIndex, slot) in group.tracks.enumerated() {
                    let member = Member(group: group, slotIndex: slotIndex, track: slot.track)
                    for edge in slot.edges { map[edge] = member }
                }
                for edge in group.auxiliaryEdges where map[edge] == nil {
                    aux[edge] = group
                }
                for island in group.islands {
                    allIslands.append(island)
                    for face in island.faces {
                        byIslandEdge[face.edge, default: []].append(island)
                    }
                }
            }
            byEdge = map
            auxiliaryByEdge = aux
            islands = allIslands
            islandsByEdge = byIslandEdge
        }

        func member(of edge: TrackEdgeID) -> Member? {
            byEdge[edge]
        }

        func group(forAuxiliary edge: TrackEdgeID) -> Map3DQuadTrackGroup? {
            auxiliaryByEdge[edge]
        }

        func owns(_ edge: TrackEdgeID) -> Bool {
            byEdge[edge] != nil || auxiliaryByEdge[edge] != nil
        }

        /// Explicit conventional track kind (`.ballast` or `.slab`) for any
        /// main or auxiliary edge belonging to an active quad-track group.
        func explicitTrackKind(of edge: TrackEdgeID) -> Map3DTrackKind? {
            if let member = byEdge[edge] {
                return member.group.resolvedTrackKind(for: edge)
            }
            if let group = auxiliaryByEdge[edge] {
                return group.resolvedTrackKind(for: edge)
            }
            return nil
        }

        func islands(on edge: TrackEdgeID) -> [Map3DQuadIslandSpec] {
            islandsByEdge[edge] ?? []
        }

        func covers(station: StationID, edge: TrackEdgeID) -> Bool {
            islandsByEdge[edge]?.contains { $0.station == station } ?? false
        }
    }

    /// Resolves active quad-track render groups whose edges exist in
    /// `snapshot`. Returns `nil` immediately when no groups are active.
    static func index(in world: GameWorld, snapshot: RailwaySnapshot) -> Index? {
        let groups = resolvedInjected
        guard !groups.isEmpty else { return nil }
        let existing = Set(snapshot.edges.map(\.edge.id))
        let matched = groups.filter { group in
            group.tracks.contains { slot in slot.edges.contains(where: existing.contains) }
                || group.auxiliaryEdges.contains(where: existing.contains)
        }
        guard !matched.isEmpty else { return nil }
        return Index(groups: matched)
    }

    /// Active groups whose edges exist in `world`'s network.
    static func activeGroups(in world: GameWorld) -> [Map3DQuadTrackGroup] {
        let groups = resolvedInjected
        guard !groups.isEmpty else { return [] }
        let existing = Set(world.network.edges.map(\.id))
        return groups.filter { group in
            group.tracks.contains { slot in slot.edges.contains(where: existing.contains) }
                || group.auxiliaryEdges.contains(where: existing.contains)
        }
    }
    /// Deterministic 64-bit FNV-1a fingerprint of a quad-track render group
    /// so ``Map3DQuadTrackSignature`` stays cross-run stable with only
    /// public storage types.
    static func fingerprint(of group: Map3DQuadTrackGroup) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            h = (h ^ value) &* 0x0000_0100_0000_01B3
        }
        for byte in group.id.utf8 { mix(UInt64(byte)) }
        mix(0xFF)
        switch group.section {
        case .through: mix(1)
        case .singleIsland: mix(2)
        case .twinIslands: mix(3)
        case .tripleIslands: mix(4)
        }
        switch group.order {
        case .directional(.outer): mix(11)
        case .directional(.inner): mix(12)
        case .byLine(left: .express): mix(13)
        case .byLine(left: .local): mix(14)
        }
        mix(UInt64(group.gauge.millimetres))
        switch group.viaduct {
        case .railway: mix(21)
        case .highSpeed: mix(22)
        case .metro: mix(23)
        }
        switch group.barrier {
        case .parapet: mix(31)
        case .noiseBarrier: mix(32)
        }
        mix(UInt64(group.tracks.count))
        for slot in group.tracks {
            mix(slot.track.lane == .express ? 1 : 0)
            mix(slot.track.up ? 1 : 0)
            mix(UInt64(slot.edges.count))
            for edge in slot.edges {
                switch edge {
                case .edge(let number): mix(UInt64(bitPattern: Int64(number)))
                }
            }
        }
        let urban = group.urbanBarrierEdges.sorted()
        mix(UInt64(urban.count))
        for edge in urban {
            switch edge {
            case .edge(let number): mix(UInt64(bitPattern: Int64(number)))
            }
        }
        mix(group.trackKind == .slab ? 41 : 40)
        mix(group.overheadEnabled ? 51 : 50)
        let slabs = group.slabEdges.sorted()
        mix(UInt64(slabs.count))
        for edge in slabs {
            switch edge {
            case .edge(let number): mix(UInt64(bitPattern: Int64(number)))
            }
        }
        let aux = group.auxiliaryEdges.sorted()
        mix(UInt64(aux.count))
        for edge in aux {
            switch edge {
            case .edge(let number): mix(UInt64(bitPattern: Int64(number)))
            }
        }
        mix(UInt64(group.islands.count))
        for island in group.islands {
            mix(UInt64(bitPattern: Int64(island.station.rawValue)))
            mix(UInt64(bitPattern: Int64(island.level)))
            switch island.structure {
            case .surface: mix(61)
            case .elevated: mix(62)
            case .bridge: mix(63)
            case .tunnel: mix(64)
            case .automatic: mix(65)
            }
            for byte in island.islandID.utf8 { mix(UInt64(byte)) }
            mix(0xFE)
            mix(UInt64(island.faces.count))
            for face in island.faces {
                for byte in face.faceID.utf8 { mix(UInt64(byte)) }
                mix(0xFD)
                switch face.edge {
                case .edge(let number): mix(UInt64(bitPattern: Int64(number)))
                }
                mix(face.boardRule.isBoardingOpen ? 1 : 0)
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

/// Signature of active quad-track render groups for ``Map3DSceneKey``.
/// Empty (zero allocation) whenever no quad-track groups are active.
public struct Map3DQuadTrackSignature: Hashable, Sendable {
    let digest: [UInt64]

    public init(world: GameWorld) {
        let groups = Map3DQuadTrackGroups.activeGroups(in: world)
        guard !groups.isEmpty else {
            digest = []
            return
        }
        digest = groups.map(Map3DQuadTrackGroups.fingerprint(of:))
    }

    public var isEmpty: Bool { digest.isEmpty }
}

/// Train car pose inspection for physical quad-track edges (decision 1346).
///
/// Trains on a four-track line already run on their own physical track
/// edges whose geometry encodes each track's lateral offset, so the 3D
/// train pose adds **zero** lateral lane shift (`lateralOffset == 0`) and
/// reads vertical elevation directly from the car's traversed edge spine.
enum Map3DQuadTrackPose {
    /// Additional lateral lane offset applied to trains on physical
    /// quad-track lines: identically zero.
    static let lateralOffset: Float = 0

    struct CarPose: Equatable, Sendable {
        let train: TrainID
        let carIndex: Int
        let front: Map3DPoint
        let back: Map3DPoint
        let centre: Map3DPoint
        let forward: Map3DPoint
        let lateralOffset: Float
    }

    /// Samples every car of `run` at `progress` in `scene`'s space using
    /// the exact same traversed-edge sampling as ``Map3DTrains/frame`` with
    /// zero extra lateral shift.
    static func carPoses(
        of run: TrainMotion.Run,
        progress: Double,
        heights: Map3DTrains.Heights,
        in scene: Map3DScene,
        models: Map3DModelPack? = nil
    ) -> [CarPose] {
        let (_, _, _, cars) = Map3DTrains.cars(of: run, progress: progress, heights: heights, models: models)
        let lift = Map3DPoint(0, Map3DScene.railLift, 0)
        var poses: [CarPose] = []
        poses.reserveCapacity(cars.count)
        for (index, car) in cars.enumerated() {
            guard let frontPt = car.first, let backPt = car.last else { continue }
            var a = scene.point(
                worldX: frontPt.x,
                worldY: frontPt.y,
                height: frontPt.z ?? heights.height(of: run.train, x: frontPt.x, y: frontPt.y)
            ) + lift
            var b = scene.point(
                worldX: backPt.x,
                worldY: backPt.y,
                height: backPt.z ?? heights.height(of: run.train, x: backPt.x, y: backPt.y)
            ) + lift
            if let flushA = scene.trackCover.embeddedRailY(at: a) { a.y = flushA }
            if let flushB = scene.trackCover.embeddedRailY(at: b) { b.y = flushB }
            let along = a - b
            guard along.length > 1 else { continue }
            let forward = along.normalized ?? Map3DPoint(0, 0, -1)
            poses.append(CarPose(
                train: run.train,
                carIndex: index,
                front: a,
                back: b,
                centre: (a + b) * 0.5,
                forward: forward,
                lateralOffset: Self.lateralOffset
            ))
        }
        return poses
    }
}

// MARK: - Scene Builder Integration

extension Map3DScene.Builder {
    /// Decision 976 & 1346: state kept while building co-structured
    /// quad-track elevated decks, piers and outer barriers
    /// (``LayerStates/quadTrack``).
    struct QuadTrackState {
        struct PendingSpan: Sendable {
            let group: Map3DQuadTrackGroup
            let slotIndex: Int
            let edgeID: TrackEdgeID
            let line: [Map3DPoint]
            let grounds: [Float]
            let kind: TrackSectionKind
            let viaduct: Map3DViaduct
            let barrier: Map3DQuadBarrier
        }

        /// Summary of one co-structured or detached deck run emitted by
        /// ``addQuadViaducts()``, kept for structural verification.
        struct BuiltRun: Equatable, Sendable {
            let groupID: String
            let slotIndices: [Int]
            let kind: TrackSectionKind
            let minDeckWidth: Float
            let maxDeckWidth: Float
            let barrierKind: Map3DQuadBarrier
            let barrierHeight: Float
            let barrierSideCount: Int
            let girderCount: Int
            let pierRowCount: Int
            let pierLegCount: Int
            let shadowStripCount: Int
            let isDetached: Bool
        }

        /// Decision 1352: deduplication key for one emitted quad-track island
        /// or side platform slab segment `(station, level, islandID, interval)`.
        struct QuadIslandSlabKey: Hashable, Sendable {
            let station: StationID
            let level: Int
            let islandID: String
            let startMillimetres: Int
            let endMillimetres: Int
        }

        /// Decision 1352: summary of one explicit quad-track platform segment
        /// built (or suppressed under a station landmark) for verification.
        struct BuiltQuadPlatform: Equatable, Sendable {
            let station: StationID
            let level: Int
            let islandID: String
            let structure: TrackStructure
            let startMetres: Float
            let endMetres: Float
            let minWidth: Float
            let maxWidth: Float
            let edgeClearance: Float
            let platformHeight: Float
            let slabEmitted: Bool
            let suppressedByLandmark: Bool
            let platformLinesRecorded: Int
            let openFaceGuideCount: Int
            let closedFaceFenceCount: Int
            let closedFaceLifeCount: Int
            let closedFacePropCount: Int
            let usedPlatformDeck: Bool
        }

        /// Decision 1352: pending quad-track span waiting for shared DC 1,500 V
        /// portal overhead catenary generation.
        struct OverheadSpan: Sendable {
            let lineIndex: Int
            let group: Map3DQuadTrackGroup
            let slotIndex: Int
            let edgeID: TrackEdgeID
            let line: [Map3DPoint]
            let kind: TrackSectionKind
            let barrier: Map3DQuadBarrier
        }

        /// Decision 1352: summary of one DC 1,500 V quad-track overhead run
        /// emitted by ``addQuadOverheadLines()``, for structural verification.
        struct BuiltQuadOverhead: Equatable, Sendable {
            let groupID: String
            let slotIndices: [Int]
            let kind: TrackSectionKind
            let contactWireTrackCount: Int
            let messengerWireTrackCount: Int
            let portalCount: Int
            let maxPortalSpacing: Float
            let portalGlobalS: [Float]
            let mastPositions: [Map3DPoint]
            let mastLateralOffsets: [Float]
            let edgeMastCount: Int
            let islandMastCount: Int
            let wallOverlaps: Int
            let barrierKind: Map3DQuadBarrier
            let leftBarrierRange: ClosedRange<Float>
            let rightBarrierRange: ClosedRange<Float>
        }

        var pending: [PendingSpan] = []
        var builtRuns: [BuiltRun] = []
        var seenIslandSlabs: Set<QuadIslandSlabKey> = []
        var builtPlatforms: [BuiltQuadPlatform] = []
        var overheadSpans: [OverheadSpan] = []
        var overheadLineIndices: Set<Int> = []
        var builtOverheads: [BuiltQuadOverhead] = []
    }

    // MARK: Constants

    /// Lateral shoulder outside the outermost track centreline (metres),
    /// matching decision 1334's ``Map3DTrackLayout/deck`` (2.5 m each side).
    static let quadDeckShoulder: Float = 2.5
    /// Vertical tolerance (metres) for grouping tracks onto one co-level
    /// deck; tracks diverging beyond this split into independent decks.
    static let quadCoLevelTolerance: Float = 0.5
    /// Maximum lateral centre-to-centre gap (metres) between adjacent tracks
    /// sharing one co-structured deck (covers 5 m plain, 11 m standard island
    /// and 17 m 14 m-grade island spacing).
    static let quadMaxAdjacentGap: Float = 18.0
    /// Horizontal clearance half-width (metres) kept around lower tracks
    /// when placing piers under an upper flyover deck.
    private static let quadLowerTrackClearance: Float = 3.5
    /// Ballast top below rail top on a co-structured concrete deck (metres),
    /// sitting 1 cm below the 0.20 m rail foot and resting on the -0.35 m slab.
    private static let quadBallastLift: Float = -0.21
    private static let quadBallastDepth: Float = 0.14

    // MARK: Per-Track Rails & Ballast on Quad Viaducts

    /// Draws one quad-track member's own ballast bed and two steel rails
    /// (preserving per-track gauge and sleeper texture) while deferring the
    /// shared wide deck, girders, piers, outer barriers and single shadow
    /// strip to ``addQuadViaducts()``.
    mutating func addQuadTrackElevatedSpan(
        _ points: [Map3DPoint],
        member: Map3DQuadTrackGroups.Member,
        edgeID: TrackEdgeID,
        kind: TrackSectionKind,
        viaduct: Map3DViaduct,
        track: Map3DTrackKind,
        gauges: [Float]
    ) {
        guard points.count > 1 else { return }
        let grounds = points.map { openGround(x: $0.x, z: $0.z) }
        state.quadTrack.pending.append(QuadTrackState.PendingSpan(
            group: member.group,
            slotIndex: member.slotIndex,
            edgeID: edgeID,
            line: points,
            grounds: grounds,
            kind: kind,
            viaduct: viaduct,
            barrier: member.group.barrierKind(for: edgeID)
        ))
        // Keep per-track ballast (or designated concrete slab) distinction
        // and two steel rails at the track's exact gauge (e.g. 1,067 mm -> +/- 0.6035 m).
        let offset = (gauges[0] + Self.railWidth) / 2
        for piece in Self.pieces(of: points) {
            let middle = piece[piece.count / 2]
            // Decision 2349: where this track leans on a curve; the shared
            // deck stays level under it.
            let cant = trackCover.cant, leaning = track == .embedded ? nil : cant.leaning(piece)
            let leaningBed = leaning == nil ? nil : cant.leaning(piece, tolerance: Map3DTrackCantField.bedToleranceMm)
            let bed = leaningBed?.points ?? piece, bedLean = leaningBed?.lean.standing(.standing)
            mesh(at: middle) { mesh in
                if track == .slab {
                    mesh.addRibbon(
                        along: bed,
                        width: Self.bedTop,
                        lift: Self.quadBallastLift,
                        depth: Self.quadBallastDepth,
                        top: Map3DTrackKind.slabColour,
                        side: Map3DTrackKind.slabColour,
                        topPaint: Self.concrete,
                        sidePaint: Self.concrete,
                        lean: bedLean
                    )
                } else {
                    mesh.addRibbon(
                        along: bed,
                        width: Self.bedTop,
                        lift: Self.quadBallastLift,
                        depth: Self.quadBallastDepth,
                        top: Map3DPalette.ballast,
                        side: Map3DPalette.ballast,
                        topPaint: Self.ballast,
                        sidePaint: Self.concrete,
                        lean: bedLean
                    )
                }
            }
            if track == .slab {
                let saved = target
                target = .near
                mesh(at: middle) { Map3DTrackKind.addDetails(.slab, along: piece, railOffset: offset, leaning: leaning, into: &$0) }
                target = saved
            } else if track == .embedded {
                mesh(at: middle) { Map3DTrackKind.addEmbeddedSurface(along: piece, green: false, into: &$0) }
            }
            let gaps = [Float(-1), 1].map { diamondGaps(piece, offset: $0 * offset) }
            mesh(at: middle) { mesh in
                func rail(_ subpiece: [Map3DPoint], at railOffset: Float) {
                    let leaned = leaning == nil ? nil : subpiece == piece ? leaning : cant.leaning(subpiece)
                    mesh.addRibbon(
                        along: leaned?.points ?? subpiece,
                        width: Self.railWidth,
                        offset: railOffset,
                        lift: 0,
                        depth: Self.railHeight,
                        top: Map3DPalette.railTop,
                        side: Map3DPalette.rail,
                        lean: leaned?.lean
                    )
                }
                for (number, side) in [Float(-1), 1].enumerated() {
                    for subpiece in gaps[number].isEmpty ? [piece] : Map3DDiamondCrossings.cut(piece, without: gaps[number]) {
                        rail(subpiece, at: side * offset)
                    }
                    for inner in gauges.dropFirst() { rail(piece, at: side * (inner + Self.railWidth) / 2) }
                }
            }
        }
    }

    // MARK: Co-Structured Wide Deck, Barriers, Shadow & Piers

    private struct QuadSlotSample {
        let point: Map3DPoint
        let ground: Float
        let barrier: Map3DQuadBarrier
    }

    private struct QuadSlotChain {
        let group: Map3DQuadTrackGroup
        let slotIndex: Int
        let kind: TrackSectionKind
        let viaduct: Map3DViaduct
        var samples: [QuadSlotSample]

        var minX: Float { samples.map(\.point.x).min() ?? 0 }
        var maxX: Float { samples.map(\.point.x).max() ?? 0 }
        var minZ: Float { samples.map(\.point.z).min() ?? 0 }
        var maxZ: Float { samples.map(\.point.z).max() ?? 0 }

        var horizontalLength: Float {
            var total: Float = 0
            for index in 1..<samples.count {
                let dx = samples[index].point.x - samples[index - 1].point.x
                let dz = samples[index].point.z - samples[index - 1].point.z
                total += hypotf(dx, dz)
            }
            return total
        }

        func overlaps(_ other: QuadSlotChain, margin: Float) -> Bool {
            maxX + margin >= other.minX && minX - margin <= other.maxX
                && maxZ + margin >= other.minZ && minZ - margin <= other.maxZ
        }
    }

    private struct QuadCrossTrack {
        let slotIndex: Int
        let point: Map3DPoint
        let offset: Float
        let ground: Float
        let barrier: Map3DQuadBarrier
    }

    private struct QuadStationSlice {
        let s: Float
        let origin: Map3DPoint
        let forward: Map3DPoint
        let right: Map3DPoint
        let tracks: [Int: QuadCrossTrack]
    }

    private struct QuadDeckSection {
        let s: Float
        let spine: Map3DPoint
        let forward: Map3DPoint
        let right: Map3DPoint
        let leftEdge: Float
        let rightEdge: Float
        let deckMid: Float
        let deckWidth: Float
        let railY: Float
        let ground: Float
        let trackOffsets: [Float]
        let barrier: Map3DQuadBarrier
    }

    /// Builds all pending co-structured quad-track wide decks, paired
    /// girders, single deck shadows, outermost exposed barriers/noise walls
    /// and shared clearance-aware piers (decision 1346).
    mutating func addQuadViaducts() {
        guard !state.quadTrack.pending.isEmpty else { return }
        let pending = state.quadTrack.pending
        state.quadTrack.pending = []

        // Partition pending spans by group ID in deterministic order.
        var groupOrder: [String] = []
        var byGroup: [String: [QuadTrackState.PendingSpan]] = [:]
        for span in pending {
            if byGroup[span.group.id] == nil { groupOrder.append(span.group.id) }
            byGroup[span.group.id, default: []].append(span)
        }

        for groupID in groupOrder {
            guard let spans = byGroup[groupID], !spans.isEmpty else { continue }
            let chains = Self.stitchQuadChains(spans)
            let clusters = Self.clusterQuadChains(chains)
            for cluster in clusters {
                buildQuadCluster(cluster)
            }
        }
    }

    /// Stitches consecutive spans of the same `(slotIndex, kind, viaduct)`
    /// into continuous polylines.
    private static func stitchQuadChains(_ spans: [QuadTrackState.PendingSpan]) -> [QuadSlotChain] {
        struct Key: Hashable {
            let slotIndex: Int
            let kind: TrackSectionKind
            let viaduct: Map3DViaduct
        }
        var keyOrder: [Key] = []
        var grouped: [Key: [QuadTrackState.PendingSpan]] = [:]
        for span in spans where span.line.count > 1 {
            let key = Key(slotIndex: span.slotIndex, kind: span.kind, viaduct: span.viaduct)
            if grouped[key] == nil { keyOrder.append(key) }
            grouped[key, default: []].append(span)
        }
        var chains: [QuadSlotChain] = []
        let eps: Float = 0.25
        for key in keyOrder {
            guard let list = grouped[key], !list.isEmpty else { continue }
            var remaining = list.map { span in
                zip(span.line, span.grounds).map { QuadSlotSample(point: $0, ground: $1, barrier: span.barrier) }
            }
            let group = list[0].group
            while !remaining.isEmpty {
                var current = remaining.removeFirst()
                var extended = true
                while extended {
                    extended = false
                    for index in remaining.indices {
                        let candidate = remaining[index]
                        guard let cFirst = candidate.first?.point, let cLast = candidate.last?.point,
                              let curFirst = current.first?.point, let curLast = current.last?.point else { continue }
                        if (cFirst - curLast).length < eps {
                            current.append(contentsOf: candidate.dropFirst())
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cLast - curLast).length < eps {
                            current.append(contentsOf: candidate.reversed().dropFirst())
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cLast - curFirst).length < eps {
                            current = Array(candidate.dropLast()) + current
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cFirst - curFirst).length < eps {
                            current = Array(candidate.reversed().dropLast()) + current
                            remaining.remove(at: index)
                            extended = true
                            break
                        }
                    }
                }
                if current.count > 1 {
                    chains.append(QuadSlotChain(
                        group: group,
                        slotIndex: key.slotIndex,
                        kind: key.kind,
                        viaduct: key.viaduct,
                        samples: current
                    ))
                }
            }
        }
        return chains
    }

    /// Groups chains of the same `kind` and `viaduct` whose 2D bounding
    /// boxes overlap within corridor reach into separate elevated clusters,
    /// so disjoint bridges/viaducts along a line stay independent.
    private static func clusterQuadChains(_ chains: [QuadSlotChain]) -> [[QuadSlotChain]] {
        guard !chains.isEmpty else { return [] }
        var visited = [Bool](repeating: false, count: chains.count)
        var clusters: [[QuadSlotChain]] = []
        let reach: Float = 40
        for start in chains.indices where !visited[start] {
            var queue = [start]
            visited[start] = true
            var cluster: [QuadSlotChain] = []
            while !queue.isEmpty {
                let index = queue.removeFirst()
                let base = chains[index]
                cluster.append(base)
                for other in chains.indices where !visited[other] {
                    let candidate = chains[other]
                    if candidate.kind == base.kind, candidate.viaduct == base.viaduct, base.overlaps(candidate, margin: reach) {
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

    /// Samples one elevated corridor cluster along a canonical reference
    /// spine, partitions intervals into co-level deck runs (splitting
    /// automatically where a track climbs/drops for a flyover) and emits
    /// each run's shared geometry.
    private mutating func buildQuadCluster(_ rawCluster: [QuadSlotChain]) {
        guard let first = rawCluster.first else { return }
        let group = first.group
        let kind = first.kind
        let viaduct = first.viaduct
        let look = viaduct.look(over: kind)

        // Pick the longest chain as canonical reference spine and orient
        // every track chain along the same forward direction (never swapping
        // physical left/right on opposite-direction tracks).
        let spineIndex = rawCluster.indices.max { a, b in
            let la = rawCluster[a].horizontalLength, lb = rawCluster[b].horizontalLength
            return la != lb ? la < lb : rawCluster[a].slotIndex > rawCluster[b].slotIndex
        } ?? 0
        let spineChain = rawCluster[spineIndex]
        guard let refStart = spineChain.samples.first?.point,
              let refEnd = spineChain.samples.last?.point,
              let refDir = Map3DPoint(refEnd.x - refStart.x, 0, refEnd.z - refStart.z).normalized else { return }

        var chains = rawCluster
        for index in chains.indices {
            guard let a = chains[index].samples.first?.point,
                  let b = chains[index].samples.last?.point else { continue }
            let dx = b.x - a.x, dz = b.z - a.z
            if dx * refDir.x + dz * refDir.z < 0 {
                chains[index].samples.reverse()
            }
        }

        // Build cumulative horizontal distance along the spine.
        let spinePts = chains[spineIndex].samples.map(\.point)
        var spineDist: [Float] = [0]
        for index in 1..<spinePts.count {
            let step = hypotf(spinePts[index].x - spinePts[index - 1].x, spinePts[index].z - spinePts[index - 1].z)
            spineDist.append(spineDist[index - 1] + step)
        }
        let totalLength = spineDist.last ?? 0
        guard totalLength > 0.1 else { return }

        // Collect all control stations along the spine: spine vertices plus
        // projected vertices of every sibling track so ramps, curves and
        // flyover take-off points are preserved exactly.
        var rawStations = spineDist
        for chain in chains {
            for sample in chain.samples {
                if let projected = Self.projectOntoPolyline(sample.point, polyline: spinePts, distances: spineDist) {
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

        // Subdivide long straight intervals to at most `trackStep` (16 m).
        let maxStep = Float(Self.trackStep)
        var sampledStations: [Float] = []
        for index in stations.indices {
            if index > 0 {
                let prev = stations[index - 1], curr = stations[index], span = curr - prev
                if span > maxStep {
                    let count = Int((span / maxStep).rounded(.up))
                    for step in 1..<count {
                        sampledStations.append(prev + span * Float(step) / Float(count))
                    }
                }
            }
            sampledStations.append(stations[index])
        }
        guard sampledStations.count >= 2 else { return }

        // Slice all chains transversely at every station `s`.
        let slices: [QuadStationSlice] = sampledStations.compactMap { s in
            guard let frame = Self.samplePolyline(spinePts, distances: spineDist, at: s) else { return nil }
            let right = Map3DPoint(-frame.forward.z, 0, frame.forward.x)
            var tracks: [Int: QuadCrossTrack] = [:]
            for chain in chains {
                if let hit = Self.intersectTransverse(chain: chain, origin: frame.point, forward: frame.forward, right: right) {
                    tracks[chain.slotIndex] = hit
                }
            }
            return QuadStationSlice(s: s, origin: frame.point, forward: frame.forward, right: right, tracks: tracks)
        }
        guard slices.count >= 2 else { return }

        // Partition each interval `[slices[i], slices[i + 1]]` into co-level
        // track clusters. Any track climbing or dropping more than 0.5 m
        // detaches into its own cluster automatically.
        var intervalClusters: [[[Int]]] = []
        intervalClusters.reserveCapacity(slices.count - 1)
        for index in 0..<(slices.count - 1) {
            let a = slices[index], b = slices[index + 1]
            let sharedSlots = a.tracks.keys.filter { b.tracks[$0] != nil }.sorted()
            guard !sharedSlots.isEmpty else {
                intervalClusters.append([])
                continue
            }
            intervalClusters.append(Self.coLevelClusters(slots: sharedSlots, sliceA: a, sliceB: b))
        }

        // Merge consecutive intervals sharing the exact same sorted slot list
        // into continuous deck runs.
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

        let baselineWidth = group.baselineDeckWidth
        for run in completed where run.endSlice > run.startSlice {
            let sections: [QuadDeckSection] = (run.startSlice...run.endSlice).compactMap { idx in
                let slice = slices[idx]
                let members = run.slots.compactMap { slice.tracks[$0] }.sorted { $0.offset < $1.offset }
                guard members.count == run.slots.count, let leftmost = members.first, let rightmost = members.last else { return nil }
                var leftEdge = leftmost.offset - Self.quadDeckShoulder
                var rightEdge = rightmost.offset + Self.quadDeckShoulder
                // Enforce decision 1334's baseline minimum deck width on full
                // four-track co-level sections (20 / 26 / 32 / 38 m).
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
                let barrier: Map3DQuadBarrier = members.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
                let spine = Map3DPoint(slice.origin.x, railY, slice.origin.z)
                return QuadDeckSection(
                    s: slice.s,
                    spine: spine,
                    forward: slice.forward,
                    right: slice.right,
                    leftEdge: leftEdge,
                    rightEdge: rightEdge,
                    deckMid: deckMid,
                    deckWidth: deckWidth,
                    railY: railY,
                    ground: avgGround,
                    trackOffsets: members.map(\.offset),
                    barrier: barrier
                )
            }
            guard sections.count >= 2 else { continue }
            let isDetached = run.slots.count < 4
            emitQuadDeckRun(
                sections: sections,
                group: group,
                slots: run.slots,
                kind: kind,
                viaduct: viaduct,
                look: look,
                isDetached: isDetached
            )
        }
    }

    /// Partitions `slots` active on `[sliceA, sliceB]` into co-level
    /// connected components: height delta `<= 0.5 m` at both ends and
    /// consecutive lateral spacing `<= 18.0 m`.
    private static func coLevelClusters(
        slots: [Int],
        sliceA: QuadStationSlice,
        sliceB: QuadStationSlice
    ) -> [[Int]] {
        // First group by height compatibility (union-find so an upper
        // flyover passing laterally between two lower tracks never breaks
        // the lower tracks' co-level deck).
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
                if abs(a1.point.y - a2.point.y) <= Self.quadCoLevelTolerance,
                   abs(b1.point.y - b2.point.y) <= Self.quadCoLevelTolerance {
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

        // Within each co-level height group, sort laterally and split only
        // if an adjacent lateral gap exceeds `quadMaxAdjacentGap`.
        var result: [[Int]] = []
        for root in groupKeys {
            guard let members = heightGroups[root] else { continue }
            let ordered = members.sorted { lhs, rhs in
                let la = ((sliceA.tracks[lhs]?.offset ?? 0) + (sliceB.tracks[lhs]?.offset ?? 0)) * 0.5
                let lb = ((sliceA.tracks[rhs]?.offset ?? 0) + (sliceB.tracks[rhs]?.offset ?? 0)) * 0.5
                return la != lb ? la < lb : lhs < rhs
            }
            var current = [ordered[0]]
            for index in 1..<ordered.count {
                let prev = ordered[index - 1], curr = ordered[index]
                let prevD = ((sliceA.tracks[prev]?.offset ?? 0) + (sliceB.tracks[prev]?.offset ?? 0)) * 0.5
                let currD = ((sliceA.tracks[curr]?.offset ?? 0) + (sliceB.tracks[curr]?.offset ?? 0)) * 0.5
                if abs(currD - prevD) <= Self.quadMaxAdjacentGap {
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

    /// Emits 1 shared wide deck slab (with closed end caps), paired girders,
    /// 1 deck shadow strip, 2 outermost exposed barriers/noise walls and
    /// clearance-aware shared piers for one continuous co-level deck run.
    private mutating func emitQuadDeckRun(
        sections: [QuadDeckSection],
        group: Map3DQuadTrackGroup,
        slots: [Int],
        kind: TrackSectionKind,
        viaduct: Map3DViaduct,
        look: Map3DViaduct.Look,
        isDetached: Bool
    ) {
        let concrete = kind == .bridge ? Map3DPalette.bridge : Map3DPalette.concrete
        let girderCount = sections[0].trackOffsets.count >= 3 ? 2 : 1

        // Split long runs into <= 256 m chunk-friendly pieces sharing their
        // boundary slice so every chunk receives its local geometry cleanly.
        var pieces: [ArraySlice<QuadDeckSection>] = []
        var start = 0
        for index in 1..<sections.count {
            let span = sections[index].s - sections[start].s
            if span >= 256 || index == sections.count - 1 {
                pieces.append(sections[start...index])
                start = index
            }
        }
        if pieces.isEmpty { pieces.append(sections[...]) }

        let savedTarget = target
        defer { target = savedTarget }

        // 1. Wide deck slab + paired girders + end caps (.base).
        target = .base
        for piece in pieces {
            let slice = Array(piece)
            let spine = slice.map(\.spine)
            let mid = spine[spine.count / 2]
            let deckWidths = slice.map(\.deckWidth)
            let deckOffsets = slice.map(\.deckMid)
            let leftGirderOffsets = slice.map { Self.girderOffset(of: $0.trackOffsets, pair: 0) }
            let rightGirderOffsets = slice.map { Self.girderOffset(of: $0.trackOffsets, pair: 1) }

            mesh(at: mid) { mesh in
                // Single shared concrete wide deck slab.
                mesh.addRibbon(
                    along: spine,
                    width: deckWidths[0],
                    lift: -Self.bedDrop,
                    depth: look.slabDepth,
                    top: concrete,
                    side: concrete,
                    topPaint: Self.concrete,
                    sidePaint: Self.concrete,
                    widths: deckWidths,
                    offsets: deckOffsets
                )
                // Paired girders beneath the deck slab.
                if girderCount == 2 {
                    mesh.addRibbon(
                        along: spine,
                        width: look.girderWidth,
                        lift: -Self.bedDrop - look.slabDepth,
                        depth: look.girderDepth - look.slabDepth,
                        top: concrete,
                        side: concrete,
                        sidePaint: Self.concrete,
                        offsets: leftGirderOffsets
                    )
                    mesh.addRibbon(
                        along: spine,
                        width: look.girderWidth,
                        lift: -Self.bedDrop - look.slabDepth,
                        depth: look.girderDepth - look.slabDepth,
                        top: concrete,
                        side: concrete,
                        sidePaint: Self.concrete,
                        offsets: rightGirderOffsets
                    )
                } else {
                    mesh.addRibbon(
                        along: spine,
                        width: look.girderWidth,
                        lift: -Self.bedDrop - look.slabDepth,
                        depth: look.girderDepth - look.slabDepth,
                        top: concrete,
                        side: concrete,
                        sidePaint: Self.concrete,
                        offsets: deckOffsets
                    )
                }
            }
        }

        // Close slab end caps at the start and end of each run (essential
        // when a climbing flyover splits off a co-structured deck).
        if let first = sections.first, let last = sections.last {
            for (end, facingForward) in [(first, false), (last, true)] {
                let topY = end.railY - Self.bedDrop
                let botY = topY - look.slabDepth
                let pLeftTop = Map3DPoint(end.spine.x + end.right.x * end.leftEdge, topY, end.spine.z + end.right.z * end.leftEdge)
                let pRightTop = Map3DPoint(end.spine.x + end.right.x * end.rightEdge, topY, end.spine.z + end.right.z * end.rightEdge)
                let pLeftBot = Map3DPoint(pLeftTop.x, botY, pLeftTop.z)
                let pRightBot = Map3DPoint(pRightTop.x, botY, pRightTop.z)
                mesh(at: end.spine) { mesh in
                    if facingForward {
                        mesh.addQuad(pLeftBot, pRightBot, pRightTop, pLeftTop, color: Map3DColor.shaded(concrete, 0.78), paint: Self.concrete)
                    } else {
                        mesh.addQuad(pRightBot, pLeftBot, pLeftTop, pRightTop, color: Map3DColor.shaded(concrete, 0.78), paint: Self.concrete)
                    }
                }
            }
        }

        // 2. One single deck shadow strip across the full wide deck.
        var shadowStripCount = 0
        for piece in pieces {
            let slice = Array(piece)
            let avgHeight = slice.map { $0.railY - $0.ground }.reduce(0, +) / Float(max(slice.count, 1))
            guard avgHeight > 2 else { continue }
            let spread = min(5, 1.5 + avgHeight * 0.15)
            var rows: [[Map3DPoint]] = []
            rows.reserveCapacity(slice.count)
            for section in slice {
                let base = section.spine
                let r = section.right
                rows.append(onGround([
                    base + r * (section.leftEdge - spread),
                    base + r * section.leftEdge,
                    base + r * section.rightEdge,
                    base + r * (section.rightEdge + spread),
                ]))
            }
            shadows[key(of: slice[slice.count / 2].spine), default: Map3DMesh()].addShadowStrip(rows, darkness: 0.26)
            shadowStripCount = 1
        }

        // 3. Outermost exposed barriers / urban noise walls ONLY (.wires).
        // Zero barriers are ever placed between interior tracks.
        let runBarrier: Map3DQuadBarrier = sections.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
        target = .wires
        for piece in pieces {
            let slice = Array(piece)
            let spine = slice.map(\.spine)
            let mid = spine[spine.count / 2]
            let barrierW = runBarrier.width
            let barrierH = runBarrier.height
            let leftOffsets = slice.map { $0.leftEdge + barrierW * 0.5 }
            let rightOffsets = slice.map { $0.rightEdge - barrierW * 0.5 }
            let wallColor = runBarrier == .noiseBarrier ? Map3DColor.shaded(concrete, 0.94) : concrete

            mesh(at: mid) { mesh in
                mesh.addRibbon(
                    along: spine,
                    width: barrierW,
                    lift: -Self.bedDrop + barrierH,
                    depth: barrierH,
                    top: wallColor,
                    side: wallColor,
                    offsets: leftOffsets
                )
                mesh.addRibbon(
                    along: spine,
                    width: barrierW,
                    lift: -Self.bedDrop + barrierH,
                    depth: barrierH,
                    top: wallColor,
                    side: wallColor,
                    offsets: rightOffsets
                )
                // 4 m panel bay seam ribs for 2.0 m urban noise barriers,
                // aligned to global corridor distance `s` across chunks.
                if runBarrier == .noiseBarrier {
                    let startS = slice.first?.s ?? 0
                    let endS = slice.last?.s ?? 0
                    let bay = Map3DQuadBarrier.panelSpacing
                    var postS = (startS / bay).rounded(.up) * bay
                    let ribColor = Map3DColor.shaded(concrete, 0.78)
                    while postS <= endS {
                        if let at = Self.interpolateSection(slice, at: postS) {
                            let postBaseY = at.railY - Self.bedDrop
                            for edgeOffset in [at.leftEdge + barrierW * 0.5, at.rightEdge - barrierW * 0.5] {
                                let base = Map3DPoint(at.spine.x + at.right.x * edgeOffset, postBaseY, at.spine.z + at.right.z * edgeOffset)
                                mesh.addBox(
                                    base: base,
                                    forward: at.forward,
                                    length: 0.14,
                                    width: barrierW + 0.06,
                                    height: barrierH,
                                    top: ribColor,
                                    side: ribColor
                                )
                            }
                        }
                        postS += bay
                    }
                }
            }
        }

        // 4. Shared clearance-aware piers (.base with bridgeStructure sizing).
        target = .base
        let (pierRows, pierLegs) = addQuadPiers(
            sections: sections,
            kind: kind,
            viaduct: viaduct,
            look: look,
            isDetached: isDetached
        )

        let minWidth = sections.map(\.deckWidth).min() ?? 0
        let maxWidth = sections.map(\.deckWidth).max() ?? 0
        state.quadTrack.builtRuns.append(QuadTrackState.BuiltRun(
            groupID: group.id,
            slotIndices: slots,
            kind: kind,
            minDeckWidth: minWidth,
            maxDeckWidth: maxWidth,
            barrierKind: runBarrier,
            barrierHeight: runBarrier.height,
            barrierSideCount: 2,
            girderCount: girderCount,
            pierRowCount: pierRows,
            pierLegCount: pierLegs,
            shadowStripCount: shadowStripCount,
            isDetached: isDetached
        ))
    }

    /// Places shared two-leg piers (for 3–4 track wide decks) or single
    /// wall piers (for 1–2 track detached decks) every `look.span` (32 m)
    /// in corridor distance phase, avoiding elevated station zones, roads,
    /// suspension cables and lower-track crossing envelopes.
    private mutating func addQuadPiers(
        sections: [QuadDeckSection],
        kind: TrackSectionKind,
        viaduct: Map3DViaduct,
        look: Map3DViaduct.Look,
        isDetached: Bool
    ) -> (rows: Int, legs: Int) {
        guard let first = sections.first, let last = sections.last, last.s > first.s else { return (0, 0) }
        let outerSizing = sizing
        if target == .base { sizing = Map3DFarDetail.bridgeStructure }
        defer { sizing = outerSizing }

        let span = look.span
        // Global corridor phase: every `span` from `span / 2`.
        var candidateS: [Float] = []
        let firstPhase = max(span * 0.5, ((first.s - span * 0.5) / span).rounded(.up) * span + span * 0.5)
        var s = firstPhase
        while s < last.s - 2 {
            if s > first.s + 2 { candidateS.append(s) }
            s += span
        }
        // Ensure a short span still gets at least one midpoint support when
        // standing high enough over ground.
        if candidateS.isEmpty, last.s - first.s >= 8 {
            candidateS.append((first.s + last.s) * 0.5)
        }
        guard !candidateS.isEmpty else { return (0, 0) }

        // Build road obstacle lookup using the existing pierRoads index.
        let probePiers: [Map3DViaducts.Pier] = candidateS.compactMap { dist in
            guard let sec = Self.interpolateSection(sections, at: dist) else { return nil }
            let top = Map3DPoint(sec.spine.x + sec.right.x * sec.deckMid, sec.railY - Self.bedDrop - look.girderDepth, sec.spine.z + sec.right.z * sec.deckMid)
            return Map3DViaducts.Pier(top: top, foot: sec.ground, forward: sec.forward, kind: kind, viaduct: viaduct)
        }
        let roads = pierRoads(near: probePiers)
        let exclusions = state.stations.elevatedPierExclusions
        let lowerTracks = state.track.trackLines

        let (pierAlong, pierAcross): (Float, Float) = switch look.pier {
        case let .wall(along, across, _): (along, across)
        case let .column(along, across, _): (along, across)
        case let .round(radius, _): (radius * 2, radius * 2)
        }
        let concrete = kind == .bridge ? Map3DPalette.bridge : Map3DPalette.concrete

        func isLegBlocked(_ footPoint: Map3DPoint, railY: Float, forward: Map3DPoint) -> Bool {
            if !roads.isEmpty,
               roads.depth(of: footPoint, forward: forward, halfAlong: pierAlong * 0.5, halfAcross: pierAcross * 0.5) != nil {
                return true
            }
            for trackLine in lowerTracks where trackLine.points.count > 1 {
                for idx in 1..<trackLine.points.count {
                    let a = trackLine.points[idx - 1], b = trackLine.points[idx]
                    // Only treat tracks strictly below the upper deck as lower-crossing hazards.
                    guard max(a.y, b.y) < railY - 1.0 else { continue }
                    let dist = Self.horizontalDistance(footPoint, toSegment: a, b)
                    if dist < Self.quadLowerTrackClearance { return true }
                }
            }
            return false
        }

        func legOffsets(for sec: QuadDeckSection) -> [Float] {
            if sec.trackOffsets.count >= 3 {
                return [
                    Self.girderOffset(of: sec.trackOffsets, pair: 0),
                    Self.girderOffset(of: sec.trackOffsets, pair: 1),
                ]
            }
            return [sec.deckMid]
        }

        var rowCount = 0
        var legCount = 0
        for targetS in candidateS {
            guard var sec = Self.interpolateSection(sections, at: targetS) else { continue }
            var topY = sec.railY - Self.bedDrop - look.girderDepth
            let midPos = Map3DPoint(sec.spine.x + sec.right.x * sec.deckMid, topY, sec.spine.z + sec.right.z * sec.deckMid)
            if exclusions.contains(where: { $0.contains(midPos) }) { continue }
            if hangsFromCables(x: midPos.x, z: midPos.z) { continue }

            var chosenOffsets = legOffsets(for: sec)
            func allLegsClear(_ candidate: QuadDeckSection, offsets: [Float]) -> Bool {
                for off in offsets {
                    let p = Map3DPoint(candidate.spine.x + candidate.right.x * off, candidate.ground, candidate.spine.z + candidate.right.z * off)
                    if isLegBlocked(p, railY: candidate.railY, forward: candidate.forward) { return false }
                }
                return true
            }

            // If blocked by a road or lower track, slide longitudinally along
            // the run within +/- 0.3 * span to find the nearest clear position.
            var clear = allLegsClear(sec, offsets: chosenOffsets)
            if !clear {
                let maxSlide = span * Map3DPierRoads.slide
                var delta = Map3DPierRoads.slideStep
                slideSearch: while delta <= maxSlide {
                    defer { delta += Map3DPierRoads.slideStep }
                    for sign in [Float(1), -1] {
                        let shiftedS = targetS + sign * delta
                        guard shiftedS >= first.s + 1, shiftedS <= last.s - 1,
                              let cand = Self.interpolateSection(sections, at: shiftedS) else { continue }
                        let candTopY = cand.railY - Self.bedDrop - look.girderDepth
                        let candMid = Map3DPoint(cand.spine.x + cand.right.x * cand.deckMid, candTopY, cand.spine.z + cand.right.z * cand.deckMid)
                        if exclusions.contains(where: { $0.contains(candMid) }) { continue }
                        let candOffsets = legOffsets(for: cand)
                        if allLegsClear(cand, offsets: candOffsets) {
                            sec = cand
                            topY = candTopY
                            chosenOffsets = candOffsets
                            clear = true
                            break slideSearch
                        }
                    }
                }
            }

            // For a detached flyover still directly above a lower track or
            // road, straddle the obstacle with a two-leg portal frame.
            var portalUsed = false
            if !clear, isDetached {
                var out: Float = Self.quadLowerTrackClearance + 0.5
                while out <= Map3DPierRoads.portalReach {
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

            let capDepth = max(look.capDepth, 1.2)
            let capFoot = topY - capDepth
            var feet: [Map3DPoint] = []
            for off in chosenOffsets {
                let worldPos = Map3DPoint(sec.spine.x + sec.right.x * off, 0, sec.spine.z + sec.right.z * off)
                let footY = openGround(x: worldPos.x, z: worldPos.z)
                feet.append(Map3DPoint(worldPos.x, footY, worldPos.z))
            }
            guard let maxFoot = feet.map(\.y).max(), topY - maxFoot > 0.5 else { continue }

            state.elevated.piers.append(contentsOf: feet)
            state.elevated.pierTops += feet.map { _ in topY }
            // Decision 1400: a clear night lends the overhead map only near one.
            markRaisedDeck(along: feet)
            if portalUsed, feet.count == 2 {
                state.elevated.portals.append((feet[0], feet[1]))
            }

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
            let capBase = Map3DPoint(sec.spine.x + sec.right.x * capCenterOff, capFoot, sec.spine.z + sec.right.z * capCenterOff)

            mesh(at: capBase) { mesh in
                for foot in feet {
                    let legHeight = max(capFoot - foot.y, 0.1)
                    mesh.addBox(
                        base: foot,
                        forward: sec.forward,
                        length: pierAlong,
                        width: pierAcross,
                        height: legHeight,
                        top: concrete,
                        side: concrete,
                        frontPaint: Self.concrete,
                        flankPaint: Self.concrete
                    )
                }
                mesh.addBox(
                    base: capBase,
                    forward: sec.forward,
                    length: max(look.capAlong, pierAlong),
                    width: capWidth,
                    height: capDepth,
                    top: concrete,
                    side: concrete,
                    frontPaint: Self.concrete,
                    flankPaint: Self.concrete
                )
            }
            rowCount += 1
            legCount += feet.count
        }
        return (rowCount, legCount)
    }

    // MARK: Geometry Helpers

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

    private static func projectOntoPolyline(_ p: Map3DPoint, polyline: [Map3DPoint], distances: [Float]) -> Float? {
        guard polyline.count > 1 else { return nil }
        var bestDistSq = Float.infinity
        var bestS: Float = 0
        for index in 1..<polyline.count {
            let a = polyline[index - 1], b = polyline[index]
            let dx = b.x - a.x, dz = b.z - a.z
            let lenSq = dx * dx + dz * dz
            guard lenSq > 1e-6 else { continue }
            let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
            let qx = a.x + dx * t - p.x, qz = a.z + dz * t - p.z
            let distSq = qx * qx + qz * qz
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestS = distances[index - 1] + (distances[index] - distances[index - 1]) * t
            }
        }
        return bestDistSq.isFinite ? bestS : nil
    }

    private static func samplePolyline(
        _ polyline: [Map3DPoint],
        distances: [Float],
        at s: Float
    ) -> (point: Map3DPoint, forward: Map3DPoint)? {
        guard polyline.count > 1, let last = distances.last else { return nil }
        let clamped = min(max(s, 0), last)
        var index = 1
        while index < polyline.count - 1, distances[index] < clamped { index += 1 }
        let a = polyline[index - 1], b = polyline[index]
        let span = distances[index] - distances[index - 1]
        let t = span > 1e-5 ? min(max((clamped - distances[index - 1]) / span, 0), 1) : 0
        guard let forward = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { return nil }
        return (a + (b - a) * t, forward)
    }

    private static func intersectTransverse(
        chain: QuadSlotChain,
        origin: Map3DPoint,
        forward: Map3DPoint,
        right: Map3DPoint
    ) -> QuadCrossTrack? {
        let samples = chain.samples
        guard samples.count > 1 else { return nil }
        var best: (lateral: Float, hit: QuadCrossTrack)?
        let maxLateral: Float = 45
        for index in 1..<samples.count {
            let a = samples[index - 1], b = samples[index]
            let da = (a.point.x - origin.x) * forward.x + (a.point.z - origin.z) * forward.z
            let db = (b.point.x - origin.x) * forward.x + (b.point.z - origin.z) * forward.z
            let t: Float
            if (da <= 0 && db >= 0) || (da >= 0 && db <= 0) {
                let denom = db - da
                t = abs(denom) > 1e-6 ? min(max(-da / denom, 0), 1) : 0
            } else if index == 1, abs(da) <= 0.25 {
                t = 0
            } else if index == samples.count - 1, abs(db) <= 0.25 {
                t = 1
            } else {
                continue
            }
            let pt = a.point + (b.point - a.point) * t
            let off = (pt.x - origin.x) * right.x + (pt.z - origin.z) * right.z
            let absOff = abs(off)
            guard absOff <= maxLateral else { continue }
            if best == nil || absOff < best!.lateral {
                let groundVal = a.ground + (b.ground - a.ground) * t
                let barrier: Map3DQuadBarrier = (a.barrier == .noiseBarrier || b.barrier == .noiseBarrier) ? .noiseBarrier : .parapet
                best = (absOff, QuadCrossTrack(slotIndex: chain.slotIndex, point: pt, offset: off, ground: groundVal, barrier: barrier))
            }
        }
        return best?.hit
    }

    private static func interpolateSection(_ sections: [QuadDeckSection], at s: Float) -> QuadDeckSection? {
        guard let first = sections.first, let last = sections.last else { return nil }
        if s <= first.s { return first }
        if s >= last.s { return last }
        var index = 1
        while index < sections.count - 1, sections[index].s < s { index += 1 }
        let a = sections[index - 1], b = sections[index]
        let span = b.s - a.s
        let t = span > 1e-5 ? min(max((s - a.s) / span, 0), 1) : 0
        let forward = (a.forward * (1 - t) + b.forward * t).normalized ?? a.forward
        let right = Map3DPoint(-forward.z, 0, forward.x)
        let offsets = zip(a.trackOffsets, b.trackOffsets).map { $0 + ($1 - $0) * t }
        return QuadDeckSection(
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
            barrier: (a.barrier == .noiseBarrier || b.barrier == .noiseBarrier) ? .noiseBarrier : .parapet
        )
    }

    private static func horizontalDistance(_ p: Map3DPoint, toSegment a: Map3DPoint, _ b: Map3DPoint) -> Float {
        let dx = b.x - a.x, dz = b.z - a.z
        let lenSq = dx * dx + dz * dz
        guard lenSq > 1e-6 else { return hypotf(p.x - a.x, p.z - a.z) }
        let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
        return hypotf(a.x + dx * t - p.x, a.z + dz * t - p.z)
    }
}
