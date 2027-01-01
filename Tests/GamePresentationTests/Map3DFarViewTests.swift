import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 709: what the 3D map draws seen from its farthest.
final class Map3DFarViewTests: XCTestCase {
    static let resources = Map3DRealTrainsTests.resources

    /// What the app builds a whole-Taiwan game's 3D map from: every file
    /// it passes (``Map3DChunkSource`` in the app).
    struct Source: Sendable {
        let world: GameWorld
        let snapshot: RailwaySnapshot
        let skyline: CitySkyline
        let tiles: BaseMapTiles
        let city: [CityTileArea]
        let footprints: FootprintTiles
        let heights: HeightGrid
        let bands: Map3DLineBands
        let temples: RealTemples
        let noBuild: RealNoBuildLand?
        let landCover: LandCoverGrid
        let water: WaterGrid
        let frame: RealWorldFrame

        init() throws {
            var world = GameWorld.newWholeTaiwanGame()
            frame = try XCTUnwrap(RealWorldFrame(world: world))
            // Decision 2327: on its real ground, as the app begins it: on
            // flat ground no road is cut in or filled, nor walled.
            try world.mapGround()
            world.setAirports(AirportCatalog.airports(in: frame, bounds: world.bounds))
            self.world = world
            snapshot = world.railwaySnapshot()
            skyline = CitySkyline(world: world)
            let base = resources.appendingPathComponent("BaseMap")
            tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
            city = CityTileArea.areas(in: base.appendingPathComponent("city"))
            footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
            heights = try HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
            bands = Map3DLineBands(world: world, palette: .standard)
            temples = try RealTemples(data: Data(contentsOf: base.appendingPathComponent("taiwan_temples.json")))
            var land = try? RealNoBuildLand(data: RealWorldDataLoadTests.file("taiwan_no_build", "json"))
            land?.airfields = try RealAirfields(data: Data(contentsOf: base.appendingPathComponent("taiwan_airfields.json")))
            noBuild = land
            landCover = try LandCoverGrid(data: RealWorldDataLoadTests.file("taiwan_landcover", "dat"))
            water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
        }

        func scene(latitude: Double, longitude: Double) -> Map3DScene {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            return Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: (at.x, at.y), baseMap: tiles, cityTiles: city,
                              footprints: footprints, heights: heights, landCover: landCover, lineBands: bands,
                              railways: Map3DRealTrainsTests.railways, temples: temples, noBuild: noBuild, water: water)
        }

        func chunks(_ keys: [Map3DStreaming.Key], of grid: Map3DStreaming, scene: Map3DScene, detail: Map3DPoint) -> [Map3DScene.Chunk] {
            Map3DScene.chunks(keys, of: grid, world: world, snapshot: snapshot, skyline: skyline, baseMap: tiles, cityTiles: city,
                              footprints: footprints, heights: heights, landCover: landCover, lineBands: bands,
                              railways: Map3DRealTrainsTests.railways, temples: temples, noBuild: noBuild, water: water,
                              trackCover: scene.trackCover, detail: detail)
        }
    }

    // MARK: - Side by side (decision 2513)

    /// Work done off the test's thread on at most four threads of its own,
    /// in the order it was given but what a test waits for next. For this
    /// class and the other three of decision 2513, each with one of its own.
    /// A job is given only values and never asks for another's result.
    final class Crew: @unchecked Sendable {
        /// As many as a CI runner has cores.
        static let most = 4

        final class Job<Value>: @unchecked Sendable {
            private let crew: Crew
            fileprivate var result: Result<Value, any Error>?

            fileprivate init(_ crew: Crew) { self.crew = crew }

            /// What it made, waited for. It keeps it as long as it is kept.
            func get() throws -> Value { try crew.wait(for: self) }
        }

        private let state = NSCondition()
        private var waiting: [(job: ObjectIdentifier, run: () -> Void)] = []
        private var working = 0, ended = false

        /// `work`'s job, begun as soon as a thread is free. Long work asks
        /// what it is handed whether it is still wanted.
        func job<Value>(_ work: @escaping @Sendable (_ isCancelled: () -> Bool) throws -> Value) -> Job<Value> {
            let job = Job<Value>(self)
            state.withLock {
                waiting.append((ObjectIdentifier(job), { [self] in
                    let result = Result { try work { [self] in state.withLock { ended } } }
                    state.withLock {
                        job.result = result
                        state.broadcast()
                    }
                }))
                guard working < Self.most else { return }
                working += 1
                let thread = Thread { [self] in
                    while let run = next() { run() }
                }
                // What a debug build's steps take: a queue's threads have
                // half a megabyte.
                thread.stackSize = 16 << 20
                #if os(macOS)
                thread.qualityOfService = .userInitiated
                #endif
                thread.start()
            }
            return job
        }

        private func next() -> (() -> Void)? {
            state.withLock {
                guard !waiting.isEmpty else {
                    working -= 1
                    state.broadcast()
                    return nil
                }
                return waiting.removeFirst().run
            }
        }

        private func wait<Value>(for job: Job<Value>) throws -> Value {
            try state.withLock {
                if let at = waiting.firstIndex(where: { $0.job == ObjectIdentifier(job) }) { waiting.insert(waiting.remove(at: at), at: 0) }
                while job.result == nil {
                    if ended, working == 0 { throw CancellationError() }
                    state.wait()
                }
                return try job.result!.get()
            }
        }

        /// Nothing more is begun, what is being done is told so, and every
        /// thread is waited for.
        func end() {
            state.withLock {
                ended = true
                waiting = []
                while working > 0 { state.wait() }
            }
        }
    }

    // MARK: - Made once for the class (decision 2435)

    /// The cities whose farthest view is held to the budget.
    enum City: CaseIterable {
        case taichung, taipei

        var place: (latitude: Double, longitude: Double) {
            switch self {
            case .taipei: (25.0478, 121.5170)
            case .taichung: (24.1372, 120.6869)
            }
        }
    }

    /// The whole-Taiwan game every test here looks at: its ground and
    /// files, opened once and only read.
    nonisolated(unsafe) private static var opened: Source?
    nonisolated(unsafe) private static var crew: Crew?
    /// The cities' scenes not yet asked for, in the strips they are built in.
    nonisolated(unsafe) private static var strips: [City: [Crew.Job<[Map3DScene.Chunk]>]] = [:]
    /// Decision 2526: and the cities' abroad.
    nonisolated(unsafe) private static var crewAbroad: Crew?
    nonisolated(unsafe) private static var abroad: [Abroad: Crew.Job<[Map3DScene.Chunk]>] = [:]

    private static func source() throws -> Source {
        if let opened { return opened }
        let source = try Source()
        opened = source
        return source
    }

    /// How many strips a city's scene is built in.
    private static let stripsACity = 4

    /// Of the temples in the scene of `region`, those it lays whatever it
    /// must leave out: the nearest its middle, up to the most triangles a
    /// scene's temples may have (``Map3DScene/Builder/addTemples(_:frame:clearOf:models:animals:)``).
    /// A strip has as many triangles for its own temples alone, and would
    /// lay ones the scene has not, in place of houses, which draw more.
    private static func temples(_ source: Source, in region: WorldRegion) -> RealTemples {
        let middle = (x: (region.minX + region.maxX) / 2, y: (region.minY + region.maxY) / 2)
        let near = source.temples.temples.compactMap { temple -> (temple: RealTemples.Temple, distance: Double)? in
            let at = source.frame.worldPosition(latitude: temple.latitude, longitude: temple.longitude)
            guard at.x >= region.minX, at.x <= region.maxX, at.y >= region.minY, at.y <= region.maxY else { return nil }
            return (temple, ((at.x - middle.x) * (at.x - middle.x) + (at.y - middle.y) * (at.y - middle.y)).squareRoot())
        }.sorted { ($0.distance, $1.temple.size) < ($1.distance, $0.temple.size) }
        var triangles = 0
        return RealTemples(temples: near.prefix { temple, _ in
            triangles += (Map3DScene.Builder.templeModels[temple.size]?.triangles ?? 0) + Map3DScene.Builder.templePlinthTriangles
            return triangles <= Map3DScene.Builder.templeTriangles
        }.map(\.temple))
    }

    /// The chunks of ``farthest(_:latitude:longitude:)`` round `city`, built
    /// in strips from west to east on `crew`: each as the app builds a block
    /// of chunks apart (``Map3DScene/chunks(_:of:world:snapshot:skyline:baseMap:cityTiles:footprints:heights:landCover:lineBands:railways:temples:noBuild:water:trackCover:detail:detailAhead:facades:vintageEdges:farBuildingsOnly:)``),
    /// with its apron, but nowhere past the scene's own edge, where the
    /// scene's chunks end too.
    private static func strips(of city: City, _ source: Source, on crew: Crew) -> [Crew.Job<[Map3DScene.Chunk]>] {
        let frame = view(source, latitude: city.place.latitude, longitude: city.place.longitude).frame
        let side = Double(Map3DScene.chunkSize) * Double(WorldCoordinate.unitsPerMetre)
        func cells(_ low: Double, _ high: Double, from origin: Double) -> Range<Int> {
            Int(((low - origin) / side).rounded(.down))..<Int(((high - origin) / side).rounded(.up))
        }
        let columns = cells(frame.region.minX, frame.region.maxX, from: frame.originX), rows = cells(frame.region.minY, frame.region.maxY, from: frame.originY)
        let apron = Map3DStreaming.apron * Double(WorldCoordinate.unitsPerMetre), temples = temples(source, in: frame.region)
        return (0..<stripsACity).map { strip in
            let mine = columns.lowerBound + columns.count * strip / stripsACity..<columns.lowerBound + columns.count * (strip + 1) / stripsACity
            let region = WorldRegion(minX: max(frame.region.minX, frame.originX + Double(mine.lowerBound) * side - apron), minY: frame.region.minY,
                                     maxX: min(frame.region.maxX, frame.originX + Double(mine.upperBound) * side + apron), maxY: frame.region.maxY)
            // At the scene's edge, what stands on it and reaches over it too,
            // however far.
            let beyond = 32
            let kept = mine.lowerBound - (strip == 0 ? beyond : 0)..<mine.upperBound + (strip == stripsACity - 1 ? beyond : 0)
            let keeping = Set(kept.flatMap { column in (rows.lowerBound - beyond..<rows.upperBound + beyond).map { Map3DScene.ChunkKey(column: column, row: $0) } })
            return crew.job { isCancelled in
                try scene(source, (region, frame.originX, frame.originY), of: frame.region, keeping: keeping, temples: temples, isCancelled: isCancelled).chunks
            }
        }
    }

    /// Everything the farthest view can hold round `city`
    /// (``farthest(_:latitude:longitude:)``): its chunks, let go of here.
    /// The first ask starts both cities.
    private static func chunks(of city: City) throws -> [Map3DScene.Chunk] {
        let source = try Self.source()
        if crew == nil {
            let crew = Crew()
            for city in City.allCases { strips[city] = strips(of: city, source, on: crew) }
            self.crew = crew
        }
        guard let crew else { return [] }
        let jobs = strips.removeValue(forKey: city) ?? strips(of: city, source, on: crew)
        return try jobs.flatMap { try $0.get() }
    }

    // MARK: - Cities abroad (decision 2526)

    /// The cities abroad whose far view was over the budget, each with
    /// where a search of the whole city every 128 m found it heaviest
    /// (Osaka over two places, for its nearer levels and the next). Only
    /// what that level's end sees round the place is built: an eighth of a
    /// ``City``, and together no more than one.
    enum Abroad: CaseIterable {
        case fukuoka, kobe, kyoto, kumamoto, osaka, osakaEast, hongKong

        var map: OverseasMap {
            switch self {
            case .fukuoka, .kumamoto: .fukuoka
            case .kobe, .kyoto, .osaka, .osakaEast: .kansai
            case .hongKong: .hongKong
            }
        }

        /// Its middle; how far south of it, in metres, its scene's is
        /// (Osaka's own search ends short of its densest wards); and from
        /// there the place, and the level.
        var heaviest: (latitude: Double, longitude: Double, south: Double, target: Map3DPoint, level: Int) {
            switch self {
            case .fukuoka: (33.5906, 130.3989, 0, Map3DPoint(-3_712, 0, 2_560), 4)
            case .kobe: (34.6946, 135.1956, 0, Map3DPoint(6_016, 0, -3_072), 4)
            case .kyoto: (34.9858, 135.7588, 0, Map3DPoint(-640, 0, -1_536), 4)
            case .kumamoto: (32.8031, 130.7079, 0, Map3DPoint(2_432, 0, 1_536), 4)
            case .osaka: (34.7025, 135.4959, 4_500, Map3DPoint(1_408, 0, 2_560), 4)
            case .osakaEast: (34.7025, 135.4959, 4_500, Map3DPoint(4_736, 0, 256), 6)
            case .hongKong: (22.3193, 114.1694, 0, Map3DPoint(1_536, 0, -1_152), 5)
            }
        }

        /// How far each way of its heaviest place its scene is built, metres.
        var half: (x: Float, z: Float) {
            let seen = Map3DCamera(target: .zero, distance: end(of: heaviest.level), viewport: (874, 402)).metresPerPoint
            return (seen * 874 / 2 + Map3DScene.chunkSize, seen * 402 / 2 + Map3DScene.chunkSize)
        }
    }

    /// A game on a map abroad, as the app builds its 3D map: only read.
    private struct SourceAbroad: Sendable {
        let world: GameWorld, ground: OverseasGround, railways: RealRailways?
        let tiles: BaseMapTiles, footprints: FootprintTiles, noBuild: RealNoBuildLand?

        init(_ map: OverseasMap) throws {
            @Sendable func file(_ path: String) throws -> Data { try Data(contentsOf: resources.appendingPathComponent(path), options: .alwaysMapped) }
            let pack = MapPack(root: resources.appendingPathComponent("MapPacks").appendingPathComponent(map.packFolder))
            ground = try OverseasGround(city: map, pack: pack)
            var world = GameWorld.newOverseasGame(ground)
            try world.mapGround()
            self.world = world
            railways = RealRailways.load(overseas: [map], pack: { _ in pack }) { name, ext in try file("RealRailways/\(name).\(ext)") }.railways
            tiles = try BaseMapTiles(data: file("BaseMap/taiwan.pmtiles"), cities: ground.baseMaps)
            footprints = try FootprintTiles(data: file("BaseMap/taiwan_buildings.pmtiles"),
                                            cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) })
            var land = try? RealNoBuildLand(data: file("RealWorld/taiwan_no_build.json"))
            land?.airfields = try RealAirfields(data: file("BaseMap/taiwan_airfields.json"))
            noBuild = land
        }

        /// The chunks round `city`'s heaviest place, all simplified, each
        /// where the scene round the city's middle has it.
        func chunks(round city: Abroad, isCancelled: () -> Bool) throws -> [Map3DScene.Chunk] {
            let metre = Double(WorldCoordinate.unitsPerMetre), (latitude, longitude, south, target, _) = city.heaviest
            guard let at = RealWorldFrame(world: world)?.worldPosition(latitude: latitude, longitude: longitude) else { return [] }
            let origin = (x: at.x.rounded(), y: (at.y + south * metre).rounded()), half = city.half
            let region = WorldRegion(minX: origin.x + Double(target.x - half.x) * metre, minY: origin.y + Double(target.z - half.z) * metre,
                                     maxX: origin.x + Double(target.x + half.x) * metre, maxY: origin.y + Double(target.z + half.z) * metre)
            return try Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: (region, origin.x, origin.y),
                                  baseMap: tiles, cityTiles: [], footprints: footprints, heights: ground.heights, landCover: ground.landCover,
                                  lineBands: Map3DLineBands(world: world, palette: .standard), railways: railways, temples: nil, noBuild: noBuild,
                                  water: ground.water, detail: Map3DPoint(1e7, 0, 1e7), isCancelled: isCancelled).chunks
        }
    }

    /// Every city abroad's job, on the class's crew, its maps opened first.
    private static func startAbroad() throws {
        guard abroad.isEmpty else { return }
        // (Not ``chunks(of:)``'s crew, whose being there says the cities at
        // home have been begun.)
        let crew = Self.crewAbroad ?? Crew()
        crewAbroad = crew
        let maps = Dictionary(grouping: Abroad.allCases, by: \.map).map { map, cities in (cities, crew.job { _ in try SourceAbroad(map) }) }
        for (cities, job) in maps {
            let source = try job.get()
            for city in cities { abroad[city] = crew.job { isCancelled in try source.chunks(round: city, isCancelled: isCancelled) } }
        }
    }

    /// Nothing of it stays for the classes after this one: a scene no
    /// test asked for (one test run alone) stops being built, and is waited
    /// for to its next layer.
    override class func tearDown() {
        crew?.end()
        crew = nil
        strips = [:]
        crewAbroad?.end()
        crewAbroad = nil
        abroad = [:]
        opened = nil
        MainActor.assumeIsolated { GameSession.letWaitingRunsAheadEnd() }
        super.tearDown()
    }

    /// The chunks the app holds (``Map3DChunkStreamer`` in the app): the
    /// scene's, and those its window (decision 358) builds and lets go as
    /// the camera's target moves.
    struct Held {
        let source: Source
        let scene: Map3DScene
        var window: Map3DStreaming.Window
        var chunks: [Map3DStreaming.Key: Map3DScene.Chunk]
        var seconds = 0.0

        init(_ source: Source, latitude: Double, longitude: Double) {
            self.source = source
            scene = source.scene(latitude: latitude, longitude: longitude)
            window = Map3DStreaming.Window(scene: scene, map: WorldRegion(bounds: source.world.bounds))
            chunks = Dictionary(uniqueKeysWithValues: scene.chunks.map { (Map3DStreaming.Key(column: $0.column, row: $0.row), $0) })
        }

        /// The target at `target` for `time` seconds, every block the
        /// window asks for built at once.
        mutating func hold(_ target: Map3DPoint, for time: Double = 0) {
            let end = seconds + time
            var idle = 0
            while seconds <= end || idle < 2 {
                let (drop, build) = window.step(target: target, at: seconds)
                for key in drop { chunks[key] = nil }
                if !build.isEmpty {
                    for chunk in source.chunks(build, of: window.grid, scene: scene, detail: window.buildingAround) {
                        chunks[Map3DStreaming.Key(column: chunk.column, row: chunk.row)] = chunk
                    }
                    _ = window.finished(build, generation: window.generation)
                    idle = 0
                } else {
                    idle += 1
                }
                seconds += Map3DStreaming.interval
            }
        }
    }

    /// Everything the farthest view can hold round (`latitude`,
    /// `longitude`), as the window builds it far from where the camera
    /// looks (simplified, decision 368): the ground a phone on its side
    /// sees from ``Map3DCamera/farthest``, and a chunk round it. More than
    /// any game holds at once (the window keeps some 4 km round the
    /// camera and the strip ahead of its motion, the scene up to 12 km
    /// across), so no game draws more from there.
    static func farthest(_ source: Source, latitude: Double, longitude: Double) throws -> (scene: Map3DScene, camera: Map3DCamera) {
        let (camera, frame) = view(source, latitude: latitude, longitude: longitude)
        return (try scene(source, frame), camera)
    }

    private typealias Frame = (region: WorldRegion, originX: Double, originY: Double)

    /// That camera, and the ground it sees with a chunk round it.
    private static func view(_ source: Source, latitude: Double, longitude: Double) -> (camera: Map3DCamera, frame: Frame) {
        let camera = Map3DCamera(target: .zero, distance: Map3DCamera.farthest, viewport: (874, 402))
        let wide = Double(camera.metresPerPoint * 874 / 2 + Map3DScene.chunkSize), tall = Double(camera.metresPerPoint * 402 / 2 + Map3DScene.chunkSize)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = source.frame.worldPosition(latitude: latitude, longitude: longitude)
        let origin = (x: at.x.rounded(), y: at.y.rounded())
        let region = WorldRegion(minX: origin.x - wide * metre, minY: origin.y - tall * metre, maxX: origin.x + wide * metre, maxY: origin.y + tall * metre)
        return (camera, (region, origin.x, origin.y))
    }

    /// The scene of `frame`; or, a part of the one of the region `whole`,
    /// only its chunks `keeping`, with `temples`. Given up on between its layers once
    /// `isCancelled` (``Map3DSceneCancelled``).
    private static func scene(_ source: Source, _ frame: Frame, of whole: WorldRegion? = nil, keeping: Set<Map3DScene.ChunkKey>? = nil,
                              temples: RealTemples? = nil, isCancelled: () -> Bool = { false }) throws -> Map3DScene {
        try Map3DScene(world: source.world, snapshot: source.snapshot, skyline: source.skyline, frame: frame,
                       baseMap: source.tiles, cityTiles: source.city, footprints: source.footprints, heights: source.heights,
                       landCover: source.landCover, lineBands: source.bands, railways: Map3DRealTrainsTests.railways,
                       temples: temples ?? source.temples, noBuild: source.noBuild, water: source.water, detail: Map3DPoint(1e7, 0, 1e7),
                       studies: whole, keepingChunks: keeping, isCancelled: isCancelled)
    }

    /// What the Metal view draws of a scene's `chunks`, all simplified, from
    /// `distance` straight over its middle: everything (`level` 0, as
    /// before decision 709) or what the distance leaves; over `target`
    /// where it is given.
    static func frame(_ chunks: [Map3DScene.Chunk], distance: Float, level: Int? = nil, over target: Map3DPoint = .zero)
        -> (chunks: Int, triangles: Int, drawCalls: Int, parts: [Int]) {
        let camera = Map3DCamera(target: target, distance: distance, viewport: (874, 402))
        let matrix = camera.viewProjection
        let level = level ?? Map3DFarDetail.level(distance: distance)
        var frame = (chunks: 0, triangles: 0, drawCalls: 0, parts: [0, 0, 0, 0])
        for chunk in chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) {
            let drawn = chunk.farFrame(at: level)
            frame.chunks += 1
            frame.triangles += drawn.triangles
            frame.drawCalls += drawn.drawCalls
            frame.parts[0] += chunk.farLevels[level].baseTriangles
            frame.parts[1] += chunk.farIndexCount(at: level) / 3
            frame.parts[2] += chunk.farBoxes.prefix(chunk.farBoxCount(at: level)).reduce(0) { $0 + $1.triangleCount }
            frame.parts[3] += chunk.shadowIndexCount(at: level) / 3
        }
        return frame
    }

    /// The distances the far view is measured from: where it begins to
    /// leave things out, to the farthest.
    static let distances: [Float] = [2_000, 3_000, 4_000, 5_000, 6_000, 8_000, 10_000, Map3DCamera.farthest]

    /// Decision 2327: each level with the farthest it is drawn from: where
    /// a camera pulling out leaves it for the next, a little past the step
    /// (``Map3DFarDetail/margin``). The same things as nearer in, with the
    /// most of the city in view: each level at its heaviest. Decision 2526:
    /// everything (level 0) only as far as ``Map3DFarDetail/from``, and the
    /// next is ``Map3DFarDetail/first``.
    static let levelEnds: [(level: Int, distance: Float)] = [(0, Map3DFarDetail.from)]
        + (Map3DFarDetail.first...Map3DFarDetail.level(distance: Map3DCamera.farthest)).map { level in
        // (The last, from which nothing more is left out, to the farthest.)
        guard Map3DFarDetail.sizes[level] * 1.000_01 < Map3DFarDetail.most else { return (level, Map3DCamera.farthest) }
        return (level, min(Map3DFarDetail.end(of: level) * Map3DFarDetail.margin * 0.999_9, Map3DCamera.farthest))
    }

    /// Where level `level` ends, of ``levelEnds``.
    static func end(of level: Int) -> Float { levelEnds.first { $0.level == level }?.distance ?? 0 }

    /// Decision 2327: a scene's `chunks` within the far view's budget at every level
    /// where it is heaviest, not only from ``distances``: over its middle
    /// or `target`, up to level `last`.
    static func assertEveryLevelIsWithinBudget(_ chunks: [Map3DScene.Chunk], over target: Map3DPoint = .zero, upTo last: Int = .max, line: UInt = #line) {
        for (level, distance) in levelEnds where level <= last {
            let frame = frame(chunks, distance: distance, level: level, over: target)
            XCTAssertLessThanOrEqual(frame.triangles, Map3DFarDetail.budget, "level \(level)'s end, \(Int(distance)) m: \(frame.chunks) chunks", line: line)
        }
    }

    /// Decision 2523: what Taichung's heaviest view may draw, wherever the
    /// camera looks: ``Map3DFarDetail/budget`` less what a scene whose chunks
    /// lie otherwise over the same streets draws more, and the next model.
    static let comfortable = Map3DFarDetail.budget - 40_000
    /// Decision 2526: and the cities' abroad.
    static let comfortableAbroad = Map3DFarDetail.budget - 20_000

    /// Decision 2523: the place where a camera at the end of `level` draws
    /// the most of `chunks`, of those every `step` metres all of whose view
    /// is within `half` of the scene's `middle`: the heaviest place moves as
    /// the rules of what is left out do, so none is written down.
    static func heaviest(_ chunks: [Map3DScene.Chunk], level: Int, distance: Float, within half: (x: Float, z: Float),
                         of middle: Map3DPoint = .zero, step: Float = 128)
        -> (triangles: Int, target: Map3DPoint) {
        let camera = Map3DCamera(target: .zero, distance: distance, viewport: (874, 402)), matrix = camera.viewProjection
        let drawn = chunks.map { $0.farFrame(at: level).triangles }
        // Straight down, what is seen across and what is seen along do not
        // depend on each other: each asked with the other in the middle.
        func seen(_ reach: Float, from middle: Float, _ moved: (Map3DScene.Chunk, Float) -> Map3DPoint) -> [(at: Float, chunks: Set<Int>)] {
            let steps = Int(max(0, reach) / step)
            return (-steps...steps).map { place in
                let at = middle + Float(place) * step
                return (at, Set(chunks.indices.filter { index in
                    let chunk = chunks[index], by = moved(chunk, at)
                    return Map3DCamera.sees(minimum: chunk.minimum - by, maximum: chunk.maximum - by, through: matrix)
                }))
            }
        }
        let across = seen(half.x - camera.metresPerPoint * 874 / 2, from: middle.x) { Map3DPoint($1, 0, ($0.minimum.z + $0.maximum.z) / 2) }
        let along = seen(half.z - camera.metresPerPoint * 402 / 2, from: middle.z) { Map3DPoint(($0.minimum.x + $0.maximum.x) / 2, 0, $1) }
        var most = (triangles: 0, target: Map3DPoint.zero)
        for row in along {
            let these = row.chunks.map { (index: $0, triangles: drawn[$0]) }
            for column in across {
                let triangles = these.reduce(0) { column.chunks.contains($1.index) ? $0 + $1.triangles : $0 }
                if triangles > most.triangles { most = (triangles, Map3DPoint(column.at, 0, row.at)) }
            }
        }
        return most
    }

    /// Decision 709: the densest city on the map, with everything the
    /// farthest view can hold built, stays within the far view's budget
    /// from every distance. Before, the same scene drew 4.16 million
    /// triangles from 12 km.
    func testTheFarthestViewOfTaipeiIsWithinBudget() throws {
        let chunks = try Self.chunks(of: .taipei)
        XCTAssertGreaterThan(Self.frame(chunks, distance: Map3DCamera.farthest, level: 0).triangles, 3_000_000, "the scene is Taipei's, whole")
        for distance in Self.distances {
            let frame = Self.frame(chunks, distance: distance)
            XCTAssertLessThanOrEqual(frame.triangles, Map3DFarDetail.budget, "from \(Int(distance)) m: \(frame.chunks) chunks")
        }
        Self.assertEveryLevelIsWithinBudget(chunks)
        // Nothing is left out where chunks are drawn in full.
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DCamera.detailDistance * 1.14), 0)
        // The ground, the main roads and the track are drawn from everywhere.
        let ground = chunks.filter { $0.baseIndexCount(at: Map3DFarDetail.always) > 0 }.count
        XCTAssertGreaterThan(ground * 10, chunks.count * 9, "\(ground) of \(chunks.count) chunks")
    }

    /// Taichung's whole city map (decision 1015) lays about five times
    /// the buildings Overture had there; its farthest views stay within
    /// the same budget as Taipei's.
    func testTheFarthestViewOfTaichungIsWithinBudget() throws {
        let source = try Self.source()
        let chunks = try Self.chunks(of: .taichung)
        // And the farthest each of its two busiest levels is drawn from:
        // the same buildings, more of the city seen.
        for distance in Self.distances + [4_450, 5_500] {
            let frame = Self.frame(chunks, distance: distance)
            XCTAssertLessThanOrEqual(frame.triangles, Map3DFarDetail.budget, "from \(Int(distance)) m: \(frame.chunks) chunks")
        }
        Self.assertEveryLevelIsWithinBudget(chunks)
        // Decision 2327: and over its North District, the heaviest of the
        // ten places in the city measured, as far out as this scene holds
        // all a camera there sees (level 7, to 5.4 km).
        let station = source.frame.worldPosition(latitude: 24.1372, longitude: 120.6869)
        let north = source.frame.worldPosition(latitude: 24.1550, longitude: 120.6750)
        let metre = Double(WorldCoordinate.unitsPerMetre), whole = Self.view(source, latitude: 24.1372, longitude: 120.6869).frame
        let target = Map3DPoint(Float((north.x - station.x) / metre), 0, Float((north.y - station.y) / metre))
        let seen = Map3DCamera(target: target, distance: Self.end(of: 7), viewport: (874, 402)).metresPerPoint
        XCTAssertLessThan(Double(abs(target.x) + seen * 874 / 2), (whole.region.maxX - whole.originX) / metre, "all in view is built")
        XCTAssertLessThan(Double(abs(target.z) + seen * 402 / 2), (whole.region.maxY - whole.originY) / metre, "all in view is built")
        Self.assertEveryLevelIsWithinBudget(chunks, over: target, upTo: 7)
        // Decision 2523: nor over anywhere else in it, the three places a
        // whole-city search found over the budget (24.160, 120.674 from
        // 4,634 m; 24.163, 120.674 from 3,880 m; 24.160, 120.662 from
        // 5,701 m; those levels now end 3 to 6 % nearer, decision 2526) and
        // the one each level is now heaviest over.
        let half = (x: Float((whole.region.maxX - whole.originX) / metre), z: Float((whole.region.maxY - whole.originY) / metre))
        for (level, distance) in Self.levelEnds {
            let most = Self.heaviest(chunks, level: level, distance: distance, within: half)
            let frame = Self.frame(chunks, distance: distance, level: level, over: most.target)
            XCTAssertEqual(frame.triangles, most.triangles, "level \(level): the search counts what the view draws")
            XCTAssertLessThanOrEqual(most.triangles, Self.comfortable, "level \(level)'s end, \(Int(distance)) m, over \(most.target)")
        }
        for (latitude, longitude, level) in [(24.160, 120.674, 6), (24.163, 120.674, 5), (24.160, 120.662, 7)] {
            let place = source.frame.worldPosition(latitude: latitude, longitude: longitude)
            let over = Map3DPoint(Float((place.x - station.x) / metre), 0, Float((place.y - station.y) / metre))
            let frame = Self.frame(chunks, distance: Self.end(of: level), level: level, over: over)
            XCTAssertGreaterThan(frame.triangles, 600_000, "level \(level): the city is under it")
            XCTAssertLessThanOrEqual(frame.triangles, Self.comfortable, "over \(latitude), \(longitude) from \(Int(Self.end(of: level))) m")
        }
    }

    /// Decision 2526: the six cities abroad whose far view was over the
    /// budget from 2,381 m (1.4 to 1.8 million triangles), each over its heaviest place and every
    /// 128 m round it, at every level as far out as is built there.
    func testTheHeaviestViewsOfSixCitiesAbroadAreWithinBudget() throws {
        try Self.startAbroad()
        for city in Abroad.allCases {
            guard let job = Self.abroad.removeValue(forKey: city) else { XCTFail("\(city) was not begun"); continue }
            let chunks = try job.get(), (_, _, _, target, last) = city.heaviest
            var heaviest = 0
            for (level, distance) in Self.levelEnds where level > 0 && level <= last {
                let most = Self.heaviest(chunks, level: level, distance: distance, within: city.half, of: target)
                XCTAssertLessThanOrEqual(most.triangles, Self.comfortableAbroad, "\(city), level \(level)'s end, \(Int(distance)) m, over \(most.target)")
                heaviest = max(heaviest, most.triangles)
            }
            XCTAssertGreaterThan(heaviest, 500_000, "\(city) is under it")
            // All of it, as it was drawn out to 2,381 m before, is not.
            let whole = Self.heaviest(chunks, level: 0, distance: 2_381, within: city.half, of: target).triangles
            XCTAssertGreaterThan(whole, Map3DFarDetail.budget, "\(city)")
            print("\(city): \(chunks.count) chunks, most \(heaviest), everything from 2,381 m \(whole)")
        }
    }

    /// The classes and levels: 1.41 times the size a class, nothing left
    /// out up to where chunks are drawn in full, more the farther.
    func testLevelsRiseWithTheDistance() {
        XCTAssertEqual(Map3DFarDetail.rank(size: 0.3), 0)
        XCTAssertEqual(Map3DFarDetail.rank(size: 1), 0)
        XCTAssertEqual(Map3DFarDetail.rank(size: 2), 2)
        XCTAssertEqual(Map3DFarDetail.rank(size: 31.9), 9)
        XCTAssertEqual(Map3DFarDetail.rank(size: 32), 10)
        XCTAssertEqual(Map3DFarDetail.rank(size: 10_000), Map3DFarDetail.always)
        XCTAssertEqual(Map3DFarDetail.rank(size: .infinity), Map3DFarDetail.always)
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DCamera.nearest), 0)
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DFarDetail.from), 0)
        // From afar the camera looks straight down, however leaned, so a
        // building's height counts only as far as perspective leans it.
        // Decision 1913: two fingers still lean it a little at 2,000 m; by
        // where that ends, only things under 2.8 m, less than a point across,
        // have been left out (decision 2526; before, 1.4 m).
        XCTAssertEqual(Map3DCamera.tilt(atDistance: Map3DCamera.leanGoneFrom, lean: Map3DCamera.mostLean), 0)
        XCTAssertLessThan(Map3DCamera.tilt(atDistance: Map3DFarDetail.from, lean: Map3DCamera.mostLean) * 180 / .pi, 21)
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DCamera.leanGoneFrom), Map3DFarDetail.first)
        XCTAssertLessThan(Map3DFarDetail.sizes[Map3DFarDetail.least], Map3DCamera(target: .zero, distance: Map3DFarDetail.from, viewport: (874, 402)).metresPerPoint)
        // And up to there nothing is, whichever way the camera comes; just
        // past it the first classes are, so no budget holds everything.
        for was in 0...Map3DFarDetail.always {
            XCTAssertEqual(Map3DFarDetail.level(distance: Map3DFarDetail.from, was: was), 0)
            XCTAssertGreaterThanOrEqual(Map3DFarDetail.level(distance: Map3DFarDetail.from + 1, was: was), Map3DFarDetail.first)
        }
        XCTAssertEqual(Map3DFarDetail.level(distance: 2_381, was: 0), Map3DFarDetail.first)
        let corner = tanf(Map3DCamera.fieldOfView / 2) * (1 + (874.0 / 402.0) * (874.0 / 402.0)).squareRoot()
        XCTAssertEqual(Map3DFarDetail.heightSeen, corner, accuracy: 0.002)
        var last = 0
        for distance in stride(from: Float(0), through: Map3DCamera.farthest, by: 50) {
            let level = Map3DFarDetail.level(distance: distance)
            XCTAssertGreaterThanOrEqual(level, last)
            XCTAssertLessThanOrEqual(level - last, 4, "no more than a few classes at once, at \(distance) m")
            // What a level draws is no smaller than the distance's smallest.
            if level > 0 { XCTAssertGreaterThanOrEqual(Map3DFarDetail.sizes[level] * 1.001, Map3DFarDetail.smallest(distance: distance)) }
            last = level
        }
        // Held at a step: a level changes only once the camera is 3 % past.
        let step = Map3DFarDetail.end(of: 9)
        XCTAssertEqual(Map3DFarDetail.level(distance: step / 1.001), 9)
        XCTAssertEqual(Map3DFarDetail.level(distance: step * 1.001), 10)
        XCTAssertEqual(Map3DFarDetail.level(distance: step * 1.001, was: 9), 9)
        XCTAssertEqual(Map3DFarDetail.level(distance: step / 1.001, was: 10), 10)
        XCTAssertEqual(Map3DFarDetail.level(distance: step * 1.04, was: 9), 10)
        XCTAssertEqual(Map3DFarDetail.level(distance: step / 1.04, was: 10), 9)
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DCamera.detailDistance * 1.14, was: 6), 0, "nothing left out where chunks are drawn in full")
        XCTAssertEqual(Map3DFarDetail.level(distance: Map3DCamera.farthest, was: 0), last)
        XCTAssertEqual(last, 10, "from the farthest, things from 32 m")
        // Decision 2327: each level's end is the last place it is drawn from.
        XCTAssertEqual(Self.levelEnds.map(\.level), [0] + Array(Map3DFarDetail.first...last))
        for (level, distance) in Self.levelEnds {
            XCTAssertEqual(Map3DFarDetail.level(distance: distance, was: level), level)
            if level < last { XCTAssertGreaterThan(Map3DFarDetail.level(distance: distance * 1.001, was: level), level) }
        }
        XCTAssertGreaterThanOrEqual(Map3DFarDetail.rank(size: Map3DFarDetail.size(of: .tertiary)), last, "a town's streets are drawn from the farthest")
        XCTAssertLessThan(last, Map3DFarDetail.always)
        // The main roads are always drawn; the lesser ones go in their order.
        XCTAssertEqual(Map3DFarDetail.rank(size: Map3DFarDetail.size(of: .primary)), Map3DFarDetail.always)
        let kinds: [Map3DBaseMap.RoadKind] = [.service, .minor, .tertiary, .secondary]
        XCTAssertEqual(kinds.map { Map3DFarDetail.rank(size: Map3DFarDetail.size(of: $0)) }.sorted(), kinds.map { Map3DFarDetail.rank(size: Map3DFarDetail.size(of: $0)) })
        XCTAssertGreaterThan(Map3DFarDetail.rank(size: Map3DFarDetail.size(of: .secondary)), last, "the secondary roads are drawn from the farthest")
    }

    /// A mesh's parts in the order of their size: the same triangles,
    /// what is in no part first, then the largest; each level a prefix.
    func testPartsAreOrderedLargestFirst() {
        var mesh = Map3DMesh()
        func quad(_ x: Float) {
            mesh.addQuad(Map3DPoint(x, 0, 0), Map3DPoint(x, 0, 1), Map3DPoint(x + 1, 0, 1), Map3DPoint(x + 1, 0, 0), color: 0xFF00_0000)
        }
        for x in 0..<5 { quad(Float(x)) }
        let before = mesh.indices
        func triangles(_ indices: some Sequence<UInt32>) -> [[UInt32]] {
            let all = Array(indices)
            return stride(from: 0, to: all.count, by: 3).map { Array(all[$0..<$0 + 3]) }
        }
        // Quad 0 is in no part; 1 is small, 2 large, 3 always, 4 middling.
        let parts = [Map3DFarDetail.Part(first: 6, count: 6, rank: 2), Map3DFarDetail.Part(first: 12, count: 6, rank: 9),
                     Map3DFarDetail.Part(first: 18, count: 6, rank: Map3DFarDetail.always), Map3DFarDetail.Part(first: 24, count: 6, rank: 5)]
        let steps = Map3DFarDetail.order(&mesh, parts: parts).indices
        XCTAssertEqual(Set(triangles(mesh.indices)), Set(triangles(before)))
        XCTAssertEqual(Array(mesh.indices[0..<6]), Array(before[0..<6]))
        XCTAssertEqual(Array(mesh.indices[6..<12]), Array(before[18..<24]))
        XCTAssertEqual(Array(mesh.indices[12..<18]), Array(before[12..<18]))
        XCTAssertEqual(Array(mesh.indices[18..<24]), Array(before[24..<30]))
        XCTAssertEqual(Array(mesh.indices[24..<30]), Array(before[6..<12]))
        XCTAssertEqual(steps.count(at: 0, of: 30), 30)
        XCTAssertEqual(steps.count(at: 2, of: 30), 24, "decision 2526: past 0, no class under the least")
        XCTAssertEqual(steps.count(at: 3, of: 30), 24)
        XCTAssertEqual(steps.count(at: 5, of: 30), 24)
        XCTAssertEqual(steps.count(at: 6, of: 30), 18)
        XCTAssertEqual(steps.count(at: 10, of: 30), 12)
        XCTAssertEqual(steps.count(at: Map3DFarDetail.always, of: 30), 12)
        // Parts that do not fit the mesh move nothing.
        var other = mesh
        XCTAssertTrue(Map3DFarDetail.order(&other, parts: [Map3DFarDetail.Part(first: 24, count: 12, rank: 3)]).indices.isEmpty)
        XCTAssertEqual(other.indices, mesh.indices)
        XCTAssertEqual(Map3DFarDetail.Steps().count(at: 9, of: 30), 30)
        // From `from` on only: what comes before stays.
        var base = Map3DMesh()
        mesh = base
        for x in 0..<3 { quad(Float(x)) }
        base = mesh
        let tail = Map3DFarDetail.order(&mesh, parts: [Map3DFarDetail.Part(first: 6, count: 6, rank: 1)], from: 6).indices
        XCTAssertEqual(Array(mesh.indices[0..<6]), Array(base.indices[0..<6]))
        XCTAssertEqual(Array(mesh.indices[6..<12]), Array(base.indices[12..<18]))
        XCTAssertEqual(tail.count(at: 2, of: 18), 12)
    }

    /// REVIEW-L20 P2-1: what is added to a mesh after its parts were put
    /// in order (a station's studied building, decision 625) is drawn at
    /// every level, with what is always drawn.
    func testWhatIsAddedAfterTheOrderIsAlwaysDrawn() {
        var mesh = Map3DMesh()
        func quad(_ x: Float, in mesh: inout Map3DMesh) {
            mesh.addQuad(Map3DPoint(x, 0, 0), Map3DPoint(x, 0, 1), Map3DPoint(x + 1, 0, 1), Map3DPoint(x + 1, 0, 0), color: 0xFF00_0000)
        }
        for x in 0..<3 { quad(Float(x), in: &mesh) }
        // Quad 0 is in no part; 1 is small, 2 middling.
        var steps = Map3DFarDetail.order(&mesh, parts: [Map3DFarDetail.Part(first: 6, count: 6, rank: 2), Map3DFarDetail.Part(first: 12, count: 6, rank: 5)]).indices
        XCTAssertEqual(steps.count(at: Map3DFarDetail.always, of: 18), 6)
        var station = Map3DMesh()
        quad(10, in: &station)
        let ordered = mesh.indices
        Map3DFarDetail.appendAlwaysDrawn(station, to: &mesh, steps: &steps)
        XCTAssertEqual(mesh.vertices.count, 16)
        // After what was always drawn, before the largest part.
        XCTAssertEqual(Array(mesh.indices[0..<6]), Array(ordered[0..<6]))
        XCTAssertEqual(Array(mesh.indices[6..<12]), station.indices.map { $0 + 12 })
        XCTAssertEqual(Array(mesh.indices[12..<24]), Array(ordered[6..<18]))
        XCTAssertEqual(steps.count(at: 0, of: 24), 24)
        XCTAssertEqual(steps.count(at: 2, of: 24), 18)
        XCTAssertEqual(steps.count(at: 3, of: 24), 18)
        XCTAssertEqual(steps.count(at: 6, of: 24), 12)
        XCTAssertEqual(steps.count(at: Map3DFarDetail.always, of: 24), 12)
        // A mesh with no parts draws all of it at every level, as before.
        var plain = Map3DMesh(), none = Map3DFarDetail.Steps()
        quad(0, in: &plain)
        Map3DFarDetail.appendAlwaysDrawn(station, to: &plain, steps: &none)
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(plain.indices, [0, 1, 2, 0, 2, 3].map { UInt32($0) } + station.indices.map { $0 + 4 })
        XCTAssertEqual(none.count(at: Map3DFarDetail.always, of: 12), 12)
    }

    func testTheFarthestViewsLayers() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let source = try Self.source()
        for (name, latitude, longitude) in [("Taipei Station", 25.0478, 121.5170), ("Nangang", 25.0522, 121.6067),
                                            ("Taoyuan Airport", 25.0777, 121.2328), ("Kaohsiung Station", 22.6394, 120.3021),
                                            ("Taichung Station", 24.1372, 120.6869)] {
            let start = Date()
            let scene = try Self.farthest(source, latitude: latitude, longitude: longitude).scene
            print("\(name): \(scene.chunks.count) chunks, built in \(Int(Date().timeIntervalSince(start))) s")
            for distance in (Self.distances + [4_450, 5_500]).sorted() {
                let before = Self.frame(scene.chunks, distance: distance, level: 0), after = Self.frame(scene.chunks, distance: distance)
                print("  \(Int(distance)) m, level \(Map3DFarDetail.level(distance: distance)) (from \(String(format: "%.1f", Map3DFarDetail.smallest(distance: distance))) m): \(after.chunks) chunks, \(before.triangles) → \(after.triangles) triangles (base \(before.parts[0]) → \(after.parts[0]), far \(before.parts[1]) → \(after.parts[1]), boxes \(before.parts[2]) → \(after.parts[2]), shadows \(before.parts[3]) → \(after.parts[3])), \(before.drawCalls) → \(after.drawCalls) draws")
            }
            print("  by level from 12 km: " + (0..<Map3DFarDetail.ranks).map { "\($0): \(Self.frame(scene.chunks, distance: Map3DCamera.farthest, level: $0).triangles)" }.joined(separator: ", "))
            let all = scene.layers.reduce(0) { $0 + $1.base + $1.far + $1.boxes + $1.shadows }
            print("  layer: base, far, boxes, shadows (share of the \(all) drawn from afar)")
            for layer in scene.layers.sorted(by: { $0.base + $0.far + $0.boxes + $0.shadows > $1.base + $1.far + $1.boxes + $1.shadows }) {
                let sum = layer.base + layer.far + layer.boxes + layer.shadows
                guard sum > 0 else { continue }
                print("  \(layer.layer): \(layer.base), \(layer.far), \(layer.boxes), \(layer.shadows) (\(String(format: "%.1f", Double(sum) * 100 / Double(max(all, 1)))) %)")
            }
        }
    }

    func testTheFarthestViewReport() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let source = try Self.source()
        for (name, latitude, longitude) in [("Nangang", 25.0522, 121.6067), ("Taipei Station", 25.0478, 121.5170)] {
            var held = Held(source, latitude: latitude, longitude: longitude)
            print("\(name): the scene \(held.chunks.count) chunks")
            held.hold(.zero)
            report("\(name), settled", held)
            // A drag east and back, 400 m a second for 5 s each way.
            for step in 0..<40 { held.hold(Map3DPoint(Float(step < 20 ? step : 40 - step) * 100, 0, 0), for: 0.25) }
            held.hold(.zero)
            report("\(name), after a drag of 2 km and back", held)
        }
    }

    private func report(_ name: String, _ held: Held) {
        print("\(name): \(held.chunks.count) chunks held, \(held.chunks.values.filter(\.coarse).count) coarse")
        for viewport in [(402, 874), (874, 402)] as [(Float, Float)] {
            for distance in [12_000, 8_000, 5_000, 3_000, 1_600, 1_000] as [Float] {
                let camera = Map3DCamera(target: .zero, distance: distance, viewport: viewport)
                let matrix = camera.viewProjection
                var chunks = 0, base = 0, full = 0, far = 0, boxes = 0, shadows = 0, draws = 0
                for chunk in held.chunks.values where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) {
                    chunks += 1
                    let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum)
                    base += chunk.baseIndexCount / 3
                    draws += 1
                    if detailed {
                        full += chunk.mesh.triangleCount - chunk.baseIndexCount / 3
                    } else {
                        far += chunk.far.triangleCount
                        boxes += chunk.farBoxes.reduce(0) { $0 + $1.triangleCount }
                        draws += (chunk.far.isEmpty ? 0 : 1) + (chunk.farBoxes.isEmpty ? 0 : 1)
                    }
                    shadows += chunk.shadows.triangleCount
                    draws += chunk.shadows.isEmpty ? 0 : 1
                }
                print("  \(Int(viewport.0))×\(Int(viewport.1)) \(Int(distance)) m: \(chunks) chunks, \(base + full + far + boxes + shadows) triangles (base \(base), full city \(full), far \(far), boxes \(boxes), shadows \(shadows)), \(draws) draws")
            }
        }
    }
}
