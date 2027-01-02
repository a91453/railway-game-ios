import GameCore

/// The order a 3D scene is built in: each layer the builder lays, one
/// after the other, from the ground to the player's buildings. Moved as
/// it was out of `Map3DScene.swift` (MAP3D-SCENE-SPLIT).
extension Map3DScene {
    /// Decision 339: the real lines' track laid in the scene `builder`
    /// builds, clear of `snapshot`'s, and their trains on it; `nil` on a
    /// map not of the real world or without `railways`' timetables.
    /// Decision 517 續 (PR 3b): apart, so a scene built again only where
    /// the track changed works them out again as the whole scene does.
    static func realTrains(world: GameWorld, railways: RealRailways?, snapshot: RailwaySnapshot,
                           builder: inout Builder) -> Map3DRealTrains? {
        if let railways, let operations = railways.operations, let frame = RealWorldFrame(world: world) {
            let region = builder.region, margin = Map3DRealTrains.margin * Builder.metre
            // Decision 876: a line's box on the map and its trains are the
            // same whatever the region, so the scene's builds keep them: a
            // line whose box is clear of the region is not read point by
            // point, and its timetable is made into runs once.
            let shared = builder.shared, key = Map3DSharedBuild.RealKey(railways, frame: frame)
            let near = Map3DBaseMap.Bounds(minX: region.minX - margin, minZ: region.minY - margin, maxX: region.maxX + margin, maxZ: region.maxY + margin)
            let traffic = RealTrainTraffic(operations: operations, bought: Set(world.acquisitions.map(\.realLine)), mayBeNear: { line, system in
                shared.box(of: line, system: system, key: key, frame: frame)
                    .meets(minX: region.minX - margin, minY: region.minY - margin, maxX: region.maxX + margin, maxY: region.maxY + margin)
            }, made: { line, system in
                shared.trafficLine(line, system: system, key: key, operations: operations)
            }, isNear: { coordinate in
                let at = frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude)
                return at.x >= region.minX - margin && at.x <= region.maxX + margin && at.y >= region.minY - margin && at.y <= region.maxY + margin
            }, crossesNear: { a, b in
                // Decision 2275: a straight stretch through there, its
                // points kilometres either side.
                let from = frame.worldPosition(latitude: a.latitude, longitude: a.longitude)
                let to = frame.worldPosition(latitude: b.latitude, longitude: b.longitude)
                return Builder.clipSegment(.init(x: from.x, z: from.y), .init(x: to.x, z: to.y), to: near) != nil
            })
            // Decision 402: the real tracks, clear of the lines the
            // player bought.
            // Decision 2463: each along the lines it is laid along.
            let railwaysBought = Set(world.acquisitions.filter { $0.kind == .railway }.map(\.realLine))
            let bought = RealTrainTraffic.realLines(ofBought: railwaysBought).sorted().compactMap { id -> (system: String, shape: [RealRailways.Coordinate])? in
                let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2, let line = operations.runningLines(inSystem: parts[0]).first(where: { $0.id == parts[1] }) else { return nil }
                return (parts[0], line.shape)
            }
            return Map3DRealTrains(traffic: traffic, structures: railways.structures, railTracks: railways.tracks,
                                   operations: operations, bought: bought,
                                   frame: frame, snapshot: snapshot, builder: &builder, key: key)
        }
        return nil
    }

    /// Decision 358: the scene of `frame`'s region round its origin (world
    /// units), built as the public initializer builds it. Decision 359:
    /// with `trackCover`, or the network's own when `nil`. Decision 368:
    /// with `detail`, the city in full only within ``detailRadius`` of it.
    /// Decision 455: the city's lots' simplified boxes as instances, or
    /// as vertices without `instancingBoxes` (as before it, for the tests).
    /// Decision 610 續: the real buildings' street fronts only with `facades`.
    /// Review L14-7: `studies`, where a station study can be drawn
    /// (``Builder/studyRegion``).
    init(world: GameWorld, snapshot: RailwaySnapshot?, skyline: CitySkyline?, frame: (region: WorldRegion, originX: Double, originY: Double),
         baseMap: BaseMapTiles?, cityTiles: [CityTileArea], footprints footprintTiles: FootprintTiles? = nil, heights: HeightGrid?,
         landCover: LandCoverGrid? = nil, lineBands: Map3DLineBands?, railways: RealRailways?, temples: RealTemples?, noBuild: RealNoBuildLand? = nil,
         water: WaterGrid? = nil, trackCover: Map3DTrackCover? = nil, detail: Map3DPoint? = nil, detailAhead: Map3DPoint? = nil, instancingBoxes: Bool = true, facades: Bool = true,
         studies: WorldRegion? = nil, vintageEdges: Set<TrackEdgeID> = [], farBuildingsOnly: Bool = false,
         keepingChunks: Set<ChunkKey>? = nil,
         fieldEdges fieldEdgeRequest: Map3DFieldEdges.Request? = nil,
         updatingRoadLife: ((inout Builder, Bool) -> Void)? = nil) {
        // Decision 1597: never cancelled, so it never throws.
        try! self.init(world: world, snapshot: snapshot, skyline: skyline, frame: frame, baseMap: baseMap, cityTiles: cityTiles,
                       footprints: footprintTiles, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways,
                       temples: temples, noBuild: noBuild, water: water, trackCover: trackCover, detail: detail, detailAhead: detailAhead,
                       instancingBoxes: instancingBoxes, facades: facades, studies: studies, vintageEdges: vintageEdges,
                       farBuildingsOnly: farBuildingsOnly, keepingChunks: keepingChunks, fieldEdges: fieldEdgeRequest,
                       updatingRoadLife: updatingRoadLife, isCancelled: { false })
    }

    /// Decision 1597 (REVIEW-L55 P2-4, decision 1451's H2c): the scene as
    /// above, given up on between its layers once `isCancelled` says so
    /// (``Map3DSceneCancelled``), so a first build replaced while it runs
    /// stops rather than build the whole scene for nothing. Decision 2608:
    /// with `wholeRegion`, no part of another scene but the scene of that
    /// region, built over `frame`'s wider one and keeping only its own
    /// chunks (`keepingChunks`).
    init(world: GameWorld, snapshot: RailwaySnapshot?, skyline: CitySkyline?, frame: (region: WorldRegion, originX: Double, originY: Double),
         baseMap: BaseMapTiles?, cityTiles: [CityTileArea], footprints footprintTiles: FootprintTiles? = nil, heights: HeightGrid?,
         landCover: LandCoverGrid? = nil, lineBands: Map3DLineBands?, railways: RealRailways?, temples: RealTemples?, noBuild: RealNoBuildLand? = nil,
         water: WaterGrid? = nil, trackCover: Map3DTrackCover? = nil, detail: Map3DPoint? = nil, detailAhead: Map3DPoint? = nil, instancingBoxes: Bool = true, facades: Bool = true,
         studies: WorldRegion? = nil, vintageEdges: Set<TrackEdgeID> = [], farBuildingsOnly: Bool = false,
         keepingChunks: Set<ChunkKey>? = nil, wholeRegion: WorldRegion? = nil,
         fieldEdges fieldEdgeRequest: Map3DFieldEdges.Request? = nil,
         updatingRoadLife: ((inout Builder, Bool) -> Void)? = nil,
         isCancelled: () -> Bool) throws(Map3DSceneCancelled) {
        func checkCancelled() throws(Map3DSceneCancelled) {
            if isCancelled() { throw Map3DSceneCancelled() }
        }
        try checkCancelled()
        (originX, originY) = (frame.originX, frame.originY)
        region = wholeRegion ?? frame.region
        self.footprintTiles = footprintTiles
        // Where the world lies on the Earth, worked out once for every
        // layer below (MAP3D-ASSEMBLY-TIDY); `nil` on a map not of the
        // real world.
        let worldFrame = RealWorldFrame(world: world)

        var builder = Builder(originX: originX, originY: originY, region: frame.region, world: world, heights: heights)
        signSheet = builder.look.buildings.signs
        builder.detail = detail
        builder.detailAhead = detailAhead
        // Decision 1057: the whole map's water, for its level.
        builder.state.water.grid = water
        // Decision 1095 (FUSE-LINE-ERA): vintage-styled track edges.
        builder.state.track.vintageEdges = vintageEdges
        builder.state.platforms.lineColours = lineBands?.colours ?? [:]
        builder.studyRegion = studies
        builder.state.facades.buildsFacades = facades
        // Decision 876: a part of a scene, built with the scene's track
        // cover, with what the scene's builds worked out before it.
        if let trackCover { builder.shared = trackCover.shared }
        // Decision 811: the land cover round the region, for the ground
        // and the forests' trees.
        if let landCover, let worldFrame { builder.readLandCover(landCover, frame: worldFrame) }
        builder.time("read the land cover")
        try checkCancelled()
        // Decision 732: Hong Kong's streets on its map.
        builder.streetLife.region = builder.look.streets
        builder.state.streets.taipeiOutline = Map3DStreetScooters.taipei(in: worldFrame, region: builder.look.streets)
        // Decision 2336: Japan's two maps told apart as the credits do
        // (decision 2065), and Finland's summer by the game's date.
        builder.state.streets.kyushu = world.geoAnchor.map { Map3DTrafficArea.isKyushu($0, region: builder.look.streets) } ?? false
        let day = GameDate.floorDivide(world.clock.now.seconds, GameTime.secondsPerDay)
        builder.state.streets.summer = builder.look.streets == .finland && Map3DTrafficArea.isFinnishSummer(month: GameDate(day: day).month)
        // Decision 1176: the surveyed levels the roads' beds aim at.
        if let grid = heights?.streetLevels, let worldFrame {
            builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: worldFrame, originX: originX, originY: originY)
        }
        let snapshot = snapshot ?? world.railwaySnapshot()
        // Decision 1057: a runway's cells are no water's.
        if baseMap != nil, let worldFrame, let fields = noBuild?.airfields { builder.keepRunwaysDry(fields, frame: worldFrame, under: snapshot) }
        // Decision 2022: nor a surveyed level site's.
        if baseMap != nil, let worldFrame { builder.keepLevelledSitesDry(frame: worldFrame, under: snapshot) }
        // Decision 737: the ground levelled before anything is laid on it.
        builder.levelGround(under: snapshot)
        // Decision 1056: the airfields' ground at their runways' planes.
        if baseMap != nil, let worldFrame, let fields = noBuild?.airfields { builder.fixAirfields(fields, frame: worldFrame, under: snapshot) }
        // Decision 1110 (continued): a park's ground level from fence to fence.
        if baseMap != nil, let worldFrame { builder.fixLevelledSites(frame: worldFrame, under: snapshot) }
        builder.time("level the ground under the track")
        try checkCancelled()
        // Decision 234: on a real-world map, the base map's water, cover
        // and roads; the ground's own water then gives way to its finer
        // shores.
        var real: Map3DBaseMap?
        if let baseMap, let frame = worldFrame {
            real = Map3DBaseMap(tiles: baseMap, frame: frame, region: builder.region, originX: originX, originY: originY,
                                names: builder.look.streets.hasStreetNameSigns)
            // BRIDGE-LANDMARK-DECK: a landmark bridge's road on its own
            // deck, not the map's bridge too.
            // Decision 2162: and a railway bridge's, where the track is on it.
            _ = builder.railDecks(snapshot, frame: frame)
            real = real?.leavingOut(builder.landmarkDecks(frame: frame))
            // Decision 2236: Sky Gate Bridge R's two carriageways on its deck.
            if let deck = builder.skyGateDeck { real = real?.carried(on: deck) }
            // Decision 1110 (continued): a park's back lanes are its models' paths.
            real = real?.leavingOutServiceRoads(within: builder.levelledSiteSquares(frame: frame))
            // Decision 2328: and a shrine's approach its model's, up its steps.
            real = real?.cuttingServiceRoads(at: builder.surveyedPaths(frame: frame))
            // Decision 2022: a pond on under the island a landmark brings.
            real = real?.runningLakes(under: builder.levelledSiteIslands(frame: frame))
            // Decision 834: the motorways held to their grade, their
            // cuttings cut out of the ground laid next.
            builder.state.roadGrade = builder.gradeMotorways(of: real!)
            // Decision 385: the city's low homes and shops along the real
            // roads, and none on the land OpenStreetMap keeps clear.
            builder.state.roadside.streetFrontage = true
            if let noBuild { builder.prepareNoBuild(noBuild, frame: frame) }
        }
        builder.time("read the base map")
        try checkCancelled()
        let airfields = real == nil ? nil : noBuild?.airfields
        // Decision 359 (續): the whole network's, so a chunk built apart
        // lays a bore beside another as the whole scene does; decision 375:
        // first, as its trenches are cut out of the ground and what lies
        // on it.
        builder.trackCover = trackCover ?? Map3DTrackCover(snapshot, builder: &builder)
        // Decision 876 (later): once for the scene and the blocks built with its
        // track cover, not again for each block.
        // Decision 1060: none beside a high-speed station's through tracks.
        let stopping = Map3DStoppingTracks(world: world)
        builder.state.underground.undergroundStations = builder.shared.undergroundStations(of: snapshot, originX: originX, originY: originY, stopping: stopping) {
            Map3DUndergroundStations(snapshot, point: builder.point, cover: builder.trackCover, stopping: stopping)
        }
        builder.planUndergroundExits(snapshot, frame: worldFrame)
        // Decision 1987: a hillside landmark's terraces, cut out of the
        // ground before it is laid.
        builder.planLandmarkTerraces(snapshot, frame: worldFrame)
        // Decision 2579: and out of Hong Kong's slopes and footbridges.
        if heights?.footbridges != nil || heights?.slopes != nil { builder.planHongKongClearings(snapshot, frame: worldFrame) }
        // Decision 2041: a pond of theirs lower than the map's lake.
        real = real?.sinkingLakes(in: builder.state.terraces.ponds)
        builder.time("track cover")
        try checkCancelled()
        // Decision 2608: the buildings read once, for the roads' cuttings here
        // and to be laid below, which leaves out those off the region itself.
        var readFootprints: Map3DFootprints?
        if let real {
            if let worldFrame, let tiles = footprintTiles {
                let expand = Map3DRoadBed.reach * Double(WorldCoordinate.unitsPerMetre)
                let fpRegion = WorldRegion(minX: builder.region.minX - expand, minY: builder.region.minY - expand,
                                           maxX: builder.region.maxX + expand, maxY: builder.region.maxY + expand)
                let read = Map3DFootprints(tiles: tiles, frame: worldFrame, region: fpRegion)
                builder.prepareRoadCutBuildings(read.buildings)
                readFootprints = read
            }
            builder.state.roadBed = builder.roadBed(of: real)
            builder.suppressEmbeddedTrenchesOnRoads()
            builder.time("road profiles")
        }
        // Decision 238: the city twice, in full and simplified for afar.
        let city = skyline ?? CitySkyline(world: world)
        // Decision 720: the ground under the city's lots in their colours,
        // plain where the player's track runs.
        builder.addGround(water: real == nil, lots: city, clearOf: builder.trackCells(snapshot))
        builder.mark("ground")
        drawnGround = builder.groundGrid()
        builder.time("ground grid")
        try checkCancelled()
        // Decision 2489: capture road street-life segments on whole streaming
        // scenes (never on per-block builds) so incremental rebuilds can
        // re-evaluate only the roads touching rebuilt chunks.
        // Decision 2608: a whole scene that keeps only its own chunks too.
        builder.state.streets.recordsRoadSources = (keepingChunks == nil || wholeRegion != nil) && Map3DStreaming.streams(world)
        let taken = real.map { builder.addBaseMap($0) } ?? Builder.TakenGround()
        builder.finishStreetLifeBatch(isOwnRoads: false)
        updatingRoadLife?(&builder, false)
        builder.time("base map")
        try checkCancelled()
        // Decision 438: the player's own roads, which the base map has not.
        if real != nil {
            builder.addOwnRoads(baseMap: baseMap, frame: worldFrame)
            builder.finishStreetLifeBatch(isOwnRoads: true)
            updatingRoadLife?(&builder, true)
        }
        // Decision 2360: what the roads' cuttings leave open beside buildings
        // and at their ends.
        // Decision 2608: timed on its own.
        builder.mark("own roads")
        if real != nil { builder.addRoadCutFaces() }
        builder.mark("road cut faces")
        // Decision 699: the airports' runways, taxiways and aprons, over
        // the base map's ground and roads.
        var runways = Set<ChunkKey>()
        if let airfields, let worldFrame { runways = builder.addAirfields(airfields, frame: worldFrame) }
        builder.mark("airfields")
        // Decision 2162: the track on a landmark's deck, asked before it is
        // laid.
        if let worldFrame { _ = builder.railDecks(snapshot, frame: worldFrame) }
        let cleared = builder.addTrack(snapshot)
        builder.addTrenches()
        if let lineBands { builder.addLineBands(lineBands, snapshot: snapshot) }
        builder.addPortals(snapshot)
        self.trackCover = builder.trackCover
        // Decision 339: the real lines' track, clear of the player's, and
        // their trains on it.
        // Decision 1035: their viaducts are scenery, with no shops under them.
        builder.state.elevated.viaducts.owned = false
        realTrains = Self.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.elevated.viaducts.owned = true
        builder.mark("real railways")
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        // Decision 1200: laid after `realTrackLines` so station landmarks with
        // `suppressesPlatforms != .none` evaluate clearance against real lines
        // before deciding whether to suppress generic platforms.
        builder.addPlatforms(snapshot, frame: worldFrame)
        // (Decision 2608: those past a whole scene's own chunks come with the
        // chunks built there, decision 1325.)
        platformGuides = Dictionary(grouping: builder.state.platforms.guides.filter { guide in
            wholeRegion == nil || keepingChunks?.contains(builder.key(of: guide.middle)) ?? true
        }, by: \.station)
        builder.mark("the player's track and platforms")
        try checkCancelled()
        // Decision 941 (later): the real map's roads crossing the track on
        // the level, the player's and the real lines', at level crossings.
        if real != nil { builder.addRealLevelCrossings() }
        // Decision 370: Taipei 101 and Taipei Main Station, clear of the
        // track; on ground no real building, temple, scene or city lot
        // takes.
        let landmarks = worldFrame.map { builder.addTaipeiLandmarks(frame: $0) } ?? [:]
        // Decision 1998: 美麗島's four glass entrances, a landmark with or
        // without a line there; before the stations, which lay none again.
        if let worldFrame { builder.addFormosaEntrances(frame: worldFrame) }
        // Decision 791: Hong Kong's landmark towers, clear of the track.
        // Decision 1020: the station landmarks over the track that runs
        // through them.
        if let worldFrame { builder.addHongKongLandmarks(frame: worldFrame, snapshot: snapshot) }
        // Decision 581, later: the locomotives in the Changhua Roundhouse.
        if let worldFrame { builder.addRoundhouseStock(frame: worldFrame) }
        // Decision 1109: and Ocean Park's cable car between its two
        // stations, where both stand.
        oceanParkCableway = builder.addOceanParkCableway(frame: worldFrame)
        // Decision 879: the earlier Sun Moon Lake's pier, boats, temple
        // and pavilion, where the real ones stand.
        if let worldFrame { builder.addSunMoonLandmarks(frame: worldFrame) }
        // Decision 1033: 西螺大橋 and 大樹舊鐵橋, span by span.
        if let worldFrame { builder.addTrussBridges(frame: worldFrame) }
        // Decision 2236: Sky Gate Bridge R, joint by joint.
        if let worldFrame { builder.addSkyGateBridge(frame: worldFrame) }
        // Decision 869: the suspension bridges' towers and cables.
        builder.addSuspensionBridges()
        // Decision 625: the real stations' exterior studies, as landmarks,
        // cut clear of the track.
        let exteriors = worldFrame.map { builder.addStationExteriors(snapshot, frame: $0) } ?? [:]
        let landmarkCells = landmarks.values.reduce(into: Set<ChunkKey>()) { $0.formUnion($1) }
            .union(exteriors.values.reduce(into: Set<ChunkKey>()) { $0.formUnion($1) })
        // Decision 321: the stations' canopies and buildings from the
        // station kit, a plaza where a building stands; Taipei's and
        // Kaohsiung's are the landmarks, where they stand (decision 370,
        // KAOHSIUNG-KIT-OVERLAP).
        // Decision 699: nor does a building stand on a runway.
        let drawnElsewhere = Set(landmarks.keys.compactMap(\.stationKitProfile))
        let stationCells = builder.addStations(snapshot, frame: worldFrame, shops: false,
                                               drawnElsewhere: drawnElsewhere)
        // Decision 407 & 1068: the viaducts, each pair of tracks on its piers
        // (after stations so elevated stations omit inner piers and add end piers).
        builder.addViaducts()
        builder.mark("viaducts")
        try checkCancelled()
        // Decision 1463: Hong Kong's man-made slopes, their retaining walls
        // clear of the roads' own (decision 1182), and its footbridges,
        // clear of the track, where its pack has them.
        if real != nil, let worldFrame, heights?.footbridges != nil || heights?.slopes != nil {
            builder.addHongKongWalkways(footbridges: heights?.footbridges, slopes: heights?.slopes, frame: worldFrame)
            builder.mark("Hong Kong footbridges and slopes")
        }
        let stations = cleared.union(stationCells).union(runways)
        // MRT-SHELL-CLEAR-OUTLINE: the real buildings are cleared by the
        // runways and what has no outline of its own; the track and the
        // stations' buildings leave out only those they overlap
        // (``onTrack(_:)``, ``underRailway(_:)``). Their cells still
        // keep no city lot.
        let realClear = stationCells.subtracting(builder.state.stations.outlineOnlyCells).union(runways)
        // What the track, the stations, the runways and the landmarks
        // take: no prop, bush or forest tree on it.
        let builtOn = stations.union(landmarkCells)
        builder.indexTrackOutline()
        // Decision 263: on a map not of the real world, seeded streets
        // between the lots, clear of the track and the platforms but where
        // they cross it, and of the stations' buildings.
        if real == nil, world.geoAnchor == nil { builder.addSeededStreets(city, clearOf: cleared) }
        builder.mark("landmarks and stations")
        try checkCancelled()
        seededStreets = SeededStreetPlan(edges: builder.state.streets.streetEdges)
        stationExteriors = builder.state.exteriors.stationExteriors
        // Decision 1035: the shops under the player's viaducts by its
        // elevated stations, clear of the streets now laid.
        builder.addViaductShops()
        // Decision 794: where the winter event's trees and lights go.
        builder.addWinterDecor(frame: worldFrame)
        winterLights = Map3DWinterLights(placements: builder.state.winter.winterDecor)
        // Decision 840: the Santa Claus village's reindeer, clear of its tree.
        builder.addReindeerHerd(frame: worldFrame)
        reindeerHerd = Map3DReindeerHerd(placements: builder.state.reindeer.reindeerHerd)
        // Decision 1110: the parts that turn of the landmarks stood.
        turningRides = Map3DTurningRides(placements: builder.state.turning.placements)
        freightYards = builder.state.freight.freightYardPlaces
        // Decision 1615: and the cutaway buildings beside the depots.
        cutawayFacilities = builder.state.stations.cutawayFacilities
        screenDoors = builder.shared.screenDoors(of: world)
        // Decision 326: the overhead line, its masts clear of the platforms;
        // on a real-world map, none along the real lines without one.
        if let railways, let worldFrame { builder.addRealLines(railways, frame: worldFrame) }
        builder.addOverheadLine()
        builder.mark("overhead line")
        try checkCancelled()
        // Decision 436: the platforms' small things, close up.
        // Decision 882: the second names on the platforms' name boards.
        if let railways, let worldFrame {
            builder.state.nameBoards.boardSecondNames = Builder.boardSecondNames(world, railways, worldFrame)
            builder.state.nameBoards.boardSigns = Builder.boardSigns(world, railways, worldFrame)
        }
        // Decision 936: the footbridges and underpass stairs, before the
        // platforms' small things, which stand clear of them.
        builder.addStationCrossings(snapshot)
        builder.addPlatformProps()
        // Decision 244: no street furniture where the track runs (nor
        // where a station's building or a landmark stands).
        // Decision 458: the conifers of the high woods, before the props
        // where the track, a station or a landmark is are taken away.
        builder.addConifers(clearOf: builder.state.realTrains.realTrackCells)
        builder.removeProps(on: builtOn)
        builder.removePropsOnLandmarks()
        // Decision 458: the bushes on the stations' plazas and the grass
        // beside the line.
        builder.addStationBushes()
        // Decision 1035: a dog and pigeons on some forecourts.
        builder.addStationAnimals()
        builder.addBushesBesideTrack(cleared.union(builder.state.realTrains.realTrackCells), clearOf: builtOn)
        // Decision 1202 (NATURE-WATERFOWL-GLB): mallard duck flocks and mute
        // swan families on unfrozen lakes, park ponds and sheltered harbor docks.
        builder.addWaterfowl(clearOf: cleared.union(builder.state.realTrains.realTrackCells).union(builtOn))
        builder.mark("trees, bushes and platform things")
        try checkCancelled()
        // Decision 229 續: the street lights' pools, seen at night.
        builder.addLampPools()
        builder.mark("street lights' pools")
        // Decision 239: on a real-world map, the real buildings round
        // Kaohsiung and Taichung Stations, and no city lot where they
        // stand.
        let frame = real == nil ? nil : worldFrame
        // The cells no real building is laid on, of the tiles' or the
        // footprints', and those no lot of the game's own city is.
        let clearOfReal = realClear.union(landmarkCells)
        // Decision 1998: nor on 美麗島's entrances.
        let clearOfCity = stations.union(builder.state.realTrains.realTrackCells).union(builder.formosaCells)
        // Decision 385: the airports' own buildings; decision 389: only
        // with no footprints, which have them.
        func addAirportBuildings() {
            if footprintTiles == nil, let noBuild, let frame { builder.addAirportBuildings(noBuild, frame: frame, clearOf: stations.union(landmarkCells)) }
        }
        var standing = landmarkCells
        // Decision 723: the cells of what is no building of the tiles' or
        // the footprints': the landmarks', then the temples', the kits'.
        var scenes = landmarkCells
        var footprints: Map3DFootprints?
        var beforeFootprints = Set<ChunkKey>(), cityTaken = Set<ChunkKey>(), thinlyBuilt = Set<ChunkKey>()
        // Decision 238: the city twice, in full and then simplified for
        // afar. MAP3D-NEAR-FAR-ONE-LOOP: both by the same calls with the
        // same arguments, each written once, so one is not changed
        // without the other. What stands in the full city alone (the
        // temples, the station hubs, the forests' trees) is laid in the
        // first pass, which also works out the cells both keep clear.
        // When `farBuildingsOnly` is set (fast high-speed rescue), skip the
        // expensive `.near` extrusion pass and run only `.far` instanced boxes
        // on real OSM footprints so the city skyline stays populated without
        // waiting for heavy `baseMap` or near polygon extrusions.
        if farBuildingsOnly, let worldFrame, let tiles = footprintTiles {
            footprints = readFootprints ?? Map3DFootprints(tiles: tiles, frame: worldFrame, region: builder.region)
            builder.state.lowRise.lowRise = Map3DLowRise(tiles: tiles, frame: worldFrame)
        }
        // Decision 2388: where a station's commerce brings the real
        // buildings to life.
        builder.planStationQuarters(snapshot)
        let targets: [Builder.Target] = farBuildingsOnly ? [.far] : [.near, .far]
        for target in targets {
            let full = target == .near
            builder.target = target
            if !full {
                // Decision 455: the city's boxes as instances: the lots',
                // the real buildings' on rectangles and their roofs'; the
                // other real outlines stay vertices.
                builder.instancingBoxes = instancingBoxes
                // Decision 709: each building left out from afar by its
                // own size.
                builder.sizesFar = true
            }
            let tileCells = frame.map { builder.addRealBuildings(cityTiles, frame: $0, clearOf: clearOfReal) } ?? []
            builder.mark("real buildings (city tiles)")
            if full {
                standing.formUnion(tileCells)
                addAirportBuildings()
                // Decision 331: the real temples, on no station or real
                // building.
                if let temples, let worldFrame {
                    let cells = builder.addTemples(temples, frame: worldFrame, clearOf: stations.union(standing))
                    standing.formUnion(cells)
                    scenes.formUnion(cells)
                    builder.target = .near
                }
                builder.mark("temples")
                // Decision 1891: the raised concourse and its bridge beside
                // the big stations expanded to a hall.
                let hubs = builder.addStationHubKit(snapshot, clearOf: standing)
                standing.formUnion(hubs)
                scenes.formUnion(hubs)
                builder.mark("station hubs")
                builder.target = .near
                // Decision 389: the footprints' buildings, on no station,
                // landmark, real building or temple; no city
                // lot on them.
                if let frame, let tiles = footprintTiles {
                    footprints = readFootprints ?? Map3DFootprints(tiles: tiles, frame: frame, region: builder.region)
                    // Decision 707: the game's own houses no taller than these.
                    builder.state.lowRise.lowRise = Map3DLowRise(tiles: tiles, frame: frame)
                }
                beforeFootprints = standing
                builder.time("read the footprints")
            }
            if let footprints {
                let cells = builder.addFootprints(footprints, clearOf: clearOfReal, takenBy: beforeFootprints)
                if full || farBuildingsOnly { standing.formUnion(cells) }
            }
            builder.mark("real buildings (footprints)")
            try checkCancelled()
            if full {
                // Decision 723: the cells the real buildings cover little
                // of, which the houses along the roads are laid on, between
                // them.
                thinlyBuilt = builder.thinlyBuilt(but: scenes.union(taken.whole))
                cityTaken = taken.whole.union(standing)
            } else {
                if farBuildingsOnly {
                    cityTaken = taken.whole.union(standing)
                }
                // After the footprints here, as before: no scene has both,
                // and what each layer added (decision 709) stays as it was.
                addAirportBuildings()
            }
            builder.addCity(city, clearOf: clearOfCity, takenBy: cityTaken, besideRoads: taken.byRoads, thinlyBuilt: thinlyBuilt)
            builder.mark("the game's own city")
            try checkCancelled()
            if full {
                // Decision 811: the land cover's forests' trees, on nothing
                // built.
                builder.addWildTrees(clearOf: builtOn.union(standing).union(taken.whole).union(builder.state.realTrains.realTrackCells))
                builder.mark("forest trees")
            }
        }
        builder.sizesFar = false
        builder.instancingBoxes = false
        builder.target = .base
        builder.addPlacedBuildings()
        builder.mark("the player's buildings")
        try checkCancelled()
        // Decision 1210: retain pre-clearance spots before clipping drops
        // ground/truncated segments so incremental rebuilds stay reversible.
        unclippedStreetLifeSpots = builder.streetLife.spots
        // Decision 2061: the trees over a landmark's ravine down on its
        // slopes.
        builder.seatPropsOnTerraceBeds()
        // Decision 1210: final railway structure-gauge clearance pass over
        // vegetation props and pedestrian / platform crowd spots.
        builder.clearPropsAndStreetLifeOffTracks()
        // Decision 1787: optional Taiwan multi-tier road LOD overlay from
        // `mappack-taiwan-plus`; zero-cost no-op when disabled, absent, or
        // outside Taiwan.
        if let worldFrame, RoadsOffer.isTaiwanBaseMap(at: worldFrame.anchor), TaiwanOverlayPackStore.hasActiveRoadLOD {
            let report = builder.addTaiwanRoadLODOverlay(frame: worldFrame)
            if report.trianglesEmitted > 0 { builder.mark("taiwan road LOD overlay") }
        }
        // Decision 1356: the field edges, only when asked, last of all, so
        // the ground, track and city have the budget first.
        if let fieldEdgeRequest {
            let result = builder.addFieldEdges(fieldEdgeRequest)
            fieldEdges = result
            if !result.batches.isEmpty { builder.mark("field edges") }
        }
        layers = builder.layers
        hongKongWalkways = builder.state.hongKongWalkways

        chunks = builder.takeChunks(keeping: keepingChunks)
        builder.time("chunks")
        steps = builder.steps
        streetLife = builder.streetLife
        streetLifeRoadBatches = builder.state.streets.roadBatches
        levelCrossings = builder.state.streets.crossings
    }
}
