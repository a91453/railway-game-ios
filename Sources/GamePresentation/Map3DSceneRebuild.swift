import GameCore

/// Decision 517 續 (PR 3b): when the player lays or takes up track or a
/// platform, the 3D map builds again only the chunks round what changed
/// and keeps the rest of the scene it had (whose ground, city and real
/// lines the change did not touch), instead of building the whole scene
/// of some 12 km a side again (decision 614 measured 12–13 s on Linux).
/// The chunks built again are built as the streaming window builds the
/// chunks ahead of the camera (decision 358,
/// ``Map3DScene/chunks(_:of:world:snapshot:skyline:baseMap:cityTiles:footprints:heights:lineBands:railways:temples:noBuild:trackCover:detail:)``),
/// a block of five by five at a time with ``Map3DStreaming/apron`` round
/// it, but kept to the scene's own region, so a chunk on its edge is built
/// as the whole scene built it; what the whole scene works out over all of
/// it (the tunnels, the real trains, the drawn ground) is worked out again
/// over all of it, which takes a small part of the time.
///
/// Only on a map that builds ahead (``Map3DStreaming/streams(_:)``, a
/// real-world map): a made-up map lays its seeded streets over the whole
/// scene at once (decision 263), so a block built on its own lays them
/// otherwise; it still builds the whole scene.
public enum Map3DSceneRebuild {
    /// How far round what changed its chunks are built again, in metres:
    /// what the track brings beside it (its trench and cutting, the bushes
    /// and the city lots it clears, the overhead line's masts, a viaduct's
    /// piers shared with the track beside, a station's building, plaza and
    /// shops) all stand within it.
    public static let reach: Float = Float(Map3DStreaming.apron)

    /// The world points (world units, seen from above) where `new`'s
    /// track, platforms and stations differ from `old`'s: every point of
    /// each edge, platform or tunnel portal added, taken away or changed,
    /// in either world, and each station changed and its platforms.
    public static func changes(from old: RailwaySnapshot, _ oldWorld: GameWorld, to new: RailwaySnapshot, _ newWorld: GameWorld) -> [(x: Double, y: Double)] {
        var points: [(x: Double, y: Double)] = []
        func add(_ coordinates: [WorldCoordinate]) {
            for (index, point) in coordinates.enumerated() {
                points.append((Double(point.x), Double(point.y)))
                // Between the points, at most a quarter chunk apart, so a
                // long straight's chunks between its ends are found.
                guard index > 0 else { continue }
                let last = coordinates[index - 1]
                let dx = Double(point.x - last.x), dy = Double(point.y - last.y)
                let metres = (dx * dx + dy * dy).squareRoot() / Double(WorldCoordinate.unitsPerMetre)
                let steps = Int((metres / Double(Map3DScene.chunkSize / 4)).rounded(.up))
                if steps > 1 {
                    for step in 1..<steps {
                        let t = Double(step) / Double(steps)
                        points.append((Double(last.x) + dx * t, Double(last.y) + dy * t))
                    }
                }
            }
        }
        // Edges by their ID; one whose alignment changed in any way (its
        // geometry, structure, sections, speed limits) counts both ways.
        let oldEdges = Dictionary(old.edges.map { ($0.edge.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newEdges = Dictionary(new.edges.map { ($0.edge.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, edge) in oldEdges where newEdges[id] != edge { add(edge.geometry.points) }
        for (id, edge) in newEdges where oldEdges[id] != edge { add(edge.geometry.points) }
        // Decision 1346: when an edge belonging to an explicit quad-track
        // render group changes, invalidate sibling member edges so the shared
        // wide deck, barriers and piers rebuild as one unit.
        let quadGroups = Map3DQuadTrackGroups.injected
        if !quadGroups.isEmpty {
            var changedEdges = Set<TrackEdgeID>()
            for (id, edge) in oldEdges where newEdges[id] != edge { changedEdges.insert(id) }
            for (id, edge) in newEdges where oldEdges[id] != edge { changedEdges.insert(id) }
            if !changedEdges.isEmpty {
                for group in quadGroups {
                    let members = group.allOwnedEdges
                    guard !members.isDisjoint(with: changedEdges) else { continue }
                    for sibling in members where !changedEdges.contains(sibling) {
                        if let edge = oldEdges[sibling] { add(edge.geometry.points) }
                        if let edge = newEdges[sibling] { add(edge.geometry.points) }
                    }
                }
            }
        }
        let oldNodes = Dictionary(old.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newNodes = Dictionary(new.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, node) in oldNodes where newNodes[id] != node { add([node.position]) }
        for (id, node) in newNodes where oldNodes[id] != node { add([node.position]) }
        // Platforms as values: one moved or resized is gone and new.
        let oldPlatforms = Set(old.platforms), newPlatforms = Set(new.platforms)
        for platform in oldPlatforms.symmetricDifference(newPlatforms) { add(platform.points) }
        // A station changed (its name on its signs, a depot, its shops):
        // where it stands and its platforms, in both worlds.
        let oldStations = Dictionary(oldWorld.stations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newStations = Dictionary(newWorld.stations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changedStations = Set<StationID>()
        for (id, station) in oldStations where newStations[id] != station { changedStations.insert(id) }
        for (id, station) in newStations where oldStations[id] != station { changedStations.insert(id) }
        for id in changedStations {
            for station in [oldStations[id], newStations[id]].compactMap({ $0 }) {
                points.append((Double(station.point.x), Double(station.point.y)))
            }
        }
        for platform in old.platforms + new.platforms where changedStations.contains(platform.platform.station) { add(platform.points) }
        // Playable 3D (Step 3): placed company buildings added, removed, or
        // modified trigger an incremental chunk rebuild instead of a 600-chunk
        // whole-scene rebuild.
        let oldBuildings = Dictionary(oldWorld.placedBuildings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newBuildings = Dictionary(newWorld.placedBuildings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, building) in oldBuildings where newBuildings[id] != building {
            points.append((Double(building.centre.x), Double(building.centre.y)))
        }
        for (id, building) in newBuildings where oldBuildings[id] != building {
            points.append((Double(building.centre.x), Double(building.centre.y)))
        }
        // Decision 2349: and the curves that lean otherwise though their own
        // track did not change: a line now runs another way round, or a
        // platform or a turnout beyond them holds them level.
        if old.edges != new.edges || oldPlatforms != newPlatforms {
            points += Map3DTrackCantField.of(newWorld).differences(from: .of(oldWorld))
        }
        return points
    }

    /// The points at which the track or the buildings of `world` are not
    /// those of `shown` (``changes(from:_:to:_:)``); none when both are the
    /// same.
    public static func edits(from shown: GameWorld, to world: GameWorld, snapshot: RailwaySnapshot) -> [(x: Double, y: Double)] {
        guard shown.placedBuildings != world.placedBuildings
            || shown.network.edges.count != world.network.edges.count
            || shown.network.edges.last?.id != world.network.edges.last?.id
            || shown.network.platforms != world.network.platforms else { return [] }
        return changes(from: shown.railwaySnapshot(), shown, to: snapshot, world)
    }

    /// The chunks within ``reach`` of `points`, `scene`'s own and those the
    /// streaming window builds beyond it on `world`'s map.
    public static func streamedKeys(round points: [(x: Double, y: Double)], of scene: Map3DScene, in world: GameWorld) -> Set<Map3DStreaming.Key> {
        guard !points.isEmpty else { return [] }
        let grid = Map3DStreaming(scene: scene, map: WorldRegion(bounds: world.bounds))
        var keys = Set<Map3DStreaming.Key>()
        for point in points {
            keys.formUnion(grid.area(round: scene.point(worldX: point.x, worldY: point.y, height: 0), radius: reach))
        }
        return keys
    }

    /// Whether `old`, built round `focus`, can be built again in part for
    /// `world`: on a map that builds ahead (``Map3DStreaming/streams(_:)``),
    /// keeping `old`'s origin and region fixed while ``Map3DChunkStreamer``
    /// streams any chunks beyond `old.region` (decision 1232: new track or
    /// stations expanding ``WorldRegion/built(in:)`` must never invalidate
    /// `old` into a 600-chunk whole-scene rebuild).
    public static func fits(_ old: Map3DScene, world: GameWorld, focus: (x: Double, y: Double)?) -> Bool {
        guard Map3DStreaming.streams(world) else { return false }
        let map = WorldRegion(bounds: world.bounds)
        guard old.region.minX >= map.minX, old.region.maxX <= map.maxX,
              old.region.minY >= map.minY, old.region.maxY <= map.maxY else { return false }
        return Map3DScene.holds(focus, in: old.region, world: world)
    }

    /// The chunks of `scene` within ``reach`` of `points` (world units):
    /// those to build again. Only the scene's own (a chunk the streaming
    /// window built beyond it is built again by the window, decision 358).
    public static func keys(round points: [(x: Double, y: Double)], in scene: Map3DScene, map: WorldRegion) -> Set<Map3DStreaming.Key> {
        keys(round: points, grid: Map3DStreaming(scene: scene, map: map), region: scene.region,
             own: Set(scene.chunks.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }))
    }

    /// Decision 1678: the same from what it reads of the scene alone: its
    /// `grid`, its `region` and the chunks it has (`own`).
    static func keys(round points: [(x: Double, y: Double)], grid: Map3DStreaming, region: WorldRegion,
                     own: Set<Map3DStreaming.Key>) -> Set<Map3DStreaming.Key> {
        // A chunk of the scene's region with nothing in it is none of its
        // chunks; one the change brings something to is built too.
        let inScene = Self.keys(of: region, in: grid)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var found = Set<Map3DStreaming.Key>()
        for point in points {
            // As ``Map3DScene/point(worldX:worldY:height:)`` on the ground.
            let at = Map3DPoint(Float((point.x - grid.originX) / metre), 0, Float((point.y - grid.originY) / metre))
            for key in grid.area(round: at, radius: reach) where own.contains(key) || inScene.contains(key) { found.insert(key) }
        }
        return found
    }

    /// The chunks any of whose square `region` holds.
    static func keys(of region: WorldRegion, in grid: Map3DStreaming) -> Set<Map3DStreaming.Key> {
        let side = Double(Map3DScene.chunkSize) * Double(WorldCoordinate.unitsPerMetre)
        let first = (column: Int(((region.minX - grid.originX) / side).rounded(.down)), row: Int(((region.minY - grid.originY) / side).rounded(.down)))
        let last = (column: Int(((region.maxX - grid.originX) / side).rounded(.up)) - 1, row: Int(((region.maxY - grid.originY) / side).rounded(.up)) - 1)
        guard first.column <= last.column, first.row <= last.row else { return [] }
        var keys = Set<Map3DStreaming.Key>()
        for row in first.row...last.row {
            for column in first.column...last.column { keys.insert(Map3DStreaming.Key(column: column, row: row)) }
        }
        return keys
    }
}

extension Map3DScene {
    /// Decision 517 續 (PR 3b): `old` with its chunks at `keys` built again
    /// from `world` (and the same files it was built from), and what the
    /// whole scene works out over all of it (the track cover, the drawn
    /// ground, the real trains) worked out again: the scene the public
    /// initializer builds for `world` round `old`'s place, where the change
    /// is only within `keys`. The chunks are built a block of
    /// ``Map3DStreaming/blockSide`` at a time with ``Map3DStreaming/apron``
    /// round it, kept to `old`'s region; the city in full only within
    /// ``detailRadius`` of `detail`, as `old` was built.
    ///
    /// Street life: the roads touching `keys` re-evaluate their segments
    /// inside each rebuilt block (decision 2489, following any change in
    /// ground levelling, surveyed grounds, road beds, bridges or trenches),
    /// while untouched roads stay `old`'s; the stations' platforms and fronts
    /// and the shops by them within `keys` are the blocks' own.
    public init(rebuilding keys: Set<Map3DStreaming.Key>, of old: Map3DScene, world: GameWorld, snapshot: RailwaySnapshot? = nil,
                skyline: CitySkyline? = nil, baseMap: BaseMapTiles? = nil, cityTiles: [CityTileArea] = [], footprints: FootprintTiles? = nil,
                heights: HeightGrid? = nil, landCover: LandCoverGrid? = nil, lineBands: Map3DLineBands? = nil, railways: RealRailways? = nil,
                temples: RealTemples? = nil, noBuild: RealNoBuildLand? = nil, water: WaterGrid? = nil, detail: Map3DPoint? = nil,
                facades: Bool = true, vintageEdges: Set<TrackEdgeID> = []) {
        region = old.region
        footprintTiles = footprints
        signSheet = old.signSheet
        originX = old.originX
        originY = old.originY
        let snapshot = snapshot ?? world.railwaySnapshot()
        // What the whole scene works out over all of it, as its
        // initializer does before it lays the city.
        var builder = Builder(originX: originX, originY: originY, region: region, world: world, heights: heights)
        builder.detail = detail
        builder.state.water.grid = water
        let worldFrame = RealWorldFrame(world: world)
        builder.streetLife.region = builder.look.streets
        builder.state.streets.taipeiOutline = Map3DStreetScooters.taipei(in: worldFrame, region: builder.look.streets)
        builder.state.streets.kyushu = world.geoAnchor.map { Map3DTrafficArea.isKyushu($0, region: builder.look.streets) } ?? false
        let day = GameDate.floorDivide(world.clock.now.seconds, GameTime.secondsPerDay)
        builder.state.streets.summer = builder.look.streets == .finland && Map3DTrafficArea.isFinnishSummer(month: GameDate(day: day).month)
        // Decision 1057: a runway's cells are no water's.
        if baseMap != nil, let frame = worldFrame, let fields = noBuild?.airfields {
            builder.keepRunwaysDry(fields, frame: frame, under: snapshot)
        }
        // Decision 2022: nor a surveyed level site's.
        if baseMap != nil, let frame = worldFrame { builder.keepLevelledSitesDry(frame: frame, under: snapshot) }
        // Decision 737: levelled as the whole scene was.
        builder.levelGround(under: snapshot)
        // Decision 1056: and its airfields' ground fixed as the whole scene's.
        if baseMap != nil, let frame = worldFrame, let fields = noBuild?.airfields {
            builder.fixAirfields(fields, frame: frame, under: snapshot)
        }
        // Decision 1110 (continued): and its parks' ground as the whole scene's.
        if baseMap != nil, let frame = worldFrame { builder.fixLevelledSites(frame: frame, under: snapshot) }
        var cover = Map3DTrackCover(snapshot, builder: &builder)
        builder.trackCover = cover
        seededStreets = old.seededStreets
        layers = old.layers
        steps = []
        // Decision 1232: when the edit touched only streamed chunks outside
        // `old.region` (`keys.isEmpty`, e.g. laying tracks/stations in Kokura
        // while `old` is centred on Fukuoka), nothing inside `old.region`
        // changed — refresh only `trackCover` (for streamed tunnels/trenches)
        // and `screenDoors`, reusing `old`'s ground grid, real trains, chunks,
        // and street life without re-clipping the whole initial city.
        if keys.isEmpty {
            cover.mergeEmbeddedFlush(from: old.trackCover) { _ in true }
            drawnGround = old.drawnGround
            realTrains = old.realTrains
            stationExteriors = old.stationExteriors
            trackCover = cover
            winterLights = old.winterLights
            reindeerHerd = old.reindeerHerd
            oceanParkCableway = old.oceanParkCableway
            turningRides = old.turningRides
            freightYards = old.freightYards
            cutawayFacilities = old.cutawayFacilities
            levelCrossings = old.levelCrossings
            platformGuides = old.platformGuides
            screenDoors = builder.shared.screenDoors(of: world)
            chunks = old.chunks
            meshes = old.meshes
            unclippedStreetLifeSpots = old.unclippedStreetLifeSpots
            streetLifeRoadBatches = old.streetLifeRoadBatches
            streetLife = old.streetLife
            return
        }
        let skyline = skyline ?? CitySkyline(world: world)
        drawnGround = builder.groundGrid()
        realTrains = Self.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)

        let map = WorldRegion(bounds: world.bounds)
        let grid = Map3DStreaming(originX: originX, originY: originY, map: map)
        cover.mergeEmbeddedFlush(from: old.trackCover) { !keys.contains(grid.key(of: $0)) }
        let apron = Map3DStreaming.apron * Double(WorldCoordinate.unitsPerMetre)
        var built: [Chunk] = []
        var life = Map3DStreetLife()
        var exteriors = old.stationExteriors
        // Decision 941 (later): the level crossings of the blocks built
        // again, the old ones elsewhere.
        var crossings = old.levelCrossings.filter { !keys.contains(grid.key(of: $0.point)) }
        var guides = old.platformGuides.values.joined().filter { !keys.contains(grid.key(of: $0.middle)) }
        var winter = old.winterLights.placements.filter { !keys.contains(grid.key(of: $0.point)) }
        var herd = old.reindeerHerd.placements.filter { !keys.contains(grid.key(of: $0.point)) }
        var turning = old.turningRides.placements.filter { !keys.contains(grid.key(of: $0.foot)) }
        var yards = old.freightYards.filter { !keys.contains(grid.key(of: $0.centre)) }
        var cutaways = old.cutawayFacilities.filter { !keys.contains(grid.key(of: $0.origin)) }
        var roadBatches = old.streetLifeRoadBatches
        var dirtyRoads = roadBatches.map { _ in Set<Int>() }
        var left = keys.sorted()
        while !left.isEmpty {
            let block = Map3DStreaming.block(of: left)
            left.removeAll(where: Set(block).contains)
            guard let box = grid.region(of: block) else { continue }
            let area = WorldRegion(minX: max(region.minX, box.minX - apron), minY: max(region.minY, box.minY - apron),
                                   maxX: min(region.maxX, box.maxX + apron), maxY: min(region.maxY, box.maxY + apron))
            guard area.minX < area.maxX, area.minY < area.maxY else { continue }
            let wanted = Set(block)
            let keeping = Set(wanted.map { ChunkKey(column: $0.column, row: $0.row) })
            let part = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, frame: (area, originX, originY), baseMap: baseMap,
                                  cityTiles: cityTiles, footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands,
                                  railways: railways,
                                  temples: temples, noBuild: noBuild, water: water, trackCover: cover, detail: detail, facades: facades,
                                  studies: Self.studyRegion(world: world, scene: region), vintageEdges: vintageEdges, keepingChunks: keeping) { partBuilder, isOwnRoads in
                guard !roadBatches.isEmpty else { return }
                partBuilder.updateStreetLifeRoadBatches(&roadBatches, dirty: &dirtyRoads, isOwnRoads: isOwnRoads, wanted: wanted, grid: grid)
            }
            cover.mergeEmbeddedFlush(from: part.trackCover) { wanted.contains(grid.key(of: $0)) }
            built += part.chunks.filter { wanted.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
            exteriors = Self.exteriors(exteriors, rebuilt: part.stationExteriors) { wanted.contains(grid.key(of: $0)) }
            // Decision 794: the trees and lights of the blocks built again.
            winter += part.winterLights.placements.filter { wanted.contains(grid.key(of: $0.point)) }
            // Decision 840: and the reindeer.
            herd += part.reindeerHerd.placements.filter { wanted.contains(grid.key(of: $0.point)) }
            // Decision 1110: and the landmarks' parts that turn.
            turning += part.turningRides.placements.filter { wanted.contains(grid.key(of: $0.foot)) }
            // Decision 837: and the freight yards.
            yards += part.freightYards.filter { wanted.contains(grid.key(of: $0.centre)) }
            // Decision 1615: and the cutaway buildings beside the depots.
            cutaways += part.cutawayFacilities.filter { wanted.contains(grid.key(of: $0.origin)) }
            crossings += part.levelCrossings.filter { wanted.contains(grid.key(of: $0.point)) }
            guides += part.platformGuides.values.joined().filter { wanted.contains(grid.key(of: $0.middle)) }
            life.spots += part.unclippedStreetLifeSpots.filter { Self.isStations($0) && wanted.contains(grid.key(of: $0.path.points[0])) }
        }
        stationExteriors = exteriors
        trackCover = cover
        winterLights = Map3DWinterLights(placements: winter)
        reindeerHerd = Map3DReindeerHerd(placements: herd)
        // Decision 1109: Ocean Park's cable car, laid with the whole scene
        // (its 1.5 km reach over many blocks), as it was.
        oceanParkCableway = old.oceanParkCableway
        turningRides = Map3DTurningRides(placements: turning)
        freightYards = yards
        cutawayFacilities = cutaways
        levelCrossings = crossings
        platformGuides = Dictionary(grouping: guides, by: \.station)
        screenDoors = builder.shared.screenDoors(of: world)
        chunks = (old.chunks.filter { !keys.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) } + built)
            .sorted { ($0.row, $0.column) < ($1.row, $1.column) }
        // Decision 1863: with the meshes of `old`'s chunks no view has
        // drawn yet; those one draws were let go, and stay on the GPU.
        meshes = old.meshes.map { waiting in Map3DSceneMeshes(waiting.waiting.filter { !keys.contains($0.key) }) }
        var streetLife = old.streetLife
        if !roadBatches.isEmpty && dirtyRoads.contains(where: { !$0.isEmpty }) {
            // Decision 2489: reconstruct lanes and sidewalks in exact road
            // order — keeping untouched roads from `old` and rebuilding only
            // roads whose segments entered `keys`.
            let oldLanes = old.streetLife.lanes
            let oldSidewalks = old.unclippedStreetLifeSpots.filter { $0.kind == .sidewalk }
            let keptOtherSpots = old.unclippedStreetLifeSpots.filter {
                $0.kind != .sidewalk && !(Self.isStations($0) && keys.contains(grid.key(of: $0.path.points[0])))
            }
            builder.streetLife = Map3DStreetLife()
            builder.streetLife.region = old.streetLife.region
            builder.streetLife.density = old.streetLife.density
            var laneCursor = 0
            var sidewalkCursor = 0
            for batchIndex in roadBatches.indices {
                let stops = roadBatches[batchIndex].markingStops
                let crossings = roadBatches[batchIndex].markingCrossings
                for roadIndex in roadBatches[batchIndex].roads.indices {
                    let laneCount = roadBatches[batchIndex].roads[roadIndex].laneCount
                    let sidewalkCount = roadBatches[batchIndex].roads[roadIndex].sidewalkCount
                    if dirtyRoads[batchIndex].contains(roadIndex) {
                        let road = roadBatches[batchIndex].roads[roadIndex]
                        let counts = builder.appendStreetLife(
                            lines: road.assembledLines(),
                            kind: road.kind,
                            isRamp: road.isRamp,
                            oneway: road.oneway,
                            lift: Builder.lift(of: road.kind) + 0.02,
                            stops: stops,
                            crossings: crossings
                        )
                        roadBatches[batchIndex].roads[roadIndex].laneCount = counts.lanes
                        roadBatches[batchIndex].roads[roadIndex].sidewalkCount = counts.sidewalks
                    } else {
                        builder.streetLife.lanes += oldLanes[laneCursor..<(laneCursor + laneCount)]
                        builder.streetLife.spots += oldSidewalks[sidewalkCursor..<(sidewalkCursor + sidewalkCount)]
                    }
                    laneCursor += laneCount
                    sidewalkCursor += sidewalkCount
                }
            }
            streetLife = builder.streetLife
            streetLife.spots += keptOtherSpots
            streetLife.spots += life.spots
        } else {
            streetLife.spots = old.unclippedStreetLifeSpots.filter { !(Self.isStations($0) && keys.contains(grid.key(of: $0.path.points[0]))) }
            streetLife.spots += life.spots
        }
        streetLifeRoadBatches = roadBatches
        // Decision 941 (later): the traffic kept over the level crossings
        // there are now (none where the track was taken up).
        streetLife.lift(over: crossings)
        // Decision 1210: save unclipped spots after lifting and before
        // clipping (preserving `ground` on lifted sidewalks, matching
        // `Map3DSceneAssembly`) so subsequent incremental edits stay reversible.
        unclippedStreetLifeSpots = streetLife.spots
        // Decision 1210: clip street-life and platform spots against the
        // scene's sampled player & real track clearance grid.
        builder.trackCover = cover
        builder.populateTrackLinesForClearance(snapshot)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.state.streets.crossings = crossings
        streetLife.spots = Map3DTrackClearance.clipSpots(
            streetLife.spots,
            against: builder.trackClearanceGrid(),
            crossings: builder.trackCrossingZones()
        )
        self.streetLife = streetLife
    }

    /// Review L14-6: the studies standing once the chunks `rebuilt(_:)`
    /// says hold an origin are built again: those of `old` elsewhere, and
    /// those `rebuilt` stood in them. One of `old` in them that `rebuilt`
    /// no longer stands (cut by new track to less than
    /// ``Builder/exteriorLeast``) goes, as it went from the drawing; one
    /// `rebuilt` stood only in the apron round them is drawn in no chunk
    /// kept, and is not taken.
    static func exteriors(_ old: [Map3DStationExterior], rebuilt: [Map3DStationExterior],
                          in block: (Map3DPoint) -> Bool) -> [Map3DStationExterior] {
        old.filter { !block($0.origin) } + rebuilt.filter { block($0.origin) }
    }

    /// Whether `spot` is a station's or its shops' (what a change of the
    /// track or the platforms moves), not a pavement's or a temple's.
    static func isStations(_ spot: Map3DStreetLife.Spot) -> Bool {
        switch spot.kind {
        case .platform, .stationFront, .shops: true
        case .temple, .sidewalk: false
        }
    }
}
