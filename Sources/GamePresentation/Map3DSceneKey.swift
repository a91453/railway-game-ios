import Foundation
import GameCore

/// What makes the still scene change: track, platforms, the player's
/// buildings, and the city, which grows by night, each week; and the
/// heights file, which can arrive after the game opened; decision 313,
/// later: and the place it is built round, to a few kilometres; decision
/// 314: and the lines, whose colour bands run beside the track, in the
/// player's palette, unless no `palette` is given (the 2D map's seeded
/// streets, which have no bands); decision 326: and the real railways,
/// which can arrive after the game opened too, on a map with a place on
/// Earth (the only one that draws them: B6 of the #911–#944 review).
///
/// Decision 1183: moved to `GamePresentation` so its incremental-vs-whole
/// rebuild rules are unit-tested directly; real-world maps (`geoAnchor != nil`)
/// draw base roads from `BaseMapTiles` and only read `world.roads?.built`
/// (`ownRoads`), so lazy `readLand`/`readRoads` cell loading no longer
/// invalidates the whole 3D scene when tapping a new neighbourhood to build.
public struct Map3DSceneKey: Hashable, Sendable {
    public let hasHeights: Bool
    public let hasRailways: Bool
    public let focus: Map3DScene.FocusArea?
    public let edges: Int
    public let lastEdge: TrackEdgeID?
    public let platforms: Int
    public let lastPlatform: TrackPlatform?
    public let buildings: Int
    public let lastBuilding: PlacedBuildingID?
    public let buildingsSignature: Int
    public private(set) var week: Int64
    public let lines: Map3DLineBands.Signature?
    public let palette: LinePalette?
    /// Decision 339: a real line bought runs no real trains.
    public let bought: Int
    /// Decision 400: a station road shows at once on made-up maps (real-world
    /// 3D scenes draw base roads from `BaseMapTiles` and player roads from
    /// ``ownRoads``, never from `world.roads.allCells`).
    public let roads: Int
    /// BUGHUNT_BUILD P2-2: a road laid along the city's (free, decision
    /// 487) shows at once too, though the count above stays.
    public let ownRoads: Set<CellPosition>
    /// Decision 506, later: an expanded station's bigger building shows
    /// at once.
    public let expansions: Int
    /// Decision 610 續 (review L12-1): whether the street fronts are built,
    /// so a scene is built again when the 3D look starts or stops drawing
    /// them.
    public let facades: Bool
    /// Decision 696: the railway museum's exhibits, each new one with its
    /// track or shed.
    public let exhibits: Int
    /// Decision 837: the freight yards, each built, taken down or switched
    /// to another kind of cargo with its own look.
    public let freightYards: [Int]
    /// Decision 947: the lines running guideway trains, whose track is
    /// drawn as their guideway.
    public let guideways: Map3DGuidewaySignature
    /// Decision 964: the lines' trains' kinds of track (a slab and a
    /// third rail, rubber-tyred pads, an embedded track), which the
    /// track is drawn as.
    public let trackKinds: Map3DTrackKindSignature
    /// Decision 847 續: the screen doors the player chose for their own
    /// metro stations (``Map3DScreenDoors/PlayerDoors``).
    public let playerDoors: [StationID: Map3DScreenDoors.Doors]
    /// Decision 1095 (FUSE-LINE-ERA): lines styled in vintage era, so toggling
    /// between modern and vintage rebuilds the 3D scene immediately.
    public let vintageLines: Set<LineID>
    /// Decision 1229 (JAPAN-PACK-SPLIT Phase 2): ``MapPackDownloads/changes``
    /// on geo-anchored maps, so arriving or removed prefecture parts trigger a
    /// full 3D scene rebuild with updated base tiles, footprints, and road levels.
    public let mapPackChanges: Int
    /// Decision 1346 (QUAD-TRACK-PHASE2B-D2-3D-RENDERING): active explicit
    /// quad-track render groups; empty on every non-quad world.
    public let quadTracks: Map3DQuadTrackSignature

    public init(world: GameWorld, hasHeights: Bool, hasRailways: Bool = false, focus: (x: Double, y: Double)? = nil, palette: LinePalette? = nil,
                facades: Bool = true, vintageLines: Set<LineID> = [],
                playerDoorsChosen: String? = nil, mapPackChanges: Int = 0) {
        self.facades = facades
        self.hasHeights = hasHeights
        self.hasRailways = hasRailways && world.geoAnchor != nil
        self.focus = focus.map { Map3DScene.FocusArea(x: $0.x, y: $0.y) }
        edges = world.network.edges.count
        lastEdge = world.network.edges.last?.id
        platforms = world.network.platforms.count
        lastPlatform = world.network.platforms.last
        buildings = world.placedBuildings.count
        lastBuilding = world.placedBuildings.last?.id
        var sig = 0
        for building in world.placedBuildings {
            sig = sig &* 31 &+ building.id.rawValue
            sig = sig &* 31 &+ building.look
            sig = sig &* 31 &+ building.exhibits.count
        }
        buildingsSignature = sig
        week = world.clock.now.seconds / (7 * GameTime.secondsPerDay)
        lines = palette == nil ? nil : Map3DLineBands.Signature(world: world)
        self.palette = palette
        bought = world.acquisitions.count { $0.kind == .railway }
        // PERF_3D_COCKPIT & decision 1183: made-up maps draw seeded streets
        // from `world.roads.allCells`; real-world maps draw base roads from
        // `BaseMapTiles` and only read `world.roads?.built` (`ownRoads`), so
        // lazy `readLand`/`readRoads` never invalidates a real-world 3D scene.
        roads = world.geoAnchor == nil ? (world.roads?.roadCellCount ?? 0) : 0
        ownRoads = world.roads?.built ?? []
        expansions = Map3DStationKit.expansionSignature(of: world)
        exhibits = Map3DRailwayMuseum.shown(in: world)
        freightYards = Map3DFreightYard.signature(of: world)
        guideways = Map3DGuidewaySignature(world: world)
        trackKinds = Map3DTrackKindSignature(world: world)
        let savedDoors = playerDoorsChosen ?? Map3DScreenDoors.PlayerDoors.saved()
        playerDoors = Map3DScreenDoors.PlayerDoors.signature(world: world, chosen: savedDoors)
        self.vintageLines = vintageLines
        self.mapPackChanges = world.geoAnchor != nil ? mapPackChanges : 0
        quadTracks = Map3DQuadTrackSignature(world: world)
    }

    /// Decision 517 續 (PR 3b), Playable 3D (Step 3), & decision 1183: whether
    /// `other` differs from this only in incremental edits (track, platforms,
    /// or placed company buildings including the railway museum) that can
    /// rebuild only the touched chunks instead of a 600-chunk whole-scene rebuild.
    public func differsOnlyInTrack(from other: Map3DSceneKey) -> Bool {
        self != other && week == other.week && sameNonIncrementalFields(as: other)
    }

    /// Decision 1183: like ``differsOnlyInTrack(from:)``, also allowing a
    /// weekly skyline rollover so a player's track/station/building edit can
    /// branch immediately from the already-displayed scene instead of blocking
    /// behind an in-flight 600-chunk weekly rebuild.
    public func differsOnlyInTrackOrWeek(from other: Map3DSceneKey) -> Bool {
        self != other && sameNonIncrementalFields(as: other)
    }

    /// Decision 1232: returns a copy whose ``week`` stays pinned to `base`'s
    /// week (when `base` is non-nil), so a `6000×` weekly rollover cannot
    /// cancel or stall active 3D quick-building with a 600-chunk rebuild.
    public func pinningWeek(to base: Map3DSceneKey?) -> Map3DSceneKey {
        guard let base else { return self }
        var copy = self
        copy.week = base.week
        return copy
    }

    /// Decision 1232: whether any player-editable incremental field (track,
    /// guideways, platforms, placed buildings, or railway museum exhibits)
    /// differs from `other`.
    public func hasIncrementalChange(comparedTo other: Map3DSceneKey) -> Bool {
        edges != other.edges || lastEdge != other.lastEdge
            || platforms != other.platforms || lastPlatform != other.lastPlatform
            || buildings != other.buildings || lastBuilding != other.lastBuilding
            || buildingsSignature != other.buildingsSignature
            || exhibits != other.exhibits
            || guideways != other.guideways
    }

    /// Decision 1232: whether `other` differs from this solely in the game
    /// week (`week` rollover for background skyline growth, with no player
    /// edits or structural changes).
    public func differsOnlyInWeek(from other: Map3DSceneKey) -> Bool {
        week != other.week && !hasIncrementalChange(comparedTo: other) && sameNonIncrementalFields(as: other)
    }

    private func sameNonIncrementalFields(as other: Map3DSceneKey) -> Bool {
        hasHeights == other.hasHeights && hasRailways == other.hasRailways && focus == other.focus
            && lines == other.lines && palette == other.palette
            && bought == other.bought && roads == other.roads && ownRoads == other.ownRoads && expansions == other.expansions
            && facades == other.facades && freightYards == other.freightYards
            && trackKinds == other.trackKinds && playerDoors == other.playerDoors
            && vintageLines == other.vintageLines && mapPackChanges == other.mapPackChanges
            && quadTracks == other.quadTracks
    }
}
