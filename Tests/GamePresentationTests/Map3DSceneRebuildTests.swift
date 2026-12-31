import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 517 續 (PR 3b): after a change to the track or the platforms,
/// the 3D map builds again only the chunks round it, and the scene it
/// gets is the scene built whole for the changed world.
final class Map3DSceneRebuildTests: XCTestCase {
    private typealias Key = Map3DStreaming.Key
    private let metre = Int64(WorldCoordinate.unitsPerMetre)

    /// Round Taichung Station, with the real ground, buildings, temples
    /// and railways and a line of the player's across it (as
    /// ``Map3DStreamingTests/testChunksBuiltApartAreTheWholeScenes()``).
    private struct Place: Sendable {
        let world: GameWorld
        let at: (x: Double, y: Double)
        let tiles: BaseMapTiles
        let city: [CityTileArea]
        let temples: RealTemples
        let railways: RealRailways
        let frame: (region: WorldRegion, originX: Double, originY: Double)

        func scene(of world: GameWorld) -> Map3DScene { try! scene(of: world) { false } }

        func scene(of world: GameWorld, isCancelled: () -> Bool) throws -> Map3DScene {
            try Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: frame, baseMap: tiles,
                           cityTiles: city, heights: nil, lineBands: Map3DLineBands(world: world, palette: .standard), railways: railways,
                           temples: temples, isCancelled: isCancelled)
        }

        func rebuilt(_ keys: Set<Key>, of old: Map3DScene, for world: GameWorld) -> Map3DScene {
            Map3DScene(rebuilding: keys, of: old, world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world),
                       baseMap: tiles, cityTiles: city, lineBands: Map3DLineBands(world: world, palette: .standard), railways: railways,
                       temples: temples)
        }

        func point(east: Int64, north: Int64) -> WorldCoordinate {
            let metre = Int64(WorldCoordinate.unitsPerMetre)
            return WorldCoordinate(x: Int64(at.x) + east * metre, y: Int64(at.y) - north * metre)
        }
    }

    // MARK: - The place opened once, its scenes built side by side (decisions 2457 and 2514)

    /// The scenes built whole that the tests ask for, and the parts of one
    /// test built side by side.
    private enum Built: Hashable, Sendable {
        case platformBefore, platformAdded, sidewalkClean, terrainClean, terrainLaid, trackLaid, realLineBefore, realLineLaid
        case part(Int)
    }

    /// What several tests look at: only read. A scene is a value, so a
    /// test that lets its meshes go does so in a copy of its own.
    nonisolated(unsafe) private static var opened: Place?, wholeScene: Map3DScene?, laidApart: Map3DScene?, taiwan: BaseMapTiles?, surveyed: Terrain?
    private static let scenes = TestBuildPool<Built, Map3DScene>()
    /// The first test that built a whole scene: when another one does, more
    /// than one is run, and the rest are built ahead.
    nonisolated(unsafe) private static var firstTest: String?, isAhead = false
    /// The scenes a test has taken: not built ahead again.
    nonisolated(unsafe) private static var taken: Set<Built> = []

    override class func tearDown() {
        scenes.end()
        opened = nil
        wholeScene = nil
        laidApart = nil
        taiwan = nil
        surveyed = nil
        firstTest = nil
        isAhead = false
        taken = []
        MainActor.assumeIsolated { GameSession.letWaitingRunsAheadEnd() }
        super.tearDown()
    }

    /// Taiwan's base map, mapped once.
    private static func tiles() throws -> BaseMapTiles {
        if let taiwan { return taiwan }
        let file = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles")
        let tiles = try BaseMapTiles(data: Data(contentsOf: file, options: .alwaysMapped))
        taiwan = tiles
        return tiles
    }

    private static func terrain() throws -> Terrain {
        if let surveyed { return surveyed }
        let terrain = try Terrain()
        surveyed = terrain
        return terrain
    }

    /// The scene of the place as it is, built whole.
    private static func scene(of place: Place) -> Map3DScene {
        if let wholeScene { return wholeScene }
        let scene = place.scene(of: place.world)
        wholeScene = scene
        return scene
    }

    /// The place's scene with the chunks round the spur's track (`keys`)
    /// built again: what two tests begin with.
    private static func laidApart(_ keys: Set<Key>, of old: Map3DScene, for laid: GameWorld, in place: Place) -> Map3DScene {
        if let laidApart { return laidApart }
        let scene = place.rebuilt(keys, of: old, for: laid)
        laidApart = scene
        return scene
    }

    /// `builds` side by side, the last on this thread: a whole scene is most
    /// of a minute of one core in a debug build.
    private static func together(_ builds: @Sendable () -> Map3DScene...) throws -> [Map3DScene] {
        for (index, build) in builds.dropLast().enumerated() { scenes.start(.part(index)) { _ in build() } }
        let last = builds.last.map { $0() }
        return try builds.indices.dropLast().map { try scenes.take(.part($0)) } + [last].compactMap(\.self)
    }

    /// Has the scenes `wanted` built, and once a second test asks for its
    /// own, those of the tests after it.
    private func start(_ wanted: Built...) throws {
        for scene in wanted { try Self.start(scene, ahead: false) }
        Self.taken.formUnion(wanted)
        guard !Self.isAhead else { return }
        guard let first = Self.firstTest else { return Self.firstTest = name }
        guard first != name else { return }
        Self.isAhead = true
        for scene in [Built.platformBefore, .platformAdded, .sidewalkClean, .terrainClean, .terrainLaid, .trackLaid, .realLineBefore, .realLineLaid]
        where !Self.taken.contains(scene) { try Self.start(scene, ahead: true) }
    }

    private static func start(_ scene: Built, ahead: Bool) throws {
        let build: @Sendable (@escaping @Sendable () -> Bool) throws -> Map3DScene
        switch scene {
        case .platformBefore, .platformAdded:
            let place = try place(), worlds = try platformWorlds(in: place), world = scene == .platformBefore ? worlds.laid : worlds.added
            build = { try place.scene(of: world, isCancelled: $0) }
        case .trackLaid:
            let place = try place(), world = try spurWorld(in: place)
            build = { try place.scene(of: world, isCancelled: $0) }
        case .realLineBefore, .realLineLaid:
            let (wide, laid) = try realLine(in: place()), world = scene == .realLineBefore ? wide.world : laid
            build = { try wide.scene(of: world, isCancelled: $0) }
        case .sidewalkClean:
            let street = try Street()
            build = { try street.scene(of: street.start, isCancelled: $0) }
        case .terrainClean, .terrainLaid:
            let terrain = try terrain(), world = scene == .terrainClean ? terrain.start : terrain.laid
            build = { try terrain.scene(of: world, isCancelled: $0) }
        case .part: return
        }
        scenes.start(scene, ahead: ahead, build)
    }

    private static func place() throws -> Place {
        if let opened { return opened }
        let place = try open()
        opened = place
        return place
    }

    private static func open() throws -> Place {
        let metre = Int64(WorldCoordinate.unitsPerMetre)
        let resources = Map3DRealTrainsTests.resources
        let start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1372, longitudeDegrees: 120.6869)))
        let frame = try XCTUnwrap(RealWorldFrame(world: start))
        let at = frame.worldPosition(latitude: 24.1372, longitude: 120.6869)
        let across = 2_000 * metre
        let world = try LineBuilder.line(through: [PlanPoint(x: Int64(at.x) - across, y: Int64(at.y) - across / 3),
                                                   PlanPoint(x: Int64(at.x) + across, y: Int64(at.y) + across / 3)], in: start)
        let origin = (x: at.x.rounded(), y: at.y.rounded())
        let grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: world.bounds))
        // Six chunks by six.
        let region = try XCTUnwrap(grid.region(of: [Key(column: -3, row: -3), Key(column: 2, row: 2)]))
        return Place(world: world, at: at,
                     tiles: try tiles(),
                     city: CityTileArea.areas(in: resources.appendingPathComponent("BaseMap/city")),
                     temples: try RealTemples(data: Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan_temples.json"))),
                     railways: try XCTUnwrap(Map3DRealTrainsTests.railways), frame: (region, origin.x, origin.y))
    }

    /// 300 m of track on its own, from `from` metres east and north of
    /// the place's middle, east.
    private static func spur(_ world: GameWorld, in place: Place, east: Int64, north: Int64) throws -> (world: GameWorld, edge: TrackEdgeID) {
        var world = world
        let a = try world.buildTrackNode(at: place.point(east: east, north: north))
        let b = try world.buildTrackNode(at: place.point(east: east + 300, north: north))
        let edge = try world.buildTrackEdge(from: a, to: b)
        return (world, edge)
    }

    /// The place with 300 m east from 700 m east and 800 m north: in the
    /// chunk two east and two north of the middle's (column 1, row −2), well
    /// inside the chunk's square in z, within ``reach`` of the next chunk
    /// east.
    private static func spurWorld(in place: Place) throws -> GameWorld {
        try spur(place.world, in: place, east: 700, north: 800).world
    }

    /// The place with track of its own, and with a station's platform on it.
    private static func platformWorlds(in place: Place) throws -> (laid: GameWorld, added: GameWorld) {
        let metre = Int64(WorldCoordinate.unitsPerMetre)
        let (laid, edge) = try spur(place.world, in: place, east: -1_100, north: -900)
        var added = laid
        let station = try added.buildStation(named: "New", at: place.point(east: -950, north: -900).plan)
        try added.addTrackPlatform(station.id, on: edge, from: 40 * metre, to: 260 * metre)
        return (laid, added)
    }

    /// The triangles of `mesh` from `range` of its indices, each as its
    /// three vertices, in no order: a chunk built apart may lay the same
    /// pieces in another order (from sets of another size), which draws
    /// the same picture.
    private static func triangles(_ mesh: Map3DMesh, _ range: Range<Int>) -> [String] {
        stride(from: range.lowerBound, to: range.upperBound, by: 3).map { start in
            (0..<3).map { "\(mesh.vertices[Int(mesh.indices[start + $0])])" }.joined(separator: "|")
        }.sorted()
    }

    private static func triangles(_ mesh: Map3DMesh) -> [String] { triangles(mesh, 0..<mesh.indices.count) }

    /// What of `chunk` draws otherwise than `same`.
    static func differences(_ chunk: Map3DScene.Chunk, _ same: Map3DScene.Chunk) -> [String] {
        func differ(_ a: Map3DMesh, _ b: Map3DMesh) -> Bool {
            (a.vertices != b.vertices || a.indices != b.indices) && triangles(a) != triangles(b)
        }
        var fields: [String] = []
        if chunk.baseIndexCount != same.baseIndexCount { fields.append("base") }
        if chunk.mesh.vertices != same.mesh.vertices || chunk.mesh.indices != same.mesh.indices {
            if triangles(chunk.mesh, 0..<chunk.baseIndexCount) != triangles(same.mesh, 0..<same.baseIndexCount) { fields.append("ground") }
            if triangles(chunk.mesh, chunk.baseIndexCount..<chunk.mesh.indices.count)
                != triangles(same.mesh, same.baseIndexCount..<same.mesh.indices.count) { fields.append("mesh") }
        }
        if differ(chunk.far, same.far) { fields.append("far") }
        if chunk.farBoxes.map({ "\($0)" }).sorted() != same.farBoxes.map({ "\($0)" }).sorted() { fields.append("farBoxes") }
        if differ(chunk.close, same.close) { fields.append("close") }
        if differ(chunk.standIn, same.standIn) { fields.append("standIn") }
        if differ(chunk.shadows, same.shadows) { fields.append("shadows") }
        if chunk.props.map({ "\($0.floats)" }).sorted() != same.props.map({ "\($0.floats)" }).sorted() { fields.append("props") }
        if chunk.signs.map({ "\($0)" }).sorted() != same.signs.map({ "\($0)" }).sorted() { fields.append("signs") }
        if chunk.landmarks.map({ "\($0)" }).sorted() != same.landmarks.map({ "\($0)" }).sorted() { fields.append("landmarks") }
        if chunk.cityTops != same.cityTops { fields.append("cityTops") }
        if chunk.coarse != same.coarse { fields.append("coarse") }
        return fields
    }

    /// `rebuilt` draws as `whole`: every chunk, in no order but for
    /// `allowing` (what a chunk built apart may draw otherwise, decision
    /// 358: the kit scenes kept to a scene's budget), and what the whole
    /// scene works out over all of it.
    private func assertSame(_ rebuilt: Map3DScene, _ whole: Map3DScene, allowing: Set<String> = [],
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(rebuilt.region, whole.region, file: file, line: line)
        XCTAssertEqual(rebuilt.chunks.map { Key(column: $0.column, row: $0.row) }, whole.chunks.map { Key(column: $0.column, row: $0.row) },
                       file: file, line: line)
        // Which chunks differ, and in what (one line each, not the meshes).
        var differing: [String] = []
        for (chunk, same) in zip(rebuilt.chunks, whole.chunks) {
            let fields = Self.differences(chunk, same).filter { !allowing.contains($0) }
            if !fields.isEmpty { differing.append("\(chunk.column),\(chunk.row): \(fields.joined(separator: " "))") }
        }
        XCTAssertEqual(differing, [], file: file, line: line)
        XCTAssertEqual(rebuilt.trackCover.openings, whole.trackCover.openings, file: file, line: line)
        XCTAssertEqual(rebuilt.trackCover.pieces.count, whole.trackCover.pieces.count, file: file, line: line)
        XCTAssertTrue(rebuilt.drawnGround.heights == whole.drawnGround.heights, "drawn ground", file: file, line: line)
        XCTAssertEqual(rebuilt.realTrains?.tracks.map { $0.map(\.lanes) }, whole.realTrains?.tracks.map { $0.map(\.lanes) }, file: file, line: line)
        XCTAssertEqual(rebuilt.realTrains?.tracks.map { $0.map(\.shown) }, whole.realTrains?.tracks.map { $0.map(\.shown) }, file: file, line: line)
        XCTAssertEqual(rebuilt.streetLife.lanes.map(\.path.points), whole.streetLife.lanes.map(\.path.points), file: file, line: line)
        func spots(_ scene: Map3DScene) -> [String] {
            scene.streetLife.spots.map { "\($0.kind) \(String(describing: $0.station)) \($0.people) \($0.width) \($0.path.points)" }.sorted()
        }
        XCTAssertEqual(spots(rebuilt), spots(whole), file: file, line: line)
    }

    /// `a`'s chunks are `b`'s, bit for bit.
    private func assertBitForBit(_ a: Map3DScene, _ b: Map3DScene, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.chunks.map { Key(column: $0.column, row: $0.row) }, b.chunks.map { Key(column: $0.column, row: $0.row) },
                       file: file, line: line)
        let differing = zip(a.chunks, b.chunks).filter { x, y in
            x.mesh.vertices != y.mesh.vertices || x.mesh.indices != y.mesh.indices || x.baseIndexCount != y.baseIndexCount
                || x.far.vertices != y.far.vertices || x.far.indices != y.far.indices || x.farBoxes != y.farBoxes
                || x.close.vertices != y.close.vertices || x.standIn.vertices != y.standIn.vertices
                || x.shadows.vertices != y.shadows.vertices || x.props.map(\.floats) != y.props.map(\.floats)
                || x.signs != y.signs || x.cityTops != y.cityTops || x.coarse != y.coarse || x.cityKits != y.cityKits
                || x.landmarks != y.landmarks
        }.map { "\($0.0.column),\($0.0.row)" }
        XCTAssertEqual(differing, [], file: file, line: line)
    }

    /// `keys` of `old` built again for `world` is the whole scene of
    /// `world`: bit for bit as the same chunks of that scene built again
    /// (so every other chunk is the same in `old` and in it, and what
    /// changed is in `keys`), and drawing as it does but for what a chunk
    /// built apart draws otherwise (`allowing`, decision 358).
    /// `rebuilt` is `keys` of `old` built again, `again` those of `whole`.
    private func assertCaught(_ rebuilt: Map3DScene, again: Map3DScene, whole: Map3DScene, allowing: Set<String>,
                              file: StaticString = #filePath, line: UInt = #line) {
        assertBitForBit(rebuilt, again, file: file, line: line)
        assertSame(rebuilt, whole, allowing: allowing, file: file, line: line)
    }

    /// Track laid: only the chunks round it are built again (of 36), and
    /// the scene is the one built whole.
    func testTrackLaidBuildsOnlyItsChunksAgain() throws {
        try start(.trackLaid)
        let place = try Self.place()
        let old = Self.scene(of: place)
        let laid = try Self.spurWorld(in: place)
        let keys = Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: place.world.railwaySnapshot(), place.world,
                                                                            to: laid.railwaySnapshot(), laid),
                                          in: old, map: WorldRegion(bounds: laid.bounds))
        XCTAssertFalse(keys.isEmpty)
        XCTAssertLessThanOrEqual(keys.count, 9, "\(keys.sorted())")
        XCTAssertTrue(keys.contains(Key(column: 1, row: -2)), "\(keys.sorted())")
        // Nothing near the player's line, which runs south of it.
        XCTAssertFalse(keys.contains(Key(column: 0, row: 0)), "\(keys.sorted())")
        // Built apart, its kit scenes keep to the block's budget (decision
        // 358), as the chunks the camera comes to.
        let rebuilt = Self.laidApart(keys, of: old, for: laid, in: place), whole = try Self.scenes.take(.trackLaid)
        assertCaught(rebuilt, again: place.rebuilt(keys, of: whole, for: laid), whole: whole, allowing: ["close"])
    }

    /// Decision 1863: built again from a scene that let go of its meshes,
    /// the chunks are bit for bit those built again from one that kept
    /// them, and the rest of the scene is the same; and a change made
    /// before the view drew the one before it still has every mesh.
    func testAChangeToASceneThatLetGoOfItsMeshesBuildsTheSame() throws {
        try start()
        let place = try Self.place()
        let old = Self.scene(of: place)
        let first = try Self.spurWorld(in: place)
        let second = try Self.spur(first, in: place, east: -900, north: 900).world
        func keys(_ a: GameWorld, _ b: GameWorld) -> Set<Key> {
            Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: a.railwaySnapshot(), a, to: b.railwaySnapshot(), b),
                                   in: old, map: WorldRegion(bounds: b.bounds))
        }
        let laid = keys(place.world, first), next = keys(first, second)
        XCTAssertFalse(laid.isEmpty)
        XCTAssertFalse(next.isEmpty)
        XCTAssertFalse(next.isSubset(of: laid))
        // The view draws the first scene, and one no view draws at all; then
        // track is laid. Each copy holds the meshes it set aside itself.
        var drawn = old
        drawn.setMeshesAside()
        drawn.letGoOfMeshesOnTheGPU()
        var unseen = old
        unseen.setMeshesAside()
        let afterDrawn = try Self.together({ [drawn] in place.rebuilt(laid, of: drawn, for: first) }, { [unseen] in place.rebuilt(laid, of: unseen, for: first) },
                                           { Self.laidApart(laid, of: old, for: first, in: place) })
        let kept = afterDrawn[2]
        var rebuilt = afterDrawn[0]
        rebuilt.setMeshesAside()
        // More track before the view drew that one.
        let afterNext = try Self.together({ [rebuilt] in place.rebuilt(next, of: rebuilt, for: second) }, { place.rebuilt(next, of: kept, for: second) })
        let keptNext = afterNext[1]
        func assertMeshes(_ chunks: [Map3DScene.Chunk], are scene: Map3DScene, at wanted: Set<Key>, line: UInt = #line) {
            let same = scene.chunks.filter { wanted.contains(Key(column: $0.column, row: $0.row)) }
            XCTAssertEqual(chunks.count, same.count, line: line)
            for (a, b) in zip(chunks, same) {
                XCTAssertTrue(a.column == b.column && a.row == b.row && a.mesh.vertices == b.mesh.vertices && a.mesh.indices == b.mesh.indices
                    && a.baseIndexCount == b.baseIndexCount && a.far.vertices == b.far.vertices && a.far.indices == b.far.indices
                    && a.farBoxes == b.farBoxes && a.close.vertices == b.close.vertices && a.close.indices == b.close.indices
                    && a.standIn.vertices == b.standIn.vertices && a.shadows.vertices == b.shadows.vertices
                    && a.facade.vertices == b.facade.vertices && a.cityKits == b.cityKits && a.landmarks == b.landmarks && a.cityTops == b.cityTops,
                    "\(a.column),\(a.row)", line: line)
            }
        }
        let all = Set(kept.chunks.map { Key(column: $0.column, row: $0.row) })

        assertMeshes(rebuilt.chunksWithMeshes(at: laid), are: kept, at: laid)
        XCTAssertEqual(rebuilt.chunksWithoutMeshes(), all.subtracting(laid), "drawn already, and not built again")
        // What is kept of every chunk is what the whole one keeps.
        var whole = kept
        whole.setMeshesAside()
        XCTAssertEqual(rebuilt.chunks.map { $0.letGo?.faces }, whole.chunks.map { $0.letGo?.faces })
        XCTAssertEqual(rebuilt.triangleCount, kept.triangleCount)
        XCTAssertEqual(rebuilt.trackCover.openings, kept.trackCover.openings)
        XCTAssertTrue(rebuilt.drawnGround.heights == kept.drawnGround.heights)
        XCTAssertEqual(rebuilt.streetLife.spots.count, kept.streetLife.spots.count)

        // The later one has both changes' chunks.
        var later = afterNext[0]
        later.setMeshesAside()
        assertMeshes(later.chunksWithMeshes(at: laid.union(next)), are: keptNext, at: laid.union(next))
        // Drawn only then, the scene before it lets go of its own; the
        // later one's are not touched.
        rebuilt.letGoOfMeshesOnTheGPU()
        XCTAssertTrue(later.chunksWithoutMeshes(at: laid.union(next)).isEmpty)

        // And one no view drew at all still has every chunk's.
        var changed = afterDrawn[1]
        changed.setMeshesAside()
        assertMeshes(changed.chunksWithMeshes(), are: kept, at: all)
        // Nothing changed within the scene: its meshes come along.
        XCTAssertTrue(place.rebuilt([], of: changed, for: first).chunksWithoutMeshes().isEmpty)
    }

    /// A station's platform added on track already there, and the track
    /// taken up again: each time only the chunks round it are built
    /// again, and the scene is the one built whole but for what building
    /// apart draws otherwise.
    func testAPlatformAddedAndTrackTakenUpBuildOnlyTheirChunksAgain() throws {
        try start(.platformBefore, .platformAdded)
        let place = try Self.place()
        let (laid, platformed) = try Self.platformWorlds(in: place)
        let clean = Self.scene(of: place)
        let before = try Self.scenes.take(.platformBefore), whole = try Self.scenes.take(.platformAdded)
        let keys = Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: laid.railwaySnapshot(), laid,
                                                                            to: platformed.railwaySnapshot(), platformed),
                                          in: before, map: WorldRegion(bounds: laid.bounds))
        XCTAssertFalse(keys.isEmpty)
        XCTAssertLessThan(keys.count, 36 / 2, "\(keys.sorted())")
        // Here the parks' and temples' scenes, nearest the middle of what
        // is built first, also fall otherwise built apart, and the city
        // lots they keep clear with them (decision 358).
        let apart: Set<String> = ["close", "mesh", "far", "cityTops", "props", "shadows", "farBoxes", "signs", "standIn"]
        // Taken up again: back to the scene without it.
        let back = Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: laid.railwaySnapshot(), laid,
                                                                            to: place.world.railwaySnapshot(), place.world),
                                          in: before, map: WorldRegion(bounds: laid.bounds))
        XCTAssertFalse(back.isEmpty)
        XCTAssertLessThan(back.count, 36 / 2, "\(back.sorted())")
        let parts = try Self.together({ place.rebuilt(keys, of: before, for: platformed) }, { place.rebuilt(keys, of: whole, for: platformed) },
                                      { place.rebuilt(back, of: before, for: place.world) }, { place.rebuilt(back, of: clean, for: place.world) })
        assertCaught(parts[0], again: parts[1], whole: whole, allowing: apart)
        assertCaught(parts[2], again: parts[3], whole: clean, allowing: apart)
    }

    /// The place on a map of eight chunks by eight, and its world with track
    /// laid on a straight of the Taiwan Railway's viaduct.
    private static func realLine(in place: Place) throws -> (wide: Place, laid: GameWorld) {
        let metre = Int64(WorldCoordinate.unitsPerMetre)
        let origin = (x: place.frame.originX, y: place.frame.originY)
        let grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: place.world.bounds))
        let region = try XCTUnwrap(grid.region(of: [Key(column: -4, row: -4), Key(column: 3, row: 3)]))
        let wide = Place(world: place.world, at: place.at, tiles: place.tiles, city: place.city, temples: place.temples,
                         railways: place.railways, frame: (region, origin.x, origin.y))
        // A straight of the Taiwan Railway's on a bridge, 150–400 m, the
        // nearest the middle the player's line lets track be laid on.
        let frame = try XCTUnwrap(RealWorldFrame(world: place.world))
        let inner = 1_500 * Double(metre)
        var straights: [(a: WorldCoordinate, b: WorldCoordinate, off: Double)] = []
        for track in try XCTUnwrap(place.railways.tracks).tracks where track.system == "tra_sched" && track.kind == .bridge && !track.isService {
            let world = track.points.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            for index in world.indices.dropFirst() {
                let a = world[index - 1], b = world[index]
                guard [a, b].allSatisfy({ abs($0.x - place.at.x) < inner && abs($0.y - place.at.y) < inner }) else { continue }
                let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / Double(metre)
                guard length >= 150, length <= 400 else { continue }
                straights.append((WorldCoordinate(x: Int64(a.x.rounded()), y: Int64(a.y.rounded())),
                                  WorldCoordinate(x: Int64(b.x.rounded()), y: Int64(b.y.rounded())),
                                  abs(a.x + b.x - 2 * place.at.x) + abs(a.y + b.y - 2 * place.at.y)))
            }
        }
        var laid: GameWorld?
        for straight in straights.sorted(by: { $0.off < $1.off }) {
            var world = place.world
            guard let a = try? world.buildTrackNode(at: straight.a), let b = try? world.buildTrackNode(at: straight.b),
                  (try? world.buildTrackEdge(from: a, to: b)) != nil else { continue }
            laid = world
            break
        }
        return (wide, try XCTUnwrap(laid, "no straight of the real viaduct near Taichung to lay track on"))
    }

    /// Review L11-1: track laid on a real line (here a straight stretch
    /// of the Taiwan Railway's viaduct through Taichung) hides that
    /// stretch of the real track, and the rest of the real track, on to
    /// the end of its window kilometres away, is still laid as the whole
    /// scene lays it: the chunks round the change built again are the
    /// scene built whole, on a map of eight chunks by eight.
    func testTrackLaidOnARealLineBuildsOnlyItsChunksAgain() throws {
        try start(.realLineBefore, .realLineLaid)
        let place = try Self.place()
        let (wide, laidWorld) = try Self.realLine(in: place)
        let old = try Self.scenes.take(.realLineBefore), whole = try Self.scenes.take(.realLineLaid)
        let keys = Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: place.world.railwaySnapshot(), place.world,
                                                                            to: laidWorld.railwaySnapshot(), laidWorld),
                                          in: old, map: WorldRegion(bounds: laidWorld.bounds))
        XCTAssertFalse(keys.isEmpty)
        XCTAssertLessThan(keys.count, 64 / 2, "\(keys.sorted())")
        // The real track there is hidden under the player's.
        XCTAssertNotEqual(whole.realTrains?.tracks.map { $0.map(\.shown) }, old.realTrains?.tracks.map { $0.map(\.shown) })
        let parts = try Self.together({ wide.rebuilt(keys, of: old, for: laidWorld) }, { wide.rebuilt(keys, of: whole, for: laidWorld) })
        assertCaught(parts[0], again: parts[1], whole: whole, allowing: ["close"])
    }

    /// Nothing changed, nothing to build; an edge changed counts where it
    /// was and where it is.
    func testChangesAreWhereTheTrackWasAndIs() throws {
        let place = try Self.place()
        let world = place.world
        XCTAssertTrue(Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: world.railwaySnapshot(), world).isEmpty)
        let laid = try Self.spur(world, in: place, east: 700, north: 800).world
        let points = Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: laid.railwaySnapshot(), laid)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        XCTAssertFalse(points.isEmpty)
        for point in points {
            XCTAssertGreaterThanOrEqual(point.x, place.at.x + 699 * metre)
            XCTAssertLessThanOrEqual(point.x, place.at.x + 1_001 * metre)
        }
        // And the other way, taken up.
        XCTAssertEqual(Map3DSceneRebuild.changes(from: laid.railwaySnapshot(), laid, to: world.railwaySnapshot(), world).count, points.count)
    }

    /// Playable 3D (Step 3): placing or demolishing a company building reports
    /// its world centre so the 3D scene rebuilds only the touched chunks
    /// instead of launching a 600-chunk whole-scene rebuild.
    func testPlacedBuildingAddedOrRemovedReportsChangePointForIncrementalRebuild() throws {
        var world = GameWorld(
            bounds: GameWorld.newGameBounds,
            economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        let before = world
        let site = PlanPoint(x: 3_000 * metre, y: 4_000 * metre)
        _ = try world.placeBuilding(.departmentStore, at: site)

        let added = Map3DSceneRebuild.changes(from: before.railwaySnapshot(), before, to: world.railwaySnapshot(), world)
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added[0].x, Double(site.x), accuracy: 0.01)
        XCTAssertEqual(added[0].y, Double(site.y), accuracy: 0.01)

        let removed = Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: before.railwaySnapshot(), before)
        XCTAssertEqual(removed.count, 1)
        XCTAssertEqual(removed[0].x, Double(site.x), accuracy: 0.01)
        XCTAssertEqual(removed[0].y, Double(site.y), accuracy: 0.01)
    }

    /// Decision 1183: lazy `readLand`/`readRoads` loading base-map road cells
    /// into `world.roads` on a real-world map (e.g. tapping Kumamoto with the
    /// building tool) must not change `Map3DSceneKey`, because real-world 3D
    /// scenes draw base roads from `BaseMapTiles` and only read `ownRoads`.
    /// Made-up maps still track `roads` so seeded streets update.
    func testRealWorldSceneKeyIgnoresLazyBaseMapRoadReads() throws {
        var realWorld = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 32.8031, longitudeDegrees: 130.7079)))
        realWorld.enableRoads()
        let keyBefore = Map3DSceneKey(world: realWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        let block = LandBlock(row: 1, column: 1)
        let cell = CellPosition(row: block.row * Land.blockCells, column: block.column * Land.blockCells)
        try realWorld.setRoads([cell], in: [block])
        let keyAfterRead = Map3DSceneKey(world: realWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertEqual(keyBefore, keyAfterRead, "Lazy base-map road reads must not invalidate a real-world 3D scene")

        // Player-built roads (`ownRoads`) on a real-world map still invalidate.
        realWorld.roads?.built.insert(cell)
        let keyAfterOwnRoad = Map3DSceneKey(world: realWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertNotEqual(keyAfterRead, keyAfterOwnRoad)

        // Made-up maps (geoAnchor == nil) still track `roads` for seeded streets.
        var madeUp = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        madeUp.enableRoads()
        let madeUpBefore = Map3DSceneKey(world: madeUp, hasHeights: false, palette: .standard, playerDoorsChosen: "")
        try madeUp.setRoads([cell], in: [block])
        let madeUpAfter = Map3DSceneKey(world: madeUp, hasHeights: false, palette: .standard, playerDoorsChosen: "")
        XCTAssertNotEqual(madeUpBefore, madeUpAfter)
    }

    /// Decision 1183: replacing a building with the same total count (e.g.
    /// undo/demolish + place) must still change `Map3DSceneKey` so `pendingBuilt`
    /// never gets stuck, and both department-store replacements and railway
    /// museum placement route through incremental `differsOnlyInTrack`.
    func testSceneKeyDetectsSameCountBuildingReplacementAndMuseumAsIncremental() throws {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 32.8031, longitudeDegrees: 130.7079)))
        world.economy = GameEconomy(balance: 1_000_000_000, costs: testCosts)
        let siteA = PlanPoint(x: 3_000 * metre, y: 4_000 * metre)
        let siteB = PlanPoint(x: 3_400 * metre, y: 4_000 * metre)
        let first = try world.placeBuilding(.departmentStore, at: siteA)
        let keyA = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")

        try world.removePlacedBuilding(first.id)
        _ = try world.placeBuilding(.departmentStore, at: siteB)
        let keyB = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertEqual(keyA.buildings, keyB.buildings)
        XCTAssertNotEqual(keyA, keyB)
        XCTAssertTrue(keyA.differsOnlyInTrack(from: keyB))

        // Placing a railway museum changes `exhibits` alongside `placedBuildings`
        // and must still use incremental chunk rebuild instead of a 600-chunk rebuild.
        var museumWorld = world
        _ = try museumWorld.placeBuilding(.railwayMuseum, at: PlanPoint(x: 4_000 * metre, y: 4_000 * metre))
        let keyMuseum = Map3DSceneKey(world: museumWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertTrue(keyB.differsOnlyInTrack(from: keyMuseum))
    }

    /// Decision 1183: `differsOnlyInTrackOrWeek` allows an incremental edit to
    /// branch from an already-displayed scene when a weekly skyline rebuild is
    /// still in flight, while rejecting structural/palette changes.
    func testSceneKeyDiffersOnlyInTrackOrWeekAllowsIncrementalBranchOverWeeklyRollover() throws {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 32.8031, longitudeDegrees: 130.7079)))
        world.economy = GameEconomy(balance: 1_000_000_000, costs: testCosts)
        let keyWeek0 = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")

        world.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + 7 * GameTime.secondsPerDay))
        _ = try world.placeBuilding(.departmentStore, at: PlanPoint(x: 3_000 * metre, y: 4_000 * metre))
        let keyWeek1Built = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertFalse(keyWeek0.differsOnlyInTrack(from: keyWeek1Built))
        XCTAssertTrue(keyWeek0.differsOnlyInTrackOrWeek(from: keyWeek1Built))

        let keyOtherPalette = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .colourBlindSafe, playerDoorsChosen: "")
        XCTAssertFalse(keyWeek0.differsOnlyInTrackOrWeek(from: keyOtherPalette))
    }

    /// Decision 1229: `mapPackChanges` invalidates geo-anchored 3D scenes for
    /// a full rebuild (not incremental) when a prefecture pack arrives or is
    /// removed, while leaving blank made-up maps untouched.
    func testSceneKeyInvalidatesRealWorldSceneOnMapPackChanges() throws {
        let realWorld = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 32.8031, longitudeDegrees: 130.7079)))
        let keyA = Map3DSceneKey(world: realWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "", mapPackChanges: 1)
        let keyB = Map3DSceneKey(world: realWorld, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "", mapPackChanges: 2)
        XCTAssertEqual(keyA.mapPackChanges, 1)
        XCTAssertEqual(keyB.mapPackChanges, 2)
        XCTAssertNotEqual(keyA, keyB)
        XCTAssertFalse(keyA.differsOnlyInTrack(from: keyB))
        XCTAssertFalse(keyA.differsOnlyInTrackOrWeek(from: keyB))

        let madeUp = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let blankA = Map3DSceneKey(world: madeUp, hasHeights: false, palette: .standard, playerDoorsChosen: "", mapPackChanges: 1)
        let blankB = Map3DSceneKey(world: madeUp, hasHeights: false, palette: .standard, playerDoorsChosen: "", mapPackChanges: 2)
        XCTAssertEqual(blankA.mapPackChanges, 0)
        XCTAssertEqual(blankA, blankB)
    }

    /// Decision 1183: on incremental edits in streamed areas outside `scene.region`,
    /// untouched streamed chunks passed via `freshKept` stay built (not stale)
    /// while dirty chunks removed from `kept` are scheduled immediately.
    func testStreamingWindowPreservesUntouchedKeptChunksAndRebuildsDirtyChunkImmediately() {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let map = WorldRegion(minX: 0, minY: 0, maxX: 120_000 * metre, maxY: 120_000 * metre)
        let grid = Map3DStreaming(originX: 10_000 * metre, originY: 10_000 * metre, map: map)
        let sceneRegion = grid.region(of: [Key(column: -2, row: -2), Key(column: 1, row: 1)])!

        // Kumamoto streamed chunks far outside Fukuoka's `sceneRegion`.
        let dirty = Key(column: 60, row: 60)
        let neighbour = Key(column: 61, row: 60)
        let farCoarse = Key(column: 62, row: 60)
        let cleanKept: Set<Key> = [neighbour, farCoarse]

        var window = Map3DStreaming.Window(
            grid: grid,
            region: sceneRegion,
            generation: 2,
            kept: cleanKept,
            freshKept: cleanKept,
            keptCoarse: [farCoarse]
        )
        XCTAssertTrue(window.stale.isEmpty, "Untouched streamed chunks must not be marked stale on incremental edits")
        XCTAssertTrue(window.built.contains(neighbour))
        XCTAssertTrue(window.built.contains(farCoarse))
        XCTAssertTrue(window.coarse.contains(farCoarse))
        XCTAssertFalse(window.built.contains(dirty))

        let side = Map3DScene.chunkSize
        let target = Map3DPoint((Float(dirty.column) + 0.5) * side, 0, (Float(dirty.row) + 0.5) * side)
        let step = window.step(target: target, at: 1.0)
        XCTAssertTrue(step.build.contains(dirty), "Dirty streamed chunk must be scheduled immediately on the first step")
    }

    /// Round Taichung Station without a line, on flat ground: four chunks by
    /// four of the base map alone.
    private struct Street: Sendable {
        let start: GameWorld, tiles: BaseMapTiles
        let frame: (region: WorldRegion, originX: Double, originY: Double)

        init() throws {
            start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1372, longitudeDegrees: 120.6869)))
            let at = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: 24.1372, longitude: 120.6869)
            let origin = (x: at.x.rounded(), y: at.y.rounded())
            let grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: start.bounds))
            frame = (try XCTUnwrap(grid.region(of: [Key(column: -2, row: -2), Key(column: 1, row: 1)])), origin.x, origin.y)
            tiles = try Map3DSceneRebuildTests.tiles()
        }

        func scene(of world: GameWorld, isCancelled: () -> Bool = { false }) throws -> Map3DScene {
            try Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: frame, baseMap: tiles,
                           cityTiles: [], heights: nil, lineBands: nil, railways: nil, temples: nil, isCancelled: isCancelled)
        }

        func rebuilt(_ keys: Set<Key>, of old: Map3DScene, for world: GameWorld) -> Map3DScene {
            Map3DScene(rebuilding: keys, of: old, world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world),
                       baseMap: tiles, cityTiles: [], lineBands: nil, railways: nil, temples: nil)
        }
    }

    /// Decision 1210: incremental rebuilds keep pre-clearance `.sidewalk` spots
    /// with their pre-lift `ground` paths so crossing ramps are never
    /// double-lifted, and sidewalks clipped or deleted by track are restored
    /// cleanly when that track is taken up again.
    func testIncrementalRebuildClipsAndRestoresSidewalkSpotsWithoutDoubleLift() throws {
        try self.start(.sidewalkClean)
        let street = try Street(), start = street.start
        func worldCoord(_ p: Map3DPoint, in base: Map3DScene) -> WorldCoordinate {
            let pos = base.worldPosition(of: p)
            return WorldCoordinate(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded()))
        }

        let clean = try Self.scenes.take(.sidewalkClean)
        let sidewalk = try XCTUnwrap(clean.streetLife.spots.first { spot in
            guard spot.kind == .sidewalk, spot.path.length >= 160 else { return false }
            let mid = spot.path.at(spot.path.length / 2).point
            return abs(mid.x) < 400 && abs(mid.z) < 400
        })

        // Track 1 crosses the sidewalk squarely (creating a level crossing that
        // lifts the sidewalk); Track 2 runs directly along another stretch of
        // the same sidewalk (clipping it without a crossing).
        var laid = start
        let crossPlace = sidewalk.path.at(30)
        let crossA = try laid.buildTrackNode(at: worldCoord(crossPlace.point - crossPlace.right * 80, in: clean))
        let crossB = try laid.buildTrackNode(at: worldCoord(crossPlace.point + crossPlace.right * 80, in: clean))
        _ = try laid.buildTrackEdge(from: crossA, to: crossB)

        let alongA = try laid.buildTrackNode(at: worldCoord(sidewalk.path.at(90).point, in: clean))
        let alongB = try laid.buildTrackNode(at: worldCoord(sidewalk.path.at(150).point, in: clean))
        _ = try laid.buildTrackEdge(from: alongA, to: alongB)

        let laidKeys = Map3DSceneRebuild.keys(
            round: Map3DSceneRebuild.changes(from: start.railwaySnapshot(), start, to: laid.railwaySnapshot(), laid),
            in: clean,
            map: WorldRegion(bounds: laid.bounds)
        )
        XCTAssertFalse(laidKeys.isEmpty)

        let scenes = try Self.together({ [laid] in street.rebuilt(laidKeys, of: clean, for: laid) }, { [laid] in try! street.scene(of: laid) })
        let rebuiltLaid = scenes[0], wholeLaid = scenes[1]
        XCTAssertFalse(wholeLaid.levelCrossings.isEmpty, "expected crossing track to create a level crossing")
        XCTAssertNotEqual(
            rebuiltLaid.streetLife.spots.map(\.path.points),
            clean.streetLife.spots.map(\.path.points),
            "expected track to lift and clip the sidewalk spot"
        )
        assertSame(rebuiltLaid, wholeLaid, allowing: ["close"])

        // Taking the tracks back up from the incremental scene restores every
        // clipped/deleted and lifted sidewalk spot identically to `clean`.
        let backKeys = Map3DSceneRebuild.keys(
            round: Map3DSceneRebuild.changes(from: laid.railwaySnapshot(), laid, to: start.railwaySnapshot(), start),
            in: rebuiltLaid,
            map: WorldRegion(bounds: start.bounds)
        )
        let rebuiltBack = street.rebuilt(backKeys, of: rebuiltLaid, for: start)
        assertSame(rebuiltBack, clean, allowing: ["close"])
    }

    /// Round Taichung Station on its real ground and water, five chunks by
    /// five, and with an elevated track ~180 m north of the Imperial Sugar
    /// Factory's surveyed ground: its held cells snap neighbouring corners
    /// between levelled and raw terrain heights.
    private struct Terrain: Sendable {
        let start: GameWorld, laid: GameWorld
        let tiles: BaseMapTiles, water: WaterGrid, heights: HeightGrid, grid: Map3DStreaming
        let frame: (region: WorldRegion, originX: Double, originY: Double)

        init() throws {
            let resources = Map3DRealTrainsTests.resources, metre = Int64(WorldCoordinate.unitsPerMetre)
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1372, longitudeDegrees: 120.6869))
            let startFrame = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
            water = try WaterGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_water.json"), options: .alwaysMapped))
            heights = try HeightGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_heights.dat"), options: .alwaysMapped))
            tiles = try Map3DSceneRebuildTests.tiles()
            var start = GameWorld.newGame(anchor: anchor, water: water.cells(frame: startFrame, bounds: GameWorld.newGameBounds))
            try start.mapGround()
            let at = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: 24.1372, longitude: 120.6869)
            let origin = (x: at.x.rounded(), y: at.y.rounded())
            grid = Map3DStreaming(originX: origin.x, originY: origin.y, map: WorldRegion(bounds: start.bounds))
            frame = (try XCTUnwrap(grid.region(of: [Key(column: -2, row: -2), Key(column: 2, row: 2)])), origin.x, origin.y)

            let pA = PlanPoint(x: Int64(at.x) + 460 * metre, y: Int64(at.y) - 240 * metre)
            let pB = PlanPoint(x: Int64(at.x) + 680 * metre, y: Int64(at.y) - 240 * metre)
            try start.readGround(under: [pA, pB], from: heights)
            var laid = start
            let zA = (laid.groundHeight(at: pA) ?? 0) + 10 * metre
            let zB = (laid.groundHeight(at: pB) ?? 0) + 10 * metre
            let a = try laid.buildTrackNode(at: WorldCoordinate(x: pA.x, y: pA.y, z: zA))
            let b = try laid.buildTrackNode(at: WorldCoordinate(x: pB.x, y: pB.y, z: zB))
            _ = try laid.buildTrackEdge(from: a, to: b, structure: .elevated)
            self.start = start
            self.laid = laid
        }

        func scene(of world: GameWorld, isCancelled: () -> Bool) throws -> Map3DScene {
            try Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: frame, baseMap: tiles,
                           cityTiles: [], heights: heights, lineBands: nil, railways: nil, temples: nil, water: water, isCancelled: isCancelled)
        }

        func rebuilt(_ keys: Set<Key>, of old: Map3DScene, for world: GameWorld) -> Map3DScene {
            Map3DScene(rebuilding: keys, of: old, world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world),
                       baseMap: tiles, cityTiles: [], heights: heights, lineBands: nil, railways: nil, temples: nil, water: water)
        }
    }

    /// Decision 2489: on real terrain with surveyed grounds
    /// (`Map3DTaichungSugarFactory.ground` and `Map3DLevelledGround`), laying
    /// or removing track shifts held ground corners and road beds inside the
    /// rebuilt chunks; incremental rebuilds must re-evaluate the affected
    /// roads' lanes and sidewalks (including long roads crossing the rebuilt
    /// chunk boundary) to match a whole-scene build, and restore them cleanly
    /// when the track is taken up again.
    func testIncrementalRebuildUpdatesStreetLifeOnRealTerrainAndSurveyedGround() throws {
        try self.start(.terrainClean, .terrainLaid)
        let terrain = try Self.terrain(), start = terrain.start, laid = terrain.laid, grid = terrain.grid
        let clean = try Self.scenes.take(.terrainClean)
        let laidKeys = Map3DSceneRebuild.keys(
            round: Map3DSceneRebuild.changes(from: start.railwaySnapshot(), start, to: laid.railwaySnapshot(), laid),
            in: clean,
            map: WorldRegion(bounds: laid.bounds)
        )
        XCTAssertFalse(laidKeys.isEmpty)
        XCTAssertLessThan(laidKeys.count, 25 / 2, "\(laidKeys.sorted())")

        let rebuiltLaid = terrain.rebuilt(laidKeys, of: clean, for: laid), wholeLaid = try Self.scenes.take(.terrainLaid)
        // Confirm the edit actually moved street-life heights on real terrain
        // (including at least one lane spanning inside and outside `laidKeys`).
        let cleanLanes = clean.streetLife.lanes.map(\.path.points)
        let wholeLanes = wholeLaid.streetLife.lanes.map(\.path.points)
        XCTAssertNotEqual(cleanLanes, wholeLanes, "expected held ground corners to move nearby street-life heights")
        let changedIndices = zip(cleanLanes, wholeLanes).enumerated().compactMap { $0.element.0 != $0.element.1 ? $0.offset : nil }
        XCTAssertTrue(changedIndices.contains { idx in
            let pts = wholeLaid.streetLife.lanes[idx].path.points
            let hasIn = pts.contains { laidKeys.contains(grid.key(of: $0)) }
            let hasOut = pts.contains { !laidKeys.contains(grid.key(of: $0)) }
            return hasIn && hasOut
        }, "expected at least one changed lane crossing the rebuilt chunk boundary")
        assertSame(rebuiltLaid, wholeLaid, allowing: ["close"])

        // Taking the track back up restores street-life heights identically to `clean`.
        let backKeys = Map3DSceneRebuild.keys(
            round: Map3DSceneRebuild.changes(from: laid.railwaySnapshot(), laid, to: start.railwaySnapshot(), start),
            in: rebuiltLaid,
            map: WorldRegion(bounds: start.bounds)
        )
        let rebuiltBack = terrain.rebuilt(backKeys, of: rebuiltLaid, for: start)
        assertSame(rebuiltBack, clean, allowing: ["close"])
    }

    /// Decision 1232: laying tracks that expand `WorldRegion.built(in:)` on a
    /// streaming real-world map (e.g. extending outward from Kokura) must keep
    /// `Map3DSceneRebuild.fits` true instead of invalidating the scene into
    /// concurrent 600-chunk whole-scene rebuilds; `focus == nil` also stays
    /// incremental while a distant new focus still triggers a fresh scene.
    func testFitsStaysTrueWhenNewTrackExpandsWorldBuiltRegionAndWithNilFocus() throws {
        var world = GameWorld.newGame(
            anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.8868, longitudeDegrees: 130.8825)),
            bounds: try WorldBounds(width: 80_000 * metre, height: 80_000 * metre),
            land: []
        )
        world.economy = GameEconomy(balance: 1_000_000_000, costs: testCosts)
        let focus = (x: 40_000 * Double(metre), y: 40_000 * Double(metre))
        let old = Map3DScene(world: world, focus: focus)

        // Four consecutive +16 m elevated segments extending outward past `old.region`.
        var after = world
        let xs: [Int64] = [40_200, 40_600, 41_100, 41_700, 42_300]
        let nodes = try xs.map { try after.buildTrackNode(at: WorldCoordinate(x: $0 * metre, y: 40_000 * metre, z: 16 * metre)) }
        for index in 0..<(nodes.count - 1) {
            _ = try after.buildTrackEdge(from: nodes[index], to: nodes[index + 1], structure: .elevated)
        }

        XCTAssertNotEqual(
            Map3DScene.region(world: after, focus: focus),
            old.region,
            "Sanity check: outward track expansion widens Map3DScene.region"
        )
        XCTAssertTrue(Map3DSceneRebuild.fits(old, world: after, focus: focus))
        XCTAssertTrue(Map3DSceneRebuild.fits(old, world: after, focus: nil))
        XCTAssertFalse(
            Map3DSceneRebuild.fits(old, world: after, focus: (x: 5_000 * Double(metre), y: 5_000 * Double(metre))),
            "A distant new focus must still build a fresh scene around the new city"
        )

        let madeUp = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let madeUpScene = Map3DScene(world: madeUp)
        XCTAssertFalse(Map3DSceneRebuild.fits(madeUpScene, world: madeUp, focus: nil))
    }

    /// Decision 1232: laying guideway track (monorail/maglev/suspended) must
    /// route through incremental `differsOnlyInTrack`; `pinningWeek(to:)` keeps
    /// 6000× weekly rollovers from cancelling active 3D quick-building while
    /// `differsOnlyInWeek` and `hasIncrementalChange` distinguish pure weekly
    /// skyline ticks from unrendered player construction edits.
    func testSceneKeyGuidewayIncrementalAndWeekPinning() throws {
        var world = GameWorld.newGame(
            anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.8868, longitudeDegrees: 130.8825)),
            bounds: try WorldBounds(width: 20_000 * metre, height: 20_000 * metre),
            land: []
        )
        world.economy = GameEconomy(balance: 1_000_000_000, costs: testCosts)
        let keyBefore = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")

        let a = try world.buildTrackNode(at: WorldCoordinate(x: 10_000 * metre, y: 10_000 * metre, z: 16 * metre))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 10_400 * metre, y: 10_000 * metre, z: 16 * metre))
        _ = try world.buildTrackEdge(from: a, to: b, structure: .elevated, system: .straddle)
        let keyGuideway = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")

        XCTAssertTrue(keyBefore.differsOnlyInTrack(from: keyGuideway))
        XCTAssertTrue(keyBefore.hasIncrementalChange(comparedTo: keyGuideway))
        XCTAssertFalse(keyBefore.differsOnlyInWeek(from: keyGuideway))

        // Weekly rollover at 6000× with no construction edits.
        world.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + 7 * GameTime.secondsPerDay))
        let keyNextWeek = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertTrue(keyGuideway.differsOnlyInWeek(from: keyNextWeek))
        XCTAssertFalse(keyGuideway.hasIncrementalChange(comparedTo: keyNextWeek))
        XCTAssertEqual(keyNextWeek.pinningWeek(to: keyGuideway), keyGuideway)

        // Placing a building after the week rolled over still counts as an
        // incremental player edit over `keyGuideway`, both pinned and unpinned.
        _ = try world.placeBuilding(.departmentStore, at: PlanPoint(x: 10_800 * metre, y: 10_400 * metre))
        let keyNextWeekBuilding = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertTrue(keyGuideway.differsOnlyInTrackOrWeek(from: keyNextWeekBuilding))
        XCTAssertTrue(keyGuideway.hasIncrementalChange(comparedTo: keyNextWeekBuilding))
        XCTAssertFalse(keyGuideway.differsOnlyInWeek(from: keyNextWeekBuilding))
        XCTAssertTrue(keyGuideway.differsOnlyInTrack(from: keyNextWeekBuilding.pinningWeek(to: keyGuideway)))

        // Map-pack changes (Decision 1229) stay non-incremental and are
        // preserved when pinning `week` during 3D quick-building.
        let keyNewPack = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "", mapPackChanges: 2)
        let pinnedNewPack = keyNewPack.pinningWeek(to: keyGuideway)
        XCTAssertEqual(pinnedNewPack.mapPackChanges, 2)
        XCTAssertFalse(keyGuideway.differsOnlyInTrack(from: pinnedNewPack))
        XCTAssertFalse(keyGuideway.differsOnlyInTrackOrWeek(from: keyNewPack))
        XCTAssertFalse(keyGuideway.differsOnlyInWeek(from: keyNewPack))
    }

    /// Decision 1232: laying track in a streamed city far outside `old.region`
    /// (`keys.isEmpty`, e.g. Kokura while `old` is centred on Fukuoka) reuses
    /// `old`'s chunks and ground grid while refreshing `trackCover` for the
    /// streamed chunks.
    func testEmptyKeysRebuildReusesInitialSceneAndRefreshesTrackCoverForStreamedTrack() throws {
        var world = GameWorld.newGame(
            anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 33.5902, longitudeDegrees: 130.4207)),
            bounds: try WorldBounds(width: 80_000 * metre, height: 80_000 * metre),
            land: []
        )
        world.economy = GameEconomy(balance: 1_000_000_000, costs: testCosts)
        let fukuoka = (x: 15_000 * Double(metre), y: 65_000 * Double(metre))
        let old = Map3DScene(world: world, focus: fukuoka)

        var after = world
        let a = try after.buildTrackNode(at: WorldCoordinate(x: 65_000 * metre, y: 15_000 * metre, z: 16 * metre))
        let b = try after.buildTrackNode(at: WorldCoordinate(x: 65_400 * metre, y: 15_000 * metre, z: 16 * metre))
        _ = try after.buildTrackEdge(from: a, to: b, structure: .elevated)

        let changedPoints = Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: after.railwaySnapshot(), after)
        let keys = Map3DSceneRebuild.keys(round: changedPoints, in: old, map: WorldRegion(bounds: after.bounds))
        XCTAssertFalse(changedPoints.isEmpty)
        XCTAssertTrue(keys.isEmpty)

        let rebuilt = Map3DScene(rebuilding: keys, of: old, world: after, snapshot: after.railwaySnapshot(), skyline: CitySkyline(world: after))
        XCTAssertEqual(rebuilt.chunks.count, old.chunks.count)
        XCTAssertEqual(rebuilt.drawnGround.heights, old.drawnGround.heights)
        XCTAssertGreaterThan(rebuilt.trackCover.pieces.count, old.trackCover.pieces.count)
    }

    /// Decision 1232: `Map3DStreaming.Window.step(priority:)` rebuilds edited
    /// streamed chunks first in a tight block (without filling unrelated
    /// distant chunks or waiting behind coarse upgrades or memory `room`).
    func testStreamingWindowPrioritizesEditedDirtyChunksTightlyEvenWithoutRoom() throws {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let map = WorldRegion(minX: 0, minY: 0, maxX: 120_000 * metre, maxY: 120_000 * metre)
        let grid = Map3DStreaming(originX: 10_000 * metre, originY: 10_000 * metre, map: map)
        let sceneRegion = try XCTUnwrap(grid.region(of: [Key(column: -2, row: -2), Key(column: 1, row: 1)]))

        let targetChunk = Key(column: 60, row: 60)
        let dirtyA = Key(column: 61, row: 60)
        let dirtyB = Key(column: 61, row: 61)
        let editedDirty: Set<Key> = [dirtyA, dirtyB]

        var window = Map3DStreaming.Window(
            grid: grid,
            region: sceneRegion,
            generation: 2,
            kept: [targetChunk],
            freshKept: [targetChunk],
            keptCoarse: [targetChunk]
        )

        let side = Map3DScene.chunkSize
        let target = Map3DPoint((Float(targetChunk.column) + 0.5) * side, 0, (Float(targetChunk.row) + 0.5) * side)
        let step = window.step(target: target, at: 1.0, room: false, priority: editedDirty)
        XCTAssertEqual(
            Set(step.build),
            editedDirty,
            "Priority edited chunks must build first in a tight block without unrelated fill or coarse upgrades"
        )
    }

    // MARK: - Decision 1892: a made-up map's weeks

    private func key(_ world: GameWorld) -> Map3DSceneKey {
        Map3DSceneKey(world: world, hasHeights: false, palette: .standard, playerDoorsChosen: "")
    }

    /// `world` with the clock `weeks` game weeks on and nothing else.
    private func later(_ world: GameWorld, weeks: Int64) -> GameWorld {
        var world = world
        world.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + weeks * 7 * GameTime.secondsPerDay), speed: world.clock.speed)
        return world
    }

    /// A made-up map's new game, its towns and streets, with a line.
    private func madeUp() throws -> GameWorld {
        let start = GameWorld.newGame()
        XCTAssertNil(start.geoAnchor)
        XCTAssertFalse(CitySkyline(world: start).lots.isEmpty)
        let middle = PlanPoint(x: start.bounds.width / 2, y: start.bounds.height / 2)
        return try LineBuilder.line(through: [middle, PlanPoint(x: middle.x + 1_500 * metre, y: middle.y)], in: start)
    }

    /// Weeks went by on a made-up map and no lot changed: its scene stays,
    /// however many they were. The scene built whole for the later week is
    /// the same (in summer, when the far trees' colour holds).
    func testAMadeUpMapsWeekWithNoGrowthBuildsNothing() throws {
        let world = later(try madeUp(), weeks: 26), next = later(world, weeks: 1), muchLater = later(world, weeks: 40)
        for then in [next, muchLater] {
            XCTAssertNotEqual(key(world), key(then))
            XCTAssertTrue(Map3DWeeklyRebuild.holdsBack(from: key(world), to: key(then), in: then))
            XCTAssertFalse(Map3DWeeklyRebuild.cityChanged(from: CitySkyline(world: world), to: CitySkyline(world: then)))
        }
        XCTAssertFalse(Map3DWeeklyRebuild.holdsBack(from: key(world), to: key(world), in: world), "no week went by")

        XCTAssertTrue(Map3DWeeklyRebuild.keepsCanopy(from: world, to: next))
        let station = try XCTUnwrap(world.stations.first).point, reach = Double(600 * metre)
        let x = Double(station.x), y = Double(station.y)
        let frame = (region: WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach), originX: x, originY: y)
        @Sendable func scene(_ world: GameWorld) -> Map3DScene {
            Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), frame: frame, baseMap: nil,
                       cityTiles: [], heights: nil, lineBands: Map3DLineBands(world: world, palette: .standard), railways: nil, temples: nil)
        }
        let scenes = try Self.together({ scene(world) }, { scene(next) })
        XCTAssertFalse(scenes[0].chunks.isEmpty)
        assertBitForBit(scenes[0], scenes[1])
    }

    /// The city put up a building since: the scene is built again.
    func testAMadeUpMapsWeekWithGrowthIsBuilt() throws {
        let world = try madeUp()
        var grown = later(world, weeks: 1)
        let taken = Set(CitySkyline(world: world).lots.map { CellPosition(row: $0.row, column: $0.column) })
        let free = try XCTUnwrap((0..<Land.columns(in: world.bounds)).lazy.map { CellPosition(row: 40, column: $0) }.first { !taken.contains($0) })
        grown.addLand(LandCell(row: free.row, column: free.column, use: .residential, residents: 400, jobs: 0))
        XCTAssertTrue(Map3DWeeklyRebuild.holdsBack(from: key(world), to: key(grown), in: grown))
        XCTAssertTrue(Map3DWeeklyRebuild.cityChanged(from: CitySkyline(world: world), to: CitySkyline(world: grown)))
        // And one taken away.
        XCTAssertTrue(Map3DWeeklyRebuild.cityChanged(from: CitySkyline(world: grown), to: CitySkyline(world: world)))
    }

    /// The city's growth waits for the camera, and at 600 times real time
    /// and up until the scene shown is 300 s old.
    func testTheCitysGrowthWaitsForTheCameraAndTheInterval() {
        func delay(_ speed: GameSpeed, built: Double, moved: Double) -> Double {
            Map3DWeeklyRebuild.delay(speed: speed, sinceBuilt: built, sinceCameraMoved: moved)
        }
        XCTAssertEqual(Map3DWeeklyRebuild.fastInterval, 300)
        for speed in [GameSpeed.normal, .double, .fast] {
            // At 6000 times a week is 100 s: the first two wait, the third is built.
            XCTAssertEqual(delay(speed, built: 100, moved: 60), 200)
            XCTAssertEqual(delay(speed, built: 299, moved: 60), 1)
            XCTAssertEqual(delay(speed, built: 300, moved: 60), 0)
            XCTAssertEqual(delay(speed, built: 300, moved: 0), Map3DWeeklyRebuild.cameraRest, "old enough, but the camera moves")
        }
        for speed in [GameSpeed.paused, .x1, .x10, .x60] {
            XCTAssertEqual(delay(speed, built: 5, moved: 60), 0, "\(speed) keeps no interval")
            XCTAssertEqual(delay(speed, built: 5, moved: 0.25), Map3DWeeklyRebuild.cameraRest - 0.25)
        }
        // Before any frame was drawn the camera counts as still.
        XCTAssertEqual(delay(.x1, built: 5, moved: 5 - Map3DCameraRest().movedAt), 0)
    }

    /// A frame counts as a move only when the picture moved, and a slow
    /// drift adds up to one.
    func testTheCamerasRestIsTold() {
        var rest = Map3DCameraRest(), camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 1_000, viewport: (width: 400, height: 800))
        rest.saw(camera, at: 10)
        XCTAssertEqual(rest.movedAt, 10)
        rest.saw(camera, at: 11)
        XCTAssertEqual(rest.movedAt, 10)
        for frame in 1...4 {
            camera.target.x += 3
            rest.saw(camera, at: 11 + Double(frame))
        }
        XCTAssertEqual(rest.movedAt, 15, "four steps of 3 m from 1,000 m away")
        let changes: [(inout Map3DCamera) -> Void] = [
            { $0.target.z += 50 }, { $0.distance *= 0.9 }, { $0.heading += 0.1 }, { $0.pitch = 0.5 }, { $0.lean += 0.1 },
        ]
        for (index, change) in changes.enumerated() {
            change(&camera)
            rest.saw(camera, at: 20 + Double(index))
            XCTAssertEqual(rest.movedAt, 20 + Double(index), "change \(index)")
        }
    }

    /// What the player changes waits for nothing, whether or not a week
    /// went by with it; and a real map's weeks go on as before.
    func testThePlayersWorkAndRealMapsDoNotWait() throws {
        let world = try madeUp()
        for weeks in [Int64(0), 1] {
            var built = later(world, weeks: weeks)
            let a = try built.buildTrackNode(at: WorldCoordinate(x: 1_000 * metre, y: 1_000 * metre))
            let b = try built.buildTrackNode(at: WorldCoordinate(x: 1_300 * metre, y: 1_000 * metre))
            _ = try built.buildTrackEdge(from: a, to: b)
            XCTAssertFalse(Map3DWeeklyRebuild.holdsBack(from: key(world), to: key(built), in: built), "track, \(weeks) weeks on")

            var placed = later(world, weeks: weeks)
            _ = try placed.placeBuilding(.departmentStore, at: PlanPoint(x: 1_000 * metre, y: 1_000 * metre))
            XCTAssertFalse(Map3DWeeklyRebuild.holdsBack(from: key(world), to: key(placed), in: placed), "a building, \(weeks) weeks on")
        }
        let real = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 24.1372, longitudeDegrees: 120.6869)))
        let next = later(real, weeks: 1)
        XCTAssertTrue(key(real).differsOnlyInWeek(from: key(next)))
        XCTAssertFalse(Map3DWeeklyRebuild.holdsBack(from: key(real), to: key(next), in: next))
    }

    /// The app's side (Metal is not built on Linux, so read as text): the
    /// wait comes before a build is asked for, never while the player
    /// builds, and the scene kept is the one shown.
    func testTheAppAsksBeforeItBuildsAWeek() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift"), encoding: .utf8)
        let asks = "if !pinWeek, let kept = await keptThroughTheWeek(for: session, focus: focus, palette: palette, base: base) { return kept }\n"
        XCTAssertTrue(text.contains(asks + "        let built = await task(for: session"))
        XCTAssertTrue(text.contains("guard Map3DWeeklyRebuild.holdsBack(from: oldKey, to: key, in: world)"))
        XCTAssertTrue(text.contains("guard changed else { return old }"))
        XCTAssertTrue(text.contains("Map3DSceneCache.shared.cameraRest.saw(camera, at: time)"))
    }
}

/// Decision 517 續 (PR 3b): how long the 3D scene takes to build again
/// after 300 m of track is laid on decision 614's late-game save, whole
/// and only round the change. Run on request:
///
///     PERF_SAVE=/tmp/big8.json swift test -c release -Xswiftc -enable-testing --skip-build \
///       --filter Map3DSceneRebuildReportTests
///
/// `PERF_BASEMAP=1` builds with the base map, the city's buildings and
/// the temples, as the app does (without, as decision 614 measured).
@MainActor
final class Map3DSceneRebuildReportTests: XCTestCase {
    func testWhatBuildingAgainCosts() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["PERF_SAVE"] else { throw XCTSkip("set PERF_SAVE=<save> to time building the 3D scene again") }
        let world = try SaveLibrary.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        let session = try BuildCommandCostReportTests.session(of: world)
        let resources = Map3DRealTrainsTests.resources
        let files = environment["PERF_BASEMAP"] != nil
        let tiles = files ? try BaseMapTiles(data: Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped)) : nil
        let city = files ? CityTileArea.areas(in: resources.appendingPathComponent("BaseMap/city")) : []
        let temples = files ? try RealTemples(data: Data(contentsOf: resources.appendingPathComponent("BaseMap/taiwan_temples.json"))) : nil
        // Round the middle of the own track, as decision 614's measurement.
        let nodes = world.network.nodes
        let middle = (x: Double(nodes.map(\.position.x).reduce(0, +)) / Double(nodes.count),
                      y: Double(nodes.map(\.position.y).reduce(0, +)) / Double(nodes.count))
        let clock = ContinuousClock()
        func scene(of world: GameWorld) -> Map3DScene {
            Map3DScene(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), focus: middle, baseMap: tiles,
                       cityTiles: city, heights: session.heights, lineBands: Map3DLineBands(world: world, palette: .standard),
                       railways: session.railways, temples: temples)
        }
        var old: Map3DScene!
        let first = clock.measure { old = scene(of: world) }
        // 300 m of track from the dead end nearest the middle, as the
        // app's track tool lays it.
        let metre = Int64(WorldCoordinate.unitsPerMetre)
        var laid: GameWorld?
        let ends = nodes.filter { $0.ends.count == 1 }.sorted {
            let a = (Double($0.position.x) - middle.x, Double($0.position.y) - middle.y)
            let b = (Double($1.position.x) - middle.x, Double($1.position.y) - middle.y)
            return a.0 * a.0 + a.1 * a.1 < b.0 * b.0 + b.1 * b.1
        }
        session.setNetworkMode(.build)
        search: for end in ends {
            for (dx, dy) in [(300, 0), (-300, 0), (0, 300), (0, -300)] {
                session.clearNetworkDraft()
                let at = end.position.plan
                session.tapNetwork(at: at, reach: 20 * metre)
                session.tapNetwork(at: PlanPoint(x: at.x + Int64(dx) * metre, y: at.y + Int64(dy) * metre), reach: 20 * metre)
                guard session.networkPreview(now: true)?.problem == nil else { continue }
                let count = session.world.network.edges.count
                session.buildNetworkTrack()
                if session.world.network.edges.count > count {
                    laid = session.world
                    break search
                }
            }
        }
        let after = try XCTUnwrap(laid, "no dead end to lay track from")
        XCTAssertTrue(Map3DSceneRebuild.fits(old, world: after, focus: middle))
        var whole: Map3DScene!
        let wholeTime = clock.measure { whole = scene(of: after) }
        var keys = Set<Map3DStreaming.Key>()
        var part: Map3DScene!
        let partTime = clock.measure {
            keys = Map3DSceneRebuild.keys(round: Map3DSceneRebuild.changes(from: world.railwaySnapshot(), world, to: after.railwaySnapshot(), after),
                                          in: old, map: WorldRegion(bounds: after.bounds))
            part = Map3DScene(rebuilding: keys, of: old, world: after, snapshot: after.railwaySnapshot(), skyline: CitySkyline(world: after),
                              baseMap: tiles, cityTiles: city, heights: session.heights,
                              lineBands: Map3DLineBands(world: after, palette: .standard), railways: session.railways, temples: temples,
                              detail: Map3DStreaming.streams(after) ? Map3DPoint(0, 0, 0) : nil)
        }
        // In no order (decision 358: built apart may lay the same pieces
        // in another order); what differs beyond the kit scenes' budget.
        let different = zip(part.chunks, whole.chunks).map { Map3DSceneRebuildTests.differences($0, $1) }.filter { !$0.isEmpty }
        let differing = different.count, beyondKits = different.filter { $0 != ["close"] }.count
        let ms = BuildCommandCostReportTests.ms
        let firstMs = ms(first), wholeMs = ms(wholeTime), partMs = ms(partTime)
        let compared = min(part.chunks.count, whole.chunks.count)
        print("PERF3B base map \(files ? "on" : "off"): first \(Int(firstMs)) ms")
        print("PERF3B after 300 m of track: whole \(Int(wholeMs)) ms, \(whole.chunks.count) chunks, \(whole.triangleCount) triangles")
        print("PERF3B only round it: \(Int(partMs)) ms, \(keys.count) chunks built again; chunks drawing otherwise \(differing) of \(compared), beyond the kit scenes \(beyondKits)")
        XCTAssertEqual(part.chunks.count, whole.chunks.count)
    }
}
