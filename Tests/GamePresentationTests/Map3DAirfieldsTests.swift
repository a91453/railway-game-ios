import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 699: the airports on the 3D map: the airfields' file, what the
/// scene lays of them, and the aircraft parked, landing and leaving.
final class Map3DAirfieldsTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static let airfields = Result {
        try RealAirfields(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan_airfields.json")))
    }

    /// Metres between two places, near enough.
    private func metres(_ a: RealAirfields.Point, _ b: RealAirfields.Point) -> Double {
        let east = (a.longitude - b.longitude) * 111_320 * cos(a.latitude * .pi / 180), north = (a.latitude - b.latitude) * 110_574
        return (east * east + north * north).squareRoot()
    }

    // MARK: - The file

    /// Every terminal of the game's catalogue stands by an airfield of the
    /// file with a runway; all but the small fields (decision 700's
    /// island strips and Chiayi, whose OSM mapping has no aprons or
    /// taxiways) have a runway a jet can use, parking positions and aprons.
    func testTheCataloguesAirportsHaveTheirAirfields() throws {
        let fields = try Self.airfields.get().fields
        let smallFields: Set<String> = ["cmj", "kyd", "gni", "cyi"]
        for place in AirportCatalog.places {
            let terminal = RealAirfields.Point(latitude: place.latitude, longitude: place.longitude)
            let field = try XCTUnwrap(fields.first { metres($0.at, terminal) < 4_000 }, place.key)
            XCTAssertFalse(field.runways.isEmpty, place.key)
            if smallFields.contains(place.key) { continue }
            let longest = field.runways.map { metres($0.line[0], $0.line[$0.line.count - 1]) }.max() ?? 0
            XCTAssertGreaterThan(longest, 2_400, place.key)
            XCTAssertGreaterThanOrEqual(field.stands.count, 6, place.key)
            XCTAssertFalse(field.aprons.isEmpty, place.key)
            XCTAssertFalse(field.taxiways.isEmpty, place.key)
        }
        XCTAssertEqual(fields.first { $0.iata == "TPE" }?.runways.count, 2)
        XCTAssertGreaterThan(fields.first { $0.iata == "TPE" }?.bridges.count ?? 0, 40)
    }

    /// A runway's first name is the number painted at its first point: the
    /// way it runs from there, in tens of degrees.
    func testARunwaysNamesFollowItsLine() throws {
        for field in try Self.airfields.get().fields {
            for runway in field.runways where runway.ref.contains("/") {
                let first = runway.line[0], last = runway.line[runway.line.count - 1]
                let east = (last.longitude - first.longitude) * cos(first.latitude * .pi / 180), north = last.latitude - first.latitude
                let heading = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                let name = Double(runway.ref.split(separator: "/")[0].filter(\.isNumber)) ?? 0
                let off = abs((heading - name * 10 + 540).truncatingRemainder(dividingBy: 360) - 180)
                // Names follow the magnetic heading, a few degrees off.
                XCTAssertLessThan(off, 20, "\(field.iata) \(runway.ref) runs \(heading)")
            }
        }
    }

    func testAFileOutOfShapeIsRefused() {
        XCTAssertThrowsError(try RealAirfields(data: Data(#"{"airports":[{"iata":"X","icao":"","at":[1],"runways":[],"taxiways":[],"aprons":[],"stands":[],"bridges":[],"towers":[]}]}"#.utf8)))
        XCTAssertThrowsError(try RealAirfields(data: Data(#"{"airports":[{"iata":"X","icao":"","at":[1,2],"runways":[{"width":45,"line":[1,2]}],"taxiways":[],"aprons":[],"stands":[],"bridges":[],"towers":[]}]}"#.utf8)))
    }

    // MARK: - The scene

    /// A real-world map round Songshan: with the airfields, the scene has
    /// the runway's asphalt along its whole length, its paint, the aprons'
    /// concrete and lights for the night; without them, none.
    func testTheSceneLaysTheRunwayItsPaintAndItsAprons() throws {
        let fields = try Self.airfields.get()
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0694, longitudeDegrees: 121.5525)))
        var land = RealNoBuildLand(areas: [])
        func count(_ colour: UInt32, in scene: Map3DScene) -> Int {
            let drawn = Map3DLook.colour(colour)
            return scene.chunks.reduce(0) { $0 + $1.mesh.vertices.filter { $0.color == drawn || $0.color == colour }.count }
        }
        let tiles = try BaseMapTiles(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                                options: .alwaysMapped))
        let bare = Map3DScene(world: world, baseMap: tiles, noBuild: land)
        land.airfields = fields
        let scene = Map3DScene(world: world, baseMap: tiles, noBuild: land)
        typealias Paint = Map3DScene.Builder.Airfield
        XCTAssertEqual(count(Paint.asphalt, in: bare), 0)
        XCTAssertGreaterThan(count(Paint.asphalt, in: scene), 100)
        XCTAssertGreaterThan(count(Paint.paint, in: scene), 300, "the runway's marks")
        XCTAssertGreaterThan(count(Paint.apron, in: scene), 100)
        XCTAssertGreaterThan(count(Paint.yellow, in: scene), 100, "the taxiways' centre lines")
        // The asphalt reaches both ends of runway 10/28.
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let runway = try XCTUnwrap(fields.fields.first { $0.iata == "TSA" }?.runways.first)
        let asphalt = Map3DLook.colour(Paint.asphalt)
        for end in [runway.line[0], runway.line[runway.line.count - 1]] {
            let at = frame.worldPosition(latitude: end.latitude, longitude: end.longitude)
            let point = scene.point(worldX: at.x, worldY: at.y, height: 0)
            let near = scene.chunks.contains { chunk in
                chunk.mesh.vertices.contains { ($0.color == asphalt || $0.color == Paint.asphalt) && abs($0.x - point.x) < 80 && abs($0.z - point.z) < 80 }
            }
            XCTAssertTrue(near, "asphalt at the runway's end")
        }
        XCTAssertGreaterThan(scene.chunks.reduce(0) { $0 + $1.shadows.triangleCount } - bare.chunks.reduce(0) { $0 + $1.shadows.triangleCount }, 500,
                             "the night lights' pools")
    }

    // MARK: - The aircraft

    private func field(runways: Int = 1, length: Float = 3_000, wide: Float = 0.3, propeller: Float = 0.2) -> Map3DAircraft.Laid.Field {
        Map3DAircraft.Laid.Field(
            seed: 7, airports: [0],
            stands: (0..<10).map { .init(nose: Map3DPoint(Float($0) * 60, 0, 300), forward: Map3DPoint(0, 0, 1), room: 57) },
            runways: (0..<runways).map { .init(a: Map3DPoint(0, 0, Float($0) * 1_500), b: Map3DPoint(length, 0, Float($0) * 1_500), length: length) },
            wide: wide, propeller: propeller
        )
    }

    private func traffic(landings: Int, takeOffs: Int) -> Map3DAircraft.Traffic {
        Map3DAircraft.Traffic(day: 0, landings: [Array(repeating: landings, count: 24)], takeOffs: [Array(repeating: takeOffs, count: 24)])
    }

    /// An hour's flights are as many as the airport counts, inside the
    /// hour, the same each time asked, and no take-off starts within 75
    /// seconds of a landing on its runway.
    func testAnHoursFlightsAreTheAirportsCount() {
        for runways in [1, 2] {
            let field = field(runways: runways), traffic = traffic(landings: 20, takeOffs: 18)
            let flights = Map3DAircraft.Laid.flights(of: field, day: 3, hour: 9, traffic: traffic)
            XCTAssertEqual(flights.filter(\.landing).count, 20)
            XCTAssertEqual(flights.filter { !$0.landing }.count, 18)
            let start = 3.0 * 86_400 + 9 * 3_600
            XCTAssertTrue(flights.allSatisfy { $0.time >= start && $0.time < start + 3_600 + 400 })
            XCTAssertEqual(flights.map(\.time), Map3DAircraft.Laid.flights(of: field, day: 3, hour: 9, traffic: traffic).map(\.time))
            for takeOff in flights where !takeOff.landing {
                XCTAssertFalse(flights.contains { $0.landing && $0.runway == takeOff.runway && abs($0.time - takeOff.time) < 75 })
            }
            XCTAssertEqual(Set(flights.map(\.runway)).count, runways)
        }
        XCTAssertTrue(Map3DAircraft.Laid.flights(of: field(), day: 3, hour: 9, traffic: traffic(landings: 0, takeOffs: 0)).isEmpty)
    }

    /// A landing comes down its glide path to the runway, touches down on
    /// it, slows and is gone before the far end; a take-off rolls from
    /// rest, lifts off on the runway and climbs away.
    func testALandingComesDownAndATakeOffClimbs() throws {
        let field = field()
        let landing = Map3DAircraft.Laid.Flight(time: 1_000, landing: true, runway: 0, kind: .narrowJet, livery: 0)
        var last: Float = .infinity, seen = 0
        for second in stride(from: 880.0, through: 1_000, by: 5) {
            guard let pose = Map3DAircraft.Laid.pose(of: landing, on: field, second: second, northEast: true) else { continue }
            XCTAssertLessThanOrEqual(pose.height, last)
            last = pose.height
            seen += 1
        }
        XCTAssertGreaterThan(seen, 15)
        let down = try XCTUnwrap(Map3DAircraft.Laid.pose(of: landing, on: field, second: 1_000, northEast: true))
        XCTAssertEqual(down.height, 0)
        XCTAssertTrue((0...3_000).contains(down.ground.x))
        // 60 m/s out, about 3° of glide path.
        let out = try XCTUnwrap(Map3DAircraft.Laid.pose(of: landing, on: field, second: 960, northEast: true))
        XCTAssertEqual(out.height / (down.ground.x - out.ground.x), Float(Map3DAircraft.glide), accuracy: 0.002)
        for second in stride(from: 1_000.0, through: 1_400, by: 5) {
            if let pose = Map3DAircraft.Laid.pose(of: landing, on: field, second: second, northEast: true) {
                XCTAssertEqual(pose.height, 0)
                XCTAssertLessThan(pose.ground.x, 3_000)
            }
        }
        XCTAssertNil(Map3DAircraft.Laid.pose(of: landing, on: field, second: 1_400, northEast: true))
        XCTAssertNil(Map3DAircraft.Laid.pose(of: landing, on: field, second: 800, northEast: true))

        let takeOff = Map3DAircraft.Laid.Flight(time: 1_000, landing: false, runway: 0, kind: .narrowJet, livery: 0)
        let waiting = try XCTUnwrap(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 990, northEast: true))
        let rolling = try XCTUnwrap(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 1_020, northEast: true))
        let climbing = try XCTUnwrap(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 1_060, northEast: true))
        XCTAssertEqual(waiting.height, 0)
        XCTAssertEqual(rolling.height, 0)
        XCTAssertGreaterThan(rolling.ground.x, waiting.ground.x + 300)
        XCTAssertGreaterThan(climbing.height, 100)
        XCTAssertGreaterThan(climbing.pitch, 0.1)
        XCTAssertNil(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 1_300, northEast: true))
        // The other way in summer: from the runway's other end.
        let summer = try XCTUnwrap(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 990, northEast: false))
        XCTAssertGreaterThan(summer.ground.x, 2_800)
        XCTAssertLessThan(summer.forward.x, 0)
    }

    /// A field with a taxiway from the runway to a stand: a landing
    /// taxis off the runway, along the taxiway and in to its stand, and
    /// stands there for the turnaround; a take-off stands there, is pushed
    /// back, taxis out and lines up. Neither jumps on the way.
    func testAFlightTaxisBetweenTheRunwayAndItsStand() throws {
        var field = field()
        field.stands = (0..<40).map { .init(nose: Map3DPoint(400 + Float($0) * 60, 0, 300), forward: Map3DPoint(0, 0, 1), room: 57) }
        field.layTaxiways([[Map3DPoint(1_800, 0, 0), Map3DPoint(1_800, 0, 200), Map3DPoint(600, 0, 200), Map3DPoint(100, 0, 200), Map3DPoint(100, 0, 0)],
                           [Map3DPoint(1_800, 0, 200), Map3DPoint(2_900, 0, 200)]])
        XCTAssertEqual(field.links.count, 2)
        XCTAssertTrue(field.stands.allSatisfy { $0.node != nil })
        // About a third of the stands take the flights.
        XCTAssertTrue((6...24).contains(field.rotation.count), "\(field.rotation.count)")
        let stand = try XCTUnwrap(field.rotation.first)
        let parked = field.stands[stand].nose - Map3DPoint(0, 0, 1) * (Map3DAircraftStudies.dimensions(.narrowJet).length / 2)
        for landing in [true, false] {
            let flight = Map3DAircraft.Laid.Flight(time: 10_000, landing: landing, runway: 0, kind: .narrowJet, livery: 0, stand: stand)
            var last: Map3DAircraft.Drawn?, wasParked = false, moved = false
            for second in stride(from: 6_500.0, through: 13_500, by: 1) {
                guard let pose = Map3DAircraft.Laid.pose(of: flight, on: field, second: second, northEast: true) else {
                    last = nil
                    continue
                }
                if let last {
                    let step = (pose.ground - last.ground).length
                    XCTAssertLessThan(step, pose.height > 0 || last.height > 0 || abs(second - 10_000) < 45 ? 95 : 10, "at \(second)")
                    // Never turned right round in a second.
                    XCTAssertGreaterThan(pose.forward.dot(last.forward), 0.2, "at \(second)")
                }
                if !pose.flying {
                    XCTAssertEqual((pose.ground - parked).length, 0, accuracy: 0.01)
                    XCTAssertEqual(pose.stand, stand)
                    wasParked = true
                } else {
                    moved = true
                }
                last = pose
            }
            XCTAssertTrue(wasParked && moved, landing ? "a landing" : "a take-off")
        }
        // A landing stands at its stand 20 minutes after; a take-off 20
        // minutes before.
        let landing = Map3DAircraft.Laid.Flight(time: 10_000, landing: true, runway: 0, kind: .narrowJet, livery: 0, stand: stand)
        XCTAssertEqual(Map3DAircraft.Laid.pose(of: landing, on: field, second: 11_200, northEast: true)?.flying, false)
        let takeOff = Map3DAircraft.Laid.Flight(time: 10_000, landing: false, runway: 0, kind: .narrowJet, livery: 0, stand: stand)
        XCTAssertEqual(Map3DAircraft.Laid.pose(of: takeOff, on: field, second: 8_800, northEast: true)?.flying, false)
    }

    /// With Reduce Motion nothing flies or taxis: only the parked ones.
    func testNothingMovesWithReducedMotion() {
        var field = field()
        field.stands = (0..<45).map { .init(nose: Map3DPoint(Float($0) * 60, 0, 300), forward: Map3DPoint(0, 0, 1), room: 57) }
        field.layTaxiways([[Map3DPoint(1_800, 0, 0), Map3DPoint(1_800, 0, 200), Map3DPoint(0, 0, 200), Map3DPoint(0, 0, 0)],
                           [Map3DPoint(1_800, 0, 200), Map3DPoint(2_700, 0, 200)]])
        XCTAssertGreaterThan(field.rotation.count, 8)
        let laid = Map3DAircraft.Laid(fields: [field])
        let traffic = traffic(landings: 1, takeOffs: 1)
        var flew = false
        for second in stride(from: 40_000.0, to: 47_200, by: 30) {
            XCTAssertTrue(laid.aircraft(second: second, traffic: traffic, still: true).allSatisfy { !$0.flying })
            flew = flew || laid.aircraft(second: second, traffic: traffic).contains { $0.flying }
        }
        XCTAssertTrue(flew)
        // No two aircraft at one stand.
        for second in stride(from: 40_000.0, to: 47_200, by: 60) {
            let stands = laid.aircraft(second: second, traffic: traffic).compactMap(\.stand)
            XCTAssertEqual(stands.count, Set(stands).count, "at \(second)")
        }
    }

    /// October to March they land towards the north-east.
    func testTheyLandIntoTheMonsoon() {
        XCTAssertTrue(Map3DAircraft.Laid.landsNorthEast(day: 0))
        XCTAssertFalse(Map3DAircraft.Laid.landsNorthEast(day: 6 * 30))
        XCTAssertTrue(Map3DAircraft.Laid.landsNorthEast(day: 10 * 30))
    }

    /// The types follow the airport and what fits: no wide-bodied jet on a
    /// short runway or a narrow stand.
    func testTheTypesFitTheRunwayAndTheStand() {
        let big = field(wide: 0.4, propeller: 0)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 3_600), .wideJet)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.3, runway: 3_600), .longHaulWide)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.3, runway: 2_600), .wideJet)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.6, runway: 3_600), .narrowJet)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.9, runway: 3_600), .regionalJet100)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 2_000), .narrowJet)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 1_600), .regionalJet100)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 3_600, room: 40), .narrowJet)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 3_600, room: 32), .regionalJet100)
        XCTAssertEqual(Map3DAircraft.Laid.kind(big, share: 0.1, runway: 3_600, room: 30), .regional70)
        let small = field(length: 1_200, wide: 0, propeller: 1)
        XCTAssertEqual(Map3DAircraft.Laid.kind(small, share: 0.5, runway: 1_200), .regional70)
        XCTAssertEqual(Map3DAircraft.Laid.kind(small, share: 0.9, runway: 1_200), .commuter19)
    }

    /// Stands OpenStreetMap maps on top of one another (a wide one and
    /// the two narrow ones sharing its ground) do not all take aircraft:
    /// every pair given room keeps 4 m between wing tips.
    func testStandsSharingGroundDoNotAllTakeAircraft() {
        var stands: [Map3DAircraft.Laid.Stand] = (0..<30).map { .init(nose: Map3DPoint(Float($0) * 20, 0, 0), forward: Map3DPoint(0, 0, 1), room: 0) }
        Map3DAircraft.Laid.giveRoom(to: &stands, seed: 5, wide: 0.4, propeller: 0, runway: 3_600)
        let given = stands.filter { $0.room > 0 }
        XCTAssertGreaterThan(given.count, 6)
        XCTAssertLessThan(given.count, 20)
        XCTAssertTrue(given.contains { $0.room > 60 }, "a wide-bodied jet's stand")
        for a in given {
            for b in given where a.nose.x < b.nose.x {
                XCTAssertGreaterThanOrEqual(b.nose.x - a.nose.x + 0.01, (a.room - 0.5) / 2 + (b.room - 0.5) / 2 + 4)
            }
        }
    }

    // MARK: - Kansai's aprons (decision 1287)

    /// What a type covers seen from above: its model's triangles laid on
    /// the ground, cells of ``Silhouette/cell`` metres (+x its nose, +y its
    /// left, its middle at 0).
    private struct Silhouette {
        static let cell: Float = 0.5
        let cells: Set<SIMD2<Int32>>

        init(_ kind: Map3DAircraft.Kind) {
            let vertices = Map3DAircraftStudies.model(kind).vertices
            var cells = Set<SIMD2<Int32>>()
            for start in stride(from: 0, to: vertices.count - 2, by: 3) {
                let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-4 else { continue }
                let lowX = Int32((min(a.x, b.x, c.x) / Self.cell).rounded(.down)), highX = Int32((max(a.x, b.x, c.x) / Self.cell).rounded(.up))
                let lowY = Int32((min(a.y, b.y, c.y) / Self.cell).rounded(.down)), highY = Int32((max(a.y, b.y, c.y) / Self.cell).rounded(.up))
                for i in lowX...highX {
                    for j in lowY...highY {
                        let px = (Float(i) + 0.5) * Self.cell, py = (Float(j) + 0.5) * Self.cell
                        let u = ((b.x - px) * (c.y - py) - (b.y - py) * (c.x - px)) / area
                        let v = ((c.x - px) * (a.y - py) - (c.y - py) * (a.x - px)) / area
                        if u >= 0, v >= 0, u + v <= 1 { cells.insert(SIMD2(i, j)) }
                    }
                }
            }
            self.cells = cells
        }

        func contains(x: Float, y: Float) -> Bool {
            cells.contains(SIMD2(Int32((x / Self.cell).rounded(.down)), Int32((y / Self.cell).rounded(.down))))
        }
    }

    /// An aircraft parked at a stand: its middle on the ground (scene
    /// metres), the way its nose points, and its type.
    private struct Parked {
        let stand: Int
        let middle: Map3DPoint
        let forward: Map3DPoint
        let kind: Map3DAircraft.Kind

        /// The scene point of the model's (`x`, `y`).
        func scene(_ x: Float, _ y: Float) -> (x: Float, z: Float) {
            (middle.x + forward.x * x + forward.z * y, middle.z + forward.z * x - forward.x * y)
        }

        /// The model's point at scene (`x`, `z`).
        func local(_ x: Float, _ z: Float) -> (x: Float, y: Float) {
            let dx = x - middle.x, dz = z - middle.z
            return (dx * forward.x + dz * forward.z, dx * forward.z - dz * forward.x)
        }
    }

    private static func inside(_ x: Float, _ z: Float, _ ring: [(x: Float, z: Float)]) -> Bool {
        var into = false
        for (index, q) in ring.enumerated() {
            let r = ring[(index + 1) % ring.count]
            if (q.z > z) != (r.z > z), x < (r.x - q.x) * (z - q.z) / (r.z - q.z) + q.x { into.toggle() }
        }
        return into
    }

    /// Kansai International's, Itami's and Kobe's stands on the 3D map
    /// (``Map3DAircraft/Laid``): the largest type a stand takes
    /// (``Map3DAircraft/Laid/giveRoom(to:seed:wide:propeller:runway:)``),
    /// seen from above as its model draws it, covers no square metre of
    /// a building the map has there, terminals and hangars too, nor of
    /// the largest aircraft at another stand.
    func testKansaisParkedAircraftClearTheBuildingsAndEachOther() throws {
        let world = GameWorld.newOverseasGame(try KansaiRailwaysTests.ground())
        let airfields = try RealAirfields(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/airfields.json")))
        let flat = Map3DGroundGrid(originX: 0, originY: 0, firstRow: 0, firstColumn: 0, rows: 2, columns: 2, heights: [0, 0, 0, 0], file: nil)
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.kansai))
        let tiles = try FootprintTiles(data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped),
                                       cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) })
        let laid = Map3DAircraft.Laid(world: world, ground: flat, originX: 0, originY: 0, airfields: airfields, footprints: tiles)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var shapes: [Map3DAircraft.Kind: Silhouette] = [:]
        for kind in Map3DAircraft.Kind.allCases { shapes[kind] = Silhouette(kind) }
        let square = Silhouette.cell * Silhouette.cell
        var named: Set<String> = []
        for field in laid.fields {
            let name = field.airports.map { world.airports[$0].englishName }.joined(separator: ", ")
            named.formUnion(field.airports.map { world.airports[$0].englishName })
            var parked: [Parked] = []
            for (index, stand) in field.stands.enumerated() where stand.room > 16 {
                let fits = Map3DAircraft.Kind.allCases.filter {
                    Map3DAircraftStudies.dimensions($0).wingspan <= stand.room && Map3DAircraft.figures($0).runway <= field.runways[0].length
                }
                guard let kind = fits.max(by: { Map3DAircraftStudies.dimensions($0).length < Map3DAircraftStudies.dimensions($1).length }) else { continue }
                let middle = stand.nose - stand.forward * (Map3DAircraftStudies.dimensions(kind).length / 2)
                parked.append(Parked(stand: index, middle: middle, forward: stand.forward, kind: kind))
            }
            XCTAssertGreaterThan(parked.count, 10, name)
            let xs = parked.map(\.middle.x), zs = parked.map(\.middle.z)
            let region = WorldRegion(minX: Double(xs.min()! - 200) * metre, minY: Double(zs.min()! - 200) * metre,
                                     maxX: Double(xs.max()! + 200) * metre, maxY: Double(zs.max()! + 200) * metre)
            let buildings = Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings.compactMap { building in
                building.rings.first.map { $0.map { (x: Float($0.x / metre), z: Float($0.y / metre)) } }
            }
            XCTAssertGreaterThan(buildings.count, 5, name)
            var hits: [String] = []
            for aircraft in parked {
                let shape = shapes[aircraft.kind]!
                let points = shape.cells.map { aircraft.scene((Float($0.x) + 0.5) * Silhouette.cell, (Float($0.y) + 0.5) * Silhouette.cell) }
                let reach = Map3DAircraftStudies.dimensions(aircraft.kind).length
                for building in buildings {
                    guard building.contains(where: { abs($0.x - aircraft.middle.x) < reach + 300 && abs($0.z - aircraft.middle.z) < reach + 300 }) else { continue }
                    let covered = Float(points.filter { Self.inside($0.x, $0.z, building) }.count) * square
                    if covered > 1 { hits.append("stand \(aircraft.stand) \(aircraft.kind) building \(Int(covered)) m²") }
                }
                for other in parked where other.stand > aircraft.stand {
                    let apart = Map3DPoint(other.middle.x - aircraft.middle.x, 0, other.middle.z - aircraft.middle.z).length
                    guard apart < 80 else { continue }
                    let theirs = shapes[other.kind]!
                    let covered = Float(points.filter { let at = other.local($0.x, $0.z); return theirs.contains(x: at.x, y: at.y) }.count) * square
                    if covered > 1 { hits.append("stands \(aircraft.stand)/\(other.stand) \(aircraft.kind)/\(other.kind) \(Int(covered)) m²") }
                }
            }
            print("1287 \(name): \(parked.count) parked, \(buildings.count) buildings, \(hits.count) hits: \(hits)")
            XCTAssertEqual(hits, [], name)
        }
        XCTAssertEqual(named, ["Kansai International Airport", "Osaka International Airport (Itami)", "Kobe Airport"])
    }

    /// The pack has each type near and far, lighter far, its livery left
    /// clear for the tint.
    func testThePackHasTheAircraft() throws {
        let pack = Map3DModelPack.standard
        for kind in Map3DAircraft.Kind.allCases {
            let near = pack.models[try XCTUnwrap(pack.index(of: Map3DAircraft.name(kind)))]
            let far = pack.models[try XCTUnwrap(pack.index(of: Map3DAircraft.name(kind, far: true)))]
            XCTAssertLessThan(far.vertexCount, near.vertexCount)
            XCTAssertEqual(near.length, Map3DAircraftStudies.dimensions(kind).length, accuracy: 0.1)
        }
        for model in Map3DAircraft.drawn where model.name.hasPrefix("aircraft-") {
            XCTAssertTrue(model.vertices.contains { $0.color >> 24 == 0 }, model.name)
        }
    }
}

