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
    /// Decision 2388: each station's commerce, which the real buildings
    /// round it and the shops under its viaduct show, so a store built or
    /// made an arcade shows at once.
    public let commerce: [StationID: StationCommerceLevel]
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
    /// Decision 2349: the lines and how fast they run, which their curves'
    /// cant is worked out from.
    public let trackCants: Map3DTrackCantSignature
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
    /// Decision 2074: ``TaiwanOverlayPackStore/changes`` on geo-anchored
    /// maps, so the Taiwan extra pack coming, or its switch turned, builds
    /// the whole scene again; always 0 without a pack.
    public let taiwanOverlayChanges: Int
    /// Decision 1346 (QUAD-TRACK-PHASE2B-D2-3D-RENDERING): active explicit
    /// quad-track render groups; empty on every non-quad world.
    public let quadTracks: Map3DQuadTrackSignature
    /// Decision 2582 (H2 + H10): presentation-layer ground season on northern
    /// maps (≥ 60° N, e.g. Rovaniemi); `nil` on Taiwan, Hong Kong, Kyushu,
    /// Kansai and made-up maps. Ensures crossing into/out of snow-free months
    /// rebuilds the ground immediately without spurious intra-season rebuilds.
    public private(set) var northernSeason: Map3DSnowGround.Season?
    /// Decision 2582 (H3): active seasonal farmland signature on Taiwan,
    /// Kyushu & Yamaguchi, and Kansai; `nil` on Hong Kong, Rovaniemi, and
    /// made-up maps.
    public private(set) var fieldSeason: Map3DFieldSeason.Signature?

    public init(world: GameWorld, hasHeights: Bool, hasRailways: Bool = false, focus: (x: Double, y: Double)? = nil, palette: LinePalette? = nil,
                facades: Bool = true, vintageLines: Set<LineID> = [],
                playerDoorsChosen: String? = nil, mapPackChanges: Int = 0, taiwanOverlayChanges: Int = 0) {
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
        commerce = world.stations.reduce(into: [:]) { levels, station in
            if !station.isDepot, let level = station.commerce { levels[station.id] = level }
        }
        exhibits = Map3DRailwayMuseum.shown(in: world)
        freightYards = Map3DFreightYard.signature(of: world)
        guideways = Map3DGuidewaySignature(world: world)
        trackKinds = Map3DTrackKindSignature(world: world)
        trackCants = Map3DTrackCantSignature(world: world)
        let savedDoors = playerDoorsChosen ?? Map3DScreenDoors.PlayerDoors.saved()
        playerDoors = Map3DScreenDoors.PlayerDoors.signature(world: world, chosen: savedDoors)
        self.vintageLines = vintageLines
        self.mapPackChanges = world.geoAnchor != nil ? mapPackChanges : 0
        self.taiwanOverlayChanges = world.geoAnchor != nil ? taiwanOverlayChanges : 0
        quadTracks = Map3DQuadTrackSignature(world: world)
        northernSeason = Map3DSnowGround.season(of: world)
        fieldSeason = Map3DFieldSeason.signature(of: world)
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

    /// Decision 1232 & 2582: returns a copy whose ``week``, ``fieldSeason``,
    /// and ``northernSeason`` stay pinned to `base`'s (when `base` is non-nil),
    /// so a `6000×` weekly, half-month, or seasonal rollover cannot cancel or
    /// stall active 3D quick-building with a 600-chunk rebuild.
    public func pinningWeek(to base: Map3DSceneKey?) -> Map3DSceneKey {
        guard let base else { return self }
        var copy = self
        copy.week = base.week
        copy.fieldSeason = base.fieldSeason
        copy.northernSeason = base.northernSeason
        return copy
    }

    /// Decision 2582 (H3): whether seasonal farmland colours remain unchanged
    /// compared to `other` (same active stage signature across the map, or
    /// `nil` on Hong Kong / Rovaniemi / made-up maps).
    public func keepsFields(comparedTo other: Map3DSceneKey) -> Bool {
        fieldSeason == other.fieldSeason
    }

    /// Decision 2582 (H2): whether the northern ground season remains unchanged
    /// compared to `other` (always `true` outside ≥ 60° N maps).
    public func keepsNorthernSeason(comparedTo other: Map3DSceneKey) -> Bool {
        northernSeason == other.northernSeason
    }

    /// Decision 1232: whether any player-editable incremental field (track,
    /// guideways, platforms, placed buildings, railway museum exhibits or
    /// the stations' commerce)
    /// differs from `other`.
    public func hasIncrementalChange(comparedTo other: Map3DSceneKey) -> Bool {
        edges != other.edges || lastEdge != other.lastEdge
            || platforms != other.platforms || lastPlatform != other.lastPlatform
            || buildings != other.buildings || lastBuilding != other.lastBuilding
            || buildingsSignature != other.buildingsSignature
            || exhibits != other.exhibits
            || guideways != other.guideways
            || commerce != other.commerce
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
            && trackKinds == other.trackKinds && trackCants == other.trackCants && playerDoors == other.playerDoors
            && vintageLines == other.vintageLines && mapPackChanges == other.mapPackChanges
            && taiwanOverlayChanges == other.taiwanOverlayChanges
            && quadTracks == other.quadTracks
            && northernSeason == other.northernSeason
            && fieldSeason == other.fieldSeason
    }
}

/// Decision 1678: what a game week's rollover builds again. The key above
/// only says a week went by (``Map3DSceneKey/differsOnlyInWeek(from:)``);
/// what the week changed in the still scene is the city, which grows by
/// night, so the two skylines are compared lot by lot and only the chunks
/// round the lots that differ are built again
/// (``Map3DScene/init(rebuilding:of:world:snapshot:skyline:baseMap:cityTiles:footprints:heights:landCover:lineBands:railways:temples:noBuild:water:detail:facades:vintageEdges:)``),
/// as a change to the track's are. The whole scene is still built when the
/// week also turned the far trees' baked colour (``keepsCanopy(from:to:)``),
/// when most of it changed (``rebuildsWhole(_:of:)``), or on a map that
/// does not build ahead (``Map3DSceneRebuild/fits(_:world:focus:)``),
/// which waits for its moment (``holdsBack(from:to:in:)``, decision 1892).
public enum Map3DWeeklyRebuild {
    /// The middles (world units, seen from above) of the cells whose lot
    /// `new` draws otherwise than `old`: one added, taken away, or changed
    /// in any way (its use, density, side or how full it is). In the
    /// skylines' own order, north to south and west to east; none when the
    /// city did not change.
    public static func changedPoints(from old: CitySkyline, to new: CitySkyline) -> [(x: Double, y: Double)] {
        let cell = Double(Land.cellLength)
        var points: [(x: Double, y: Double)] = []
        func add(_ lot: CitySkyline.Lot) {
            points.append(((Double(lot.column) + 0.5) * cell, (Double(lot.row) + 0.5) * cell))
        }
        // Both are in order by row, then column: walked side by side.
        let before = old.lots, after = new.lots
        var i = 0, j = 0
        while i < before.count, j < after.count {
            let a = before[i], b = after[j]
            if (a.row, a.column) == (b.row, b.column) {
                if a != b { add(b) }
                i += 1
                j += 1
            } else if (a.row, a.column) < (b.row, b.column) {
                add(a)
                i += 1
            } else {
                add(b)
                j += 1
            }
        }
        while i < before.count {
            add(before[i])
            i += 1
        }
        while j < after.count {
            add(after[j])
            j += 1
        }
        return points
    }

    /// The chunks of `scene` to build again for the city's change from
    /// `old` to `new`: those within ``Map3DSceneRebuild/reach`` of a lot
    /// that differs (``Map3DSceneRebuild/keys(round:in:map:)``), none when
    /// no lot does.
    public static func keys(from old: CitySkyline, to new: CitySkyline, in scene: Map3DScene, map: WorldRegion) -> Set<Map3DStreaming.Key> {
        Map3DSceneRebuild.keys(round: changedPoints(from: old, to: new), in: scene, map: map)
    }

    /// The same from what it reads of the scene alone: its `grid`, its
    /// `region` and the chunks it has (`own`).
    static func keys(from old: CitySkyline, to new: CitySkyline, grid: Map3DStreaming, region: WorldRegion,
                     own: Set<Map3DStreaming.Key>) -> Set<Map3DStreaming.Key> {
        Map3DSceneRebuild.keys(round: changedPoints(from: old, to: new), grid: grid, region: region, own: own)
    }

    /// Whether so many of a scene's `chunks` changed (`keys` of them) that
    /// it is built whole: over half, where a block at a time with its
    /// apron takes longer than the whole at once.
    public static func rebuildsWhole(_ keys: Int, of chunks: Int) -> Bool {
        keys * 2 > chunks
    }

    /// Whether the far trees' clumps keep their colour from `old`'s week
    /// to `new`'s. Their colour is the season's at the start of the game
    /// week, baked into every chunk that has trees
    /// (``Map3DFarCanopy/season(of:)``), so a week that turns it changes
    /// chunks the skyline does not name and the scene is built whole.
    public static func keepsCanopy(from old: GameWorld, to new: GameWorld) -> Bool {
        guard Map3DFarCanopy.enabled else { return true }
        if Map3DSnowGround.season(of: old) != Map3DSnowGround.season(of: new) { return false }
        let look = Map3DRegionLook(world: new)
        return keepsCanopy(from: Map3DFarCanopy.season(of: old), to: Map3DFarCanopy.season(of: new),
                           region: look.streets, snow: Map3DSnowGround.covers(new))
    }

    /// Decision 2582 (H3): whether seasonal farmland ground colours keep their
    /// palette from `old` to `new` (same rule as ``keepsCanopy(from:to:)``:
    /// unchanged stages — and Hong Kong, Rovaniemi, and made-up maps — never
    /// trigger a whole-scene rebuild).
    public static func keepsFields(from old: GameWorld, to new: GameWorld) -> Bool {
        keepsFields(from: Map3DFieldSeason.signature(of: old), to: Map3DFieldSeason.signature(of: new))
    }

    /// Pure signature comparison for ``keepsFields(from:to:)``.
    public static func keepsFields(from before: Map3DFieldSeason.Signature?, to after: Map3DFieldSeason.Signature?) -> Bool {
        before == after
    }

    /// The same for two seasons on a map of `region` (under snow when
    /// `snow`): every kind of tree's tint the same to within
    /// ``canopyTolerance``.
    public static func keepsCanopy(from before: Map3DSeason, to after: Map3DSeason, region: Map3DStreetRegion, snow: Bool) -> Bool {
        guard before != after else { return true }
        for kind in Map3DFoliage.Kind.allCases {
            let strength = Map3DSeason.strength(region: region, snow: snow, kind: kind)
            let a = before.tint(kind, strength: strength), b = after.tint(kind, strength: strength)
            for channel in 0..<4 where abs(a[channel] - b[channel]) > canopyTolerance { return false }
        }
        return true
    }

    /// How far a tint's channel may move between two weeks and the clumps
    /// still count as the same colour: a quarter of the least step a
    /// screen's 8-bit channel shows. In the weeks a tree's colour holds
    /// (high summer, deep winter) the tint is worked out between two days
    /// of one colour and differs only in its last bits.
    public static let canopyTolerance: Float = 1.0 / 1024

    /// How many chunks a build may make the buffers of ahead whatever the
    /// memory: a change to the track's or a quiet week's handful.
    public static let smallUpload = 32
    /// Decision 2454: how many chunks a build may make the buffers of ahead
    /// beside those they replace on any device, memory short or not: a line
    /// bought builds some 400 to 600 again, whose new buffers, old buffers
    /// and meshes stood together.
    public static let mostBesideShown = 128
    /// How many chunks a frame takes of a scene shown a part at a time.
    public static let stagedBatch = 16

    /// Whether a build of `chunks` chunks makes all their buffers ahead,
    /// off the main thread, before the view lets go of those it draws. Not
    /// when it takes the place of a scene on screen (`replacing`) on a
    /// device of little memory or with memory short: the old buffers and
    /// the new would stand together, each some hundreds of MB for a real
    /// city. Its chunks then go to the view a few a frame
    /// (``stagedBatch``), each taking the place of the old one there.
    /// Decision 1863: nor the first scene on a device of little memory,
    /// whose meshes and buffers would stand together the same way: a few
    /// a frame, each chunk's meshes let go as its buffers are made.
    public static func uploadsAhead(chunks: Int, replacing: Bool, tier: DeviceMemoryTier,
                                    pressure: Map3DStreaming.MemoryPressure) -> Bool {
        guard chunks > smallUpload else { return true }
        guard replacing else { return tier != .tight }
        return chunks <= mostBesideShown && tier != .tight && pressure == .normal
    }

    /// Decision 1863: whether a scene lets go of its meshes once they are
    /// on the GPU (``Map3DScene/setMeshesAside()``): on the devices whose
    /// memory they weigh on. The others keep them, so a scene kept while
    /// the 3D map is closed opens again at once.
    /// Decision 2454: but not meshes of more than ``mostMeshBytesKept``
    /// (``Map3DScene/meshBytes``): Kyushu's cities have 760 to 1,370 MB.
    public static func letsGoOfMeshes(tier: DeviceMemoryTier, meshBytes: Int) -> Bool {
        tier != .ample || meshBytes > mostMeshBytesKept
    }

    /// The most bytes of meshes a device of much memory keeps beside their
    /// buffers.
    public static let mostMeshBytesKept = 400 << 20

    /// Decision 1863: the order chunks at `keys` go to a view looking at
    /// `target`: the nearest first, and of two as near as they were.
    public static func nearestFirst(_ keys: [Map3DStreaming.Key], to target: Map3DPoint) -> [Int] {
        let distances = keys.map { Map3DStreaming.distance(of: $0, to: target) }
        return keys.indices.sorted { (distances[$0], $0) < (distances[$1], $1) }
    }
}

// MARK: - Decision 1892: a made-up map's weeks

/// A made-up map does not build ahead (``Map3DStreaming/streams(_:)``), so
/// what the city grew cannot be built a few chunks at a time: its whole
/// scene is built again. At 6000 times real time that was every 100 s,
/// grown or not. So a week that changed no lot builds nothing, and one
/// that did waits until the camera rests and, at 600 times real time and
/// up, until the scene shown is five minutes old. Only a week that went by
/// waits: whatever the player changes is built at once, with the city as
/// it is by then.
extension Map3DWeeklyRebuild {
    /// Whether the scene of `old` may stay on screen for a while though
    /// `new` is the world's key now: only game weeks went by between them,
    /// on a map that is built whole or not at all.
    public static func holdsBack(from old: Map3DSceneKey, to new: Map3DSceneKey, in world: GameWorld) -> Bool {
        !Map3DStreaming.streams(world) && old.differsOnlyInWeek(from: new)
    }

    /// Whether the city changed at all from `old` to `new`
    /// (``changedPoints(from:to:)``). When it did not, the scene of `old`
    /// stays. The far trees' baked colour is not asked
    /// (``keepsCanopy(from:to:)``): it turns in most weeks of a year, by
    /// little, and takes the season's colour with the next build.
    public static func cityChanged(from old: CitySkyline, to new: CitySkyline) -> Bool {
        !changedPoints(from: old, to: new).isEmpty
    }

    /// How long the camera must have stood still, in seconds of real time.
    public static let cameraRest: Double = 1
    /// How old the scene shown must be at ``fastSpeed`` and up, in seconds
    /// of real time.
    public static let fastInterval: Double = 300
    /// 600 times real time: a game week in 17 minutes.
    public static let fastSpeed = GameSpeed.normal

    /// How much longer the city's growth waits to be built, in seconds of
    /// real time; 0 when it may be built now. `speed` is the clock's (a
    /// paused one has no interval to keep), `sinceBuilt` the age of the
    /// scene shown, `sinceCameraMoved` how long the camera has stood still.
    public static func delay(speed: GameSpeed, sinceBuilt: Double, sinceCameraMoved: Double) -> Double {
        let interval = speed.tenthsPerTick >= fastSpeed.tenthsPerTick ? fastInterval - sinceBuilt : 0
        return max(0, interval, cameraRest - sinceCameraMoved)
    }
}

/// Decision 1892: when the 3D map's camera last moved, told each frame.
public struct Map3DCameraRest: Sendable {
    /// The camera when it last counted as moved.
    private var camera: Map3DCamera?
    /// When that was; before any frame, long ago.
    public private(set) var movedAt: Double = -.infinity

    public init() {}

    /// The camera of the frame drawn at `time`. Measured from where it
    /// last counted as moved, so a slow drift adds up to a move.
    public mutating func saw(_ now: Map3DCamera, at time: Double) {
        if let camera, !Self.moved(from: camera, to: now) { return }
        camera = now
        movedAt = time
    }

    /// Whether the picture moved by what an eye sees: over a hundredth of
    /// the camera's distance along the ground or toward it, or half a
    /// degree of a turn or tilt.
    static func moved(from a: Map3DCamera, to b: Map3DCamera) -> Bool {
        let share = max(a.distance, 1) * 0.01, angle = Float.pi / 360
        return abs(a.target.x - b.target.x) > share || abs(a.target.y - b.target.y) > share || abs(a.target.z - b.target.z) > share
            || abs(a.distance - b.distance) > share || abs(a.heading - b.heading) > angle
            || abs((a.pitch ?? 0) - (b.pitch ?? 0)) > angle || abs(a.lean - b.lean) > angle
    }
}
