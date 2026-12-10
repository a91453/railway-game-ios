import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1264 (SHARED-CORRIDOR): a line on another's track, a crossing
/// on the flat, a curve joining two lines and lines on levels of their own
/// at one station, each measured on a real place: Hong Kong's Airport
/// Express on the Tung Chung Line's track over the Tsing Ma Bridge, the
/// Nagasaki Electric Tramway's Route 5 on Route 3's and Route 1's and its
/// crossing past Shinchi Chinatown, the Kagoshima City Tram's triangle at
/// Korimoto, Shin-Osaka's three levels and Umeda's three stations.
@MainActor
final class RealLineSharedCorridorTests: XCTestCase {
    static let metre = RealLineAcquisition.metre

    /// A street tram's stop from its middle to the node past it: half its
    /// 26 m platform and the 16 m kept clear of a node.
    static let tramClear = 13 * metre + RealWorldDemo.platformMargin

    // MARK: - Hong Kong: the Airport Express on the Tung Chung Line's track

    /// The Airport Express comes onto the Tung Chung Line's track past Tsing
    /// Yi, where each has platforms of its own, and leaves it where the
    /// pack's two ways part before Tung Chung: some 17 km on one pair of
    /// tracks, the Tsing Ma Bridge in it, Sunny Bay the one station on the
    /// way, where it runs through the middle.
    func testTheAirportExpressRunsOnTheTungChungLinesTrackOverTsingMa() throws {
        let railways = try HongKongRailwaysTests.railways()
        let spec = SharedCorridorSpec.airportExpressOnTungChung
        XCTAssertEqual(SharedCorridorSpec.declared(of: "hkmtr:AEL"), [spec])
        let tsingYi = try XCTUnwrap(railways.stops["hkmtr|AEL"]?.first { $0.chinese == "青衣" })
        let frame = try RealLineDrawing.frame(at: tsingYi.coordinate)
        let express = try RealLineDrawing.drawn(["hkmtr|AEL"], in: railways, frame: frame)
        let local = try RealLineDrawing.drawn(["hkmtr|TCL"], in: railways, frame: frame)
        XCTAssertEqual(express.stops.map(\.name), ["香港", "九龍", "青衣", "機場", "博覽館"])
        XCTAssertTrue(local.stops.map(\.name).contains("欣澳"))

        // Together within 20 m (the pack draws each line's own centre
        // line); a junction no nearer Tsing Yi's middle than half its
        // 200 m platform and the room for a node.
        let reach = 20 * Self.metre, clear = 100 * Self.metre + RealWorldDemo.platformMargin
        let solution = SharedCorridor.solve(spec, line: express, host: local, reach: reach, clear: clear)
        XCTAssertEqual(solution.issues, [])
        XCTAssertEqual(solution.sharedStops, ["欣澳"], "Tsing Yi's platforms are each line's own")
        XCTAssertLessThanOrEqual(solution.widest, reach)
        let merge = try XCTUnwrap(solution.merge), diverge = try XCTUnwrap(solution.diverge)

        // Onto it just west of Tsing Yi.
        let yi = express.path.nearest(try XCTUnwrap(express.point(of: "青衣"))).along
        XCTAssertEqual(merge.lineAlong, yi + clear, accuracy: 1)
        XCTAssertEqual(solution.from, merge.lineAlong)
        XCTAssertLessThan(merge.gap, reach)
        XCTAssertLessThan(local.path.nearest(merge.point).away, 1, "on the Tung Chung Line's way")
        XCTAssertGreaterThan(merge.way.dot(express.path.tangent(at: merge.lineAlong)), 0.95)
        XCTAssertEqual(merge.node(z: 0), merge.point.coordinate(z: 0))

        // Off it between Sunny Bay and Tung Chung, where the Airport
        // Express turns for the airport: 16 to 18 km on the one track.
        let sunnyBay = express.path.nearest(try XCTUnwrap(local.point(of: "欣澳"))).along
        let tungChung = express.path.nearest(try XCTUnwrap(local.point(of: "東涌"))).along
        XCTAssertGreaterThan(diverge.lineAlong, sunnyBay + 5_000 * Self.metre)
        XCTAssertLessThan(diverge.lineAlong, tungChung - 1_000 * Self.metre)
        XCTAssertEqual(solution.to, diverge.lineAlong)
        let kilometres = solution.length / Self.metre / 1_000
        XCTAssertTrue((16.5...17.2).contains(kilometres), "\(kilometres) km")
        // Just past it the ways are apart.
        XCTAssertGreaterThan(local.path.nearest(express.path.point(at: diverge.lineAlong + 100 * Self.metre)).away, reach)

        // The Tsing Ma Bridge is on it.
        let bridge = RealLineDrawing.point(latitude: 22.3513, longitude: 114.0741, in: frame)
        let onBridge = express.path.nearest(bridge)
        XCTAssertLessThan(onBridge.away, 100 * Self.metre)
        XCTAssertTrue((solution.from...solution.to).contains(onBridge.along))
        XCTAssertLessThan(local.path.nearest(express.path.point(at: onBridge.along)).away, reach)

        // Sunny Bay: no Airport Express train calls there, every Tung
        // Chung Line train's way has it; four tracks, the Airport Express
        // on the two in the middle.
        let passing = try XCTUnwrap(spec.overtaking.first)
        XCTAssertEqual(passing.station, "欣澳")
        XCTAssertEqual([passing.through, passing.stopping], ["hkmtr:AEL", "hkmtr:TCL"])
        XCTAssertFalse(spec.calls.contains("欣澳"))
        XCTAssertFalse(express.stops.map(\.name).contains("欣澳"))
        let offsets = passing.trackOffsets(second: -HighSpeedDemo.trackOffset, loop: RealWorldDemo.groundLoopOffset)
        XCTAssertEqual(offsets.through.map { $0 / Self.metre }, [0, -5])
        XCTAssertEqual(offsets.stopping.map { $0 / Self.metre }, [6, -11])
        let across = (offsets.through + offsets.stopping).sorted()
        XCTAssertEqual(across.count, 4)
        XCTAssertEqual(Array(across[1...2]), offsets.through.sorted(), "through the middle")
        // Mirrored where the second track is on the right.
        let mirrored = passing.trackOffsets(second: HighSpeedDemo.trackOffset, loop: RealWorldDemo.groundLoopOffset)
        XCTAssertEqual(mirrored.stopping.map { $0 / Self.metre }, [-6, 11])
    }

    // MARK: - Nagasaki: Route 5 on Route 3's track, then Route 1's

    /// Route 5 begins on Route 3's track at Hotarujaya and shares its four
    /// stops to Suwa-jinja; Route 3 turns off before Shiyakusho. Past its
    /// own stop at Nishihamanomachi it comes onto Route 1's, shares
    /// Shinchi Chinatown, and Route 1 turns off past it.
    func testNagasakisRoute5RunsOnRoute3sTrackThenRoute1s() throws {
        let railways = try FukuokaRailwaysTests.railways()
        XCTAssertEqual(SharedCorridorSpec.declared(of: "nagasakitram:5"), [.nagasakiRoute5OnRoute3, .nagasakiRoute5OnRoute1])
        let chinatown = try XCTUnwrap(railways.stops["nagasakitram|5"]?.first { $0.chinese == "新地中華街" })
        let frame = try RealLineDrawing.frame(at: chinatown.coordinate)
        let five = try RealLineDrawing.drawn(["nagasakitram|5"], in: railways, frame: frame)
        let three = try RealLineDrawing.drawn(["nagasakitram|3"], in: railways, frame: frame)
        let one = try RealLineDrawing.drawn(["nagasakitram|1"], in: railways, frame: frame)
        let at = Dictionary(uniqueKeysWithValues: zip(five.stops.map(\.name), RealLineDrawing.alongs(of: five)))
        func along(_ name: String) throws -> Double { try XCTUnwrap(at[name], name) }
        // Two tracks drawn as one way each: together within 8 m.
        let reach = 8 * Self.metre, clear = Self.tramClear

        // Route 3: from the line's own start.
        let first = SharedCorridor.solve(.nagasakiRoute5OnRoute3, line: five, host: three, reach: reach, clear: clear)
        XCTAssertEqual(first.issues, [])
        XCTAssertNil(first.merge, "it begins on Route 3's track")
        XCTAssertEqual(first.from, 0)
        XCTAssertEqual(first.sharedStops, ["螢茶屋", "新中川町", "新大工町", "諏訪神社"])
        XCTAssertEqual(first.sharedStops, SharedCorridorSpec.nagasakiRoute5OnRoute3.calls)
        let sakuramachi = try XCTUnwrap(first.diverge)
        XCTAssertGreaterThanOrEqual(sakuramachi.lineAlong, try along("諏訪神社") + clear)
        XCTAssertLessThanOrEqual(sakuramachi.lineAlong, try along("市役所") - clear)
        let firstMetres = first.length / Self.metre
        XCTAssertTrue((1_370...1_410).contains(firstMetres), "\(firstMetres) m")
        XCTAssertGreaterThan(three.path.nearest(five.path.point(at: sakuramachi.lineAlong + 60 * Self.metre)).away, reach, "Route 3 has turned off")

        // Route 1: between the two junctions, Shinchi Chinatown in it.
        // Nishihamanomachi's stop is Route 5's own, on its branch, and
        // the junction a stop's room past it, where the pack's two ways
        // are one.
        let second = SharedCorridor.solve(.nagasakiRoute5OnRoute1, line: five, host: one, reach: reach, clear: clear)
        XCTAssertEqual(second.issues, [])
        XCTAssertEqual(second.sharedStops, ["新地中華街"])
        XCTAssertEqual(second.sharedStops, SharedCorridorSpec.nagasakiRoute5OnRoute1.calls)
        let triangle = try XCTUnwrap(second.merge), tsukimachi = try XCTUnwrap(second.diverge)
        XCTAssertEqual(triangle.lineAlong, try along("西濱町") + clear, accuracy: 1)
        XCTAssertLessThan(triangle.gap, Self.metre)
        XCTAssertLessThanOrEqual(triangle.lineAlong, try along("新地中華街") - clear)
        XCTAssertGreaterThanOrEqual(tsukimachi.lineAlong, try along("新地中華街") + clear)
        XCTAssertLessThan(tsukimachi.lineAlong, try along("醫療中心") - clear)
        XCTAssertLessThanOrEqual(tsukimachi.gap, reach)
        let secondMetres = second.length / Self.metre
        XCTAssertTrue((190...240).contains(secondMetres), "\(secondMetres) m")
        XCTAssertLessThan(second.widest, reach)
        // Route 1 runs the other way along its own stops there: the way
        // at each junction is Route 5's (the tangent is taken over 50 m,
        // and Route 1 is already turning at the second).
        XCTAssertGreaterThan(triangle.way.dot(five.path.tangent(at: triangle.lineAlong)), 0.9)
        XCTAssertLessThan(triangle.way.dot(one.path.tangent(at: triangle.hostAlong)), -0.9)
        XCTAssertGreaterThan(tsukimachi.way.dot(five.path.tangent(at: tsukimachi.lineAlong)), 0.5)
        XCTAssertLessThan(tsukimachi.way.dot(one.path.tangent(at: tsukimachi.hostAlong)), -0.9)
        // The two stretches do not meet: between them Route 5 has its own
        // track by Megane-bashi.
        XCTAssertLessThan(first.to, second.from)
        XCTAssertTrue((first.to...second.from).contains(try along("眼鏡橋")))

        // What a wrong spec is told.
        let unknown = SharedCorridorSpec(line: "nagasakitram:5", host: "nagasakitram:1", merge: .past("出島"), diverge: .lineEnd)
        XCTAssertEqual(SharedCorridor.solve(unknown, line: five, host: three, reach: reach, clear: clear).issues, [.unknownStation("出島")])
        let never = SharedCorridorSpec(
            line: "nagasakitram:5", host: "nagasakitram:3", merge: .lineStart, diverge: .tracesMeet(after: "大浦海岸通", before: "石橋")
        )
        XCTAssertEqual(
            SharedCorridor.solve(never, line: five, host: three, reach: reach, clear: clear).issues,
            [.tracesNeverMeet(after: "大浦海岸通", before: "石橋")]
        )
        let outside = SharedCorridorSpec(
            line: "nagasakitram:5", host: "nagasakitram:3", merge: .lineStart, diverge: .tracesMeet(after: "諏訪神社", before: "市役所"),
            calls: ["石橋"]
        )
        XCTAssertEqual(SharedCorridor.solve(outside, line: five, host: three, reach: reach, clear: clear).issues, [.callOutside("石橋")])
        let whole = SharedCorridorSpec(line: "nagasakitram:5", host: "nagasakitram:3", merge: .lineStart, diverge: .lineEnd)
        let apart = SharedCorridor.solve(whole, line: five, host: three, reach: reach, clear: clear).issues
        XCTAssertEqual(apart.count, 1)
        guard case .apart(let where_, let by) = try XCTUnwrap(apart.first) else { return XCTFail("\(apart)") }
        XCTAssertEqual(where_, first.to, accuracy: 15 * Self.metre)
        XCTAssertGreaterThan(by, reach)
        let backwards = SharedCorridorSpec(line: "nagasakitram:5", host: "nagasakitram:1", merge: .past("新地中華街"), diverge: .before("新地中華街"))
        XCTAssertTrue(SharedCorridor.solve(backwards, line: five, host: one, reach: reach, clear: clear).issues.contains(.backwards))
    }

    // MARK: - Nagasaki: the crossing past Shinchi Chinatown

    /// Where Route 1 turns right off Route 5's way past Shinchi
    /// Chinatown, its trams toward Dejima cross the track of Route 5's
    /// trams from Ishibashi: a diamond the game can lay, where the
    /// tracks' own geometry puts it.
    func testRoute1CrossesRoute5OnTheFlatPastShinchiChinatown() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let junction = FlatDoubleJunctionSpec.nagasakiTsukimachi
        XCTAssertEqual([junction.straight, junction.turning, junction.past], ["nagasakitram:5", "nagasakitram:1", "新地中華街"])
        XCTAssertTrue(junction.keepsLeft)
        let chinatown = try XCTUnwrap(railways.stops["nagasakitram|5"]?.first { $0.chinese == junction.past })
        let frame = try RealLineDrawing.frame(at: chinatown.coordinate)
        let five = try RealLineDrawing.drawn(["nagasakitram|5"], in: railways, frame: frame)
        let one = try RealLineDrawing.drawn(["nagasakitram|1"], in: railways, frame: frame)
        let shared = SharedCorridor.solve(.nagasakiRoute5OnRoute1, line: five, host: one, reach: 8 * Self.metre, clear: Self.tramClear)
        let place = try XCTUnwrap(shared.diverge)

        // Each line's way on from the junction, 20 to 60 m past it.
        let straight = five.path.point(at: place.lineAlong + 60 * Self.metre) - five.path.point(at: place.lineAlong + 20 * Self.metre)
        let turning = one.path.point(at: place.hostAlong - 60 * Self.metre) - one.path.point(at: place.hostAlong - 20 * Self.metre)
        let spacing = HighSpeedDemo.trackOffset
        let diamond = try XCTUnwrap(FlatDoubleJunction.diamond(at: place.point, straight: straight, turning: turning, spacing: spacing, keepsLeft: junction.keepsLeft))
        XCTAssertTrue(diamond.turnsRight, "Route 1 turns right, for Dejima")
        XCTAssertEqual(diamond.conflict, .turningOutAcrossStraightIn)
        let degrees = asin(diamond.sine) * 180 / .pi
        XCTAssertTrue((80...90).contains(degrees), "\(degrees)°")
        XCTAssertTrue(diamond.canBeLaid)
        XCTAssertGreaterThanOrEqual(diamond.sine, NetworkDiamond.minimumSine)
        XCTAssertEqual(diamond.node(z: 0), diamond.point.coordinate(z: 0))
        // Half the spacing over tan(half the turn) along Route 1's track.
        let turn = straight.angle(to: turning)
        XCTAssertEqual(diamond.alongTurning, spacing / 2 / tan(turn / 2), accuracy: 1)
        XCTAssertLessThan((diamond.point - place.point).length, 5 * Self.metre)

        // The same place as the two tracks drawn out and crossed: Route
        // 1's outside track, on the left of its way, and Route 5's inside
        // one, on the right of its own.
        let h = straight.unit, b = turning.unit, far = 100 * Self.metre
        let outside = place.point - b.normal * (spacing / 2), inside = place.point + h.normal * (spacing / 2)
        let trackA = WorldPath([outside - b * far, outside + b * far]), trackB = WorldPath([inside - h * far, inside + h * far])
        let crossings = FlatCrossing.crossings(of: trackA, with: trackB)
        XCTAssertEqual(crossings.count, 1)
        let crossing = try XCTUnwrap(crossings.first)
        XCTAssertLessThan((crossing.point - diamond.point).length, 1)
        XCTAssertEqual(crossing.sine, diamond.sine, accuracy: 1e-9)
        XCTAssertEqual(crossing.angle, turn > .pi / 2 ? .pi - turn : turn, accuracy: 1e-6)
        XCTAssertEqual(crossing.alongA, far + diamond.alongTurning, accuracy: 1)
        XCTAssertTrue(crossing.canBeLaid)
        // A tram 1.2 m to either side of its track is in the other's way
        // out to 1.2 / tan(half the angle) from the diamond.
        let foul = crossing.foulingReach(halfWidth: 1.2 * Self.metre)
        XCTAssertEqual(foul, 1.2 * Self.metre / tan(crossing.angle / 2), accuracy: 1e-6)
        XCTAssertGreaterThan(foul, 1.2 * Self.metre)
        // Clear of nodes 22 m off, not of one 10 m off.
        let spacingNeeded = Double(NetworkBuilding.minimumSpacing)
        XCTAssertTrue(crossing.isClear(ofA: [crossing.alongA - spacingNeeded], ofB: [crossing.alongB + spacingNeeded]))
        XCTAssertFalse(crossing.isClear(ofA: [], ofB: [crossing.alongB + 10 * Self.metre]))

        // Were trams to keep right, the other pair would meet.
        let right = try XCTUnwrap(FlatDoubleJunction.diamond(at: place.point, straight: straight, turning: turning, spacing: spacing, keepsLeft: false))
        XCTAssertEqual(right.conflict, .turningInAcrossStraightOut)
        XCTAssertEqual(right.point, diamond.point)
        // A line turning left is the mirror; two that do not part have none.
        let mirror = WorldVector(x: -turning.x, y: turning.y), ahead = WorldVector(x: -straight.x, y: straight.y)
        let left = try XCTUnwrap(FlatDoubleJunction.diamond(at: place.point, straight: ahead, turning: mirror, spacing: spacing, keepsLeft: true))
        XCTAssertFalse(left.turnsRight)
        XCTAssertEqual(left.conflict, .turningInAcrossStraightOut)
        XCTAssertNil(FlatDoubleJunction.diamond(at: place.point, straight: straight, turning: straight, spacing: spacing, keepsLeft: true))

        // Ways that only run along each other cross nowhere; a crossing
        // flatter than 1 in 4 is found and is not one the game lays.
        XCTAssertEqual(FlatCrossing.crossings(of: trackB, with: WorldPath([inside + h.normal * spacing - h * far, inside + h.normal * spacing + h * far])), [])
        let flat = WorldPath([WorldVector(x: -far, y: -far / 10), WorldVector(x: far, y: far / 10)])
        let level = WorldPath([WorldVector(x: -far, y: 0), WorldVector(x: far, y: 0)])
        let shallow = try XCTUnwrap(FlatCrossing.crossings(of: flat, with: level).first)
        XCTAssertFalse(shallow.canBeLaid)
        XCTAssertGreaterThan(shallow.foulingReach(halfWidth: 1.2 * Self.metre), 20 * Self.metre)
    }

    // MARK: - Kagoshima: the triangle at Korimoto

    /// The Toso line (Route 2) comes down from Nakagori to the Taniyama
    /// line (Route 1) between Korimoto and Korimoto-minami: a curve north
    /// to Korimoto's platforms, which the pack draws, and one south
    /// toward Taniyama, which it does not, each at the tightest radius
    /// the game lays in a street.
    func testKagoshimasCurveAtKorimotoJoinsTheTaniyamaLineSouthOfKorimoto() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let spec = LinkCurveSpec.kagoshimaKorimotoSouth
        XCTAssertEqual([spec.from, spec.after, spec.onto, spec.toward], ["kagoshimatram:2", "中郡", "kagoshimatram:1", "郡元南側"])
        XCTAssertEqual(spec.skips, ["郡元"])
        let korimoto = try XCTUnwrap(railways.stops["kagoshimatram|1"]?.first { $0.chinese == "郡元" })
        let frame = try RealLineDrawing.frame(at: korimoto.coordinate)
        let taniyama = try RealLineDrawing.drawn(["kagoshimatram|1"], in: railways, frame: frame)
        let toso = try RealLineDrawing.drawn(["kagoshimatram|2"], in: railways, frame: frame)
        XCTAssertEqual(toso.stops.suffix(2).map(\.name), ["中郡", "郡元"])
        let north = taniyama.path.nearest(try XCTUnwrap(taniyama.point(of: "郡元"))).along
        let south = taniyama.path.nearest(try XCTUnwrap(taniyama.point(of: "郡元南側"))).along
        XCTAssertLessThan(north, south)

        // The Toso line's way where the pack leaves it, at its own stop
        // at Korimoto 164 m short of the Taniyama line's way, run
        // straight on.
        let end = toso.path.length
        let leaving = toso.path.point(at: end), heading = leaving - toso.path.point(at: end - 40 * Self.metre)
        let radius = GameSession.urbanTraceMinimumRadius
        let wye = try XCTUnwrap(LinkCurve.wye(from: leaving, heading: heading, onto: taniyama.path, radius: radius))
        XCTAssertTrue((north...south).contains(wye.vertexAlong), "between Korimoto and Korimoto-minami")
        let fromKorimoto = (wye.vertexAlong - north) / Self.metre, toMinami = (south - wye.vertexAlong) / Self.metre
        XCTAssertTrue((65...85).contains(fromKorimoto), "\(fromKorimoto) m south of Korimoto")
        XCTAssertTrue((32...50).contains(toMinami), "\(toMinami) m short of Korimoto-minami")

        // Two curves of a triangle: one right toward Taniyama, one left
        // back to Korimoto, turning half a circle between them.
        XCTAssertTrue(wye.toward.turnsRight)
        XCTAssertFalse(wye.back.turnsRight)
        XCTAssertEqual(wye.toward.turn + wye.back.turn, .pi, accuracy: 1e-6)
        let southTurn = wye.toward.turn * 180 / .pi
        XCTAssertTrue((70...82).contains(southTurn), "\(southTurn)°")
        for curve in [wye.toward, wye.back] {
            XCTAssertEqual(curve.radius, radius)
            XCTAssertEqual(curve.tangentLength, radius * tan(curve.turn / 2), accuracy: 1e-6)
            XCTAssertEqual((curve.start - curve.vertex).length, curve.tangentLength, accuracy: 1)
            XCTAssertEqual((curve.end - curve.vertex).length, curve.tangentLength, accuracy: 1)
            XCTAssertLessThan(taniyama.path.nearest(curve.end).away, 2 * Self.metre, "onto the Taniyama line's way")
            // Its way: an arc of the radius from the one track to the other.
            let path = curve.path()
            XCTAssertLessThan((try XCTUnwrap(path.points.first) - curve.start).length, 1)
            XCTAssertLessThan((try XCTUnwrap(path.points.last) - curve.end).length, 1)
            XCTAssertTrue(path.points.allSatisfy { abs(($0 - curve.centre).length - radius) < 1 })
            XCTAssertEqual(path.length, curve.length, accuracy: curve.length / 100)
        }
        // Each joins the Taniyama line the vertex's own side of it: the
        // south curve past Korimoto's platforms, which its trams do not
        // pass, and short of Korimoto-minami's, where they call.
        XCTAssertEqual(wye.towardAlong, wye.vertexAlong + wye.toward.tangentLength)
        XCTAssertEqual(wye.backAlong, wye.vertexAlong - wye.back.tangentLength)
        XCTAssertGreaterThan(wye.towardAlong, north + Self.tramClear)
        XCTAssertLessThan(wye.towardAlong, south)
        // That leaves 25 m before Korimoto-minami's stop, short of the
        // 29 m a stop's half and a node's room take: only a curve of 15 m
        // would leave them, tighter than the 20 m the game lays.
        let room = (south - wye.towardAlong) / Self.metre
        XCTAssertTrue((20...Self.tramClear / Self.metre).contains(room), "\(room) m")
        let fits = LinkCurve.largestRadius(turn: wye.toward.turn, room: south - Self.tramClear - wye.vertexAlong)
        XCTAssertTrue((12...18).contains(fits / Self.metre), "\(fits / Self.metre) m")
        XCTAssertLessThan(fits, radius)

        // A radius too wide for the way left does not fit; ways that run
        // along each other have no curve between them.
        XCTAssertNil(LinkCurve.wye(from: leaving, heading: heading, onto: taniyama.path, radius: 500 * Self.metre))
        XCTAssertNil(LinkCurve.fillet(from: leaving, heading: heading, onto: wye.vertex, onward: heading, radius: radius))
        XCTAssertNil(LinkCurve.wye(from: leaving, heading: heading.reversed, onto: taniyama.path, radius: radius), "facing away, it never meets it")
        XCTAssertEqual(LinkCurve.largestRadius(turn: .pi / 2, room: 20 * Self.metre), 20 * Self.metre, accuracy: 1e-6)
    }

    // MARK: - Shin-Osaka: three levels

    /// Shin-Osaka as surveyed (the national land numerical data's railway
    /// lines of 2025 and OpenStreetMap), read from Kansai's map pack
    /// (decision 1266; before it was merged the points were written here):
    /// the JR Kyoto Line on the ground, the Midosuji Line 365 m west of it
    /// on its viaduct, and the Tokaido and San'yo Shinkansen across both.
    /// Each line's way is its track's in the pack 100 m either side of the
    /// station (to the station's end where the line ends there).
    private static func shinOsaka() throws -> [VerticalInterchangeRule.Line] {
        let railways = try KansaiRailwaysTests.railways()
        let jrStation = try kansaiStation(railways, "jrwest", "新大阪")
        let frame = try RealLineDrawing.frame(at: jrStation)
        func line(_ id: String, extent: Double) throws -> VerticalInterchangeRule.Line {
            let real = try XCTUnwrap(RealTrackLevel.declared(line: id, station: "新大阪"), id)
            let system = String(id.prefix { $0 != ":" })
            let at = RealLineDrawing.point(latitude: try kansaiStation(railways, system, "新大阪").latitude,
                                           longitude: try kansaiStation(railways, system, "新大阪").longitude, in: frame)
            let way = try kansaiWay(railways, id.replacingOccurrences(of: ":", with: "|"), through: at, in: frame, reach: 100 * metre)
            return VerticalInterchangeRule.Line(id: id, at: at, way: way, level: real.level, tier: real.tier, extent: extent * metre)
        }
        // A Shinkansen station: half its 410 m platforms and its turnouts.
        return [
            try line("jrwest:A", extent: 150),
            try line("osakametro:M", extent: 110),
            try line("tokaidoshinkansen:TK", extent: 260),
            try line("sanyoshinkansen:SYK", extent: 260),
        ]
    }

    /// The pack's station `name` of `system` (the first of that name in
    /// it, as ``RealRailways/stations`` keeps).
    private static func kansaiStation(_ railways: RealRailways, _ system: String, _ name: String) throws -> RealRailways.Coordinate {
        try XCTUnwrap(railways.stations.first { $0.system.id == system && $0.chinese == name }, "\(system) \(name)").coordinate
    }

    /// The way of the line `lineKey` through `station`: from its track
    /// `reach` before the vertex nearest the station to `reach` after it,
    /// along the piece of the line that passes closest.
    private static func kansaiWay(_ railways: RealRailways, _ lineKey: String, through station: WorldVector, in frame: RealWorldFrame, reach: Double) throws -> WorldVector {
        let pieces = railways.lines.filter { $0.lineKey == lineKey }.map { piece in
            piece.points.map { RealLineDrawing.point(latitude: $0.latitude, longitude: $0.longitude, in: frame) }
        }
        var best: (piece: [WorldVector], index: Int, distance: Double)?
        for piece in pieces {
            for (index, point) in piece.enumerated() where best == nil || (point - station).length < best!.distance {
                best = (piece, index, (point - station).length)
            }
        }
        let (piece, index, _) = try XCTUnwrap(best, lineKey)
        func walk(_ step: Int) -> WorldVector {
            var at = index, gone = 0.0
            while piece.indices.contains(at + step), gone < reach {
                gone += (piece[at + step] - piece[at]).length
                at += step
            }
            return piece[at]
        }
        return walk(1) - walk(-1)
    }

    /// The Shinkansen crosses JR's lines at 57° and the Midosuji Line at
    /// 65°: over both, 8 m over the Midosuji Line's viaduct, which stands
    /// 10 m over the ground JR's lines are on. Three levels, not one
    /// height side by side.
    func testShinOsakaStandsOnThreeLevels() throws {
        let lines = try Self.shinOsaka()
        let jr = lines[0], midosuji = lines[1], tokaido = lines[2], sanyo = lines[3]
        let rule = VerticalInterchangeRule.standard
        func degrees(_ a: VerticalInterchangeRule.Line, _ b: VerticalInterchangeRule.Line) -> Double { rule.angle(a, b) * 180 / .pi }
        XCTAssertEqual(degrees(tokaido, jr), 57.2, accuracy: 1)
        XCTAssertEqual(degrees(tokaido, midosuji), 65, accuracy: 1)
        XCTAssertEqual(degrees(sanyo, midosuji), 67.5, accuracy: 1)
        XCTAssertEqual(degrees(jr, midosuji), 8.4, accuracy: 1.5)
        XCTAssertEqual((jr.at - midosuji.at).length / Self.metre, 366, accuracy: 5)

        for shinkansen in [tokaido, sanyo] {
            XCTAssertEqual(rule.relation(shinkansen, jr), .stacked)
            XCTAssertEqual(rule.relation(jr, shinkansen), .stacked)
            XCTAssertEqual(rule.relation(shinkansen, midosuji), .stacked)
            XCTAssertEqual(rule.relation(midosuji, shinkansen), .stacked)
        }
        XCTAssertEqual(rule.relation(tokaido, sanyo), .sideBySide, "one viaduct, end to end")
        XCTAssertEqual(rule.relation(jr, midosuji), .apart, "along each other, a block apart")

        let arrangement = rule.heights(of: lines)
        XCTAssertEqual(arrangement.issues, [])
        XCTAssertEqual(arrangement.height(of: "jrwest:A"), 0)
        XCTAssertEqual(arrangement.height(of: "osakametro:M"), 10 * Self.metre)
        XCTAssertEqual(arrangement.height(of: "tokaidoshinkansen:TK"), 18 * Self.metre)
        XCTAssertEqual(arrangement.height(of: "sanyoshinkansen:SYK"), 18 * Self.metre)
        XCTAssertEqual(arrangement.storeys, 3)
        XCTAssertEqual(arrangement.assignments.map(\.storey), [0, 1, 2, 2])
        XCTAssertEqual(arrangement.assignments.map(\.level), [.ground, .elevated, .elevated, .elevated])
        // Every pair that crosses is the track's crossing clearance apart
        // or more; the order they are given in does not matter.
        for a in lines {
            for b in lines where rule.relation(a, b) == .stacked {
                let apart = abs(try XCTUnwrap(arrangement.height(of: a.id)) - (try XCTUnwrap(arrangement.height(of: b.id))))
                XCTAssertGreaterThanOrEqual(apart, Double(TrackStructure.clearance), "\(a.id) \(b.id)")
                XCTAssertGreaterThanOrEqual(apart, 8 * Self.metre)
            }
        }
        let turned = rule.heights(of: lines.reversed())
        for line in lines { XCTAssertEqual(turned.height(of: line.id), arrangement.height(of: line.id)) }
        // On a hill the whole station goes up with the ground.
        XCTAssertEqual(rule.heights(of: lines, ground: 5 * Self.metre).height(of: "tokaidoshinkansen:TK"), 23 * Self.metre)

        // A rule that asked for more than 60° would miss the Shinkansen
        // over JR's lines.
        var strict = rule
        strict.crossingAngle = 60 * .pi / 180
        XCTAssertEqual(strict.relation(tokaido, jr), .apart)
        XCTAssertEqual(strict.relation(tokaido, midosuji), .stacked)
    }

    /// The rule beyond Shin-Osaka: two lines that cross both on the
    /// ground are told so, a tunnel goes under what it crosses, and lines
    /// that run along each other stay side by side (decision 848).
    func testLinesThatCrossTakeLevelsAndLinesAlongEachOtherDoNot() {
        let rule = VerticalInterchangeRule.standard
        let extent = 100 * Self.metre
        let east = WorldVector(x: 1, y: 0), south = WorldVector(x: 0, y: 1), origin = WorldVector(x: 0, y: 0)
        typealias Line = VerticalInterchangeRule.Line

        // Two on the ground at right angles.
        let flat = rule.heights(of: [
            Line(id: "a", at: origin, way: east, level: .ground, extent: extent), Line(id: "b", at: origin, way: south, level: .ground, extent: extent),
        ])
        XCTAssertEqual(flat.issues, [.sameLevelCrossing("a", "b")])

        // A viaduct over the ground and two tunnels under it, the deeper
        // the lower tier: 10 m up, 13 m and 21 m down.
        let deep = rule.heights(of: [
            Line(id: "viaduct", at: origin, way: east, level: .elevated, extent: extent),
            Line(id: "ground", at: origin, way: south, level: .ground, extent: extent),
            Line(id: "upper", at: origin, way: east, level: .underground, tier: 1, extent: extent),
            Line(id: "lower", at: origin, way: south, level: .underground, tier: 0, extent: extent),
        ])
        XCTAssertEqual(deep.issues, [])
        XCTAssertEqual(deep.height(of: "viaduct"), 10 * Self.metre)
        XCTAssertEqual(deep.height(of: "ground"), 0)
        XCTAssertEqual(deep.height(of: "upper"), -13 * Self.metre)
        XCTAssertEqual(deep.height(of: "lower"), -21 * Self.metre)
        XCTAssertEqual(deep.storeys, 4)

        // Side by side, 11 m apart: one height, one storey (decision 848).
        let beside = [
            Line(id: "a", at: origin, way: east, level: .elevated, extent: extent),
            Line(id: "b", at: WorldVector(x: 20 * Self.metre, y: RealLineAcquisition.islandSpacing), way: east, level: .elevated, extent: extent),
        ]
        XCTAssertEqual(rule.relation(beside[0], beside[1]), .sideBySide)
        let level = rule.heights(of: beside)
        XCTAssertEqual(level.assignments.map(\.height), [10 * Self.metre, 10 * Self.metre])
        XCTAssertEqual(level.storeys, 1)

        // Between along and across (35°), or crossing outside both
        // stations: neither rule's.
        let slant = Line(id: "c", at: origin, way: WorldVector(x: cos(35 * Double.pi / 180), y: sin(35 * Double.pi / 180)), level: .ground, extent: extent)
        XCTAssertEqual(rule.relation(beside[0], slant), .apart)
        let far = Line(id: "d", at: WorldVector(x: 300 * Self.metre, y: 0), way: south, level: .ground, extent: extent)
        XCTAssertEqual(rule.relation(beside[0], far), .apart)
        // Deeper than track may go is said.
        var steep = rule
        steep.underground = 2_000 * Self.metre
        XCTAssertEqual(steep.heights(of: [Line(id: "t", at: origin, way: east, level: .underground, extent: extent)]).issues, [.outOfRange("t")])
    }

    // MARK: - Umeda is not Osaka-umeda

    /// The Midosuji Line's Umeda, Hankyu's Osaka-umeda and JR's Osaka are
    /// within the reach a line's station joins a company's station at,
    /// and are three stations: their names differ. One name on a viaduct
    /// and in a tunnel (Hakata) is one station on two levels, and a
    /// station the player built has no real name to differ by.
    func testUmedaAndOsakaUmedaAreTwoStations() throws {
        // Decision 1266: where each stands, from Kansai's map pack.
        let railways = try KansaiRailwaysTests.railways()
        let frame = try RealLineDrawing.frame(at: try Self.kansaiStation(railways, "osakametro", "梅田"))
        func face(_ line: String, _ station: String, _ english: String) throws -> RealStationIdentity.Face {
            let real = try XCTUnwrap(RealTrackLevel.declared(line: line, station: station), line)
            let system = String(line.prefix { $0 != ":" })
            let coordinate = try Self.kansaiStation(railways, system, station)
            return RealStationIdentity.Face(
                system: system, realNames: [station, english], level: real.level,
                at: RealLineDrawing.point(latitude: coordinate.latitude, longitude: coordinate.longitude, in: frame)
            )
        }
        let umeda = try face("osakametro:M", "梅田", "Umeda")
        let osakaUmeda = try face("hankyu:HK", "大阪梅田", "Osaka-umeda")
        let osaka = try face("jrwest:A", "大阪", "Osaka")
        XCTAssertEqual([umeda.level, osakaUmeda.level, osaka.level], [.underground, .elevated, .elevated])

        // Near enough that the reach alone would make them one.
        XCTAssertEqual((umeda.at - osakaUmeda.at).length / Self.metre, 307, accuracy: 5)
        XCTAssertEqual((umeda.at - osaka.at).length / Self.metre, 230, accuracy: 5)
        XCTAssertLessThan((umeda.at - osakaUmeda.at).length, RealLineAcquisition.junctionReach)
        XCTAssertLessThan((umeda.at - osaka.at).length, RealLineAcquisition.junctionReach)

        XCTAssertEqual(RealStationIdentity.relation(umeda, osakaUmeda), .separate, "梅田 is part of 大阪梅田, and another name")
        XCTAssertEqual(RealStationIdentity.relation(osakaUmeda, umeda), .separate)
        XCTAssertEqual(RealStationIdentity.relation(umeda, osaka), .separate)
        XCTAssertEqual(RealStationIdentity.relation(osakaUmeda, osaka), .separate)
        XCTAssertFalse(RealStationIdentity.joins(umeda, osakaUmeda))
        XCTAssertFalse(RealStationIdentity.joins(umeda, osaka))

        // One name on one level joins; in either language.
        let hanshin = RealStationIdentity.Face(system: "hanshin", realNames: ["大阪梅田"], level: .elevated, at: osakaUmeda.at + WorldVector(x: 200 * Self.metre, y: 0))
        XCTAssertEqual(RealStationIdentity.relation(osakaUmeda, hanshin), .same)
        XCTAssertTrue(RealStationIdentity.joins(osakaUmeda, hanshin))
        let english = RealStationIdentity.Face(system: "other", realNames: ["Umeda"], level: .underground, at: umeda.at)
        XCTAssertTrue(RealStationIdentity.joins(umeda, english))
        // One name, a viaduct over a tunnel: Hakata (decision 975).
        let shinkansen = RealStationIdentity.Face(system: "kyushushinkansen", realNames: ["博多"], level: .elevated, at: umeda.at)
        let subway = RealStationIdentity.Face(system: "fukuokasubway", realNames: ["博多"], level: .underground, at: umeda.at + WorldVector(x: 150 * Self.metre, y: 0))
        XCTAssertEqual(RealStationIdentity.relation(shinkansen, subway), .ownLevels)
        XCTAssertFalse(RealStationIdentity.joins(shinkansen, subway))
        // The player's own station there: a real line's station joins it
        // within reach, as it does today, and not beyond.
        let built = RealStationIdentity.Face(system: "", realNames: [], level: .ground, at: osaka.at + WorldVector(x: 100 * Self.metre, y: 0))
        XCTAssertEqual(RealStationIdentity.relation(osaka, built), .same)
        XCTAssertEqual(RealStationIdentity.relation(osaka, built, reach: 50 * Self.metre), .separate)

        // The levels as declared, by line and station.
        XCTAssertEqual(RealTrackLevel.declared(line: "sanyoshinkansen:SYK", station: "新大阪")?.tier, 1)
        XCTAssertNil(RealTrackLevel.declared(line: "osakametro:M", station: "大阪梅田"))
        XCTAssertLessThan(RealTrackLevel.underground, .ground)
        XCTAssertLessThan(RealTrackLevel.ground, .elevated)
    }
}
