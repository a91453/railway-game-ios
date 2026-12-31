import Foundation
@testable import GameCore
@testable import GameCoreC
@testable import GamePresentation
import XCTest

/// Decision 2512: Android's 3D light stands the sun where iOS's does
/// (`Map3DSunPath`, `Map3DLighting(at:place:)`), over every place and day.
final class Scene3DSunPathTests: XCTestCase {
    private static let places: [(name: String, latitude: Double, longitude: Double)] = [
        ("Taipei", 25.05, 121.53), ("Hong Kong", 22.302, 114.174), ("Rovaniemi", 66.5, 25.717), ("Utsjoki", 69.908, 27.027),
        ("equator", 0, 0), ("Sydney", -33.87, 151.21), ("Antarctic circle", -66.6, -68), ("north pole", 90, 0), ("south pole", -90, -180),
    ]

    private func anchor(_ latitude: Double, _ longitude: Double) throws -> GeoAnchor {
        try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
    }

    private func gameDay(_ month: Int, _ day: Int) -> Int64 { GameCalendar.day(year: 0, month: month, day: day) }

    private func light(_ latitude: Double, _ longitude: Double, day: Int64, minute: Double) throws -> [Float] {
        Scene3DLighting.computeFloats(
            secondsInDay: minute * 60, day: Scene3DSunPath.realDayOfYear(gameDay: day),
            place: Scene3DSunPlace(anchor: try anchor(latitude, longitude))
        )
    }

    func testEveryNumberIsIOSs() throws {
        for (name, latitude, longitude) in Self.places {
            let place = Map3DSunPlace(anchor: try anchor(latitude, longitude))
            for day in [gameDay(3, 20), gameDay(3, 29), gameDay(6, 21), gameDay(9, 22), gameDay(12, 21)] {
                for minute in stride(from: 0.0, to: 1_440, by: 20) {
                    let label = "\(name), day \(day), minute \(minute)"
                    let time = GameTime(seconds: day * GameTime.secondsPerDay + Int64(minute * 60))
                    let expected = Map3DLighting(at: time, place: place), grade = Map3DNightGlow.grade(for: expected)
                    let actual = try light(latitude, longitude, day: day, minute: minute)
                    XCTAssertEqual(actual.count, lighting3DFloats, label)
                    // iOS's night light is as strong as the moon (decision 942); this one's always the full moon's.
                    let moon = Map3DLighting.moonlight(Map3DSunPath.moonPosition(date: time, place: place))
                    let moonShare = 1 - (1 - moon) * min(max(expected.night, 0), 1)
                    func rgb(_ colour: PopTravel.RGB) -> [Float] { [colour.red, colour.green, colour.blue].map { Float($0) / 255 } }
                    func close(_ at: Int, _ values: [Float], _ accuracy: Float) {
                        for (index, value) in values.enumerated() {
                            XCTAssertEqual(actual[at + index], value, accuracy: accuracy, "\(label), number \(at + index)")
                        }
                    }
                    close(0, [expected.sunDirection.x, expected.sunDirection.y, expected.sunDirection.z, expected.lights], 1e-4)
                    close(4, [expected.sunLight.x, expected.sunLight.y, expected.sunLight.z].map { $0 / moonShare }, 0.003)
                    close(7, [expected.night], 1e-4)
                    close(8, [expected.skyLight.x, expected.skyLight.y, expected.skyLight.z], 0.003)
                    close(11, [Float(minute / 60)], 1e-4)
                    close(12, [expected.groundLight.x, expected.groundLight.y, expected.groundLight.z], 0.003)
                    close(15, [expected.sunStrength / moonShare], 1e-4)
                    close(16, rgb(expected.sky) + [expected.ambient], 0.003)
                    close(20, rgb(expected.zenith), 0.003)
                    close(23, [Map3DNightGlow.sunElevationDegrees(expected)], 0.02)
                    close(24, grade.floats, 1e-3)
                }
            }
        }
    }

    func testThePlaceIsIOSs() throws {
        for (name, latitude, longitude) in Self.places + [("Kinmen", 24.43, 118.32), ("Fukuoka", 33.59, 130.42)] {
            let anchor = try self.anchor(latitude, longitude)
            let ours = Scene3DSunPlace(anchor: anchor), theirs = Map3DSunPlace(anchor: anchor)
            XCTAssertEqual(ours.latitude, theirs.latitude, name)
            XCTAssertEqual(ours.longitude, theirs.longitude, name)
            for day in 1...365 { XCTAssertEqual(ours.utcOffsetMinutes(onDay: day), theirs.utcOffsetMinutes(onDay: day), "\(name) \(day)") }
        }
        for day: Int64 in [-1, 0, 58, 59, 171, 364, 365, 789, 790, 1_096, 5_000] {
            XCTAssertEqual(Scene3DSunPath.realDayOfYear(gameDay: day), Map3DSunPath.realDayOfYear(gameDay: day), "game day \(day)")
        }
    }

    /// At both poles, on both circles and past them, round the day and the year.
    func testNoPlaceOrDayGivesANumberThatIsNoneOrABlackMap() {
        for latitude in stride(from: -90.0, through: 90, by: 7.5) + [-66.5, 66.5, -23.44, 23.44, 89.999_999, -89.999_999] {
            for longitude in [-180.0, 25.7, 179.999] {
                let place = Scene3DSunPlace(latitude: latitude, longitude: longitude, standardOffset: Int((longitude / 15).rounded()) * 60)
                for day in stride(from: 1, through: 365, by: 28) {
                    for minute in stride(from: 0.0, through: 1_440, by: 60) {
                        let l = Scene3DLighting.computeFloats(secondsInDay: minute * 60, day: day, place: place)
                        let isSound = l.allSatisfy(\.isFinite)
                            && abs(l[0] * l[0] + l[1] * l[1] + l[2] * l[2] - 1) < 1e-3 && l[1] > 0.05
                            && l[4...6].allSatisfy { $0 >= 0 } && l[15] > 0.3
                            && l[8...10].allSatisfy { $0 > 0.2 } && l[12...14].allSatisfy { $0 > 0.1 }
                            && (l[16...18] + l[20...22] + l[28...30] + [l[3], l[7], l[27], l[31]]).allSatisfy { 0...1 ~= $0 }
                            && -90...90 ~= l[23]
                        if !isSound { return XCTFail("\(latitude)°, \(longitude)°, day \(day), minute \(minute): \(l)") }
                    }
                }
            }
        }
    }

    func testTheDaysAreTheSeasonsAndTheLatitudes() throws {
        // Rovaniemi: a blue twilight at December's noon, the lamps lit; no night in June.
        let december = try light(66.5, 25.717, day: gameDay(12, 21), minute: 735)
        XCTAssertLessThan(december[23], 1)
        // `PhotoLighting3DTest.POLAR_NOON` in Kotlin has these numbers.
        XCTAssertEqual(december.map { String(format: "%.5f", $0) }.joined(separator: ","), "0.11311,0.61980,0.77656,0.42000,0.07805,0.05632,0.04897,0.30000,0.52960,0.51889,0.53228,12.25000,0.32762,0.34369,0.37583,0.45000,0.76863,0.70588,0.78431,1.05000,0.30980,0.43137,0.61961,0.06292,1.07216,0.98196,0.87372,0.21588,0.75286,0.54324,0.47238,0.70000")
        XCTAssertEqual(december[7], 0.3, accuracy: 0.02)
        XCTAssertGreaterThan(december[3], 0.3)
        XCTAssertGreaterThan(december[22], december[20] + 0.15)
        for minute in stride(from: 0.0, to: 1_440, by: 30) {
            XCTAssertLessThan(try light(66.5, 25.717, day: gameDay(6, 21), minute: minute)[7], 0.75, "minute \(minute)")
        }
        // Taipei at 18:15: still day in June, nearly night in December.
        XCTAssertLessThan(try light(25.05, 121.53, day: gameDay(6, 21), minute: 1_095)[7], 0.5)
        XCTAssertGreaterThan(try light(25.05, 121.53, day: gameDay(12, 21), minute: 1_095)[7], 0.75)
        // South of the equator the noon sun stands in the north (−z), and is higher in December.
        let south = try light(-33.87, 151.21, day: gameDay(12, 21), minute: 715), winter = try light(-33.87, 151.21, day: gameDay(6, 21), minute: 715)
        XCTAssertLessThan(winter[2], -0.7)
        XCTAssertGreaterThan(south[23], winter[23] + 40)
        XCTAssertGreaterThan(try light(25.05, 121.53, day: gameDay(12, 21), minute: 711)[2], 0.7)
        // In the east in the morning, in the west in the afternoon.
        XCTAssertGreaterThan(try light(25.05, 121.53, day: gameDay(3, 20), minute: 480)[0], 0.5)
        XCTAssertLessThan(try light(25.05, 121.53, day: gameDay(3, 20), minute: 960)[0], -0.5)
    }

    func testAWorldIsLitByItsPlaceAndDate_andTaipeisWithoutOne() throws {
        func floats(_ anchor: GeoAnchor?, day: Int64) throws -> [Float] {
            var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 0))
            world.setGeoAnchor(anchor)
            world.clock = GameClock(now: GameTime(seconds: day * GameTime.secondsPerDay + 12 * GameTime.secondsPerHour))
            let handle = Unmanaged.passRetained(WorldBox(world: world)).toOpaque()
            defer { worldFree(handle) }
            var out = [Float](repeating: .nan, count: lighting3DFloats)
            XCTAssertEqual(worldLighting3D(handle, &out), 1)
            return out
        }
        let december = gameDay(12, 21)
        XCTAssertEqual(try floats(nil, day: december), try light(25.0478, 121.517, day: december, minute: 720))
        XCTAssertEqual(try floats(anchor(66.5, 25.717), day: december), try light(66.5, 25.717, day: december, minute: 720))
        XCTAssertNotEqual(try floats(nil, day: december), try floats(nil, day: gameDay(6, 21)))
        XCTAssertEqual(worldLighting3D(nil, nil), 0)
    }
}
