import Foundation
import GameCore
import XCTest

@testable import GamePresentation

/// Decision 1964: which way the driving lever goes for power, by the map's
/// region or the player's choice, and the lever the same way up in all of
/// its parts.
final class ManualDriveLeverDirectionTests: XCTestCase {
    private typealias Direction = ManualDrive.LeverDirection
    private typealias Mode = ManualDrive.LeverDirectionMode
    private typealias Lever = ManualDrive.Lever
    private typealias Notch = ManualDrive.Notch

    /// One notch of the lever's length.
    private let step = 1.0 / Double(ManualDrive.Notch.all.count - 1)

    // MARK: - The choice

    func testLocalConventionFollowsTheMapsRegion() {
        XCTAssertEqual(Mode.regional.resolved(for: .taiwan), .pullForPower)
        XCTAssertEqual(Mode.regional.resolved(for: .japan), .pullForPower)
        XCTAssertEqual(Mode.regional.resolved(for: .hongKong), .pullForPower)
        XCTAssertEqual(Mode.regional.resolved(for: .finland), .pushForPower)
    }

    func testAChosenDirectionIsTheSameInEveryRegion() {
        for region in [Map3DStreetRegion.taiwan, .japan, .hongKong, .finland] {
            XCTAssertEqual(Mode.pullForPower.resolved(for: region), .pullForPower)
            XCTAssertEqual(Mode.pushForPower.resolved(for: region), .pushForPower)
        }
    }

    /// The real maps' own places, and a map with no place under it.
    @MainActor
    func testASessionsRegionIsItsMaps() throws {
        func direction(_ latitude: Double, _ longitude: Double) throws -> Direction {
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
            return Mode.regional.resolved(for: Map3DRegionLook(anchor: anchor).streets)
        }
        XCTAssertEqual(try direction(25.0478, 121.5170), .pullForPower, "Taipei")
        XCTAssertEqual(try direction(33.5902, 130.4206), .pullForPower, "Hakata")
        XCTAssertEqual(try direction(34.7025, 135.4959), .pullForPower, "Osaka")
        XCTAssertEqual(try direction(22.2819, 114.1583), .pullForPower, "Hong Kong")
        XCTAssertEqual(try direction(66.4979, 25.7060), .pushForPower, "Rovaniemi")

        let blank = GameSession(world: try GameWorld(
            bounds: WorldBounds(width: 4_096, height: 4_096), economy: GameEconomy(balance: 0, costs: testCosts)
        ))
        XCTAssertNil(blank.world.geoAnchor)
        XCTAssertEqual(blank.mapRegion, Map3DStreetRegion.taiwan)
        XCTAssertEqual(Mode.regional.resolved(for: blank.mapRegion), .pullForPower)
    }

    /// What `@AppStorage` keeps: a renamed case would lose the choice.
    func testTheChoiceIsKeptByItsName() {
        XCTAssertEqual(Mode.key, "manualDrive.leverDirection")
        XCTAssertEqual(Mode.allCases.map(\.rawValue), ["regional", "pullForPower", "pushForPower"])
    }

    // MARK: - The lever pulled for power

    func testTheEndsAndTheTicksTurnOver() {
        XCTAssertEqual(Lever.fraction(of: .emergency, direction: .pullForPower), 0, "the emergency brake is at the top")
        XCTAssertEqual(Lever.fraction(of: .fullPower, direction: .pullForPower), 1)
        XCTAssertEqual(Lever.fraction(of: .neutral, direction: .pullForPower), 8.0 / 13, accuracy: 1e-12)
        for notch in Notch.all {
            XCTAssertEqual(Lever.fraction(of: notch, direction: .pullForPower) + Lever.fraction(of: notch, direction: .pushForPower), 1, accuracy: 1e-12)
        }
        let pulled = Lever.ticks(direction: .pullForPower), pushed = Lever.ticks(direction: .pushForPower)
        XCTAssertEqual(pulled.map(\.mark), ["B7", "B6", "B5", "B4", "B3", "B2", "B1", "N", "P1", "P2", "P3", "P4", "P5"])
        XCTAssertEqual(pushed, pulled.reversed())
        // The handle stands on its own tick; on the emergency brake, at
        // the last brake notch's.
        for direction in Direction.allCases {
            let ticks = Lever.ticks(direction: direction)
            for notch in ticks {
                XCTAssertEqual(ticks[Lever.tick(of: notch, direction: direction)], notch)
            }
            XCTAssertEqual(ticks[Lever.tick(of: .emergency, direction: direction)], .fullBrake)
        }
        XCTAssertEqual(Lever.tick(of: .emergency, direction: .pullForPower), 0)
        XCTAssertEqual(Lever.tick(of: .emergency, direction: .pushForPower), 12)
    }

    func testPulledDownIsPowerAndPushedUpIsTheBrake() {
        func drag(_ start: Notch, _ notches: Double) -> Notch {
            Lever.notch(from: start, dragged: notches * step, direction: .pullForPower)
        }
        XCTAssertEqual(drag(.neutral, 0), .neutral)
        XCTAssertEqual(drag(.neutral, 0.49), .neutral, "less than half a notch: it stays")
        XCTAssertEqual(drag(.neutral, 0.51).mark, "P1")
        XCTAssertEqual(drag(.neutral, -0.51).mark, "B1")
        XCTAssertEqual(drag(.neutral, 3).mark, "P3")
        XCTAssertEqual(drag(.neutral, 5), .fullPower)
        XCTAssertEqual(drag(.neutral, 40), .fullPower, "no further than the end")
        XCTAssertEqual(drag(.neutral, -7), .fullBrake)
        XCTAssertEqual(drag(.neutral, -8), .emergency, "one notch past the last brake")
        XCTAssertEqual(drag(.neutral, -40), .emergency)
        XCTAssertEqual(drag(.fullBrake, -1), .emergency)
        XCTAssertEqual(drag(.emergency, 1), .fullBrake)
        XCTAssertEqual(Lever.notch(from: Notch(step: -2), dragged: .nan, direction: .pullForPower), Notch(step: -2))
    }

    /// Decision 1234's catch, from both sides, pulled for power.
    func testNeutralCatchesTheHandleTheOtherWayUp() {
        let power = Notch(step: 3), brake = Notch(step: -2)
        func drag(_ start: Notch, _ notches: Double) -> Notch {
            Lever.notch(from: start, dragged: notches * step, direction: .pullForPower)
        }
        // Pushed up out of the power.
        XCTAssertEqual(drag(power, -2.4).mark, "P1")
        XCTAssertEqual(drag(power, -3), .neutral)
        XCTAssertEqual(drag(power, -(3.5 + Lever.neutralCatch - 0.01)), .neutral, "caught")
        XCTAssertEqual(drag(power, -(3.5 + Lever.neutralCatch + 0.01)).mark, "B1", "pushed on, it goes into the brake")
        XCTAssertEqual(drag(power, -5.2).mark, "B2")
        // Pulled down out of the brake.
        XCTAssertEqual(drag(brake, 2), .neutral)
        XCTAssertEqual(drag(brake, 2.5 + Lever.neutralCatch - 0.01), .neutral)
        XCTAssertEqual(drag(brake, 2.5 + Lever.neutralCatch + 0.01).mark, "P1")
        // Within one side nothing is held.
        XCTAssertEqual(drag(brake, -0.6).mark, "B3")
        XCTAssertEqual(drag(power, 0.6).mark, "P4")
    }

    /// The same drag the other way ends on the same notch, from every notch.
    func testTheTwoDirectionsAreMirrored() {
        for start in Notch.all {
            for tenth in -140...140 {
                let dragged = Double(tenth) / 10 * step
                XCTAssertEqual(Lever.notch(from: start, dragged: dragged, direction: .pullForPower),
                               Lever.notch(from: start, dragged: -dragged, direction: .pushForPower), "\(start.mark) \(tenth)")
            }
        }
    }

    /// The handle goes the way the finger does.
    func testTheHandleFollowsTheFinger() {
        for direction in Direction.allCases {
            for start in Notch.all {
                let from = Lever.fraction(of: start, direction: direction)
                for end in Notch.all {
                    let to = Lever.fraction(of: end, direction: direction)
                    XCTAssertEqual(Lever.notch(from: start, dragged: to - from, direction: direction), end)
                }
            }
        }
    }

    // MARK: - The words and the screen

    func testTheHintSaysTheDirectionInUse() {
        XCTAssertTrue(ManualDrive.leverHint(direction: .pullForPower, in: .traditionalChinese).hasPrefix("下拉加速，上推煞車"))
        XCTAssertTrue(ManualDrive.leverHint(direction: .pushForPower, in: .traditionalChinese).hasPrefix("上推加速，下拉煞車"))
        XCTAssertTrue(ManualDrive.leverHint(direction: .pullForPower, in: .english).hasPrefix("Drag down for power and up for the brake"))
        XCTAssertTrue(ManualDrive.leverHint(direction: .pushForPower, in: .english).hasPrefix("Drag up for power and down for the brake"))
        XCTAssertTrue(ManualDrive.leverHint(direction: .pullForPower, in: .japanese).hasPrefix("下にドラッグで力行、上でブレーキ"))
        XCTAssertTrue(ManualDrive.leverHint(direction: .pushForPower, in: .japanese).hasPrefix("上にドラッグで力行、下でブレーキ"))
    }

    func testTheSettingIsWrittenInThreeLanguages() {
        for write in [Mode.settingTitle, Mode.settingFooter] + Mode.allCases.map({ mode in { mode.title(in: $0) } }) {
            let texts = [DisplayLanguage.english, .traditionalChinese, .japanese].map(write)
            XCTAssertEqual(Set(texts).count, 3, "\(texts)")
        }
    }

    /// Every part of the driving panel's lever takes the one direction, and
    /// the settings and the panel keep the one choice.
    func testThePanelAndTheSettingsAreHookedUp() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views")
        let panel = try String(contentsOf: views.appendingPathComponent("Map3D/Map3DDriveControls.swift"), encoding: .utf8)
        for part in ["directionMode.resolved(for: session.mapRegion)", "ManualDrive.Lever.ticks(direction: direction)",
                     "ManualDrive.Lever.tick(of: reading.notch, direction: direction)", "ManualDrive.leverHint(direction: direction, in: language)",
                     "@AppStorage(ManualDrive.LeverDirectionMode.key)"] {
            XCTAssertTrue(panel.contains(part), part)
        }
        for identifier in ["map3D.drive.power", "map3D.drive.brake", "map3D.drive.emergency", "map3D.drive.notch"] {
            XCTAssertEqual(panel.components(separatedBy: "\"\(identifier)\"").count - 1, 1, identifier)
        }
        // From the top down, pulled for power: the emergency brake's key
        // over the notch, the brake's half over the power's.
        XCTAssertLessThan(try offset(of: "emergencyKey(reading, waits", in: panel), try offset(of: "notchMark(reading, language", in: panel))
        XCTAssertLessThan(try offset(of: "brakeHalf(reading, waits", in: panel), try offset(of: "powerHalf(reading, waits", in: panel))
        let settings = try String(contentsOf: views.appendingPathComponent("SettingsView.swift"), encoding: .utf8)
        XCTAssertTrue(settings.contains("@AppStorage(ManualDrive.LeverDirectionMode.key)"))
        XCTAssertTrue(settings.contains("\"settings.leverDirection\""))
    }

    /// Where `call` first stands after a `case .pullForPower:`.
    private func offset(of call: String, in text: String) throws -> String.Index {
        let pulled = try XCTUnwrap(text.range(of: "case .pullForPower:"))
        return try XCTUnwrap(text.range(of: call, range: pulled.upperBound..<text.endIndex), call).lowerBound
    }
}
