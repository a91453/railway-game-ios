import Foundation
import XCTest
import GameCore
@testable import GamePresentation

/// Decision 1852: the 3D city's lit windows follow the game's hour
/// (`Map3DLighting.nightWindowRows(hour:timeScale:reduceMotion:)`).
final class Map3DLightingNightWindowsTests: XCTestCase {
    private typealias Windows = Map3DNightWindows

    /// The share of `surface`'s windows the shader is given at `hour`, at
    /// real time's speed.
    private func lit(_ surface: Map3DSurface, _ hour: Float) -> Float {
        rows(hour)[surface.rawValue * 2]
    }

    private func rows(_ hour: Float, timeScale: Double = 1, reduceMotion: Bool = false) -> [Float] {
        Map3DLighting.nightWindowRows(hour: hour, timeScale: timeScale, reduceMotion: reduceMotion)
    }

    private static let evening: [Float] = [16, 17.5, 18.5, 20, 22, 23.5, 0.5, 2, 4]

    // MARK: - The curves

    func testHomesLightUpAfterWorkAndGoToBedAfterMidnight() {
        let full = Windows.rule(.homeWindows).share
        let shares = Self.evening.map { lit(.homeWindows, $0) }
        XCTAssertEqual(shares[0], 0, "16:00")
        XCTAssertEqual(lit(.homeWindows, 17), 0, "17:00")
        XCTAssertEqual(shares[1], 0, "17:30, the first about to come on")
        XCTAssertGreaterThan(shares[2], 0, "18:30, coming on")
        XCTAssertLessThan(shares[2], full, "18:30, not all yet")
        XCTAssertEqual(shares[3], full, accuracy: 1e-6, "20:00")
        XCTAssertEqual(shares[4], full, accuracy: 1e-6, "22:00")
        XCTAssertLessThan(shares[5], shares[4], "23:30")
        XCTAssertLessThan(shares[6], shares[5], "00:30")
        XCTAssertLessThan(shares[7], shares[6], "02:00")
        XCTAssertEqual(shares[7], full * 0.25, accuracy: 1e-6, "02:00, a quarter still up")
        XCTAssertEqual(shares[8], shares[7], "04:00")
    }

    func testOfficesEmptyThroughTheEvening() {
        let full = Windows.rule(.officeGlass).share
        let shares = Self.evening.map { lit(.officeGlass, $0) }
        for (index, hour) in [(0, "16:00"), (1, "17:30"), (2, "18:30")] {
            XCTAssertEqual(shares[index], full, accuracy: 1e-6, hour)
        }
        XCTAssertLessThan(shares[3], full, "20:00")
        XCTAssertLessThan(shares[4], shares[3], "22:00")
        for share in shares[4...] { XCTAssertEqual(share, full * 0.15, accuracy: 1e-6, "from 22:00 on") }
    }

    func testShopsCloseFromNine() {
        let full = Windows.rule(.shopEatery).share
        let shares = Self.evening.map { lit(.shopEatery, $0) }
        for share in shares[...3] { XCTAssertEqual(share, full, accuracy: 1e-6, "to 21:00") }
        XCTAssertLessThan(shares[4], full, "22:00")
        XCTAssertLessThan(shares[5], shares[4], "23:30")
        for share in shares[5...] { XCTAssertEqual(share, full * 0.1, accuracy: 1e-6, "from 23:00 on") }
    }

    /// From noon to noon each kind climbs and then falls, or falls and then
    /// climbs, never more: a room, lit while the share is over its own
    /// hash, comes on once and goes out once a day.
    func testARoomComesOnOnceAndGoesOutOnceADay() {
        for use in Windows.Use.allCases {
            let day = (0..<1_440).map { Windows.litShare(use, hour: Float($0) / 60) }
            for threshold: Float in [0.05, 0.12, 0.2, 0.3, 0.5, 0.8, 0.99] {
                var on = 0, off = 0
                for minute in day.indices {
                    let before = day[minute] > threshold, after = day[(minute + 1) % day.count] > threshold
                    if !before, after { on += 1 }
                    if before, !after { off += 1 }
                }
                XCTAssertLessThanOrEqual(on, 1, "\(use) at \(threshold)")
                XCTAssertEqual(on, off, "\(use) at \(threshold)")
            }
            // Through the evening, once on they only go out.
            let night = (19 * 60..<29 * 60).map { day[$0 % 1_440] }
            for (now, next) in zip(night, night.dropFirst()) { XCTAssertLessThanOrEqual(next, now + 1e-6, "\(use)") }
        }
    }

    /// No step anywhere in the day, midnight and noon (where the curve is
    /// joined) among them.
    func testNothingStepsAcrossMidnightOrAnyMinute() {
        for use in Windows.Use.allCases {
            for minute in 0..<1_440 {
                let now = Windows.litShare(use, hour: Float(minute) / 60)
                let next = Windows.litShare(use, hour: Float(minute + 1) / 60)
                // The steepest is a smoothstep over an hour and a half: 1.5 / 90 a minute.
                XCTAssertLessThan(abs(next - now), 0.02, "\(use) at minute \(minute)")
            }
            XCTAssertEqual(Windows.litShare(use, hour: 23.9999), Windows.litShare(use, hour: 0), accuracy: 1e-3, "\(use)")
        }
        let homes: [Float] = [23.5, 0.5, 4.5].map { lit(.homeWindows, $0) }
        XCTAssertEqual(homes, homes.sorted(by: >), "homes go out over midnight")
    }

    func testTheCityIsNeverBlackAtNight() {
        for surface in Map3DSurface.allCases where Windows.use(surface) != nil {
            for minute in stride(from: 19 * 60, through: 29 * 60, by: 10) {
                XCTAssertGreaterThan(lit(surface, Float(minute % 1_440) / 60), 0, "\(surface) at minute \(minute % 1_440)")
            }
        }
    }

    /// Offices and shops climb back while the city's lights are off, so
    /// no window is seen coming on in the morning: in Taiwan on any day.
    func testTheMorningsClimbIsNotSeen() {
        for use in [Windows.Use.office, .shop] {
            for minute in 6 * 60..<13 * 60
            where Windows.litShare(use, hour: Float(minute + 1) / 60) > Windows.litShare(use, hour: Float(minute) / 60) + 1e-6 {
                XCTAssertTrue((10 * 60 - 1...12 * 60).contains(minute), "\(use) at minute \(minute)")
            }
        }
        let taipei = Map3DSunPlace(latitude: 25.05, longitude: 121.5, standardOffset: 480)
        for day in stride(from: 0, to: 366, by: 5) {
            for hour in [10, 11, 12] {
                let time = GameTime(seconds: Int64(day) * GameTime.secondsPerDay + Int64(hour) * 3_600)
                XCTAssertEqual(Map3DLighting(at: time, place: taipei).lights, 0, "day \(day) at \(hour):00")
            }
        }
    }

    // MARK: - Fast time and Reduce Motion

    func testFastTimeAndReduceMotionHoldTheFullEvening() {
        for hour in Self.evening + [0, 8, 12] {
            for speed in GameSpeed.allCases {
                let scale = Double(speed.tenthsPerTick)
                let expected = [.double, .fast].contains(speed) ? Map3DLighting.nightWindowRows : rows(hour)
                XCTAssertEqual(rows(hour, timeScale: scale), expected, "\(speed) at \(hour)")
                XCTAssertEqual(rows(hour, timeScale: scale, reduceMotion: true), Map3DLighting.nightWindowRows, "\(speed) at \(hour)")
            }
            XCTAssertEqual(rows(hour, timeScale: 600.1), Map3DLighting.nightWindowRows, "just over 600 times")
        }
        XCTAssertNotEqual(rows(2, timeScale: 600), Map3DLighting.nightWindowRows, "at 600 times they still follow the hour")
        XCTAssertEqual(rows(2, timeScale: 600), rows(2, timeScale: 0), "and while paused")
    }

    // MARK: - What the shader is handed

    func testEveryValueIsAShareTheShaderCanUse() {
        let hours = (0..<288).map { Float($0) / 12 } + [-1, -25, 24, 49.5, .nan, .infinity, -.infinity]
        for hour in hours {
            for scale in [0, 1, 60, 600, 1_200, 6_000, .nan, .infinity] {
                let rows = rows(hour, timeScale: scale)
                XCTAssertEqual(rows.count, Map3DLighting.nightWindowRowCount * 4, "\(hour)")
                XCTAssertTrue(rows.allSatisfy { $0.isFinite && (0...1).contains($0) }, "\(hour) at \(scale)")
            }
        }
        XCTAssertEqual(rows(-1), rows(23))
        XCTAssertEqual(rows(24), rows(0))
    }

    /// Only the shares move, never over the full evening's; how bright the
    /// glass may be stays, and a wall with no windows stays dark.
    func testOnlyTheSharesMove() {
        let full = Map3DLighting.nightWindowRows
        for hour in Self.evening {
            let now = rows(hour)
            for surface in Map3DSurface.allCases {
                let share = surface.rawValue * 2
                XCTAssertEqual(now[share + 1], full[share + 1], "\(surface) at \(hour)")
                XCTAssertLessThanOrEqual(now[share], full[share], "\(surface) at \(hour)")
                XCTAssertEqual(Windows.use(surface) == nil, full[share] == 0, "\(surface)")
            }
        }
    }

    /// The view hands the shader the hour's rows, with the game's speed and
    /// Reduce Motion (read from its source: Linux does not build it).
    func testTheViewFollowsTheHour() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"), encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        XCTAssertTrue(source.contains("Map3DLighting.nightWindowRows(hour: shown.hour, timeScale: Double(simulationSpeed.tenthsPerTick), "
                                      + "reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled)"))
        XCTAssertTrue(source.contains("+ nightWindows + Map3DReflection.rows("), "in the shader's place for them")
    }
}
