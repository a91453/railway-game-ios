import GameCore

/// Which part of the world a 3D scene covers, where its origin is, and
/// building a few of its chunks on their own (decisions 313, 358, 368).
/// Moved as it was out of `Map3DScene.swift` (MAP3D-SCENE-SPLIT).
extension Map3DScene {
    // MARK: - Building

    /// The part of `world` a scene covers and its origin (world units):
    /// what is built and ``margin`` round it, at most ``reach`` each way
    /// from its middle; with nothing built, round the map's middle.
    /// Decision 313, later (2026-10-21, the owner's iPhone: the high-speed
    /// demo's 3D map opened over Sun Moon Lake, a new real-world game's
    /// over the mountains, the middle of what is built or of the whole
    /// island): with `focus`, the point the 2D map looked at (kept within
    /// the map), the middle, and what is built and the focus with
    /// ``margin`` round them, at most ``reach`` each way from it.
    /// Decision 2608: or at most `reach` metres each way, from the origin
    /// itself (a whole world unit), so that a reach of whole chunks ends on
    /// their edges.
    static func frame(world: GameWorld, focus: (x: Double, y: Double)?, reach asked: Double? = nil) -> (region: WorldRegion, originX: Double, originY: Double) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let mapRegion = WorldRegion(bounds: world.bounds)
        let built = WorldRegion.built(in: world)
        let focus = focus.map { (x: min(max($0.x, mapRegion.minX), mapRegion.maxX), y: min(max($0.y, mapRegion.minY), mapRegion.maxY)) }
        var middle = focus ?? built.map { (x: ($0.minX + $0.maxX) / 2, y: ($0.minY + $0.maxY) / 2) }
            ?? (x: (mapRegion.minX + mapRegion.maxX) / 2, y: (mapRegion.minY + mapRegion.maxY) / 2)
        if asked != nil { middle = (x: middle.x.rounded(), y: middle.y.rounded()) }
        let reach = (asked ?? Self.reach) * metre, margin = Self.margin * metre
        var shown = built ?? WorldRegion(minX: middle.x, minY: middle.y, maxX: middle.x, maxY: middle.y)
        if focus != nil {
            shown = WorldRegion(minX: min(shown.minX, middle.x), minY: min(shown.minY, middle.y),
                                maxX: max(shown.maxX, middle.x), maxY: max(shown.maxY, middle.y))
        }
        let wanted = WorldRegion(minX: shown.minX - margin, minY: shown.minY - margin, maxX: shown.maxX + margin, maxY: shown.maxY + margin)
        let region = WorldRegion(
            minX: max(mapRegion.minX, max(wanted.minX, middle.x - reach)), minY: max(mapRegion.minY, max(wanted.minY, middle.y - reach)),
            maxX: min(mapRegion.maxX, min(wanted.maxX, middle.x + reach)), maxY: min(mapRegion.maxY, min(wanted.maxY, middle.y + reach))
        )
        return (region, middle.x.rounded(), middle.y.rounded())
    }

    /// The part of `world` a scene built round `focus` covers
    /// (``frame(world:focus:)``), for a cache of scenes to tell whether it
    /// holds another focus (``holds(_:in:world:)``).
    public static func region(world: GameWorld, focus: (x: Double, y: Double)?, reach: Double? = nil) -> WorldRegion {
        frame(world: world, focus: focus, reach: reach).region
    }

    /// Decision 2608: how far each way the first scene of `world` is built on
    /// a device of `tier`, for the initializers' `reach`: where the camera
    /// builds ahead (``Map3DStreaming/streams(_:)``), only near, and the
    /// window builds the rest after it opens; elsewhere `nil`, the whole
    /// ``reach``.
    public static func initialReach(of world: GameWorld, tier: DeviceMemoryTier) -> Double? {
        Map3DStreaming.streams(world) ? streamingInitialReach(for: tier) : nil
    }

    /// Decision 2608: how a whole scene of `frame` that ends at a `reach` is
    /// built: the chunks it keeps, those its region reaches into (at the map's
    /// edge, or ``margin`` round what is built, also one cut short), without
    /// what stands over their edge, which the window builds whole; and the
    /// region it is built over, ``initialApron`` wider on the map.
    static func wholeScene(of frame: (region: WorldRegion, originX: Double, originY: Double), in world: GameWorld) -> (chunks: Set<ChunkKey>, built: WorldRegion) {
        let map = WorldRegion(bounds: world.bounds), own = frame.region, apron = initialApron * Double(WorldCoordinate.unitsPerMetre)
        let keys = Map3DSceneRebuild.keys(of: own, in: Map3DStreaming(originX: frame.originX, originY: frame.originY, map: map))
        return (Set(keys.map { ChunkKey(column: $0.column, row: $0.row) }),
                WorldRegion(minX: max(map.minX, own.minX - apron), minY: max(map.minY, own.minY - apron),
                            maxX: min(map.maxX, own.maxX + apron), maxY: min(map.maxY, own.maxY + apron)))
    }

    /// Whether a scene covering `region` holds `focus` (kept within the
    /// map) with half ``margin`` round it, as far as the map goes; any
    /// scene holds no focus at all. Decision 313, later (PR #873–#910
    /// review): a scene round a focus with nothing built near covers only
    /// ``margin`` round it, less than a ``FocusArea``'s square, so a focus
    /// in the same square can be off it.
    public static func holds(_ focus: (x: Double, y: Double)?, in region: WorldRegion, world: GameWorld) -> Bool {
        guard let focus else { return true }
        let map = WorldRegion(bounds: world.bounds)
        let half = margin / 2 * Double(WorldCoordinate.unitsPerMetre)
        let x = min(max(focus.x, map.minX), map.maxX), y = min(max(focus.y, map.minY), map.maxY)
        return region.minX <= max(map.minX, x - half) && min(map.maxX, x + half) <= region.maxX
            && region.minY <= max(map.minY, y - half) && min(map.maxY, y + half) <= region.maxY
    }

    /// Decision 313, later: which square of half ``reach`` a scene's focus
    /// falls in. A scene built round a focus in the same square is reused
    /// when it holds the new focus (``holds(_:in:world:)``), so the 3D map
    /// opens on a scene already built; a focus further off builds anew.
    public struct FocusArea: Hashable, Sendable {
        public let column: Int64
        public let row: Int64

        public init(x: Double, y: Double) {
            let side = Map3DScene.reach / 2 * Double(WorldCoordinate.unitsPerMetre)
            column = Int64((x / side).rounded(.down))
            row = Int64((y / side).rounded(.down))
        }
    }

    /// Decision 270: the seeded streets of `world` alone, as the scene
    /// would lay them (decision 263: the track and platforms first), for
    /// the 2D map: the track and platforms are laid, the city is not, so
    /// this is a small part of building the scene; the streets are chosen,
    /// not laid (decision 659). None on a real-world map.
    public static func seededStreets(world: GameWorld, snapshot: RailwaySnapshot? = nil, skyline: CitySkyline? = nil) -> SeededStreetPlan {
        guard world.geoAnchor == nil else { return SeededStreetPlan(edges: [:]) }
        let frame = frame(world: world, focus: nil)
        var builder = Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
        let snapshot = snapshot ?? world.railwaySnapshot()
        let cleared = builder.addTrack(snapshot)
        builder.addViaducts()
        builder.addPlatforms(snapshot)
        builder.addSeededStreets(skyline ?? CitySkyline(world: world), clearOf: cleared, laying: false)
        return SeededStreetPlan(edges: builder.state.streets.streetEdges)
    }

    /// The scene of `world`: what is built and ``margin`` round it, at most
    /// ``reach`` each way from its middle; on a map with nothing built,
    /// round the map's middle. With `focus` (world units, the point the 2D
    /// map looked at), round it instead (decision 313, later).
    /// On a real-world map, `baseMap`'s ground and `cityTiles`' buildings,
    /// and `heights`' ground where the world has not read its own.
    /// Decision 314: `lineBands` beside the track. Decision 326: an
    /// overhead line over the track, but along `railways`' lines run
    /// without one. Decision 331: on a real-world map, `temples` where
    /// they stand.
    /// Decision 389: on a real-world map, `footprints`' buildings, and the
    /// city's own only where there are none.
    /// Decision 2608: at most `reach` metres each way instead
    /// (``initialReach(of:tier:)``).
    public init(world: GameWorld, snapshot: RailwaySnapshot? = nil, skyline: CitySkyline? = nil, focus: (x: Double, y: Double)? = nil,
                reach: Double? = nil, baseMap: BaseMapTiles? = nil, cityTiles: [CityTileArea] = [], footprints: FootprintTiles? = nil, heights: HeightGrid? = nil,
                landCover: LandCoverGrid? = nil,
                lineBands: Map3DLineBands? = nil, railways: RealRailways? = nil, temples: RealTemples? = nil, noBuild: RealNoBuildLand? = nil,
                water: WaterGrid? = nil, facades: Bool = true, vintageEdges: Set<TrackEdgeID> = []) {
        // Decision 1597: never cancelled, so it never throws.
        try! self.init(world: world, snapshot: snapshot, skyline: skyline, focus: focus, reach: reach, baseMap: baseMap, cityTiles: cityTiles,
                       footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways,
                       temples: temples, noBuild: noBuild, water: water, facades: facades, vintageEdges: vintageEdges,
                       isCancelled: { false })
    }

    /// Decision 1597 (REVIEW-L55 P2-4, decision 1451's H2c): the scene as
    /// above, given up on between its layers (throwing
    /// ``Map3DSceneCancelled``) once `isCancelled` says so: a first build
    /// replaced while it runs stops there rather than build the whole
    /// scene for nothing.
    public init(world: GameWorld, snapshot: RailwaySnapshot? = nil, skyline: CitySkyline? = nil, focus: (x: Double, y: Double)? = nil,
                reach: Double? = nil, baseMap: BaseMapTiles? = nil, cityTiles: [CityTileArea] = [], footprints: FootprintTiles? = nil, heights: HeightGrid? = nil,
                landCover: LandCoverGrid? = nil,
                lineBands: Map3DLineBands? = nil, railways: RealRailways? = nil, temples: RealTemples? = nil, noBuild: RealNoBuildLand? = nil,
                water: WaterGrid? = nil, facades: Bool = true, vintageEdges: Set<TrackEdgeID> = [],
                isCancelled: () -> Bool) throws(Map3DSceneCancelled) {
        // Decision 368: on a map the camera builds ahead on (decision 358),
        // the city in full only round the middle, which the window builds
        // in full as the camera comes near.
        let frame = Self.frame(world: world, focus: focus, reach: reach)
        // Decision 2608: to a `reach`, only its own chunks.
        let whole = reach != nil && Map3DStreaming.streams(world) ? Self.wholeScene(of: frame, in: world) : nil
        try self.init(world: world, snapshot: snapshot, skyline: skyline, frame: (whole?.built ?? frame.region, frame.originX, frame.originY), baseMap: baseMap,
                      cityTiles: cityTiles, footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways,
                      temples: temples, noBuild: noBuild, water: water,
                      detail: Map3DStreaming.streams(world) ? Map3DPoint(0, 0, 0) : nil, facades: facades,
                      studies: Self.studyRegion(world: world, scene: frame.region),
                      vintageEdges: vintageEdges,
                      keepingChunks: whole?.chunks, wholeRegion: whole == nil ? nil : frame.region, isCancelled: isCancelled)
    }

    /// Review L14-7: where a station study (decision 625) of a scene of
    /// `scene`'s region can be drawn: the whole map where the camera builds
    /// ahead (decision 358), as a block of chunks there may hold its
    /// origin, else the scene's own region.
    static func studyRegion(world: GameWorld, scene: WorldRegion) -> WorldRegion {
        Map3DStreaming.streams(world) ? WorldRegion(bounds: world.bounds) : scene
    }

    /// Decision 358: chunks `keys` of `streaming`'s scene (its origin),
    /// each built as the whole scene builds it, from the same files: a
    /// scene of the squares round them with ``Map3DStreaming/apron`` more
    /// each way, on the map, of which only `keys`' chunks are kept (a
    /// chunk with nothing in it is none). Its real trains and street life
    /// are not kept. Decision 359 (續): `trackCover` is the whole scene's
    /// (``trackCover``), worked out again when `nil`. Decision 368: with
    /// `detail`, a scene point, only the chunks within ``detailRadius`` of
    /// it in full (``Chunk/coarse``); HSRPACE (decision 861): with
    /// `detailAhead` too, within it of the way from `detail` to there.
    /// Decision 610 續: the real buildings' street fronts only with
    /// `facades` (``Map3DRealFacade/mayDraw(quality:device:)``).
    public static func chunks(_ keys: some Collection<Map3DStreaming.Key>, of streaming: Map3DStreaming, world: GameWorld,
                              snapshot: RailwaySnapshot? = nil, skyline: CitySkyline? = nil, baseMap: BaseMapTiles? = nil,
                              cityTiles: [CityTileArea] = [], footprints: FootprintTiles? = nil, heights: HeightGrid? = nil,
                              landCover: LandCoverGrid? = nil, lineBands: Map3DLineBands? = nil, railways: RealRailways? = nil, temples: RealTemples? = nil,
                              noBuild: RealNoBuildLand? = nil, water: WaterGrid? = nil,
                              trackCover: Map3DTrackCover? = nil, detail: Map3DPoint? = nil, detailAhead: Map3DPoint? = nil,
                              facades: Bool = true, vintageEdges: Set<TrackEdgeID> = [], farBuildingsOnly: Bool = false) -> [Chunk] {
        Self.chunks(keys, of: streaming, world: world, snapshot: snapshot, skyline: skyline, baseMap: baseMap, cityTiles: cityTiles,
                    footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways, temples: temples,
                    noBuild: noBuild, water: water, trackCover: trackCover, detail: detail, detailAhead: detailAhead, facades: facades,
                    vintageEdges: vintageEdges, farBuildingsOnly: farBuildingsOnly, fieldEdges: nil).chunks
    }

    /// Decision 1356: the chunks as above, and with `fieldEdges` their
    /// field edges (``Map3DFieldEdges``), kept only in `keys`' chunks, and
    /// what that pass did (`nil` without one).
    static func chunks(_ keys: some Collection<Map3DStreaming.Key>, of streaming: Map3DStreaming, world: GameWorld,
                       snapshot: RailwaySnapshot? = nil, skyline: CitySkyline? = nil, baseMap: BaseMapTiles? = nil,
                       cityTiles: [CityTileArea] = [], footprints: FootprintTiles? = nil, heights: HeightGrid? = nil,
                       landCover: LandCoverGrid? = nil, lineBands: Map3DLineBands? = nil, railways: RealRailways? = nil, temples: RealTemples? = nil,
                       noBuild: RealNoBuildLand? = nil, water: WaterGrid? = nil,
                       trackCover: Map3DTrackCover? = nil, detail: Map3DPoint? = nil, detailAhead: Map3DPoint? = nil,
                       facades: Bool = true, vintageEdges: Set<TrackEdgeID> = [], farBuildingsOnly: Bool = false,
                       fieldEdges: Map3DFieldEdges.Request?) -> (chunks: [Chunk], fieldEdges: FieldEdgeDeduplicator.Result?) {
        guard let box = streaming.region(of: keys) else { return ([], nil) }
        let apron = Map3DStreaming.apron * Double(WorldCoordinate.unitsPerMetre), map = streaming.map
        let region = WorldRegion(minX: max(map.minX, box.minX - apron), minY: max(map.minY, box.minY - apron),
                                 maxX: min(map.maxX, box.maxX + apron), maxY: min(map.maxY, box.maxY + apron))
        guard region.minX < region.maxX, region.minY < region.maxY else { return ([], nil) }
        let wanted = Set(keys)
        let keeping = Set(wanted.map { ChunkKey(column: $0.column, row: $0.row) })
        // Decision 1356: the field edges only of the chunks kept.
        let fieldEdges = fieldEdges.map { request in
            var request = request
            request.chunks = request.chunks.map { $0.intersection(wanted) } ?? wanted
            return request
        }
        // Decision 359: the whole network's track cover (`trackCover`, the
        // scene's, or worked out again), which lays the tunnels.
        let scene = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, frame: (region, streaming.originX, streaming.originY),
                               baseMap: baseMap, cityTiles: cityTiles, footprints: footprints, heights: heights, landCover: landCover,
                               lineBands: lineBands, railways: railways, temples: temples, noBuild: noBuild, water: water, trackCover: trackCover,
                               detail: detail, detailAhead: detailAhead, facades: facades, studies: map, vintageEdges: vintageEdges,
                               farBuildingsOnly: farBuildingsOnly, keepingChunks: keeping, fieldEdges: fieldEdges)
        // Decision 1325: each streamed chunk carries the platform guides
        // whose middle stands in it (as the incremental rebuild assigns
        // them), so the doors open at stations beyond the scene's region.
        let guides = Dictionary(grouping: scene.platformGuides.values.joined()) { streaming.key(of: $0.middle) }
        let chunks: [Chunk] = scene.chunks.compactMap { chunk in
            let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
            guard wanted.contains(key) else { return nil }
            var chunk = chunk
            chunk.platformGuides = guides[key] ?? []
            return chunk
        }
        return (chunks, scene.fieldEdges)
    }
}

/// Decision 1597 (REVIEW-L55 P2-4): a scene's build given up on between
/// its layers, its caller having said it is no longer wanted
/// (``Map3DScene/init(world:snapshot:skyline:focus:reach:baseMap:cityTiles:footprints:heights:landCover:lineBands:railways:temples:noBuild:water:facades:vintageEdges:isCancelled:)``).
public struct Map3DSceneCancelled: Error, Equatable, Sendable {
    public init() {}
}
