import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2344: the cant of curved track. `Map3DTrackCantEngineTest.kt`
/// asks Android's engine the same, with the same table and fingerprints; a
/// separate Python version of the formulas gave their values.
final class Map3DTrackCantTests: XCTestCase {
    private typealias Cant = Map3DTrackCant
    private typealias Profile = Map3DTrackCant.CantProfile
    private typealias Point = Map3DTrackCant.Point
    private typealias Zone = Map3DTrackCant.ZeroZone
    private typealias Place = Map3DTrackCant.CrossSection

    private let profiles: [(name: String, profile: Profile)] = [
        ("tra", .tra), ("thsr", .thsr), ("metro", .metro), ("japanConventional", .japanConventional),
        ("shinkansen", .shinkansen), ("finlandVR", .finlandVR),
    ]

    /// System, signed radius (m), line speed (km/h), cant (mm), roll (rad).
    private static let golden = """
    tra 2500 130 55 0.049126901379339644
    tra -600 110 105 -0.09388787510751648
    tra 300 130 105 0.09388787510751648
    tra -1000 90 70 -0.06254076179649139
    tra 4000 60 0 0
    thsr 2500 300 180 0.12028988239478806
    thsr -6250 300 170 -0.11357736376130269
    thsr 9000 300 115 0.07674197095531347
    thsr -10001 300 0 0
    metro 300 80 150 0.1001674211615598
    metro -200 35 70 -0.0466836215593276
    metro 800 80 90 0.06003605844527842
    metro -1500 100 75 -0.050020856805770016
    japanConventional 400 95 105 0.09388787510751648
    japanConventional -1200 130 105 -0.09388787510751648
    japanConventional 5000 130 25 0.022323282581543057
    japanStandardGauge 800 110 105 0.07005729308805025
    shinkansen 2500 270 160 0.10686998097078523
    shinkansen -4000 320 160 -0.10686998097078523
    shinkansen 8000 320 150 0.1001674211615598
    finlandVR 6000 160 50 0.031255088499495154
    finlandVR 200 80 105 0.06567219540330649
    finlandVR -260 120 147 -0.09200474649497764
    finlandVR -1500 200 150 -0.09388787510751648
    finlandVR 60 40 0 0
    """

    /// FNV-1a over the bits of `values`, low byte first.
    private func fingerprint(_ values: [Double]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for value in values {
            for shift in stride(from: 0, to: 64, by: 8) {
                hash = (hash ^ (value.bitPattern >> UInt64(shift) & 0xff)) &* 0x100_0000_01b3
            }
        }
        return String(hash, radix: 16)
    }

    /// 400 m of straight going east, then `radius` metres' curve through
    /// `turn` radians (left when positive), then, for an S, as much the
    /// other way: a point every 2 m or so.
    private func track(radius: Double, turn: Double, back: Bool = false) -> [Point] {
        var points = (0...200).map { Point(x: Double($0) * 2, y: 0) }
        var x = 400.0, y = 0.0, heading = 0.0
        let hands = back ? [turn, -turn] : [turn]
        for hand in hands {
            let pieces = Int(radius * abs(hand) / 2)
            let bend = hand / Double(pieces)
            let chord = 2 * radius * sin(abs(bend) / 2)
            for _ in 0..<pieces {
                x += chord * cos(heading + bend / 2)
                y -= chord * sin(heading + bend / 2) // y runs south
                heading += bend
                points.append(Point(x: x, y: y))
            }
        }
        return points
    }

    /// Asserts that nowhere does the cant change by more than 1 in n, read
    /// every 0.7 m so as to fall between stations as well as on them.
    private func assertGentle(_ layout: Cant.Layout, _ message: String, line: UInt = #line) {
        let end = layout.stations.last?.distance ?? 0
        XCTAssertGreaterThan(end, 0, message, line: line)
        var last = layout.signedCantMm(at: 0)
        for i in 1...Int(end / 0.7) {
            let next = layout.signedCantMm(at: Double(i) * 0.7)
            XCTAssertLessThanOrEqual(abs(next - last) / 700, 1 / layout.profile.rampFactor + 1e-12, "\(message) at \(Double(i) * 0.7) m", line: line)
            last = next
        }
    }

    // MARK: The systems

    func testTheSystemsAreTheDecisionsTable() {
        func row(_ p: Profile) -> [Double] {
            [p.gaugeMm, p.railCentreMm, p.maxCantMm, p.deficiencyMm, p.rampFactor, p.minCantMm]
        }
        XCTAssertEqual(row(.tra), [1_067, 1_120, 105, 60, 400, 20])
        XCTAssertEqual(row(.thsr), [1_435, 1_500, 180, 65, 450, 20])
        XCTAssertEqual(row(.metro), [1_435, 1_500, 150, 25, 400, 20])
        XCTAssertEqual(Profile.mtr, .metro)
        XCTAssertEqual(row(.japanConventional), [1_067, 1_120, 105, 60, 400, 20])
        XCTAssertEqual(row(.japanStandardGauge), [1_435, 1_500, 105, 60, 400, 20])
        XCTAssertEqual(row(.shinkansen), [1_435, 1_500, 160, 90, 450, 20])
        XCTAssertEqual(row(.finlandVR), [1_524, 1_600, 150, 105, 400, 20])
        for (name, profile) in profiles {
            XCTAssertEqual(profile.tightRadiusCap, name == "finlandVR", name)
        }
    }

    func testEverySystemsGaugeIsOneTheGameLays() {
        XCTAssertEqual(Profile.tra.gaugeMm, Double(RailGauge.cape.millimetres))
        XCTAssertEqual(Profile.japanConventional.gaugeMm, Double(RailGauge.cape.millimetres))
        for profile in [Profile.thsr, .metro, .japanStandardGauge, .shinkansen] {
            XCTAssertEqual(profile.gaugeMm, Double(RailGauge.standard.millimetres))
        }
        XCTAssertEqual(Profile.finlandVR.gaugeMm, Double(RailGauge.broad.millimetres))
    }

    // MARK: The numbers both platforms share

    func testTheGoldenTable() throws {
        let named = Dictionary(uniqueKeysWithValues: profiles.map { ($0.name, $0.profile) } + [("japanStandardGauge", .japanStandardGauge)])
        let rows = Self.golden.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        XCTAssertEqual(rows.count, 25)
        XCTAssertEqual(Set(rows.map { $0[0] }), Set(named.keys))
        for row in rows {
            let profile = try XCTUnwrap(named[row[0]])
            let radius = try XCTUnwrap(Double(row[1])), speed = try XCTUnwrap(Double(row[2]))
            let cant = Cant.designCantMm(signedRadius: radius, lineSpeedKmh: speed, profile: profile)
            XCTAssertEqual(cant, try XCTUnwrap(Double(row[3])), accuracy: 1e-9, "\(row)")
            let roll = Cant.rollRadians(signedCantMm: radius < 0 ? -cant : cant, profile: profile)
            XCTAssertEqual(roll, try XCTUnwrap(Double(row[4])), accuracy: 1e-9, "\(row)")
        }
        XCTAssertEqual(Cant.rollRadians(signedCantMm: 180, profile: .thsr) * 180 / .pi, 6.89, accuracy: 0.005)
    }

    func testCantsAreTheSameBitsOnBothPlatforms() {
        var cants: [Double] = []
        for (_, profile) in profiles {
            for radius in stride(from: 40, to: 10_040, by: 37) {
                for speed in stride(from: 20, to: 321, by: 20) {
                    cants.append(Cant.designCantMm(signedRadius: Double(radius) + 0.25, lineSpeedKmh: Double(speed), profile: profile))
                }
            }
        }
        XCTAssertEqual(cants.count, 26_016)
        XCTAssertEqual(fingerprint(cants), "18953c614ad6f1aa")
    }

    func testALayoutIsTheSameBitsOnBothPlatforms() {
        // An S curve of exact points: left, then right.
        let points = (0...60).map { i -> Point in
            let k = Double(i - 30)
            return Point(x: Double(i) * 20, y: k * k * k / 64)
        }
        let layout = Cant.layout(along: points, lineSpeedKmh: 110, profile: .tra,
                                 zeroZones: [Zone(start: 300, end: 480), Zone(start: 1_030, end: 1_000)])
        XCTAssertEqual(layout.stations.count, 318)
        XCTAssertEqual(fingerprint(layout.stations.flatMap { [$0.distance, $0.designCantMm, $0.cantMm] }), "e10d078b674eeb03")
        assertGentle(layout, "S of exact points")
    }

    // MARK: Radius

    func testRadiusIsPositiveToTheLeftWithSouthDown() throws {
        // Going east and bending north, which is y falling, is to the left.
        let left = try XCTUnwrap(Cant.signedRadius(Point(x: 0, y: 0), Point(x: 300, y: -100), Point(x: 400, y: -400)))
        XCTAssertGreaterThan(left, 0)
        let right = try XCTUnwrap(Cant.signedRadius(Point(x: 0, y: 0), Point(x: 300, y: 100), Point(x: 400, y: 400)))
        XCTAssertEqual(right, -left)
        // A quarter of a circle of 500 m about (0, −500).
        let quarter = try XCTUnwrap(Cant.signedRadius(Point(x: 0, y: 0), Point(x: 300, y: -100), Point(x: 500, y: -500)))
        XCTAssertEqual(quarter, 500, accuracy: 1e-9)
        // The other way along it bends right.
        let back = try XCTUnwrap(Cant.signedRadius(Point(x: 500, y: -500), Point(x: 300, y: -100), Point(x: 0, y: 0)))
        XCTAssertEqual(back, -500, accuracy: 1e-9)
    }

    func testStraightsAndVeryGentleCurvesHaveNoRadius() {
        let a = Point(x: 0, y: 0)
        XCTAssertNil(Cant.signedRadius(a, Point(x: 50, y: 0), Point(x: 100, y: 0)))
        XCTAssertNil(Cant.signedRadius(a, a, Point(x: 100, y: 0)))
        XCTAssertNil(Cant.signedRadius(a, Point(x: 50, y: 3), a))
        XCTAssertNil(Cant.signedRadius(a, Point(x: .nan, y: 0), Point(x: 100, y: 0)))
        XCTAssertNil(Cant.signedRadius(a, Point(x: 50, y: 1e-9), Point(x: 100, y: 0)))
        // About 12,500 m, and about 8,333 m.
        XCTAssertNil(Cant.signedRadius(a, Point(x: 50, y: 0.1), Point(x: 100, y: 0)))
        XCTAssertNotNil(Cant.signedRadius(a, Point(x: 50, y: 0.15), Point(x: 100, y: 0)))
    }

    func testStraightTrackIsLevel() {
        for (name, profile) in profiles {
            for radius in [nil, 0, 10_000.5, -12_000, Double.infinity, Double.nan] as [Double?] {
                XCTAssertEqual(Cant.designCantMm(signedRadius: radius, lineSpeedKmh: 300, profile: profile), 0, name)
            }
            for speed in [0, -80, Double.nan, Double.infinity] {
                XCTAssertEqual(Cant.designCantMm(signedRadius: 500, lineSpeedKmh: speed, profile: profile), 0, name)
            }
            let layout = Cant.layout(along: [Point(x: 0, y: 0), Point(x: 700, y: 900)], lineSpeedKmh: 300, profile: profile)
            XCTAssertFalse(layout.stations.isEmpty)
            XCTAssertTrue(layout.stations.allSatisfy { $0.cantMm == 0 }, name)
        }
        XCTAssertTrue(Cant.layout(along: [Point(x: 5, y: 5), Point(x: 5, y: 5)], lineSpeedKmh: 80, profile: .tra).stations.isEmpty)
        XCTAssertEqual(Cant.layout(along: [], lineSpeedKmh: 80, profile: .tra).signedCantMm(at: 10), 0)
    }

    // MARK: Cant and roll

    func testEveryCantIsAStepWithinTheSystemsLimits() {
        for (name, profile) in profiles {
            for radius in stride(from: 10.0, through: 10_000, by: 13) {
                for speed in stride(from: 15.0, through: 320, by: 15) {
                    let cant = Cant.designCantMm(signedRadius: radius, lineSpeedKmh: speed, profile: profile)
                    XCTAssertEqual(cant, Cant.designCantMm(signedRadius: -radius, lineSpeedKmh: speed, profile: profile))
                    XCTAssertLessThanOrEqual(cant, profile.maxCantMm)
                    XCTAssertTrue(cant == 0 || cant >= profile.minCantMm, "\(name) \(radius) \(speed)")
                    if profile.tightRadiusCap, radius < 320 {
                        XCTAssertLessThanOrEqual(cant, max(0, (radius - 50) * 0.7))
                    } else {
                        XCTAssertEqual(cant.truncatingRemainder(dividingBy: 5), 0, "\(name) \(radius) \(speed)")
                    }
                }
            }
        }
    }

    func testLeftAndRightLeanAlikeAndNeverPastEightDegrees() {
        let limit = 8 * Double.pi / 180
        for (name, profile) in profiles {
            for exaggeration in [0.5, 1, 1.5, 3, 100] {
                for cant in stride(from: 5.0, through: 2_000, by: 5) {
                    let left = Cant.pose(signedCantMm: cant, profile: profile, exaggeration: exaggeration)
                    let right = Cant.pose(signedCantMm: -cant, profile: profile, exaggeration: exaggeration)
                    XCTAssertGreaterThan(left.rollRadians, 0, name)
                    XCTAssertLessThanOrEqual(left.rollRadians, limit, name)
                    XCTAssertEqual(right.rollRadians, -left.rollRadians)
                    XCTAssertEqual(right.lateralOffset, -left.lateralOffset)
                    XCTAssertEqual(right.up, Place(lateral: -left.up.lateral, height: left.up.height))
                    XCTAssertEqual(right.outerRailLiftMetres, left.outerRailLiftMetres)
                }
            }
            // The systems' own cants need no limit.
            XCTAssertLessThan(Cant.rollRadians(signedCantMm: profile.maxCantMm, profile: profile), limit, name)
        }
        for exaggeration in [0, -1, Double.nan, Double.infinity] {
            XCTAssertEqual(Cant.rollRadians(signedCantMm: 100, profile: .tra, exaggeration: exaggeration), 0)
        }
    }

    func testTheInnerRailStaysAndTheOuterRisesByTheCant() {
        for (name, profile) in profiles {
            let half = profile.railCentreMm / 2_000
            for cant in stride(from: 20.0, through: profile.maxCantMm, by: 5) {
                for hand in [1.0, -1.0] {
                    let pose = Cant.pose(signedCantMm: hand * cant, profile: profile)
                    // On a left-hand curve the inner rail is the left one.
                    let inner = pose.placing(Place(lateral: -hand * half, height: 0))
                    let outer = pose.placing(Place(lateral: hand * half, height: 0))
                    let centre = pose.placing(Place(lateral: 0, height: 0))
                    XCTAssertEqual(inner.lateral, -hand * half, accuracy: 1e-12, name)
                    XCTAssertEqual(inner.height, 0, accuracy: 1e-12, name)
                    XCTAssertEqual(outer.height, cant / 1_000, accuracy: 1e-12, name)
                    XCTAssertEqual(pose.outerRailLiftMetres, cant / 1_000, accuracy: 1e-12, name)
                    XCTAssertEqual(centre.lateral, pose.lateralOffset, accuracy: 1e-12, name)
                    XCTAssertEqual(centre.height, pose.centreLiftMetres, accuracy: 1e-12, name)
                    XCTAssertEqual(pose.centreLiftMetres, cant / 2_000, accuracy: 1e-12, name)
                    // The roof goes towards the inside of the curve.
                    XCTAssertLessThan(pose.up.lateral * hand, 0, name)
                    XCTAssertEqual(pose.up.lateral * pose.up.lateral + pose.up.height * pose.up.height, 1, accuracy: 1e-12, name)
                }
            }
        }
    }

    func testACarsUndersideStaysAboveBothRails() {
        // A Shinkansen's half-width, 0.3 m above the rails, at the limit.
        for (name, profile) in profiles {
            let half = profile.railCentreMm / 2_000
            for hand in [1.0, -1.0] {
                let pose = Cant.pose(signedCantMm: hand * profile.maxCantMm, profile: profile, exaggeration: 3)
                XCTAssertEqual(abs(pose.rollRadians), Cant.maxRollRadians, name)
                let a = pose.placing(Place(lateral: -half, height: 0)), b = pose.placing(Place(lateral: half, height: 0))
                for lateral in stride(from: -1.69, through: 1.69, by: 0.13) {
                    let under = pose.placing(Place(lateral: lateral, height: 0.3))
                    XCTAssertGreaterThan(under.height, 0, name)
                    // Its distance from the line through the rail heads.
                    let off = ((b.lateral - a.lateral) * (under.height - a.height) - (b.height - a.height) * (under.lateral - a.lateral)) / (2 * half)
                    XCTAssertEqual(off, 0.3, accuracy: 1e-12, name)
                }
            }
        }
    }

    // MARK: Along a track

    func testACurveReachesItsCantAndTheStraightStaysLevel() {
        for (name, profile) in profiles {
            for hand in [1.0, -1.0] {
                let layout = Cant.layout(along: track(radius: 600, turn: hand * 1.2), lineSpeedKmh: 90, profile: profile)
                let due = Cant.designCantMm(signedRadius: 600, lineSpeedKmh: 90, profile: profile)
                XCTAssertGreaterThan(due, 0)
                XCTAssertEqual(layout.signedCantMm(at: 760), hand * due, accuracy: 5, name)
                for distance in stride(from: 0.0, through: 350, by: 5) {
                    XCTAssertEqual(layout.signedCantMm(at: distance), 0, name)
                }
                for station in layout.stations {
                    XCTAssertGreaterThanOrEqual(station.cantMm * hand, 0, name)
                    XCTAssertLessThanOrEqual(abs(station.cantMm), abs(station.designCantMm), name)
                }
                assertGentle(layout, name)
            }
        }
    }

    func testPlatformsAndTurnoutsAreLevelAndTheRampsBesideThemAreGentle() {
        // A platform, a turnout shorter than a step, a crossing at one
        // place, one written end first, and one past the track's end.
        let points = track(radius: 500, turn: 2.8)
        let end = Cant.Path(points).length
        let zones = [Zone(start: 520, end: 741.3), Zone(start: 902.1, end: 903.4), Zone(start: 1_101.7, end: 1_101.7),
                     Zone(start: 1_333, end: 1_301), Zone(start: end + 10, end: end + 200)]
        for (name, profile) in profiles {
            let layout = Cant.layout(along: points, lineSpeedKmh: 100, profile: profile, zeroZones: zones)
            for zone in zones.dropLast() {
                for k in 0...100 {
                    let distance = k == 100 ? zone.end : zone.start + (zone.end - zone.start) * Double(k) / 100
                    XCTAssertEqual(layout.signedCantMm(at: distance), 0, "\(name) at \(distance)")
                    XCTAssertEqual(layout.pose(at: distance).rollRadians, 0, name)
                }
                // One in n from the zone's end, no more.
                XCTAssertEqual(layout.signedCantMm(at: zone.end + 5), 5_000 / profile.rampFactor, accuracy: 1e-9, name)
            }
            XCTAssertLessThanOrEqual(layout.signedCantMm(at: end), 10_000 / profile.rampFactor + 1e-9, name)
            // Between them the curve still gets what it is due, L = n × C on.
            let due = Cant.designCantMm(signedRadius: 500, lineSpeedKmh: 100, profile: profile)
            XCTAssertEqual(layout.signedCantMm(at: 741.3 + profile.rampFactor * due / 1_000 / 2), due / 2, accuracy: 1.5, name)
            assertGentle(layout, name)
        }
        // All of it a platform.
        let level = Cant.layout(along: points, lineSpeedKmh: 100, profile: .tra, zeroZones: [Zone(start: -50, end: 9_999)])
        XCTAssertTrue(level.stations.allSatisfy { $0.cantMm == 0 && $0.designCantMm >= 0 })
    }

    func testAnSCurvePassesThroughLevelAsGently() {
        // The hand changes at 760 m, between the stations at 756 and 763,
        // and neither reads past it: two ramps meet there with nothing
        // straight between, and together are no steeper than one.
        for (name, profile) in profiles {
            let layout = Cant.layout(along: track(radius: 400, turn: 0.9, back: true), lineSpeedKmh: 80, profile: profile,
                                     sample: 3, step: 7)
            XCTAssertTrue(zip(layout.stations, layout.stations.dropFirst()).contains { $0.designCantMm * $1.designCantMm < 0 }, name)
            XCTAssertGreaterThan(layout.signedCantMm(at: 580), 40, name)
            XCTAssertLessThan(layout.signedCantMm(at: 940), -40, name)
            assertGentle(layout, name)
        }
    }
}
