import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2079: the houses the game lays along the roads keep off the
/// ground of every registered landmark, walls and yards and all, however it
/// is turned and whichever block of chunks is being built; the streets
/// beside it keep theirs.
final class Map3DFrontageLandmarkAvoidanceTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias House = Map3DScene.Builder.StreetHouse

    // MARK: - A made-up street

    /// A blank map with a lane slanting across two cells and a street along
    /// their south edge, and those two cells, side by side; `west` and
    /// `north` the first one's corner.
    private func street() -> (builder: Builder, cells: [Map3DScene.ChunkKey], west: Float, north: Float) {
        let world = GameWorld.newGame()
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let cell = Map3DScene.ChunkKey(column: Int(world.bounds.width / 2 / Land.cellLength), row: Int(world.bounds.height / 2 / Land.cellLength))
        let west = Float(builder.gridLine(cell.column, origin: 0)), north = Float(builder.gridLine(cell.row, origin: 0))
        let roads: [([Map3DPoint], Float, Map3DBaseMap.RoadKind)] = [
            ([Map3DPoint(-40, 0, -6), Map3DPoint(170, 0, 40)], 2.5, .minor),
            ([Map3DPoint(-40, 0, 66), Map3DPoint(170, 0, 66)], 6.5, .secondary),
        ]
        for (points, half, kind) in roads {
            builder.state.baseMap.roadLines.append((points.map { $0 + Map3DPoint(west, 0, north) }, half))
            builder.state.baseMap.roadKinds.append((kind, false))
        }
        builder.state.roadside.streetFrontage = true
        builder.prepareFrontage()
        return (builder, [cell, Map3DScene.ChunkKey(column: cell.column + 1, row: cell.row)], west, north)
    }

    /// A model of walls `height` high round each of `boxes` (metres east and
    /// north of its middle), with a roof over each.
    private func model(_ boxes: [(x: ClosedRange<Float>, y: ClosedRange<Float>)], height: Float = 3) -> LandmarkMesh {
        var mesh = LandmarkMesh(full: true)
        for box in boxes {
            let ring: [LandmarkMesh.P2] = [(box.x.lowerBound, box.y.lowerBound), (box.x.upperBound, box.y.lowerBound),
                                           (box.x.upperBound, box.y.upperBound), (box.x.lowerBound, box.y.upperBound)]
            mesh.addPlinth(ring, top: height, bottom: 0, colour: Map3DPalette.stone)
        }
        return mesh
    }

    private static func lay(_ builder: Builder, _ cells: [Map3DScene.ChunkKey]) -> [House] {
        var builder = builder
        return cells.flatMap { builder.layFrontage($0, density: 1, shops: false, blocked: []).houses.map(\.house) }
    }

    /// Lays the street's houses bare and round `mesh`: some stood in it, none
    /// does after; and each house laid bare still fits just when it is clear
    /// of it.
    @discardableResult
    private func check(_ mesh: Map3DMesh, file: StaticString = #filePath, line: UInt = #line) -> (bare: [House], after: [House], builder: Builder) {
        let (bare, cells, _, _) = street()
        var builder = bare
        builder.coverGround(under: mesh)
        let ground = Self.triangles(mesh)
        let before = Self.lay(bare, cells), after = Self.lay(builder, cells)
        let hit = before.filter { Self.distance($0, ground) == 0 }
        XCTAssertFalse(hit.isEmpty, "the case: no house stood in it", file: file, line: line)
        for house in after { XCTAssertGreaterThanOrEqual(Self.distance(house, ground), Builder.RealCover.margin - 0.01, file: file, line: line) }
        // The margin, and at most a cell's diagonal more.
        let diagonal = Float(2).squareRoot()
        let clear: Float = (Builder.RealCover.margin + LandmarkGround.cell) * diagonal + 0.01
        var kept = 0
        for house in before where Self.distance(house, ground) > clear {
            kept += 1
            let near = builder.state.roadside.frontage.byCell[builder.chunk(of: house.middle)] ?? []
            XCTAssertTrue(builder.fits(house, near: near, blocked: []), "a house clear of it at \(house.middle)", file: file, line: line)
        }
        XCTAssertGreaterThan(kept, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(after.count, kept, "the rest of the street", file: file, line: line)
        return (before, after, builder)
    }

    /// A long wall one cell of the raster thick, turned across the lane's
    /// houses and over the edge between two 64 m cells.
    func testHousesKeepOffATurnedWallAcrossTwoCells() {
        let (_, cells, west, north) = street()
        for turn: Float in [0, 17, 45, 90, 133] {
            let mesh = model([(x: -45...45, y: -0.4...0.4)]).placed(origin: Map3DPoint(west + 64, 0, north + 36), ground: 0, rotation: turn)
            let builder = check(mesh).builder
            for cell in cells { XCTAssertEqual(builder.state.landmarks.cover.byCell[cell], [0], "turned \(turn)") }
        }
    }

    /// A model whose parts lie to one side of where it is placed, in an L:
    /// the houses in its notch, inside the box round it, stay.
    func testHousesStayInTheNotchOfAnLShapedLandmarkOffItsMiddle() {
        let (_, _, west, north) = street()
        let mesh = model([(x: 20...26, y: -60...0), (x: 26...110, y: -6...0)]).placed(origin: Map3DPoint(west - 14, 0, north + 8), ground: 0, rotation: 0)
        let (_, after, _) = check(mesh)
        let xs = mesh.vertices.map(\.x), zs = mesh.vertices.map(\.z)
        let wide = xs.min()!...xs.max()!, deep = zs.min()!...zs.max()!
        XCTAssertTrue(after.contains { house in house.corners.allSatisfy { wide.contains($0.x) && deep.contains($0.z) } },
                      "none left inside the box round it")
    }

    /// No house in a yard walled all round, though nothing of the model lies
    /// over it; one open on a side is not filled.
    func testNoHouseInAWalledYard() throws {
        let (bare, cells, west, north) = street()
        let middle = Map3DPoint(west + 50, 0, north + 30)
        let wide: ClosedRange<Float> = -40...40, deep: ClosedRange<Float> = -34...34
        let walls: [(x: ClosedRange<Float>, y: ClosedRange<Float>)] = [(wide, -34 ... -33), (wide, 33...34), (-40 ... -39, deep), (39...40, deep)]
        func inside(_ house: House) -> Bool {
            let off = house.middle - middle
            return abs(off.x) < 30 && abs(off.z) < 24
        }
        XCTAssertGreaterThan(Self.lay(bare, cells).filter(inside).count, 3)
        var walled = bare
        walled.coverGround(under: model(walls).placed(origin: middle, ground: 0, rotation: 0))
        let after = Self.lay(walled, cells)
        XCTAssertEqual(after.filter(inside).count, 0)
        XCTAssertGreaterThan(after.count, 0, "the street outside it")
        var open = bare
        open.coverGround(under: model(Array(walls.dropLast())).placed(origin: middle, ground: 0, rotation: 0))
        XCTAssertGreaterThan(Self.lay(open, cells).filter(inside).count, 3)
    }

    /// The corner buildings (FUSE-FLATIRON) keep off it too.
    func testNoFlatironOnALandmark() throws {
        var (builder, cells, west, north) = street()
        builder.state.baseMap.roadLines = [[Map3DPoint(4, 0, 8), Map3DPoint(84, 0, 8)], [Map3DPoint(4, 0, 8), Map3DPoint(60, 0, 64)]].map { points in
            (points.map { $0 + Map3DPoint(west, 0, north) }, 3)
        }
        builder.state.baseMap.roadKinds = [(.secondary, false), (.secondary, false)]
        builder.prepareFrontage()
        var bare = builder
        let flatiron = try XCTUnwrap(bare.layFrontage(cells[0], density: 1, shops: false, blocked: []).flatirons.first)
        builder.coverGround(under: model([(x: -1...1, y: -1...1)]).placed(origin: flatiron.centre, ground: 0, rotation: 30))
        XCTAssertTrue(builder.layFrontage(cells[0], density: 1, shops: false, blocked: []).flatirons.isEmpty)
    }

    /// Decision 2293: nor does a tower or a block of the game's city, alone
    /// in its cell, stand up through one; the next cell's stands.
    func testNoCityTowerOnALandmark() {
        var (builder, cells, west, north) = street()
        builder.state.baseMap.roadLines = []
        builder.state.baseMap.roadKinds = []
        builder.target = .near
        func triangles(_ builder: Builder) -> Int { builder.nearMeshes.values.reduce(0) { $0 + $1.triangleCount } }
        func laid(_ cell: Map3DScene.ChunkKey, _ use: LandUse, on builder: Builder) -> Int {
            var builder = builder
            let before = triangles(builder)
            builder.addCity(CitySkyline(lots: [.init(row: cell.row, column: cell.column, use: use, density: 4)], time: GameTime(minutes: 0)), clearOf: [])
            return triangles(builder) - before
        }
        var kept = builder
        // A roof over the first cell's middle, 10 m of it.
        kept.coverGround(under: model([(x: -5...5, y: -5...5)]).placed(origin: Map3DPoint(west + 32, 0, north + 32), ground: 0, rotation: 20))
        for use in [LandUse.office, .residential, .commercial] {
            for cell in cells { XCTAssertGreaterThan(laid(cell, use, on: builder), 0, "\(use): the case") }
            XCTAssertEqual(laid(cells[0], use, on: kept), 0, "\(use): on the landmark")
            XCTAssertEqual(laid(cells[1], use, on: kept), laid(cells[1], use, on: builder), "\(use): beside it")
        }
    }

    /// A map that lays no houses along its roads keeps nothing.
    func testNothingIsKeptWhereNoHouseIsLaidAlongTheRoads() {
        var (builder, _, west, north) = street()
        builder.state.roadside.streetFrontage = false
        builder.coverGround(under: model([(x: -5...5, y: -5...5)]).placed(origin: Map3DPoint(west, 0, north), ground: 0, rotation: 0))
        XCTAssertTrue(builder.state.landmarks.cover.isEmpty)
        XCTAssertNil(LandmarkGround(Map3DMesh()))
    }

    // MARK: - The real landmarks

    // Every registered landmark of the five maps, the real roads round it all
    // lined with low homes (no real building in the way, so more houses than
    // the game lays): none stands on it, near model or far, and the streets
    // round it keep theirs. A map each, so they can run side by side.

    func testNoHouseStandsOnAnyLandmarkOfTaiwan() throws {
        try checkLandmarks(of: "taiwan", tiles: BaseMapTiles(data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles"),
                                                                        options: .alwaysMapped)), onThem: 20)
    }

    func testNoHouseStandsOnAnyLandmarkOfHongKong() throws { try checkLandmarks(of: .hongKong, onThem: 20) }
    func testNoHouseStandsOnAnyLandmarkOfRovaniemi() throws { try checkLandmarks(of: .rovaniemi, onThem: 1) }
    func testNoHouseStandsOnAnyLandmarkOfKyushu() throws { try checkLandmarks(of: .fukuoka, onThem: 20) }
    func testNoHouseStandsOnAnyLandmarkOfKansai() throws { try checkLandmarks(of: .kansai, onThem: 20) }

    private func checkLandmarks(of city: OverseasMap, onThem least: Int) throws {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[city.packFolder]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        try checkLandmarks(of: city.packFolder, tiles: tiles, onThem: least)
    }

    /// `least`: how many houses stood on them at least before, so the case
    /// is one.
    private func checkLandmarks(of folder: String, tiles: BaseMapTiles, onThem least: Int) throws {
        var checked = 0, hit = 0, bareCount = 0, onThem = 0, count = 0
        let crew = Map3DFarViewTests.Crew()
        defer { crew.end() }
        let found = Map3DLandmarkRegistry.landmarks.filter { $0.map == folder }.map { landmark in
            (landmark.id, crew.job { _ in try Self.houses(by: landmark, tiles: tiles) })
        }
        for (id, job) in found {
            guard let houses = try job.get() else {
                XCTFail("\(id) does not stand")
                continue
            }
            XCTAssertEqual(houses.left, 0, "\(id): \(houses.left) houses on it")
            checked += 1
            hit += houses.on > 0 ? 1 : 0
            bareCount += houses.before
            onThem += houses.on
            count += houses.after
        }
        print("DECISION-2079 \(folder): \(checked) landmarks, \(hit) had houses on them, \(onThem) of \(bareCount) houses; \(count) laid now")
        XCTAssertGreaterThan(checked, 0)
        XCTAssertGreaterThanOrEqual(onThem, least, "the case: houses stood on them")
        XCTAssertGreaterThan(count, bareCount / 2, "the streets round them")
    }

    /// The houses laid by the roads round `landmark`: how many without
    /// keeping off it and how many of those on it, and the same as the game
    /// lays them. `nil` where it does not stand. Off the test's thread
    /// (decision 2521), so nothing is asserted here.
    private static func houses(by landmark: Map3DLandmarkRegistration, tiles: BaseMapTiles) throws -> (before: Int, on: Int, after: Int, left: Int)? {
        var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: landmark.map, latitude: landmark.latitude, longitude: landmark.longitude,
                                                                           half: Double(max(landmark.size.x, landmark.size.y)) / 2 + 100)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
        lineRoads(of: map, in: &builder)
        guard builder.addHongKongLandmarks(frame: frame).contains(landmark.id) else { return nil }
        // Where it stands: a station's may be moved.
        let at = landmark.station == nil ? Map3DPoint.zero : builder.stationLandmarkPlace(landmark, snapshot: nil, frame: frame).centre
        let ground = [true, false].flatMap { triangles(landmark.model(full: $0).placed(origin: at, ground: 0, rotation: 0)) }
        // The cells round it.
        let half = Map3DPoint(landmark.size.x / 2 + 30, 0, landmark.size.y / 2 + 30)
        let cells = builder.cells(under: [at - half, at + half]).sorted { ($0.row, $0.column) < ($1.row, $1.column) }
        var bare = builder
        bare.state.landmarks.cover = .init()
        let before = lay(bare, cells), after = lay(builder, cells)
        return (before.count, before.filter { distance($0, ground) == 0 }.count, after.count, after.filter { distance($0, ground) == 0 }.count)
    }

    /// The longest landmarks, whose middle a block of chunks beside them
    /// does not hold even with its apron: the block keeps the same ground of
    /// them as the one that draws them.
    func testABlockBesideALongLandmarkKeepsItsGroundToo() throws {
        let apron = Float(Map3DStreaming.apron)
        // Those that reach the ground read below, which starts eleven metres
        // past the apron and ends ten past the landmark. Nijo Castle's end is
        // 0.23 m past the apron: none of it lies there.
        let long = Map3DLandmarkRegistry.landmarks.filter { max($0.size.x, $0.size.y) / 2 > apron + 1 && Map3DPlacementAuditLandmarksTests.hasGround($0) }
        XCTAssertTrue(long.contains { $0.station != nil } && long.contains { $0.station == nil }, "\(long.map(\.id))")
        for landmark in long {
            var (whole, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: landmark.map, latitude: landmark.latitude, longitude: landmark.longitude, half: 500)
            whole.state.roadside.streetFrontage = true
            // From just past its middle on, along its longer side; read where
            // a chunk it keeps may lie, its apron on.
            let metre = Builder.metre, all = whole.region, east = landmark.size.x >= landmark.size.y
            let west: Double = east ? all.minX + 510 * metre : all.minX, north: Double = east ? all.minY : all.minY + 510 * metre
            var beside = Builder(originX: whole.originX, originY: whole.originY,
                                 region: WorldRegion(minX: west, minY: north, maxX: all.maxX, maxY: all.maxY), world: whole.world,
                                 heights: landmark.map == "taiwan" ? try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
                                     : try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[landmark.map]).get().heights)
            beside.state.roadside.streetFrontage = true
            let snapshot = whole.world.railwaySnapshot()
            XCTAssertTrue(whole.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(landmark.id))
            XCTAssertFalse(beside.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(landmark.id))
            var on = 0
            for along in stride(from: apron + 11, to: max(landmark.size.x, landmark.size.y) / 2 + 10, by: 2) {
                for across in stride(from: Float(-300), to: 300, by: 4) {
                    let middle = east ? Map3DPoint(along, 0, across) : Map3DPoint(across, 0, along)
                    let house = House(middle: middle, front: Map3DPoint(1, 0, 0), along: Map3DPoint(0, 0, 1),
                                      width: 5, depth: 10)
                    let held = whole.reachesWhatStands(house, corners: house.corners)
                    XCTAssertEqual(beside.reachesWhatStands(house, corners: house.corners), held, "\(landmark.id) at \(house.middle)")
                    if held { on += 1 }
                }
            }
            XCTAssertGreaterThan(on, 0, landmark.id)
        }
    }

    /// In the game: Kansai with the Hanshin Main Line bought and its towns
    /// along it, the real buildings drawn. Of the landmarks by the line none
    /// has a house of the game's on it, and there are houses round them.
    @MainActor
    func testNoHouseStandsOnTheLandmarksByTheHanshinLineOnceBought() throws {
        let session = try KansaiRailwaysTests.kansai(balance: KansaiEveryLineTests.everyLine, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["hanshin:HS"], on: session)
        let world = session.world, snapshot = world.railwaySnapshot(), skyline = CitySkyline(world: world)
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["kansai"]).get()
        let tiles = try BaseMapTiles(data: try XCTUnwrap(ground.baseMaps.first), cities: Array(ground.baseMaps.dropFirst()))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Builder.metre
        var checked = 0, laid = 0
        for landmark in Map3DLandmarkRegistry.landmarks where landmark.map == "kansai" && landmark.station == nil {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            func near(_ at: WorldCoordinate) -> Bool {
                let dx = Double(at.x) - place.x, dy = Double(at.y) - place.y
                return (dx * dx + dy * dy).squareRoot() < 600 * metre
            }
            guard snapshot.edges.contains(where: { $0.geometry.points.contains(where: near) }) else { continue }
            let half = 400 * metre
            var builder = Builder(originX: place.x.rounded(), originY: place.y.rounded(),
                                  region: WorldRegion(minX: place.x - half, minY: place.y - half, maxX: place.x + half, maxY: place.y + half),
                                  world: world, heights: session.heights)
            builder.levelGround(under: snapshot)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY)
            Self.lineRoads(of: map, in: &builder)
            let cleared = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot, frame: frame)
            guard builder.addHongKongLandmarks(frame: frame, snapshot: snapshot).contains(landmark.id) else { continue }
            builder.indexTrackOutline()
            func houses(_ start: Builder) -> [House] {
                var builder = start
                builder.target = .near
                let standing = builder.addFootprints(Map3DFootprints(tiles: footprints, frame: frame, region: builder.region), clearOf: [], takenBy: [])
                builder.addCity(skyline, clearOf: cleared, takenBy: standing, thinlyBuilt: builder.thinlyBuilt(but: []))
                return builder.state.roadside.frontage.laid.values.flatMap { $0.houses.map(\.house) }
            }
            var bare = builder
            bare.state.landmarks.cover = .init()
            let on = Self.triangles(landmark.model(full: true).placed(origin: builder.point(x: place.x, y: place.y, height: 0), ground: 0, rotation: 0))
            let before = houses(bare), after = houses(builder)
            let hit = before.filter { Self.distance($0, on) == 0 }.count
            print("DECISION-2079 the Hanshin Main Line bought: \(landmark.id): \(hit) of \(before.count) houses on it before, \(after.count) laid now")
            XCTAssertEqual(after.filter { Self.distance($0, on) == 0 }.count, 0, landmark.id)
            checked += 1
            laid += after.count
        }
        XCTAssertGreaterThan(checked, 0)
        XCTAssertGreaterThan(laid, 0)
    }

    // MARK: -

    /// `map`'s roads in `builder`, as the scene lays them, for houses.
    private static func lineRoads(of map: Map3DBaseMap, in builder: inout Builder) {
        for road in map.roads {
            builder.state.baseMap.roadLines.append((road.points.map { Map3DPoint(Float($0.x), 0, Float($0.z)) },
                                                    road.kind.width(ramp: road.isRamp) / 2 + Builder.sidewalk(of: road.kind)))
            builder.state.baseMap.roadKinds.append((road.kind, road.isRamp))
        }
        builder.state.roadside.streetFrontage = true
        builder.prepareFrontage()
    }

    /// A triangle of a model on the ground, and the box round it.
    private struct Flat {
        let corners: [Map3DPoint]
        let lowX: Float, highX: Float, lowZ: Float, highZ: Float
    }

    /// The triangles of `mesh` on the ground.
    private static func triangles(_ mesh: Map3DMesh) -> [Flat] {
        stride(from: 0, to: mesh.indices.count - 2, by: 3).map { at in
            let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
            return Flat(corners: [Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z), Map3DPoint(c.x, 0, c.z)],
                        lowX: min(a.x, b.x, c.x), highX: max(a.x, b.x, c.x), lowZ: min(a.z, b.z, c.z), highZ: max(a.z, b.z, c.z))
        }
    }

    /// How far `house` is from the nearest of `triangles` within ``sight``
    /// metres (``sight`` for none), 0 where it stands on one: worked out from
    /// the triangles' sides, not the raster.
    private static func distance(_ house: House, _ triangles: [Flat]) -> Float {
        let reach = (house.width * house.width + house.depth * house.depth).squareRoot() / 2 + sight
        let west = house.middle.x - reach, east = house.middle.x + reach, north = house.middle.z - reach, south = house.middle.z + reach
        var least = sight
        for flat in triangles where flat.highX >= west && flat.lowX <= east && flat.highZ >= north && flat.lowZ <= south {
            let t = flat.corners
            // Its middle in the triangle, or a side reaching the house.
            if Builder.NoBuild.inside(house.middle.x, house.middle.z, [(t[0].x, t[0].z), (t[1].x, t[1].z), (t[2].x, t[2].z)]) { return 0 }
            for k in 0..<3 { least = min(least, house.distance(from: t[k], to: t[(k + 1) % 3])) }
            if least == 0 { return 0 }
        }
        return least
    }

    private static let sight: Float = 6
}
