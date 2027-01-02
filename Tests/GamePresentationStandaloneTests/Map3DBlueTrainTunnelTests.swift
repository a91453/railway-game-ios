@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2581 (H6): the Blue Train's coaches turn their lamps down in a
/// tunnel by day, to a dim amber, and not at night; every other car is lit
/// to the bit as before.
final class Map3DBlueTrainTunnelTests: XCTestCase {
    private let pack = Map3DModelPack.standard
    private typealias Stripe = (Float, Float, Float)

    /// The showcase's row of `key`, every car `immersion` in a tunnel, before
    /// and after its lights.
    private func lit(_ key: String, far: Bool = false, immersion: Float, lights: Float) -> (before: Map3DTrains.Frame, after: Map3DTrains.Frame) {
        var before = Map3DShowcase.frame(Map3DShowcase.layout(keys: [key], far: far), pack: pack)
        for index in before.instances.indices { before.instances[index].tunnelImmersion = immersion }
        var after = before
        Map3DTrainLights.add(to: &after, pack: pack, lights: lights)
        return (before, after)
    }

    /// The windows lit, each with the name of the car it is in.
    private func windows(_ frames: (before: Map3DTrains.Frame, after: Map3DTrains.Frame)) throws -> [(car: String, stripe: Stripe)] {
        try frames.after.instances.dropFirst(frames.before.instances.count).map { pane in
            let car = try XCTUnwrap(frames.before.instances.first { $0.transform == pane.transform && pack.lights[$0.model]?.windows == pane.model })
            return (pack.models[car.model].name, pane.stripe)
        }
    }

    private func brightness(_ stripe: Stripe) -> Float { stripe.0 * 0.2126 + stripe.1 * 0.7152 + stripe.2 * 0.0722 }

    /// What ``Map3DTrainLights`` gave every car before this decision, channel
    /// by channel; `nil` for none.
    private func lightBefore(immersion: Float, lights: Float) -> Stripe? {
        let share = Map3DTrainTunnelLighting.effectiveLight(ambientLights: lights, tunnelImmersion: immersion)
        guard lights > 0 ? share > 0 : share >= Map3DTrainTunnelLighting.minimumVisibleLight else { return nil }
        let saloon = Map3DTrainLights.saloon
        return (Float(saloon & 0xFF) / 255 * share, Float((saloon >> 8) & 0xFF) / 255 * share, Float((saloon >> 16) & 0xFF) / 255 * share)
    }

    private func bits(_ stripe: Stripe) -> [UInt32] { [stripe.0.bitPattern, stripe.1.bitPattern, stripe.2.bitPattern] }

    func testByDayInATunnelItsCoachesAreAQuarterAsBrightAsACommutersAndAmber() throws {
        let commuter = try windows(lit("emu800", immersion: 1, lights: 0))
        XCTAssertFalse(commuter.isEmpty)
        for far in [false, true] {
            let blue = try windows(lit("BLUE", far: far, immersion: 1, lights: 0)).filter { Map3DBlueTrainTunnel.isCoach($0.car) }
            XCTAssertEqual(blue.count, 5, "the five coaches behind the locomotives")
            for window in blue {
                let other = commuter[0].stripe
                let share = brightness(window.stripe) / brightness(other)
                XCTAssertEqual(share, 0.25, accuracy: 0.04, window.car)
                // #FFC873: red over green over blue, each further apart than
                // in the trains' own light.
                XCTAssertEqual(window.stripe.1 / window.stripe.0, 200 / 255, accuracy: 1e-3, window.car)
                XCTAssertEqual(window.stripe.2 / window.stripe.0, 115 / 255, accuracy: 1e-3, window.car)
                XCTAssertLessThan(window.stripe.2 / window.stripe.0, other.2 / other.0 * 0.7, "warmer than a commuter's")
            }
        }
    }

    func testAtNightItIsLitAsEveryTrainIs() throws {
        for immersion: Float in [0, 0.5, 1] {
            let blue = try windows(lit("BLUE", immersion: immersion, lights: 1))
            XCTAssertGreaterThanOrEqual(blue.count, 5)
            let whole = try XCTUnwrap(lightBefore(immersion: immersion, lights: 1))
            for window in blue { XCTAssertEqual(bits(window.stripe), bits(whole), window.car) }
        }
    }

    /// In the open nothing of it changes either, at any hour.
    func testOutOfATunnelItIsLitAsBefore() throws {
        for lights: Float in [0, 0.3, 0.7, 1] {
            let blue = try windows(lit("BLUE", immersion: 0, lights: lights))
            XCTAssertEqual(blue.isEmpty, lights == 0)
            for window in blue { XCTAssertEqual(bits(window.stripe), try bits(XCTUnwrap(lightBefore(immersion: 0, lights: lights))), window.car) }
        }
    }

    /// Every other train's windows, near and far, and the Blue Train's own
    /// locomotives: to the bit what they were.
    func testEveryOtherCarIsLitToTheBitAsBefore() throws {
        var cars = 0
        for entry in Map3DShowcase.catalog {
            for far in [false, true] {
                for (immersion, lights) in [(1, 0), (0.4, 0), (0.01, 0), (1, 0.3), (0.6, 0.8), (1, 1)] as [(Float, Float)] {
                    let frames = lit(entry.key, far: far, immersion: immersion, lights: lights)
                    for window in try windows(frames) where !Map3DBlueTrainTunnel.isCoach(window.car) {
                        let before = try XCTUnwrap(lightBefore(immersion: immersion, lights: lights), window.car)
                        XCTAssertEqual(bits(window.stripe), bits(before), "\(window.car) \(immersion) \(lights)")
                        cars += 1
                    }
                    guard entry.key != Map3DBlueTrainTunnel.setKey else { continue }
                    let expected = lightBefore(immersion: immersion, lights: lights) == nil ? 0
                        : frames.before.instances.filter { pack.lights[$0.model]?.windows != nil }.count
                    XCTAssertEqual(frames.after.instances.count - frames.before.instances.count, expected, "\(entry.key): as many lit windows")
                }
            }
        }
        XCTAssertGreaterThan(cars, 1_000)
    }

    func testOnlyTheBlueTrainsCoachesAreItsCoaches() {
        let coaches = pack.models.map(\.name).filter(Map3DBlueTrainTunnel.isCoach)
        XCTAssertEqual(Set(coaches), Set(["set-BLUE-", "set-BLUEFar-"].flatMap { set in ["car", "panto", "fourth", "tail"].map { set + $0 } }))
        for name in ["set-BLUE-head", "set-BLUEFar-head", "set-R100CK-car", "commuter-car"] {
            XCTAssertFalse(Map3DBlueTrainTunnel.isCoach(name), name)
        }
    }

    /// The headlamps and the tail lamps are the same by day in a tunnel as
    /// at night in the open: lit, and not in the coaches' dim light.
    func testItsHeadlampsAndTailLampsStayAsTheyWere() {
        func lamps(_ frames: (before: Map3DTrains.Frame, after: Map3DTrains.Frame)) -> [Map3DVertex] {
            Array(frames.after.boxes.vertices.dropFirst(frames.before.boxes.vertices.count))
        }
        let day = lamps(lit("BLUE", immersion: 1, lights: 0)), night = lamps(lit("BLUE", immersion: 0, lights: 1))
        XCTAssertEqual(day, night)
        XCTAssertTrue(day.contains { Map3DTrainLights.isRed($0.color) })
        XCTAssertTrue(day.contains { !Map3DTrainLights.isRed($0.color) })
    }

    /// Over the portal's ramp and through dusk the light never jumps nor
    /// turns back.
    func testTheLightGoesEvenlyOverThePortalAndThroughDusk() {
        var last = Map3DBlueTrainTunnel.light(ambientLights: 0, tunnelImmersion: 0)
        XCTAssertEqual(last, .init(share: 0, amber: 0))
        for step in 1...100 {
            let light = Map3DBlueTrainTunnel.light(ambientLights: 0, tunnelImmersion: Float(step) / 100)
            XCTAssertGreaterThan(light.share, last.share)
            XCTAssertLessThan(light.share - last.share, 0.01)
            XCTAssertGreaterThan(light.amber, last.amber)
            last = light
        }
        XCTAssertEqual(last.share, Map3DTrainTunnelLighting.tunnelLightingFloor * 0.25, accuracy: 1e-5)
        XCTAssertEqual(last.amber, 1)
        for step in 1...100 {
            let light = Map3DBlueTrainTunnel.light(ambientLights: Float(step) / 100, tunnelImmersion: 1)
            XCTAssertGreaterThanOrEqual(light.share, last.share)
            XCTAssertLessThan(light.share - last.share, 0.02)
            XCTAssertLessThan(light.amber, last.amber)
            last = light
        }
        XCTAssertEqual(last, .init(share: 1, amber: 0))
        XCTAssertEqual(Map3DBlueTrainTunnel.light(ambientLights: .nan, tunnelImmersion: .nan), .init(share: 0, amber: 0))
    }

    // MARK: - What the follow bar says

    /// A train of `type` with its front in a tunnel, or before it, at `hour`.
    @MainActor
    private func session(_ type: TrainType, inTunnel: Bool, hour: Int64) throws -> (session: GameSession, train: Train) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 81_920, height: 32_768), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(seconds: hour * 3_600), speed: .normal)
        )
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 2_048, y: 16_384))
        let portal = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 16_384))
        let down = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: 16_384, z: -256))
        let open = try world.buildTrackEdge(from: a, to: portal)
        let tunnel = try world.buildTrackEdge(from: portal, to: down, structure: .tunnel)
        let id = try world.purchaseTrain(named: "A").id
        try world.setTrainType(id, to: type)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: inTunnel ? tunnel : open, direction: .forward), offset: 20_480))
        return (GameSession(world: world), try XCTUnwrap(world.train(id: id)))
    }

    @MainActor
    func testItIsSaidOfTheBlueTrainInATunnelByDayOnly() throws {
        func dims(_ type: TrainType, _ inTunnel: Bool, _ hour: Int64) throws -> Bool {
            let (session, train) = try session(type, inTunnel: inTunnel, hour: hour)
            return session.isBlueTrainDimmed(train)
        }
        XCTAssertTrue(try dims(.blueTrain, true, 12))
        XCTAssertFalse(try dims(.blueTrain, false, 12), "in the open")
        XCTAssertFalse(try dims(.blueTrain, true, 0), "at night")
        XCTAssertFalse(try dims(.emu800, true, 12), "another train")
    }

    func testItIsSaidOnceForEachTunnel() {
        var watch = Map3DBlueTrainTunnel.Watch()
        let said = [false, true, true, true, false, false, true, true].map { watch.update(train: TrainID(rawValue: 1), isDimmed: $0) }
        XCTAssertEqual(said, [false, true, false, false, false, false, true, false])
        XCTAssertTrue(watch.update(train: TrainID(rawValue: 2), isDimmed: true), "another train followed in a tunnel")
        XCTAssertFalse(watch.update(train: TrainID(rawValue: 2), isDimmed: true))
    }

    func testItsWords() {
        XCTAssertEqual(Map3DBlueTrainTunnel.notice(in: .english), "Tunnel lights dimmed")
        XCTAssertEqual(Map3DBlueTrainTunnel.notice(in: .traditionalChinese), "隧道熄燈中")
        XCTAssertEqual(Map3DBlueTrainTunnel.notice(in: .japanese), "トンネル消灯中")
    }
}
