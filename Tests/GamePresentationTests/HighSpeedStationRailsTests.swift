import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2254: on Taiwan's map the High Speed Rail's stations on viaducts
/// have their tracks at the real ones' height, whether or not the line is
/// bought, so a station modelled at its real height stands there as it was
/// made.
@MainActor
final class HighSpeedStationRailsTests: XCTestCase {
    private typealias Heights = HighSpeedStationHeights
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    private static func whole() throws -> GameSession { try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic) }

    /// The scene's builder with the ground 700 m round a place.
    private static func builder(_ session: GameSession, _ latitude: Double, _ longitude: Double) throws -> Map3DScene.Builder {
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let place = frame.worldPosition(latitude: latitude, longitude: longitude), reach = 700 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: session.world,
                                         heights: session.heights)
        builder.addGround(water: true)
        return builder
    }

    /// Nobody has bought the line: each track of it along the platforms at
    /// the station's height over the ground, and no steeper than its grade
    /// anywhere round it, before decision 2424 levels those the station
    /// landmarks stand on (`Map3DStationLevelsTests`).
    func testTheUnboughtTracks() throws {
        let session = try Self.whole(), frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let tracks = try XCTUnwrap(session.railways?.tracks)
        for station in Heights.stations {
            var builder = try Self.builder(session, station.latitude, station.longitude)
            let laid = builder.realTracks(tracks, systems: [Heights.system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]), landmarks: [])
            let segments = try XCTUnwrap(laid.segments[Heights.system]?.values.joined(), station.name)
            var platforms = 0, highest: Float = 0
            for segment in segments where max(hypot(segment.a.x, segment.a.z), hypot(segment.b.x, segment.b.z)) < 650 {
                for end in [segment.a, segment.b] {
                    let over = end.y - builder.drawnGround(x: end.x, z: end.z) - Map3DScene.railLift
                    highest = max(highest, over)
                    guard hypot(end.x, end.z) < 315 else { continue }
                    platforms += 1
                    XCTAssertEqual(Double(over), station.track, accuracy: 0.02, station.name)
                }
                let run = hypot(segment.b.x - segment.a.x, segment.b.z - segment.a.z)
                let ground = builder.drawnGround(x: segment.b.x, z: segment.b.z) - builder.drawnGround(x: segment.a.x, z: segment.a.z)
                if run > 4 { XCTAssertLessThan(abs(segment.b.y - segment.a.y - ground) / run, 0.0125, "\(station.name): over the ground") }
            }
            XCTAssertGreaterThan(platforms, 40, station.name)
            XCTAssertEqual(Double(highest), station.track, accuracy: 0.02, station.name)
        }
    }

    /// Decision 2275: nobody has bought the line, and its trains run through
    /// each station at its height, though its shape may have no point for
    /// kilometres either side; the station's building stands over them.
    func testTheUnboughtTrainsRunThroughTheStations() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let studies: [String: Map3DExteriorStudy] = ["新竹": .batch1(.hsinchuHSR)]
        // Decisions 2273, 2290 and 2377: the others' are landmarks, set on
        // the rails under them, as high over their foot as their models'.
        let landmarks = ["台南": (Map3DTainanHSRStation.registration, Float(13.7), Float(0.02)),
                         // On a slope: level by its middle (decision 2424).
                         "苗栗": (Map3DMiaoliHSRStation.registration, 16.5, 0.1),
                         "彰化": (Map3DChanghuaHSRStation.registration, 15.1, 0.1),
                         "雲林": (Map3DYunlinHSRStation.registration, 15.3, 0.1),
                         // Its foot at one height, 14 m, over ground 13 to 14 m high.
                         "嘉義": (Map3DChiayiHSRStation.registration, 14, 0.5)]
        for station in Heights.stations {
            let study = studies[station.name], landmark = landmarks[station.name]
            guard study != nil || landmark != nil else { continue }
            var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)), land: [])
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
            let place = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), reach = 700 * Self.metre
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
            builder.addGround(water: true)
            let trains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
            builder.state.realTrains.realTrackLines = trains?.shownLanes ?? []
            // Its rails over the ground along the platforms.
            let index = try XCTUnwrap(trains?.traffic.lines.firstIndex { $0.system == "thsr" }, station.name)
            let over = (trains?.tracks[index] ?? []).flatMap { zip($0.lanes, $0.shown) }.flatMap { zip($0, $1) }
                .filter { $1 && hypot($0.x, $0.z) < 200 }.map { Double($0.0.y - builder.drawnGround(x: $0.0.x, z: $0.0.z)) }
            if let (landmark, height, accuracy) = landmark {
                let rails = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame).rails
                XCTAssertEqual(try XCTUnwrap(rails, station.name).drawn, height, accuracy: accuracy, "\(station.name): its landmark on the high-speed rails")
            }
            let exterior = study.flatMap { builder.addStationExterior($0, snapshot: snapshot, frame: frame) }
            print("DECISION-2275 \(station.name): \(over.count) points, rails \(over.min() ?? .nan)...\(over.max() ?? .nan) m over the ground,",
                  "building kept near \(exterior?.kept.near ?? 0) far \(exterior?.kept.far ?? 0)")
            if study != nil { XCTAssertNotNil(exterior, "\(station.name): its building") }
            XCTAssertFalse(over.isEmpty, "\(station.name): no high-speed track")
            guard let landmark = landmark?.0 else {
                for height in over { XCTAssertEqual(height, station.track + Double(Map3DScene.railLift), accuracy: 0.05, station.name) }
                continue
            }
            // Decision 2424: along its landmark's platforms they are level
            // instead, over ground that is not (19 to 21 m by Miaoli's): at
            // the station's height over the ground by its middle.
            let levels = builder.stationLevels(of: try XCTUnwrap(railways.tracks), frame: frame, landmarks: Map3DLandmarkRegistry.landmarks).levels
            let level = try XCTUnwrap(levels.first { $0.id == landmark.id }, "\(station.name): level")
            XCTAssertEqual(level.over, station.track, accuracy: 0.05, "\(station.name): over the ground by its middle")
            let rails = (trains?.tracks[index] ?? []).flatMap { zip($0.lanes, $0.shown) }.flatMap { zip($0, $1) }
                .filter { $1 && hypot($0.x, $0.z) < 150 }.map { Double($0.0.y) }
            XCTAssertGreaterThan(rails.count, 40, station.name)
            for rail in rails { XCTAssertEqual(rail, level.height + Double(Map3DScene.railLift), accuracy: 0.01, "\(station.name): level") }
        }
    }

    /// The whole line bought: Taichung's and Tainan's platforms at the real
    /// ones' heights, the others' at them or on a viaduct higher already;
    /// each station's at one level, Zuoying's on the ground as it was.
    func testTheBoughtLine() throws {
        let session = try Self.whole()
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        let world = session.world
        func over(_ at: WorldCoordinate) -> Double {
            (Double(at.z) - Double(world.groundHeight(at: PlanPoint(x: at.x, y: at.y)) ?? 0)) / Self.metre
        }
        var places: [TrackNodeID: WorldCoordinate] = [:]
        for node in world.network.nodes { places[node.id] = node.position }
        for station in Heights.stations {
            let game = try XCTUnwrap(world.stations.first { $0.name == station.name && !$0.isDepot }, station.name)
            let ends = world.network.platforms.filter { $0.station == game.id }.compactMap { platform in
                world.network.edges.first { $0.id == platform.edge }.flatMap { edge in places[edge.from] }
            }
            XCTAssertGreaterThanOrEqual(ends.count, 2, station.name)
            let heights = ends.map(over)
            if ["台中", "台南"].contains(station.name) {
                XCTAssertTrue(heights.allSatisfy { abs($0 - station.track) < 0.3 }, "\(station.name): \(heights)")
            } else {
                // The ground is not level along 400 m of platform.
                XCTAssertGreaterThan(heights.max() ?? 0, station.track - 0.3, "\(station.name): \(heights)")
            }
            XCTAssertEqual(Set(ends.map(\.z)).count, 1, "\(station.name): one level")
        }
        // Zuoying's on the ground.
        let zuoying = try XCTUnwrap(world.stations.first { $0.name == "左營" && !$0.isDepot })
        for platform in world.network.platforms where platform.station == zuoying.id {
            let edge = try XCTUnwrap(world.network.edges.first { $0.id == platform.edge })
            XCTAssertLessThan(abs(over(try XCTUnwrap(places[edge.from]))), 3)
        }
        // A station modelled at its real height stands as it was made.
        try checkModels(session, "bought")
    }

    /// ... and with nothing bought, on the real track.
    func testModelsStandAsTheyWereMade() throws {
        try checkModels(try Self.whole(), "nothing bought")
    }

    /// A station of each height, its rails where the studio's Taichung,
    /// Hsinchu and Tainan have them over their foot (22 m, 13.6 m, 16.1 m)
    /// and as deep in the ground: what is under its rails neither squeezed
    /// nor stretched by a twentieth; but Hsinchu's by a tenth once the line
    /// is bought, its viaduct a metre higher already for the ground it
    /// crosses.
    private func checkModels(_ session: GameSession, _ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), snapshot = session.world.railwaySnapshot()
        let mesh = Map3DHakataStation.registration
        for (station, rail, sink) in [("台中", 22, 3.6), ("新竹", 13.6, 2.8), ("台南", 16.1, 3.6)] as [(String, Float, Float)] {
            let place = try XCTUnwrap(Heights.stations.first { $0.name == station })
            var builder = try Self.builder(session, place.latitude, place.longitude)
            _ = builder.addTrack(snapshot)
            if snapshot.edges.isEmpty, let tracks = session.railways?.tracks {
                // What the scene keeps of the tracks nobody bought.
                let laid = builder.realTracks(tracks, systems: [Heights.system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
                builder.state.realTrains.realTrackLines = (laid.segments[Heights.system] ?? [:]).values.flatMap { $0 }.map { [$0.a, $0.b] }
            }
            let model = Map3DLandmarkRegistration(id: mesh.id, map: "taiwan", latitude: place.latitude, longitude: place.longitude, sink: sink,
                                                  palette: mesh.palette, encoded: mesh.encoded,
                                                  station: Map3DStationLandmark(railHeight: rail, maxShift: 0), size: mesh.size)
            let stood = builder.stationLandmarkPlace(model, snapshot: snapshot, frame: frame)
            let rails = try XCTUnwrap(stood.rails, "\(name): \(station)", file: file, line: line)
            print("HSR rails \(name) \(station): model \(rails.model) drawn \(rails.drawn) ratio \(rails.drawn / rails.model)")
            let bound: Float = station == "新竹" && !snapshot.edges.isEmpty ? 0.1 : 0.05
            XCTAssertEqual(rails.drawn / rails.model, 1, accuracy: bound, "\(name): \(station)", file: file, line: line)
        }
    }
}
