@testable import GamePresentation
import XCTest

/// Decision 1110: the registered landmarks' parts that turn
/// (``Map3DTurningPart``, ``Map3DTurningRides``).
final class Map3DTurningPartsTests: XCTestCase {
    private func assertClose(_ a: Map3DPoint, _ b: Map3DPoint, _ message: String = "", line: UInt = #line) {
        XCTAssertLessThan((a - b).length, 1e-3, "\(message) \(a) vs \(b)", line: line)
    }

    private func part(_ name: String, pivot: (east: Float, north: Float, up: Float), axis: Map3DTurningPart.Axis = .vertical,
                      seconds: Float, carrier: Int? = nil) -> Map3DTurningPart {
        Map3DTurningPart(name: name, palette: [], encoded: [:], pivot: pivot, axis: axis, secondsPerTurn: seconds, carrier: carrier)
    }

    private func landmark(_ turning: [Map3DTurningPart]) -> Map3DLandmarkRegistration {
        Map3DLandmarkRegistration(id: "test-ride", map: "hongkong", latitude: 0, longitude: 0, palette: [], encoded: [:],
                                  size: (1, 1, 1), turning: turning)
    }

    /// A part turns the right-hand way about its axle, once a turn, and
    /// not at all with Reduce Motion on.
    func testTheAngle() {
        let ride = part("ride", pivot: (0, 0, 0), seconds: 8)
        XCTAssertEqual(ride.angle(at: 2, still: false), .pi / 2, accuracy: 1e-5)
        XCTAssertEqual(ride.angle(at: 8 * 1000 + 4, still: false), .pi, accuracy: 1e-4)
        XCTAssertEqual(ride.angle(at: 2, still: true), 0)
        XCTAssertEqual(part("back", pivot: (0, 0, 0), seconds: -8).angle(at: 2, still: false), -.pi / 2, accuracy: 1e-5)
    }

    /// Unturned, a part stands as a prop facing east does: its east, north
    /// and up the scene's x, -z and y.
    func testUnturnedIsAsAPropFacingEast() {
        let at = Map3DPoint(3, 4, 5)
        let turned = Map3DTurningRides.instance(7, at: at, turn: .none)
        let prop = Map3DInstance.prop(7, at: at, forward: Map3DPoint(1, 0, 0), scale: 1, tint: 0xFFFFFF)
        XCTAssertEqual(turned.transform, prop.transform)
        XCTAssertEqual(turned.model, 7)
    }

    /// A quarter turn about an upright axle takes east to north; about a
    /// level one pointing north, it takes east to down (the right-hand
    /// way).
    func testTheTurns() {
        let up = Map3DTurn(axle: (0, 0, 1), angle: .pi / 2).applied(to: (1, 0, 0))
        assertClose(Map3DPoint(up.0, up.1, up.2), Map3DPoint(0, 1, 0))
        let north = Map3DTurningPart(name: "wheel", palette: [], encoded: [:], pivot: (0, 0, 0), axis: .horizontal(facing: 90),
                                     secondsPerTurn: 4).axle
        let level = Map3DTurn(axle: north, angle: .pi / 2).applied(to: (1, 0, 0))
        assertClose(Map3DPoint(level.0, level.1, level.2), Map3DPoint(0, 0, -1))
    }

    /// A part carried by another swings round the carrier's axle with it:
    /// a quarter turn of the turntable takes the cup 5 m east of its middle
    /// to 5 m north, its own turn after the turntable's.
    func testACarriedPartSwingsRound() {
        let ride = landmark([part("turntable", pivot: (0, 0, 0.4), seconds: 10),
                             part("cup", pivot: (5, 0, 0.7), seconds: -5, carrier: 0)])
        let foot = Map3DPoint(100, 9, 200)
        let table = Map3DTurningRides.pose(of: 0, in: ride, foot: foot, second: 2.5, still: false)
        assertClose(table.point, Map3DPoint(100, 9.4, 200))
        let cup = Map3DTurningRides.pose(of: 1, in: ride, foot: foot, second: 2.5, still: false)
        assertClose(cup.point, Map3DPoint(100, 9.7, 195), "north is the scene's -z")
        // The turntable's quarter turn one way, the cup's half turn the
        // other: a quarter turn back, east to south.
        let east = cup.turn.applied(to: (1, 0, 0))
        assertClose(Map3DPoint(east.0, east.1, east.2), Map3DPoint(0, -1, 0))
        let still = Map3DTurningRides.pose(of: 1, in: ride, foot: foot, second: 2.5, still: true)
        assertClose(still.point, Map3DPoint(105, 9.7, 200))
        XCTAssertEqual(still.turn, .none)
    }

    /// A gondola on a big wheel, turning back as fast as its rotor turns,
    /// goes round with the rotor and hangs as it did.
    func testAGondolaHangsUpright() {
        let wheel = landmark([part("rotor", pivot: (0, 0, 40), axis: .horizontal(facing: 0), seconds: 600),
                              part("gondola", pivot: (0, 0, 75), axis: .horizontal(facing: 0), seconds: -600, carrier: 0)])
        let foot = Map3DPoint(0, 0, 0)
        let top = Map3DTurningRides.pose(of: 1, in: wheel, foot: foot, second: 150, still: false)
        // A quarter turn about the axle pointing east takes up to south.
        assertClose(top.point, Map3DPoint(0, 40, 35))
        let up = top.turn.applied(to: (0, 0, 1))
        assertClose(Map3DPoint(up.0, up.1, up.2), Map3DPoint(0, 0, 1))
    }

    /// Every registered part decodes near and far, its far model no
    /// fuller than its near one; parts that share a name share their
    /// models; its carrier comes before it; and the pack holds each
    /// name's two models once.
    func testEveryRegisteredPart() {
        var models: [String: [String: String]] = [:]
        for landmark in Map3DLandmarkRegistry.landmarks {
            for (index, part) in landmark.turning.enumerated() {
                if let shared = models[part.name] {
                    XCTAssertEqual(shared[part.name], part.encoded[part.name], "\(part.name): two shapes under one name")
                    XCTAssertEqual(shared[part.name + "-far"], part.encoded[part.name + "-far"], "\(part.name): two shapes under one name")
                }
                models[part.name] = part.encoded
                XCTAssertNotEqual(part.secondsPerTurn, 0, part.name)
                guard let near = part.model(far: false), let far = part.model(far: true) else {
                    XCTFail("\(part.name): its models do not decode")
                    continue
                }
                XCTAssertLessThanOrEqual(far.vertices.count, near.vertices.count, part.name)
                if let carrier = part.carrier { XCTAssertLessThan(carrier, index, "\(part.name): its carrier comes before it") }
            }
        }
        XCTAssertEqual(Map3DTurningRides.drawn.map(\.name).sorted(), models.keys.flatMap { [$0, $0 + "-far"] }.sorted())
    }
}
