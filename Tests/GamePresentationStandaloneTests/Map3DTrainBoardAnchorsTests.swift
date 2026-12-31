import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2368: where the trains' lit destination signs sit, on every train
/// of the game. The cars are redrawn now and then, so what is asked of them
/// is what holds for any car, not today's figures.
final class Map3DTrainBoardAnchorsTests: XCTestCase {
    private typealias Anchors = Map3DTrainBoardAnchors

    private struct Car {
        let set: String, name: String, unit: String
        let model: Map3DModelPack.Model
        let signs: [Map3DTrainBoardAnchor]
        func sign(_ place: Map3DTrainBoardAnchor.Place) -> Map3DTrainBoardAnchor? { signs.first { $0.place == place } }
    }

    /// Every near car of every set.
    private static let cars: [Car] = Map3DTrainSet.all.filter { !$0.key.hasSuffix("Far") }.flatMap { set -> [Car] in
        set.models().compactMap { model in
            guard let unit = set.unit(of: model.name) else { return nil }
            let signs = Anchors.anchors(of: Map3DTrainMaterial.marked(model), unit: unit, doors: Map3DTrainDoors.definitions[model.name] ?? [],
                                        rule: Anchors.rule(ofSet: set.key))
            return Car(set: set.key, name: model.name, unit: unit, model: model, signs: signs)
        }
    }

    private static func head(_ set: String) throws -> Car { try XCTUnwrap(cars.first { $0.set == set && ($0.unit == "head" || $0.unit == "single") }, set) }

    /// How far the car lies behind `sign`'s face, straight in from places all
    /// over it: worked out here by itself, in Double and on a finer grid.
    private static func gaps(behind sign: Map3DTrainBoardAnchor, of model: Map3DModelPack.Model) -> [Double] {
        typealias V = SIMD3<Double>
        func v(_ p: Map3DPoint) -> V { V(Double(p.x), Double(p.y), Double(p.z)) }
        func dot(_ a: V, _ b: V) -> Double { (a * b).sum() }
        func cross(_ a: V, _ b: V) -> V { V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
        let centre = v(sign.centre), right = v(sign.right), up = v(sign.up), way = -v(sign.normal), normalIn = way
        var near: [(V, V, V)] = []
        for first in stride(from: 0, to: model.vertices.count - 2, by: 3) {
            let corners = (0..<3).map { V(Double(model.vertices[first + $0].x), Double(model.vertices[first + $0].y), Double(model.vertices[first + $0].z)) - centre }
            let along = corners.map { dot($0, right) }, rise = corners.map { dot($0, up) }
            guard along.min()! < 0.75, along.max()! > -0.75, rise.min()! < 0.12, rise.max()! > -0.12 else { continue }
            near.append((corners[0], corners[1] - corners[0], corners[2] - corners[0]))
        }
        var gaps: [Double] = []
        // A wiper or a rail falls between them: along each edge too.
        for (corner, one, two) in near {
            for (from, way) in [(corner, one), (corner, two), (corner + one, two - one)] {
                for step in 0...64 {
                    let at = from + way * (Double(step) / 64)
                    guard abs(dot(at, right)) <= Double(sign.width) / 2, abs(dot(at, up)) <= Double(sign.height) / 2 else { continue }
                    let gap = dot(at, normalIn)
                    if abs(gap) < 0.5 { gaps.append(gap) }
                }
            }
        }
        for row in 0...8 {
            for column in 0...16 {
                let from = right * (Double(column) / 16 - 0.5) * Double(sign.width) + up * (Double(row) / 8 - 0.5) * Double(sign.height)
                var nearest = Double.infinity
                for (corner, one, two) in near {
                    // Möller and Trumbore's.
                    let p = cross(way, two), turn = dot(one, p)
                    guard abs(turn) > 1e-9 else { continue }
                    let s = from - corner, u = dot(s, p) / turn, q = cross(s, one), w = dot(way, q) / turn
                    guard u >= 0, w >= 0, u + w <= 1 else { continue }
                    // From half a metre out: what stands through the face
                    // counts less than 0.
                    let t = dot(two, q) / turn
                    if t > -0.5 { nearest = min(nearest, t) }
                }
                if nearest < 0.5 { gaps.append(nearest) }
            }
        }
        return gaps
    }

    // MARK: - Every train

    /// Every car's signs, written out for looking at with
    /// `TRAIN_BOARD_SURVEY=<file>`.
    func testSurvey() throws {
        guard let path = ProcessInfo.processInfo.environment["TRAIN_BOARD_SURVEY"] else { throw XCTSkip("only when asked for") }
        let rows = Self.cars.map { car in
            car.name + "\t" + car.signs.map { String(format: "%@ w%.2f h%.2f c(%.2f,%.2f,%.2f) t%.1f d%.0fmm", $0.place.rawValue, $0.width, $0.height, $0.centre.x, $0.centre.y, $0.centre.z, $0.tilt,
                                                       $0.depth * 1000) }.joined(separator: " | ")
        }
        try rows.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// Each sign: a true face of its own size, inside the car's bounds, close
    /// on the car with nothing through it, and upright or lying back as glass
    /// does.
    func testEverySignLiesOnItsCar() {
        XCTAssertGreaterThan(Self.cars.count, 300)
        var signs = 0, most = 0.0, least = 1.0
        for car in Self.cars {
            XCTAssertEqual(Set(car.signs.map(\.place)).count, car.signs.count, car.name)
            for sign in car.signs {
                signs += 1
                let here = "\(car.name) \(sign.place)"
                for axis in [sign.right, sign.up, sign.normal] { XCTAssertEqual(axis.length, 1, accuracy: 1e-4, here) }
                XCTAssertGreaterThan(sign.right.cross(sign.up).dot(sign.normal), 0.9999, "\(here): not in a mirror")
                XCTAssertEqual(sign.right.z, 0, accuracy: 1e-5, "\(here): level")
                XCTAssertGreaterThan(sign.up.z, 0.3, "\(here): the right way up")
                switch sign.place {
                case .front: XCTAssertGreaterThan(sign.normal.x, 0.3, here); XCTAssertEqual(sign.centre.y, 0, here); XCTAssertGreaterThan(sign.right.y, 0.999, here)
                case .back: XCTAssertLessThan(sign.normal.x, -0.3, here); XCTAssertEqual(sign.centre.y, 0, here); XCTAssertLessThan(sign.right.y, -0.999, here)
                case .left: XCTAssertGreaterThan(sign.normal.y, 0.9, here); XCTAssertGreaterThan(sign.centre.y, 0.9, here); XCTAssertLessThan(sign.right.x, -0.999, here)
                case .right: XCTAssertLessThan(sign.normal.y, -0.9, here); XCTAssertLessThan(sign.centre.y, -0.9, here); XCTAssertGreaterThan(sign.right.x, 0.999, here)
                }
                switch sign.place {
                case .front, .back:
                    XCTAssertTrue((-1...70).contains(sign.tilt), "\(here) \(sign.tilt)")
                    XCTAssertTrue((Anchors.narrowest...Anchors.frontWidth).contains(sign.width), here)
                    XCTAssertEqual(sign.height, 0.22, here)
                case .left, .right:
                    // Decision 2387: as large as the panel it is set into, or
                    // as there is room for.
                    XCTAssertTrue((-1...20).contains(sign.tilt), "\(here) \(sign.tilt)")
                    XCTAssertTrue(Anchors.sideWidths.contains(sign.width), "\(here) \(sign.width)")
                    XCTAssertTrue(Anchors.sideHeights.contains(sign.height), "\(here) \(sign.height)")
                    XCTAssertGreaterThanOrEqual(sign.width, 1.8 * sign.height, here)
                }
                // By its vertices: a model's own bounds leave out its trims.
                func reach(_ axis: KeyPath<Map3DVertex, Float>) -> ClosedRange<Float> {
                    let all = car.model.vertices.map { $0[keyPath: axis] }
                    return all.min()! - 0.02...all.max()! + 0.02
                }
                let along = reach(\.x), across = reach(\.y), up = reach(\.z)
                for corner in sign.corners {
                    XCTAssertTrue(along.contains(corner.x) && across.contains(corner.y) && up.contains(corner.z) && corner.z > 1.2, "\(here) \(corner)")
                }
                let gaps = Self.gaps(behind: sign, of: car.model)
                guard let nearest = gaps.min() else { XCTFail("\(here): nothing behind it"); continue }
                most = max(most, nearest)
                least = min(least, nearest)
                XCTAssertLessThan(nearest, 0.010, "\(here): close on it")
                XCTAssertGreaterThan(nearest, 0.004, "\(here): and nothing through it")
                XCTAssertLessThanOrEqual(sign.depth, Anchors.deepest + Anchors.standOff + 1e-4, here)
            }
        }
        print("Decision 2368: \(signs) signs on \(Self.cars.count) cars, \(least * 1_000) to \(most * 1_000) mm off")
        XCTAssertGreaterThan(signs, 500)
    }

    /// Decision 2375: no front sign lies over a head or tail lamp: looked at
    /// straight on, each lamp is outside it, corners, edges and middle.
    func testNoSignCoversALamp() {
        var lamps = 0
        for car in Self.cars {
            let own = Map3DTrainLights.marksOwnLamps(car.name), vertices = car.model.vertices
            let lit = stride(from: 0, to: vertices.count - 2, by: 3).filter { Map3DTrainLights.isLamp(vertices[$0], ownLamps: own) }
            for sign in car.signs where sign.place == .front || sign.place == .back {
                for first in lit {
                    let corners = (0..<3).map { Map3DPoint(vertices[first + $0].x, vertices[first + $0].y, vertices[first + $0].z) - sign.centre }
                    guard corners[0].length < 4 else { continue }
                    lamps += 1
                    let middle = (corners[0] + corners[1] + corners[2]) * (1 / 3)
                    for at in corners + [middle, (corners[0] + corners[1]) * 0.5, (corners[1] + corners[2]) * 0.5, (corners[2] + corners[0]) * 0.5] {
                        XCTAssertFalse(abs(at.dot(sign.right)) < sign.width / 2 && abs(at.dot(sign.up)) < sign.height / 2, "\(car.name) \(sign.place): over a lamp")
                    }
                }
            }
        }
        XCTAssertGreaterThan(lamps, 1_000)
    }

    /// Which trains have none in front, by name: a train redrawn that loses
    /// its sign, or gains one, is to be looked at.
    func testWhichTrainsHaveASignInFront() {
        let sets = Set(Self.cars.map(\.set))
        let none = sets.filter { set in !Self.cars.contains { $0.set == set && ($0.sign(.front) != nil || $0.sign(.back) != nil) } }
        // The long noses, whose windscreen is out of a sign's reach.
        let long: Set = ["kyushuN700", "n700s", "series700", "kyushu800", "n700st", "n700sKamome", "shinkansen500", "n700a"]
        // Whose cab glass is painted with the black round it, and those with
        // no clear place on it: a sign by hand (``Map3DTrainBoardRule/overrides``)
        // when they are drawn.
        let unknown: Set = ["osakaMetro400", "osakaMetro66", "osakaMetro22", "osakaMetro23", "osakaMetro25", "kitaOsaka9000", "kyotoSubway20", "hanshin5700",
                            "nankai8300", "kyushu883", "kyushuKiha200", "kyushuKiha220", "osakaMetro30000", "tokyoMetro1000", "nankai50000"]
        let freight = sets.filter { $0.hasPrefix("FREIGHT") }
        // Decision 2387: and those whose real trains have none there.
        let known = long.union(unknown).union(freight).union(Anchors.hauled).union(Anchors.noFront)
        XCTAssertEqual(none.subtracting(known).sorted(), [], "no sign any more")
        XCTAssertEqual(known.subtracting(none).sorted(), [], "a sign now")
        XCTAssertTrue(long.isSubset(of: Anchors.noFront), "the long noses are told so, not left to measure to none")
    }

    /// Decision 2387: the trains with no sign in front, and those whose signs
    /// show every colour, by name; the commuter trains keep theirs.
    func testWhichTrainsHaveNoneInFrontAndWhichShowEveryColour() throws {
        let none: Set = ["highSpeed", "n700s", "n700a", "n700st", "series700", "shinkansen500", "kyushuN700", "kyushu800", "n700sKamome", "emu3000", "taroko",
                         "puyuma", "EMU100", "jrWest271", "jrWest281", "nankai50000", "nankai12000", "kintetsu80000", "kyushu885", "kyushu883", "kyushu787",
                         "kyushu783", "meitetsu2000", "kyushuAsoboy", "kyushuYufuinNoMori", "kyushuTamatebako", "kyushuKawasemiYamasemi", "mtrDisneylandLine"]
        XCTAssertEqual(Set(Anchors.noFront), none)
        XCTAssertEqual(Anchors.noFront.count, none.count, "none twice")
        for set in none {
            XCTAssertNotNil(Map3DTrainSet.byKey[set], set)
            XCTAssertEqual(Anchors.rule(ofSet: set).front, .off, set)
            XCTAssertEqual(Anchors.rule(ofSet: set + "Far").front, .off, set)
            for car in Self.cars where car.set == set { XCTAssertNil(car.sign(.front) ?? car.sign(.back), car.name) }
        }
        for set in ["emu900", "emu800", "emu700", "emu500", "jrWest223", "mtrEastRailLine", "mtrUrbanLine"] {
            XCTAssertEqual(Anchors.rule(ofSet: set).front, .on, set)
            XCTAssertNotNil(try Self.head(set).sign(.front), set)
        }
        let every: Set = ["emu3000", "emu900", "highSpeed", "jrWest225", "jrWest323", "jrWest271", "shinkansen500", "n700a", "n700s", "kyushuN700", "n700sKamome",
                          "kyushu305", "fukuokaAirportLine", "kyotoSubway20", "hankyu1000", "keihan13000", "keihan3000", "hanshin5700", "kintetsu80000",
                          "kitaOsaka9000", "nankai50000"]
        XCTAssertEqual(Set(Anchors.fullColour), every)
        for set in Set(Self.cars.map(\.set)) {
            XCTAssertEqual(Anchors.rule(ofSet: set).colour, every.contains(set) ? .fullColour : .amber, set)
            XCTAssertEqual(Anchors.rule(ofSet: set + "Far").colour, Anchors.rule(ofSet: set).colour, set)
        }
        // A rule that turns the colour does not turn the front back on.
        XCTAssertEqual(Anchors.rule(ofSet: "emu3000"), Map3DTrainBoardRule(front: .off, colour: .fullColour))
        XCTAssertEqual(Anchors.rule(ofSet: "emu900"), Map3DTrainBoardRule(colour: .fullColour))
    }

    /// The cars whose windscreens were measured by hand (the survey the
    /// signs were designed on): on the glass, in reach of its measured top.
    func testTheSurveyedCars() throws {
        // The windscreen's top there, metres over the rail.
        let tops: [(set: String, top: Float)] = [("emu3000", 3.61), ("emu900", 3.03), ("emu800", 3.40), ("emu700", 3.04), ("EMU100", 2.95), ("taroko", 3.32),
                                                 ("puyuma", 2.99), ("jrWest223", 3.19), ("kyushu885", 3.36), ("mtrEastRailLine", 2.95), ("mtrUrbanLine", 2.80)]
        for (set, top) in tops {
            let sign = try XCTUnwrap(try Self.measuredFront(set), set)
            XCTAssertLessThan(sign.centre.z, top + 0.1, set)
            XCTAssertGreaterThan(sign.centre.z, top - 1, set)
        }
        let finland = try XCTUnwrap(Self.cars.first { $0.set == "finlandIntercity" && $0.unit == "tail" })
        XCTAssertNotNil(finland.sign(.back), "its control car's")
        // The long nose has none; the 700T's could be measured but is not
        // put there.
        XCTAssertNil(try Self.head("n700s").sign(.front))
        XCTAssertNil(try Self.head("highSpeed").sign(.front))
        XCTAssertNotNil(Anchors.end(of: Map3DTrainMaterial.marked(try Self.head("highSpeed").model), .front))
        // Steep noses lie well back, a flat front hardly.
        for set in ["emu3000", "taroko", "puyuma", "kyushu885"] { XCTAssertGreaterThan(try XCTUnwrap(Self.measuredFront(set)).tilt, 30, set) }
        for set in ["EMU100", "jrWest223", "mtrUrbanLine"] { XCTAssertLessThan(try XCTUnwrap(Self.measuredFront(set)).tilt, 15, set) }
    }

    /// Where the sign in front of `set`'s head would be measured to be,
    /// whether its rule puts one there or not (decision 2387).
    private static func measuredFront(_ set: String) throws -> Map3DTrainBoardAnchor? {
        Anchors.end(of: Map3DTrainMaterial.marked(try head(set).model), .front)
    }

    /// Decision 2352 took away the plane every train's sign hung on, upright
    /// 0.12 m before the nose: a sign here is where its own car's glass is.
    func testNoSignHangsOnASharedPlane() throws {
        let fronts = try ["emu900", "emu800", "emu500", "emu3000", "taroko", "puyuma"].map { (set: $0, car: try Self.head($0)) }
        var places = Set<[Int]>()
        for (set, car) in fronts {
            let sign = try XCTUnwrap(try Self.measuredFront(set), set)
            XCTAssertLessThan(sign.corners.map(\.x).max()!, car.model.maximum.x, "\(set): behind the nose, not before it")
            places.insert([Int((sign.centre.z * 100).rounded()), Int(sign.tilt.rounded())])
        }
        XCTAssertGreaterThanOrEqual(places.count, 5)
        // Nor in the two colours it had.
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation")
        for file in ["Anchors", "Text", "LOD"].map({ "Map3DTrainBoard\($0).swift" }) + ["Map3DTrainDestination.swift"] {
            let source = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8).lowercased()
            XCTAssertFalse(source.contains("2e6fb0") || source.contains("c0392b"), file)
        }
    }

    // MARK: - By the doors

    func testASideSignIsByADoorNotOverOne() throws {
        for car in Self.cars {
            let doors = Map3DTrainDoors.definitions[car.name] ?? []
            for (place, side) in [(Map3DTrainBoardAnchor.Place.left, Float(1)), (.right, -1)] {
                guard let sign = car.sign(place) else { continue }
                let all = doors.filter { $0.side == 0 || $0.side == side }.map(\.x), own = doors.filter { !$0.crew && ($0.side == 0 || $0.side == side) }.map(\.x)
                let reach = sign.centre.x - sign.width / 2...sign.centre.x + sign.width / 2
                // Clear of every door, its crew's too, by 3 cm.
                let clear = all.map { max($0.lowerBound - reach.upperBound, reach.lowerBound - $0.upperBound) }.min()
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(clear), Anchors.clearance - 2e-3, "\(car.name) \(place): over a door")
                let gap = own.map { max($0.lowerBound - reach.upperBound, reach.lowerBound - $0.upperBound) }.min()
                XCTAssertLessThanOrEqual(try XCTUnwrap(gap), Anchors.boxReach, "\(car.name) \(place): by a passenger door")
            }
        }
        // A double decker's is by its upper windows.
        let finland = try XCTUnwrap(Self.cars.first { $0.set == "finlandIntercity" && $0.sign(.left) != nil }?.sign(.left))
        XCTAssertGreaterThan(finland.centre.z, 3.5)
        // The trains that run on Taiwan's lines most.
        for set in ["emu3000", "emu900", "emu800", "taroko", "puyuma", "highSpeed"] {
            for car in Self.cars where car.set == set {
                XCTAssertNotNil(car.sign(.left), car.name)
                XCTAssertNotNil(car.sign(.right), car.name)
            }
        }
    }

    /// Decision 2387: no side sign lies over a passenger window, not by a
    /// centimetre: looked at straight on, what of each window's triangles is
    /// inside a sign has no area, and no place on them is inside it.
    func testNoSideSignCoversAPassengerWindow() throws {
        var signs = 0, panes = 0
        for car in Self.cars {
            let doors = Map3DTrainDoors.definitions[car.name] ?? [], model = Map3DTrainMaterial.marked(car.model)
            for place in [Map3DTrainBoardAnchor.Place.left, .right] {
                guard let sign = car.sign(place) else { continue }
                signs += 1
                for corners in Anchors.passengerWindows(of: model, place, doors: doors) {
                    // Each by the sign's own axes, along and up.
                    let own = corners.map { corner -> (x: Double, y: Double) in
                        let from = corner - sign.centre
                        return (Double(from.dot(sign.right)), Double(from.dot(sign.up)))
                    }
                    let w = Double(sign.width) / 2, h = Double(sign.height) / 2
                    guard own.contains(where: { $0.x < w }), own.contains(where: { $0.x > -w }), own.contains(where: { $0.y < h }), own.contains(where: { $0.y > -h }) else { continue }
                    panes += 1
                    // Sutherland and Hodgman's, in Double.
                    func clip(_ part: [(x: Double, y: Double)], _ inside: ((x: Double, y: Double)) -> Double) -> [(x: Double, y: Double)] {
                        var kept: [(x: Double, y: Double)] = []
                        for (index, a) in part.enumerated() {
                            let b = part[(index + 1) % part.count], here = inside(a), there = inside(b)
                            if here >= 0 { kept.append(a) }
                            if (here >= 0) != (there >= 0) { let t = here / (here - there); kept.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)) }
                        }
                        return kept
                    }
                    let part = clip(clip(clip(clip(own) { w - $0.x }) { $0.x + w }) { h - $0.y }) { $0.y + h }
                    var area = 0.0
                    for index in part.indices { let a = part[index], b = part[(index + 1) % part.count]; area += a.x * b.y - b.x * a.y }
                    XCTAssertLessThanOrEqual(abs(area) / 2, 1e-6, "\(car.name) \(place): over a window")
                    // And no place on the window, its corners, its edges' middles and its middle, inside.
                    let middle = (x: (own[0].x + own[1].x + own[2].x) / 3, y: (own[0].y + own[1].y + own[2].y) / 3)
                    for at in own + [middle] + (0..<3).map({ (x: (own[$0].x + own[($0 + 1) % 3].x) / 2, y: (own[$0].y + own[($0 + 1) % 3].y) / 2) }) {
                        XCTAssertFalse(abs(at.x) < w - 1e-4 && abs(at.y) < h - 1e-4, "\(car.name) \(place): over a window")
                    }
                }
            }
        }
        print("Decision 2387: \(signs) side signs, \(panes) window triangles near one, none under one")
        XCTAssertGreaterThan(signs, 500)
    }

    /// Decision 2387: the 700T's signs are in the black panels its cars have
    /// for them over the windows by the doors, not on the windows below.
    func testThe700TsSignsAreInTheirPanels() throws {
        let units = ["head", "car", "panto", "tail", "carBack", "pantoBack"]
        for unit in units {
            let name = "set-\(Map3DTHSR700T.key)-\(unit)"
            let car = try XCTUnwrap(Self.cars.first { $0.set == Map3DTHSR700T.key && $0.name == name }, name)
            XCTAssertNil(car.sign(.front) ?? car.sign(.back), name)
            for place in [Map3DTrainBoardAnchor.Place.left, .right] {
                let sign = try XCTUnwrap(car.sign(place), "\(name) \(place)")
                for corner in sign.corners { XCTAssertTrue((2.900...3.075).contains(corner.z), "\(name) \(place) \(corner)") }
                XCTAssertTrue((0.40...0.55).contains(sign.width), "\(name) \(place) \(sign.width)")
            }
        }
        // The cab car's, where the model has it.
        let cab = try XCTUnwrap(Self.cars.first { $0.name == "set-\(Map3DTHSR700T.key)-head" }?.sign(.left))
        XCTAssertEqual(cab.centre.x, (3.405 + 3.945) / 2, accuracy: 0.03)
        XCTAssertEqual(cab.centre.z, (2.900 + 3.075) / 2, accuracy: 0.03)
    }

    // MARK: - The rules

    func testTheRules() throws {
        let car = try Self.head("emu900"), model = Map3DTrainMaterial.marked(car.model), doors = Map3DTrainDoors.definitions[car.name] ?? []
        func places(_ rule: Map3DTrainBoardRule, unit: String = "head") -> [Map3DTrainBoardAnchor.Place] {
            Anchors.anchors(of: model, unit: unit, doors: doors, rule: rule).map(\.place)
        }
        XCTAssertEqual(places(.init()), [.front, .left, .right])
        XCTAssertEqual(places(.init(front: .off)), [.left, .right])
        XCTAssertEqual(places(.init(side: .off)), [.front])
        XCTAssertEqual(places(.init(side: .cabCarsOnly)), [.front, .left, .right])
        XCTAssertEqual(places(.init(side: .cabCarsOnly), unit: "car"), [])
        XCTAssertEqual(places(.init(), unit: "car"), [.left, .right], "no sign in front of a middle car")
        XCTAssertEqual(Map3DTrainBoardRule().colour, .amber)
        XCTAssertEqual(Map3DTrainBoardRule().front, .on)
        let own = Map3DTrainBoardAnchor(place: .front, centre: Map3DPoint(10, 0, 3), right: Map3DPoint(0, 1, 0), up: Map3DPoint(0, 0, 1), normal: Map3DPoint(1, 0, 0),
                                        width: 1, height: 0.2, depth: 0.006)
        XCTAssertEqual(Anchors.anchors(of: model, unit: "head", doors: doors, rule: .init(overrides: ["head": [own]])), [own])
        XCTAssertEqual(places(.init(overrides: ["head": []])), [])
        XCTAssertEqual(places(.init(overrides: ["head": []]), unit: "car"), [.left, .right])
        // Every rule is for a set there is, and a far set has its near one's.
        for (key, rule) in Anchors.rules {
            XCTAssertNotNil(Map3DTrainSet.byKey[key], key)
            XCTAssertEqual(Anchors.rule(ofSet: key + "Far"), rule, key)
        }
        XCTAssertEqual(Anchors.anchors(ofSet: "none"), [:])
        XCTAssertEqual(Anchors.anchors(ofSet: "emu900")[car.name], car.signs)
        // A car with no glass or no triangles has none, and nothing fails.
        let empty = Map3DModelPack.Model(name: "empty", vertices: [], minimum: .zero, maximum: .zero)
        XCTAssertEqual(Anchors.anchors(of: empty, unit: "single", doors: doors, rule: .init()), [])
    }

    // MARK: - On the map

    /// Trains heading each way of the compass: their signs are ahead,
    /// behind, left and right of them in the scene (z runs south), and read
    /// from left to right.
    func testASignTurnsWithItsTrain() throws {
        var world = try makeWorld(width: 131_072, height: 131_072, balance: 1_000_000_000)
        let ways: [(Int64, Int64)] = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        for (index, way) in ways.enumerated() {
            let middle = (Int64(32_768 + index % 2 * 65_536), Int64(32_768 + index / 2 * 65_536))
            let from = try world.buildTrackNode(at: WorldCoordinate(x: middle.0 - way.0 * 28_672, y: middle.1 - way.1 * 28_672))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: middle.0 + way.0 * 28_672, y: middle.1 + way.1 * 28_672))
            let edge = try world.buildTrackEdge(from: from, to: to, gauge: .standard)
            // Decision 2387: a commuter train whose every car has both end and
            // side signs (`.emu800` rotates to EMU500, which has no door table).
            let train = try world.purchaseTrain(named: "Train \(index)", as: .keikyuNew1000).id
            try world.setTrainCars(train, to: 8)
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 50_000))
        }
        let pack = Map3DModelPack.standard, scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0)
        let heights = Map3DTrains.Heights(world: world)
        let signs = Anchors.anchors(ofSet: Map3DKeikyuNew1000.key)
        let plain = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        XCTAssertEqual(plain.heads.count, 4)
        var seen = Set<[Int]>()
        for head in plain.heads {
            let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: head.point + Map3DPoint(0, 30, 0))
            let ahead = try XCTUnwrap(head.forward.normalized), left = Map3DPoint(ahead.z, 0, -ahead.x)
            seen.insert([Int(ahead.x.rounded()), Int(ahead.z.rounded())])
            var fronts = 0, sides = 0
            for instance in frame.instances {
                let at = instance.transform, off = Map3DPoint(at[12], at[13], at[14]) - head.point
                guard abs(off.dot(left)) < 5, off.length < 260 else { continue }
                for sign in signs[pack.models[instance.model].name] ?? [] {
                    let placed = try XCTUnwrap(sign.placed(by: at))
                    XCTAssertGreaterThan(placed.right.cross(placed.up).dot(placed.normal), 0.999)
                    XCTAssertGreaterThan(placed.up.y, 0.3, "the right way up")
                    XCTAssertEqual(placed.width, sign.width, accuracy: 0.1)
                    XCTAssertEqual(placed.height, sign.height, accuracy: 0.02)
                    XCTAssertEqual(asinf(min(1, placed.normal.y)) * 180 / .pi, sign.tilt, accuracy: 1, "lying back as far as on its car")
                    let out = placed.centre - Map3DPoint(at[12], at[13], at[14])
                    switch sign.place {
                    case .front:
                        fronts += 1
                        XCTAssertGreaterThan(placed.normal.dot(ahead), 0.3)
                        XCTAssertGreaterThan(out.dot(ahead), 5)
                        // Read from ahead looking back, its right is the
                        // train's left.
                        XCTAssertGreaterThan(placed.right.dot(left), 0.99)
                    case .back:
                        fronts += 1
                        XCTAssertLessThan(placed.normal.dot(ahead), -0.3)
                        XCTAssertLessThan(out.dot(ahead), -5)
                        XCTAssertLessThan(placed.right.dot(left), -0.99)
                    case .left:
                        sides += 1
                        XCTAssertGreaterThan(placed.normal.dot(left), 0.9)
                        XCTAssertGreaterThan(out.dot(left), 0.9)
                        XCTAssertLessThan(placed.right.dot(ahead), -0.99)
                    case .right:
                        sides += 1
                        XCTAssertLessThan(placed.normal.dot(left), -0.9)
                        XCTAssertLessThan(out.dot(left), -0.9)
                        XCTAssertGreaterThan(placed.right.dot(ahead), 0.99)
                    }
                }
            }
            XCTAssertEqual(fronts, 2, "one each end")
            XCTAssertEqual(sides, 16, "two a car")
        }
        XCTAssertEqual(seen, [[1, 0], [-1, 0], [0, 1], [0, -1]])
        let sign = try XCTUnwrap(signs.values.first?.first)
        XCTAssertNil(sign.placed(by: []), "no transform")
        XCTAssertNil(sign.placed(by: [Float](repeating: 0, count: 16)))
    }
}
