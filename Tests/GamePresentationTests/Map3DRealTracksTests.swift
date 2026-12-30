import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 402: the 3D map's real lines on their real tracks, single or
/// double as they are, at the heights the owner's site shows them.
final class Map3DRealTracksTests: XCTestCase {
    static let tracks: RealRailTracks? = try? RealRailTracks(
        data: Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("RealRailways/rail_tracks.json")))

    private let weekday = RealServiceDay(weekday: 3)
    private let tuesday = RealServiceDay(weekday: 2)

    /// A real-world game round (`latitude`, `longitude`) with a line 10 km
    /// across (``Map3DRealTrainsTests``'s), its scene there with the real
    /// railways, and a builder of the same ground.
    private func scene(latitude: Double, longitude: Double) throws -> (scene: Map3DScene, builder: Map3DScene.Builder) {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: latitude, longitude: longitude)
        let across = Int64(5_000 * WorldCoordinate.unitsPerMetre)
        let middle = (x: Int64(at.x), y: Int64(at.y))
        let built = try LineBuilder.line(through: [PlanPoint(x: middle.x - across, y: middle.y + across / 2),
                                                   PlanPoint(x: middle.x, y: middle.y + across / 3),
                                                   PlanPoint(x: middle.x + across, y: middle.y + across / 2)], in: world)
        let scene = Map3DScene(world: built, focus: (at.x, at.y), railways: try XCTUnwrap(Map3DRealTrainsTests.railways))
        return (scene, Map3DScene.Builder(originX: scene.originX, originY: scene.originY, region: scene.region, world: built))
    }

    /// The samples of `system`'s line `id` in `scene` within `metres` of
    /// the scene's origin (seen from above) where a car shows both ways:
    /// the rails each way.
    private func samples(_ scene: Map3DScene, _ system: String, _ id: String, within metres: Float) throws -> [(Map3DPoint, Map3DPoint)] {
        let real = try XCTUnwrap(scene.realTrains)
        let line = try XCTUnwrap(real.traffic.lines.firstIndex { $0.system == system && $0.line.id == id }, "\(system) \(id)")
        return real.tracks[line].flatMap { track in
            track.km.indices.compactMap { index in
                let a = track.lanes[0][index], b = track.lanes[1][index]
                guard track.shown[0][index], track.shown[1][index], a.x * a.x + a.z * a.z < metres * metres else { return nil }
                return (a, b)
            }
        }
    }

    private static func across(_ a: Map3DPoint, _ b: Map3DPoint) -> Float { ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot() }

    /// The file as the app bundles it: every running track of the ten
    /// systems, read by the loader.
    func testTheFileReads() throws {
        let tracks = try XCTUnwrap(Self.tracks)
        // Decision 600: and the 441 sidings, crossovers and yard tracks
        // the dispatched trains run on.
        // Decision 2443: less two short ways that were drawn twice.
        XCTAssertEqual(tracks.tracks.count, 4_668)
        XCTAssertEqual(tracks.tracks.filter(\.isService).count, 441)
        XCTAssertEqual(tracks.systems, ["tra_sched", "thsr_sched", "afr_sched", "mrt", "tymc", "ntdlrt", "ntalrt", "sanying", "krtc", "tmrt"])
        XCTAssertTrue(tracks.tracks.allSatisfy { $0.points.count >= 2 && $0.points.count == $0.heights.count })
        XCTAssertTrue(tracks.tracks.allSatisfy { track in track.points.allSatisfy { (21.8...25.4).contains($0.latitude) && (119.8...122.1).contains($0.longitude) } })
        XCTAssertEqual(Map3DRealTrainsTests.railways?.tracks?.tracks, tracks.tracks)
        // Out of shape: points not in threes, a system it does not list.
        XCTAssertThrowsError(try RealRailTracks(data: Data(#"{"systems":["tra_sched"],"ways":[{"system":0,"kind":"s","points":[1,2,3,4]}]}"#.utf8)))
        XCTAssertThrowsError(try RealRailTracks(data: Data(#"{"systems":["tra_sched"],"ways":[{"system":1,"kind":"s","points":[1,2,3,4,5,6]}]}"#.utf8)))
    }

    /// Where two systems' lines cross, the one OpenStreetMap's `layer`
    /// puts above is higher (the site's `data/rail_crossing_levels.json`,
    /// its crossings of two systems).
    func testCrossingsAreTheRightWayUp() throws {
        let tracks = try XCTUnwrap(Self.tracks)
        let crossings: [(latitude: Double, longitude: Double, above: String, below: String)] = [
            (24.182086, 120.702288, "tmrt", "tra_sched"), // Taichung metro over the TRA Mountain Line
            (24.951978, 121.351441, "sanying", "tra_sched"), // the Sanying Line over the TRA
            (25.047662, 121.509945, "tra_sched", "mrt"), // the TRA over the Songshan–Xindian Line
            (23.328529, 120.336978, "thsr_sched", "tra_sched"), // the High Speed Rail over the TRA
            (25.047485, 121.509933, "thsr_sched", "mrt"),
            (25.036113, 121.506376, "mrt", "thsr_sched"), // the Bannan Line over the High Speed Rail
            (25.014785, 121.465227, "mrt", "tra_sched"), // the Circular Line over the TRA
        ]
        func height(of system: String, at latitude: Double, _ longitude: Double) -> Double? {
            let metresPerDegree = 111_320.0, east = cos(latitude * .pi / 180)
            var best: (distance: Double, height: Double)?
            for track in tracks.tracks where track.system == system {
                let flat = track.points.map { ((($0.longitude - longitude) * metresPerDegree * east), ($0.latitude - latitude) * metresPerDegree) }
                for index in flat.indices.dropFirst() {
                    let a = flat[index - 1], b = flat[index], dx = b.0 - a.0, dy = b.1 - a.1
                    let squared = dx * dx + dy * dy
                    let t = squared > 0 ? max(0, min(1, -(a.0 * dx + a.1 * dy) / squared)) : 0
                    let distance = ((a.0 + dx * t) * (a.0 + dx * t) + (a.1 + dy * t) * (a.1 + dy * t)).squareRoot()
                    if distance < 60, distance < (best?.distance ?? .infinity) {
                        best = (distance, track.heights[index - 1] + (track.heights[index] - track.heights[index - 1]) * t)
                    }
                }
            }
            return best?.height
        }
        for crossing in crossings {
            let above = try XCTUnwrap(height(of: crossing.above, at: crossing.latitude, crossing.longitude), "\(crossing)")
            let below = try XCTUnwrap(height(of: crossing.below, at: crossing.latitude, crossing.longitude), "\(crossing)")
            XCTAssertGreaterThan(above, below + 3, "\(crossing)")
        }
    }

    /// Round Taichung Station, the TRA's double track on its viaduct: two
    /// tracks 4 m or so apart, each way's trains on the left one, 8 m over
    /// the ground as the site's profile has it.
    func testADoubleLineIsTwoTracks() throws {
        var (scene, builder) = try scene(latitude: 24.1369, longitude: 120.6850)
        let pairs = try samples(scene, "tra", try taichungLine(scene), within: 600)
        XCTAssertGreaterThan(pairs.count, 100)
        let apart = pairs.filter { (3...6).contains(Self.across($0.0, $0.1)) }
        XCTAssertGreaterThan(Double(apart.count), Double(pairs.count) * 0.9, "two tracks")
        // Going up the km on the left one: the other way's is on its right
        // (the scene's z is south).
        var left = 0
        for (index, pair) in apart.enumerated().dropFirst() {
            let previous = apart[index - 1].0, step = pair.0 - previous
            guard step.length > 1, step.length < 20 else { continue }
            let toOther = pair.1 - pair.0
            if -(step.x * toOther.z - step.z * toOther.x) < 0 { left += 1 } else { left -= 1 }
        }
        XCTAssertGreaterThan(left, apart.count / 2, "left-hand running")
        // On the viaduct, as high as the profile puts it.
        let lifts = pairs.filter { $0.0.x * $0.0.x + $0.0.z * $0.0.z < 200 * 200 }.map { $0.0.y - Map3DScene.railLift - builder.drawnGround(x: $0.0.x, z: $0.0.z) }
        XCTAssertFalse(lifts.isEmpty)
        XCTAssertTrue(lifts.allSatisfy { $0 > 6 && $0 < 10 }, "\(lifts)")
    }

    /// The TRA line through Taichung Station.
    private func taichungLine(_ scene: Map3DScene) throws -> String {
        let real = try XCTUnwrap(scene.realTrains)
        return try XCTUnwrap(real.traffic.lines.first { $0.system == "tra" && $0.line.name.contains("山線") }?.line.id
            ?? real.traffic.lines.first { $0.system == "tra" }?.line.id)
    }

    /// The Pingxi Line through Shifen is single track: both ways' trains on
    /// the one.
    func testASingleLineIsOneTrack() throws {
        let (scene, _) = try scene(latitude: 25.0473, longitude: 121.7556)
        let pairs = try samples(scene, "tra", "PINGXI", within: 2_000)
        XCTAssertGreaterThan(pairs.count, 100)
        XCTAssertGreaterThan(Double(pairs.filter { Self.across($0.0, $0.1) < 0.5 }.count), Double(pairs.count) * 0.8)
    }

    /// The Wenhu line's trains keep to the right, as the metros' do.
    func testTheMetrosKeepRight() throws {
        let (scene, _) = try scene(latitude: 25.0521, longitude: 121.5440)
        let pairs = try samples(scene, "trtc", "BR", within: 2_000).filter { (2...8).contains(Self.across($0.0, $0.1)) }
        XCTAssertGreaterThan(pairs.count, 50)
        var right = 0
        for (index, pair) in pairs.enumerated().dropFirst() {
            let step = pair.0 - pairs[index - 1].0
            guard step.length > 1, step.length < 20 else { continue }
            let toOther = pair.1 - pair.0
            if -(step.x * toOther.z - step.z * toOther.x) > 0 { right += 1 } else { right -= 1 }
        }
        XCTAssertGreaterThan(right, pairs.count / 2)
        // And a train drawn on it.
        var frame = Map3DTrains.Frame()
        try XCTUnwrap(scene.realTrains).add(to: &frame, second: 8 * 3_600, day: weekday, dayBefore: tuesday, models: nil, eye: nil)
        XCTAssertFalse(frame.boxes.vertices.isEmpty)
    }

    /// Decision 742 (amending 402): the player's track stands for the real
    /// line's whole corridor. The real line's other track, 4.2 m beside,
    /// is left out too, and no train shows on it; a real track 20 m
    /// beside is laid, unless it runs beside one of the player's
    /// platforms (32 m); a real track crossing the player's is laid but
    /// where it lies on it.
    func testThePlayersTrackClearsTheRealLinesCorridor() throws {
        let latitude = 25.0478, longitude = 121.5170
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: latitude, longitude: longitude)
        func builder() -> Map3DScene.Builder {
            Map3DScene.Builder(originX: origin.x, originY: origin.y,
                               region: WorldRegion(minX: origin.x - 2_000 * metre, minY: origin.y - 2_000 * metre,
                                                   maxX: origin.x + 2_000 * metre, maxY: origin.y + 2_000 * metre),
                               world: world)
        }
        // Tracks 400 m long east to west: the player's, one 4.2 m beside
        // (38 millionths of a degree of latitude), one 20 m beside (181),
        // and one north to south across them; on the ground.
        let (lon, lat) = (Int(longitude * 1e6) - 2_000, Int(latitude * 1e6))
        let json = #"{"systems":["tra_sched"],"ways":[{"system":0,"kind":"s","points":[\#(lon),\#(lat),0,4000,0,0]},"#
            + #"{"system":0,"kind":"s","points":[\#(lon),\#(lat - 38),0,4000,0,0]},"#
            + #"{"system":0,"kind":"s","points":[\#(lon),\#(lat - 181),0,4000,0,0]},"#
            + #"{"system":0,"kind":"s","points":[\#(lon + 2_000),\#(lat + 1_800),0,0,-3600,0]}]}"#
        let tracks = try RealRailTracks(data: Data(json.utf8))
        var plain = builder()
        let first = tracks.tracks[0].points.map { coordinate in
            let at = frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude)
            return plain.point(x: at.x, y: at.y, height: 0)
        }
        let laid = plain.realTracks(tracks, systems: ["tra_sched"], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([first]))
        let segments = try XCTUnwrap(laid.segments["tra_sched"]).values.flatMap { $0 }
        func of(_ track: Int) -> [Map3DRealTrains.Laid.Segment] { segments.filter { $0.track == track } }
        XCTAssertTrue(of(0).allSatisfy { !$0.shown }, "under the player's")
        XCTAssertFalse(of(1).isEmpty)
        XCTAssertTrue(of(1).allSatisfy { !$0.shown }, "the real line's other track, beside it")
        XCTAssertTrue(of(2).allSatisfy(\.shown), "20 m beside")
        // Across: laid but where it lies on the player's (its samples are
        // 8 m apart, so one may not fall within 3.4 m of it).
        XCTAssertFalse(of(3).isEmpty)
        XCTAssertTrue(of(3).filter { abs($0.a.z) > 10 && abs($0.b.z) > 10 }.allSatisfy(\.shown), "across, away from it")
        XCTAssertFalse(plain.meshes.isEmpty)
        // No real train shows on either track of the player's corridor.
        let middle = Map3DPoint(0, 0, 2)
        let lanes = try XCTUnwrap(laid.lanes(at: middle, along: Map3DPoint(1, 0, 0), system: "tra_sched"))
        XCTAssertFalse(lanes[0].shown)
        XCTAssertFalse(lanes[1].shown)

        // Beside a platform of the player's, the track 20 m away is left
        // out too.
        var station = builder()
        let platformed = station.realTracks(tracks, systems: ["tra_sched"], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([first]),
                                            platforms: Map3DRealTrains.PlayerTrack([first]))
        let wide = try XCTUnwrap(platformed.segments["tra_sched"]).values.flatMap { $0 }
        XCTAssertTrue(wide.filter { $0.track == 2 }.allSatisfy { !$0.shown }, "20 m beside the player's platform")
    }

    /// A builder round Taipei Main Station, 2 km either way, and its frame.
    private func taipei() throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame, lon: Int, lat: Int) {
        let latitude = 25.0478, longitude = 121.5170
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: latitude, longitude: longitude)
        let builder = Map3DScene.Builder(originX: origin.x, originY: origin.y,
                                         region: WorldRegion(minX: origin.x - 2_000 * metre, minY: origin.y - 2_000 * metre,
                                                             maxX: origin.x + 2_000 * metre, maxY: origin.y + 2_000 * metre),
                                         world: world)
        return (builder, frame, Int(longitude * 1e6) - 2_000, Int(latitude * 1e6))
    }

    /// Decision 406: a tunnel the site draws at the ground (a mountain's:
    /// its flat map has no hills) is bored straight from mouth to mouth,
    /// out of sight only under the game's own ground. On the flat basin
    /// of Taipei no ground covers it, so its track is laid and a train
    /// shows on it, where it once left a gap; a subway's, 20 m under, is
    /// not.
    func testATunnelTheGroundDoesNotCoverIsLaid() throws {
        var (builder, frame, lon, lat) = try taipei()
        let json = #"{"systems":["tra_sched"],"ways":[{"system":0,"kind":"t","points":[\#(lon),\#(lat),0,4000,0,0]},"#
            + #"{"system":0,"kind":"t","points":[\#(lon),\#(lat - 900),-200,4000,0,0]}]}"#
        let laid = builder.realTracks(try RealRailTracks(data: Data(json.utf8)), systems: ["tra_sched"], frame: frame,
                                      clearOf: Map3DRealTrains.PlayerTrack([]))
        let segments = try XCTUnwrap(laid.segments["tra_sched"]).values.flatMap { $0 }
        XCTAssertFalse(segments.filter { $0.track == 0 }.isEmpty)
        XCTAssertTrue(segments.filter { $0.track == 0 }.allSatisfy(\.shown), "a mountain's tunnel under no hill")
        XCTAssertTrue(segments.filter { $0.track == 1 }.allSatisfy { !$0.shown }, "a subway's")
        XCTAssertFalse(builder.meshes.isEmpty)
    }

    /// Decision 406: where the real tunnels the site draws at the ground
    /// lie under the game's hills (the heights file's), they stay out of
    /// sight: of the Taiwan Railway's ten longest, most of each.
    func testAMountainsTunnelStaysUnderTheHill() throws {
        let tracks = try XCTUnwrap(Self.tracks)
        func length(_ track: RealRailTracks.Track) -> Double {
            zip(track.points, track.points.dropFirst()).reduce(0) { sum, pair in
                let dy = (pair.1.latitude - pair.0.latitude) * 111_000
                let dx = (pair.1.longitude - pair.0.longitude) * 111_000 * cos(pair.0.latitude * .pi / 180)
                return sum + (dx * dx + dy * dy).squareRoot()
            }
        }
        let tunnels = tracks.tracks.filter { $0.system == "tra_sched" && $0.kind == .tunnel && $0.heights.allSatisfy { $0 > -3 } }
            .sorted { length($0) > length($1) }.prefix(10)
        XCTAssertEqual(tunnels.count, 10)
        let heights = try XCTUnwrap(TRADemoTests.heights)
        // A game's world, its ground read only where its track is (none).
        var world = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, land: [])
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        for tunnel in tunnels {
            let middle = tunnel.points[tunnel.points.count / 2]
            let at = frame.worldPosition(latitude: middle.latitude, longitude: middle.longitude)
            let reach = 6_000 * Double(WorldCoordinate.unitsPerMetre)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y,
                                             region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                             world: world, heights: heights)
            let laid = builder.realTracks(RealRailTracks(tracks: [tunnel]), systems: ["tra_sched"], frame: frame,
                                          clearOf: Map3DRealTrains.PlayerTrack([]))
            let segments = try XCTUnwrap(laid.segments["tra_sched"]).values.flatMap { $0 }
            let hidden = Double(segments.filter { !$0.shown }.count) / Double(segments.count)
            XCTAssertGreaterThan(hidden, 0.6, "\(Int(length(tunnel))) m at \(middle)")
        }
    }

    /// Decision 406: a train stays on its own track where another line's
    /// of its system comes nearer the line's shape, rather than stepping
    /// 14 m across to it: here the shape runs 5 m from the line's single
    /// track, then 9 m, where the other line's, 14 m beside, is 5 m off.
    func testATrainKeepsToItsTrack() throws {
        var (builder, frame, lon, lat) = try taipei()
        // 14 m is 126 millionths of a degree of latitude.
        let json = #"{"systems":["tra_sched"],"ways":[{"system":0,"kind":"s","points":[\#(lon),\#(lat),0,4000,0,0]},"#
            + #"{"system":0,"kind":"s","points":[\#(lon),\#(lat + 126),0,4000,0,0]}]}"#
        let laid = builder.realTracks(try RealRailTracks(data: Data(json.utf8)), systems: ["tra_sched"], frame: frame,
                                      clearOf: Map3DRealTrains.PlayerTrack([]))
        let shape = [(lon + 100, lat + 45), (lon + 1_600, lat + 45), (lon + 2_400, lat + 81), (lon + 3_900, lat + 81)].map { point in
            WorldVector(frame.worldPosition(latitude: Double(point.1) / 1e6, longitude: Double(point.0) / 1e6))
        }
        var km = [0.0]
        for (a, b) in zip(shape, shape.dropFirst()) { km.append(km.last! + (b - a).length / Double(WorldCoordinate.unitsPerMetre) / 1_000) }
        let stretch = Map3DRealTrains.Stretch(points: Array(zip(shape, km)).map { (point: $0.0, km: $0.1) }, core: 0...km.last!)
        let track = try XCTUnwrap(laid.track(along: stretch, system: "tra_sched", builder: builder))
        let own = builder.point(x: shape[0].x, y: frame.worldPosition(latitude: Double(lat) / 1e6, longitude: Double(lon) / 1e6).y, height: 0).z
        for lane in 0..<2 {
            XCTAssertTrue(track.shown[lane].allSatisfy { $0 })
            XCTAssertTrue(track.lanes[lane].allSatisfy { abs($0.z - own) < 1 }, "on its own track, lane \(lane)")
        }
    }

    /// How far the TRA demo's double track (decision 240) lies from the
    /// real Yilan Line's tracks: the real tracks within 30 m of it, by
    /// how far from it, and how many of those are left out
    /// (``Map3DRealTrains/overlap``). Only on request:
    /// `MAP3D_FRAME_REPORT=1`.
    func testTheTRADemoBesideTheRealTracks() throws {
        guard ProcessInfo.processInfo.environment["MAP3D_FRAME_REPORT"] != nil else { throw XCTSkip("Set MAP3D_FRAME_REPORT=1.") }
        let world = try TRADemoTests.opened.get()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world)
        let snapshot = world.railwaySnapshot()
        let player = Map3DRealTrains.PlayerTrack(snapshot.edges.map { $0.geometry.points.map(builder.point) })
        var counts = [Int](repeating: 0, count: 6) // < 1, 1-2, 2-3.4, 3.4-8, 8-16, 16-30 m
        let bounds: [Float] = [1, 2, Map3DRealTrains.overlap, 8, 16, 30]
        for track in try XCTUnwrap(Self.tracks).tracks where track.system == "tra_sched" && track.kind != .tunnel {
            for coordinate in track.points {
                let at = frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude)
                let p = builder.point(x: at.x, y: at.y, height: 0)
                guard let band = bounds.firstIndex(where: { player.isNear(p, within: $0) }) else { continue }
                counts[band] += 1
            }
        }
        print("TRA demo: real TRA track points within 30 m of the player's, by distance (< 1, 1-2, 2-\(Map3DRealTrains.overlap), -8, -16, -30 m): \(counts)")
    }

    // MARK: - Decision 2398

    /// The Circular Line's ways where one deck is over the other and where
    /// the upper one climbs to it, the way its trains run.
    private static let towardsIndustrialPark = ["198159370", "665151385", "741259907", "741259908", "492239306", "767908306", "492239303"]
    private static let towardsDapinglin = ["492239305", "492239307", "767908307", "741259909", "198159369", "741259906", "584844917"]

    private struct Place {
        let x, y, height: Double

        func away(from other: Place) -> Double { ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot() }
    }

    /// `track`'s points in metres east and north of the Circular Line's
    /// Qiaohe, and their heights.
    private static func places(_ track: RealRailTracks.Track) -> [Place] {
        zip(track.points, track.heights).map { point, height in
            Place(x: (point.longitude - 121.4902498) * 111_320 * cos(point.latitude * .pi / 180), y: (point.latitude - 25.0046066) * 111_320, height: height)
        }
    }

    private static func length(_ track: RealRailTracks.Track) -> Double {
        let places = places(track)
        return zip(places, places.dropFirst()).reduce(0) { $0 + $1.0.away(from: $1.1) }
    }

    private func ways() throws -> [String: RealRailTracks.Track] {
        Dictionary(uniqueKeysWithValues: try XCTUnwrap(Self.tracks).tracks.compactMap { track in track.way.map { ($0, track) } })
    }

    /// The ways `ids` as one line, each beginning where, and as high as,
    /// the one before it ends.
    private func line(_ ids: [String], file: StaticString = #filePath, at sourceLine: UInt = #line) throws -> [Place] {
        let ways = try ways()
        var line: [Place] = []
        for id in ids {
            let places = Self.places(try XCTUnwrap(ways[id], id))
            if let last = line.last, let first = places.first {
                XCTAssertLessThan(last.away(from: first), 0.05, "\(id) begins where the last ends", file: file, line: sourceLine)
                XCTAssertEqual(last.height, first.height, accuracy: 0.001, "no step at \(id)", file: file, line: sourceLine)
                line += places.dropFirst()
            } else {
                line = places
            }
        }
        return line
    }

    /// The Circular Line between Zhongyuan, Qiaohe and Zhonghe is one
    /// viaduct of two decks: towards Dapinglin on the fifth floor, towards
    /// New Taipei Industrial Park on the third. Wherever its two tracks lie
    /// on one another in plan, the one is 7 m over the other.
    func testTheCircularLinesDecksAreOneOverTheOther() throws {
        let upper = try line(Self.towardsDapinglin), lower = try line(Self.towardsIndustrialPark)
        // Which way each runs: to Dapinglin is east.
        XCTAssertLessThan(try XCTUnwrap(upper.first).x, try XCTUnwrap(upper.last).x)
        XCTAssertGreaterThan(try XCTUnwrap(lower.first).x, try XCTUnwrap(lower.last).x)
        XCTAssertTrue(lower.allSatisfy { $0.height == 8 }, "the lower deck stays as high as the viaduct either side")

        var stacked = 0.0
        for (a, b) in zip(upper, upper.dropFirst()) {
            let steps = max(1, Int((a.away(from: b) / 5).rounded(.up)))
            for step in 0..<steps {
                let share = Double(step) / Double(steps)
                let p = Place(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share, height: a.height + (b.height - a.height) * share)
                var nearest = Place(x: .infinity, y: .infinity, height: 0), off = Double.infinity
                for (c, d) in zip(lower, lower.dropFirst()) {
                    let dx = d.x - c.x, dy = d.y - c.y, squared = dx * dx + dy * dy
                    let t = squared > 0 ? max(0, min(1, ((p.x - c.x) * dx + (p.y - c.y) * dy) / squared)) : 0
                    let q = Place(x: c.x + dx * t, y: c.y + dy * t, height: c.height + (d.height - c.height) * t)
                    if q.away(from: p) < off { (nearest, off) = (q, q.away(from: p)) }
                }
                guard off <= 2 else { continue }
                stacked += a.away(from: b) / Double(steps)
                XCTAssertTrue((6.5...7.5).contains(p.height - nearest.height), "\(p.height) over \(nearest.height), \(off) m apart in plan at \(p.x), \(p.y)")
            }
        }
        XCTAssertGreaterThan(stacked, 1_850)
        XCTAssertLessThan(stacked, 2_100)
    }

    /// The upper deck climbs and comes down at 4 % at most, over 175 m or
    /// more either end, to the viaduct's 8 m.
    func testTheCircularLinesUpperDeckClimbsGently() throws {
        for (name, ids) in [("upper", Self.towardsDapinglin), ("lower", Self.towardsIndustrialPark)] {
            let line = try line(ids)
            XCTAssertEqual(line.first?.height, 8, name)
            XCTAssertEqual(line.last?.height, 8, name)
            for (a, b) in zip(line, line.dropFirst()) where a.height != b.height {
                XCTAssertLessThanOrEqual(abs(b.height - a.height) / a.away(from: b), 0.04, "\(name) at \(a.x), \(a.y)")
            }
        }
        let upper = try line(Self.towardsDapinglin)
        var along = [0.0]
        for (a, b) in zip(upper, upper.dropFirst()) { along.append(along[along.count - 1] + a.away(from: b)) }
        XCTAssertEqual(upper.map(\.height).max(), 15)
        let foot = try XCTUnwrap(upper.firstIndex { $0.height > 8 }) - 1, top = try XCTUnwrap(upper.firstIndex { $0.height == 15 })
        let down = try XCTUnwrap(upper.lastIndex { $0.height == 15 }), end = try XCTUnwrap(upper.lastIndex { $0.height > 8 }) + 1
        XCTAssertGreaterThan(along[top] - along[foot], 175)
        XCTAssertGreaterThan(along[end] - along[down], 175)
        XCTAssertTrue(upper[top...down].allSatisfy { $0.height == 15 }, "level between")
    }

    /// The site draws a mountain's tunnel as high over its flat ground as
    /// the track at its mouths: the Baguashan Tunnel 8 m up. So a tunnel
    /// that is 3 m or more over the ground throughout is no viaduct: of
    /// the 140 such, 138 are under a hill of the game's own ground, or run
    /// on into one that is. The other two, 71 and 42 m of the airport
    /// line, OpenStreetMap says are tunnels.
    func testTheTunnelsDrawnOverTheGroundAreUnderHills() throws {
        let tracks = try XCTUnwrap(Self.tracks).tracks
        let tunnels = tracks.filter { $0.kind == .tunnel }
        XCTAssertEqual(tunnels.count, 671)
        let raised = tunnels.filter { $0.heights.allSatisfy { $0 >= 3 } }
        XCTAssertEqual(Dictionary(grouping: raised, by: \.system).mapValues(\.count),
                       ["thsr_sched": 89, "tra_sched": 37, "mrt": 6, "tymc": 6, "afr_sched": 2])

        var ground = HeightGrid.Reader(try XCTUnwrap(TRADemoTests.heights))
        /// How far the ground rises over the straight line from mouth to
        /// mouth, at most.
        func cover(_ track: RealRailTracks.Track) -> Double {
            let places = Self.places(track), whole = Self.length(track)
            var samples: [(along: Double, ground: Double)] = [], along = 0.0
            for index in track.points.indices.dropFirst() {
                let a = track.points[index - 1], b = track.points[index], length = places[index - 1].away(from: places[index])
                let steps = max(1, Int((length / 30).rounded(.up)))
                for step in (index == 1 ? 0 : 1)...steps {
                    let share = Double(step) / Double(steps)
                    samples.append((along + length * share, ground.height(latitude: a.latitude + (b.latitude - a.latitude) * share,
                                                                          longitude: a.longitude + (b.longitude - a.longitude) * share)))
                }
                along += length
            }
            guard let first = samples.first?.ground, let last = samples.last?.ground else { return 0 }
            return samples.map { $0.ground - (first + (last - first) * $0.along / whole) }.max() ?? 0
        }
        // The tunnels, joined where one's end is another's.
        var joined: [String: [Int]] = [:]
        for (index, track) in tunnels.enumerated() {
            for end in [track.points[0], track.points[track.points.count - 1]] {
                joined["\(track.system) \(end.latitude) \(end.longitude)", default: []].append(index)
            }
        }
        var open: Set<String> = []
        for (index, track) in tunnels.enumerated() where track.heights.allSatisfy({ $0 >= 3 }) {
            var reached: Set<Int> = [index], next = [index], covered = false
            while !covered, let at = next.popLast() {
                covered = cover(tunnels[at]) > 3
                for end in [tunnels[at].points[0], tunnels[at].points[tunnels[at].points.count - 1]] {
                    for other in joined["\(track.system) \(end.latitude) \(end.longitude)"] ?? [] where reached.insert(other).inserted { next.append(other) }
                }
            }
            if !covered, let way = track.way { open.insert(way) }
        }
        XCTAssertEqual(open, ["1494511284", "1494511285"])
    }

    /// The two files say the same of a way both list.
    func testTheStructuresAndTheTracksAgree() throws {
        struct File: Decodable {
            struct Structure: Decodable {
                let way: String
                let kind: RealRailStructures.Kind
            }

            let structures: [Structure]
        }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: Self.realRailways.appendingPathComponent("rail_structures.json")))
        let ways = try ways()
        for structure in file.structures {
            XCTAssertEqual(try XCTUnwrap(ways[structure.way], structure.way).kind, structure.kind == .tunnel ? .tunnel : .bridge, structure.way)
        }
    }

    /// The tunnels whose track fell 8 % from their mouths fall no faster
    /// than the line does in the open, the mouths where they were; and the
    /// four hidden for lying over 3 m down still do.
    func testTheTunnelsFallGentlyFromTheirMouths() throws {
        let ways = try ways()
        let portals: [(way: String, grade: Double, mouths: (Double, Double), hidden: Bool)] = [
            ("118296630", 0.025, (-1.3, -1.6), true), ("376922441", 0.025, (-1.5, -1.6), true),
            ("525611070", 0.025, (-6.8, -3.1), true), ("533464245", 0.025, (-3.1, -7.0), true),
            ("229143353", 0.06, (4.7, 0), false),
        ]
        for portal in portals {
            let track = try XCTUnwrap(ways[portal.way], portal.way), places = Self.places(track)
            XCTAssertEqual(track.kind, .tunnel)
            XCTAssertEqual(track.heights.first, portal.mouths.0, portal.way)
            XCTAssertEqual(track.heights.last, portal.mouths.1, portal.way)
            for (a, b) in zip(places, places.dropFirst()) {
                // Heights are whole tenths of a metre.
                XCTAssertLessThanOrEqual(abs(b.height - a.height), portal.grade * a.away(from: b) + 0.1, portal.way)
            }
            XCTAssertEqual(track.heights.contains { $0 < -Double(Map3DRealTrains.tunnelDepth) }, portal.hidden, portal.way)
        }
    }

    private static let realRailways = Map3DRealTrainsTests.resources.appendingPathComponent("RealRailways")

    /// `rail_dispatch.json` names a track's points by their number, so a
    /// correction may not add or drop one: every path runs from one of its
    /// ways' points to another, and the points are as many as they were.
    func testTheDispatchedPathsRunFromPointToPoint() throws {
        struct File: Decodable {
            /// A way's name, or the number of a point.
            enum Entry: Decodable {
                case way(String)
                case point(Int)

                init(from decoder: any Decoder) throws {
                    let container = try decoder.singleValueContainer()
                    if let point = try? container.decode(Int.self) { self = .point(point) } else { self = .way(try container.decode(String.self)) }
                }
            }

            let paths: [[Entry]]
        }
        let ways = try ways()
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: Self.realRailways.appendingPathComponent("rail_dispatch.json")))
        XCTAssertEqual(file.paths.count, 1_363)
        var runs = 0
        for (number, path) in file.paths.enumerated() {
            XCTAssertEqual(path.count % 3, 0, "path \(number)")
            for index in stride(from: 0, to: path.count - 2, by: 3) {
                guard case .way(let way) = path[index], case .point(let from) = path[index + 1], case .point(let to) = path[index + 2] else {
                    XCTFail("path \(number) is not way, from, to")
                    continue
                }
                let points = try XCTUnwrap(ways[way], "path \(number): \(way)").points.indices
                XCTAssertTrue(points.contains(from) && points.contains(to) && from != to, "path \(number): \(way) \(from) to \(to) of \(points.count)")
                runs += 1
            }
        }
        XCTAssertEqual(runs, 20_258)
        XCTAssertEqual(ways.values.reduce(0) { $0 + $1.points.count }, 43_855)
    }

    /// Decision 2443: no way is drawn from point to point of another of its
    /// system, as 144 m at Sandiaoling and 38 m at Ershui were; and on the
    /// ground only four pairs lie within 2 m of each other, at one height,
    /// for 200 m on end. Those are two tracks each, the double line at
    /// Tongluo, Houbi and Miaoli and tracks 1 and 2 of Shifen Station
    /// (decision 2417): each way of a pair leaves the other further on.
    func testNoRealTrackIsDrawnTwice() throws {
        struct Side: Hashable { let system: String, a: RealRailways.Coordinate, b: RealRailways.Coordinate }
        struct Square: Hashable { let x: Int, y: Int }
        struct Place { let x: Double, y: Double, height: Double }
        let tracks = try XCTUnwrap(Self.tracks).tracks

        // Point to point.
        var drawn: [Side: Set<Int>] = [:]
        func sides(_ track: RealRailTracks.Track) -> [Side] {
            zip(track.points, track.points.dropFirst()).filter { $0 != $1 }.map { a, b in
                (a.longitude, a.latitude) < (b.longitude, b.latitude) ? Side(system: track.system, a: a, b: b) : Side(system: track.system, a: b, b: a)
            }
        }
        for (number, track) in tracks.enumerated() { for side in sides(track) { drawn[side, default: []].insert(number) } }
        for (number, track) in tracks.enumerated() {
            var over: Set<Int>?
            for side in sides(track) { over = over?.intersection(drawn[side] ?? []) ?? drawn[side] }
            XCTAssertEqual(over ?? [number], [number], "\(track.way ?? "") is drawn twice")
        }

        // Beside each other on the ground, in metres as
        // `tools/real-railways/duplicate_ways.py` has them.
        let degree = 6_371_000 * Double.pi / 180, east = degree * cos(23.7 * .pi / 180), square = 25.0
        let ground = tracks.filter { $0.kind == .surface }
        let ways = ground.map { track in zip(track.points, track.heights).map { Place(x: $0.longitude * east, y: $0.latitude * degree, height: $1) } }
        func length(_ way: [Place]) -> Double { zip(way, way.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        /// Places at most `step` apart all along `way`, and the metres each stands for.
        func samples(_ way: [Place], _ step: Double, _ each: (Double, Place) -> Void) {
            for (a, b) in zip(way, way.dropFirst()) {
                let long = hypot(b.x - a.x, b.y - a.y), count = max(1, Int((long / step).rounded(.up)))
                for index in 0..<count {
                    let t = (Double(index) + 0.5) / Double(count)
                    each(long / Double(count), Place(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, height: a.height + (b.height - a.height) * t))
                }
            }
        }
        /// Whether `place` is within 2 m of the side from `a` to `b`, at its height.
        func close(_ place: Place, _ a: Place, _ b: Place) -> Bool {
            let dx = b.x - a.x, dy = b.y - a.y, squared = dx * dx + dy * dy
            let t = squared > 0 ? max(0, min(1, ((place.x - a.x) * dx + (place.y - a.y) * dy) / squared)) : 0
            return hypot(place.x - a.x - dx * t, place.y - a.y - dy * t) <= 2 && abs(place.height - a.height - (b.height - a.height) * t) <= 1
        }
        var grid: [Square: [(way: Int, side: Int)]] = [:]
        for (number, way) in ways.enumerated() {
            for side in way.indices.dropLast() {
                var last: Square?
                samples([way[side], way[side + 1]], square / 2) { _, at in
                    let here = Square(x: Int(at.x / square), y: Int(at.y / square))
                    if here != last { grid[here, default: []].append((number, side)) }
                    last = here
                }
            }
        }
        var found: Set<[String]> = []
        for (number, way) in ways.enumerated() where length(way) >= 200 {
            var run: [Int: Double] = [:], near: Set<Int> = []
            samples(way, 20) { metres, at in
                var beside: Set<Int> = []
                let x = Int(at.x / square), y = Int(at.y / square)
                for column in x - 1...x + 1 {
                    for row in y - 1...y + 1 {
                        for (other, side) in grid[Square(x: column, y: row)] ?? []
                        where other != number && ground[other].system == ground[number].system && close(at, ways[other][side], ways[other][side + 1]) {
                            beside.insert(other)
                        }
                    }
                }
                run = Dictionary(uniqueKeysWithValues: beside.map { ($0, (run[$0] ?? 0) + metres) })
                near.formUnion(run.filter { $0.value >= 160 }.keys)
            }
            // Measured closely.
            for other in near {
                let sides = Array(zip(ways[other], ways[other].dropFirst()))
                var on = 0.0, longest = 0.0, all = 0.0
                samples(way, 2) { metres, at in
                    on = sides.contains { close(at, $0.0, $0.1) } ? on + metres : 0
                    longest = max(longest, on)
                    all += on > 0 ? metres : 0
                }
                guard longest >= 200 else { continue }
                found.insert([ground[number].way ?? "", ground[other].way ?? ""].sorted())
                XCTAssertLessThan(all, length(way) - 50, "\(ground[number].way ?? "") never leaves \(ground[other].way ?? "")")
            }
        }
        XCTAssertEqual(found, [["479986816", "808484288"], ["197761739", "461912852"], ["746106071", "976013552"], ["1075249287", "1075249288"]])
    }

    /// Decision 2460: every one of the five named stacked way pairs along the
    /// Circular Line (Zhonghe–Qiaohe–Zhongyuan) keeps at least 5.5 m vertical
    /// clearance wherever the two tracks lie within 2 m in plan, ramps over
    /// at least 150 m at both ends, and neither deck exceeds a 5% grade or
    /// 3 m height jump over any 20 m sliding window (or 8 m engine step).
    func testTheCircularLineStackedPairsAnd20mGradesStayWithinLimits() throws {
        let ways = try ways()
        let stackedPairs: [(name: String, upper: String, lower: String)] = [
            ("中和站一帶", "198159369", "741259907"),
            ("中和站南", "741259906", "665151385"),
            ("橋和—中和", "741259909", "741259908"),
            ("中原—橋和", "767908307", "492239306"),
            ("中原站一帶", "492239307", "767908306"),
        ]
        for pair in stackedPairs {
            let upper = Self.places(try XCTUnwrap(ways[pair.upper], pair.upper))
            let lower = Self.places(try XCTUnwrap(ways[pair.lower], pair.lower))
            var overlapMetres = 0.0
            for (a, b) in zip(upper, upper.dropFirst()) {
                let segLength = a.away(from: b)
                let steps = max(1, Int((segLength / 2).rounded(.up)))
                for step in 0..<steps {
                    let share = (Double(step) + 0.5) / Double(steps)
                    let p = Place(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share, height: a.height + (b.height - a.height) * share)
                    var nearestHeight = 0.0, best = Double.infinity
                    for (c, d) in zip(lower, lower.dropFirst()) {
                        let dx = d.x - c.x, dy = d.y - c.y, squared = dx * dx + dy * dy
                        let t = squared > 0 ? max(0, min(1, ((p.x - c.x) * dx + (p.y - c.y) * dy) / squared)) : 0
                        let q = Place(x: c.x + dx * t, y: c.y + dy * t, height: c.height + (d.height - c.height) * t)
                        let dist = q.away(from: p)
                        if dist < best { (nearestHeight, best) = (q.height, dist) }
                    }
                    guard best <= 2.0 else { continue }
                    overlapMetres += segLength / Double(steps)
                    XCTAssertGreaterThanOrEqual(p.height - nearestHeight, 5.5, "\(pair.name): \(p.height) over \(nearestHeight)")
                }
            }
            XCTAssertGreaterThan(overlapMetres, 60, "\(pair.name) overlap length")
        }

        for (label, ids) in [("upper", Self.towardsDapinglin), ("lower", Self.towardsIndustrialPark)] {
            let chain = try line(ids)
            let stats20 = Self.slidingElevationStats(along: chain, window: 20, step: 1)
            let stats8 = Self.slidingElevationStats(along: chain, window: 8, step: 1)
            XCTAssertLessThanOrEqual(stats20.maxGrade, 0.05, "\(label) 20 m grade \(stats20.maxGrade)")
            XCTAssertLessThanOrEqual(stats20.maxDelta, 3.0, "\(label) 20 m delta \(stats20.maxDelta)")
            XCTAssertLessThanOrEqual(stats8.maxDelta, 3.0, "\(label) 8 m delta \(stats8.maxDelta)")
        }
    }

    /// Decision 2460: across all Taiwan viaduct ways (`kind == .bridge`), no
    /// 20 m sliding window exceeds 6% grade or jumps more than 3 m in height.
    func testTaiwanViaductsHaveNoSteep20mGradesOrHeightJumps() throws {
        let viaducts = try XCTUnwrap(Self.tracks).tracks.filter { $0.kind == .bridge }
        XCTAssertGreaterThan(viaducts.count, 1_800)
        for track in viaducts {
            let pts = Self.places(track)
            for (a, b) in zip(pts, pts.dropFirst()) {
                let ds = a.away(from: b)
                if ds > 0.5 {
                    XCTAssertLessThanOrEqual(abs(b.height - a.height) / ds, 0.06, "\(track.system):\(track.way ?? "") segment grade")
                }
            }
            let stats20 = Self.slidingElevationStats(along: pts, window: 20, step: 2)
            XCTAssertLessThanOrEqual(stats20.maxGrade, 0.06, "\(track.system):\(track.way ?? "") 20 m grade \(stats20.maxGrade)")
            XCTAssertLessThanOrEqual(stats20.maxDelta, 3.0, "\(track.system):\(track.way ?? "") 20 m delta \(stats20.maxDelta)")
        }
    }

    /// Maximum grade and height change over a sliding `window` (metres) along `pts`.
    private static func slidingElevationStats(along pts: [Place], window: Double, step: Double) -> (maxGrade: Double, maxDelta: Double) {
        guard pts.count >= 2 else { return (0, 0) }
        var cum = [0.0]
        cum.reserveCapacity(pts.count)
        for (a, b) in zip(pts, pts.dropFirst()) { cum.append(cum[cum.count - 1] + a.away(from: b)) }
        let total = cum[cum.count - 1]
        guard total >= window else { return (0, 0) }
        func height(at distance: Double) -> Double {
            var lo = 0, hi = cum.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if cum[mid] <= distance { lo = mid } else { hi = mid }
            }
            let span = cum[lo + 1] - cum[lo]
            let f = span > 0 ? (distance - cum[lo]) / span : 0
            return pts[lo].height + (pts[lo + 1].height - pts[lo].height) * f
        }
        var maxDelta = 0.0
        var d = 0.0
        while d + window <= total {
            maxDelta = max(maxDelta, abs(height(at: d + window) - height(at: d)))
            d += step
        }
        return (maxDelta / window, maxDelta)
    }

    #if os(macOS) || os(Linux)
    /// The corrections are in the files, and made again change nothing.
    func testTheCorrectionsChangeNothingMadeAgain() throws {
        let names = ["rail_structures.json", "rail_tracks.json"]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("osm-corrections-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in names { try FileManager.default.copyItem(at: Self.realRailways.appendingPathComponent(name), to: folder.appendingPathComponent(name)) }
        let root = Map3DRealTrainsTests.resources.deletingLastPathComponent().deletingLastPathComponent()
        let python = Process()
        python.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        python.arguments = ["python3", "-I", root.appendingPathComponent("tools/real-railways/osm_corrections.py").path, folder.path]
        try python.run()
        python.waitUntilExit()
        // `env`'s answer where there is no python3.
        if python.terminationStatus == 127 { throw XCTSkip("No python3 here.") }
        XCTAssertEqual(python.terminationStatus, 0)
        for name in names {
            XCTAssertTrue(try Data(contentsOf: folder.appendingPathComponent(name)) == Data(contentsOf: Self.realRailways.appendingPathComponent(name)), name)
        }
    }
    #endif
}
