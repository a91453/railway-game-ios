@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1047 (FUSE-BUY-CARD-FIT): the showroom's card says which kind
/// of line a type suits, and on the line it is chosen for how many riders a
/// day pay for one of its trains.
@MainActor
final class TrainLineFitTests: XCTestCase {
    private static let line = LineID(rawValue: 1)

    /// Every built-in type's kind of line, by its code: a new type lands
    /// here and is looked at.
    func testEveryTypeHasTheLineItSuits() {
        let expected: [String: TrainLineFit] = [
            "A": .busyMain, "B": .busyMain, "C": .busyMain, "L": .busyMain, "D": .busyMain,
            "APM": .quietBranch, "MAGLEV": .busyMain, "SKYRAIL": .quietBranch, "MONORAIL": .busyMain,
            "STEAM": .quietBranch, "HSR": .longDistance, "EMU3000": .longDistance, "EMU100": .longDistance,
            "E200CK": .longDistance, "E500CK": .longDistance, "R100CK": .longDistance, "R200CK": .longDistance,
            "HAIFENG": .sightseeing, "BLUE": .sightseeing, "SHANLAN": .sightseeing, "MINGRI": .sightseeing,
            "STAR": .sightseeing, "SUMMER": .sightseeing, "ALISHAN": .mountain,
            "TAROKO": .longDistance, "PUYUMA": .longDistance, "EMU800": .busyMain, "PUSHPULL": .longDistance,
            "DR3100": .longDistance, "DR1000": .quietBranch, "C381": .busyMain, "KEIKYU1000": .busyMain, "JREAST20": .busyMain,
        ]
        for type in TrainType.allCases {
            XCTAssertEqual(TrainLineFit(type), expected[type.rawValue], "\(type.rawValue)")
        }
        XCTAssertEqual(Set(TrainType.allCases.map(\.rawValue)), Set(expected.keys), "Every type is listed, and only they")
        XCTAssertEqual(TrainLineFit(nil), .busyMain, "The standard car: 320 a car, four doors")
    }

    /// Each kind says something of its own in each language, Japanese from
    /// its table, not the English.
    func testEachKindIsSaidInEveryLanguage() {
        for fit in TrainLineFit.allCases {
            let english = fit.text(in: .english)
            let chinese = fit.text(in: .traditionalChinese)
            let japanese = fit.text(in: .japanese)
            XCTAssertFalse(english.isEmpty)
            XCTAssertNotEqual(chinese, english, "\(fit)")
            XCTAssertNotEqual(japanese, english, "\(fit): Japanese has its sentence")
            XCTAssertFalse(fit.symbol.isEmpty)
        }
        XCTAssertEqual(Set(TrainLineFit.allCases.map { $0.text(in: .english) }).count, TrainLineFit.allCases.count)
        let riders = TrainLineFit.breakEvenText(1_200, in: .english)
        XCTAssertTrue(riders.contains("1,200"), riders)
        XCTAssertTrue(TrainLineFit.breakEvenText(1_200, in: .traditionalChinese).contains("1,200"))
        let japanese = TrainLineFit.breakEvenText(1_200, in: .japanese)
        XCTAssertNotEqual(japanese, riders)
        XCTAssertTrue(japanese.contains("1,200"), japanese)
    }

    /// The riders a day are the train's day's cost over the line's average
    /// fare, rounded up; a bigger train needs more of them.
    func testBreakEvenRidersAreTheDaysCostOverTheAverageFare() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        let fare = try XCTUnwrap(world.averageStopFare(onLine: Self.line))
        XCTAssertGreaterThan(fare, 0)
        let type = TrainType(rawValue: "EMU800")
        let four = try XCTUnwrap(world.breakEvenRiders(of: type, cars: 4, fare: fare))
        let daily = Double(world.dailyRunningCost(of: type, cars: 4).amount) / 100
        XCTAssertEqual(four, Int64((daily / fare).rounded(.up)))
        let eight = try XCTUnwrap(world.breakEvenRiders(of: type, cars: 8, fare: fare))
        XCTAssertGreaterThan(eight, four)
        XCTAssertNil(world.breakEvenRiders(of: type, cars: 4, fare: 0))
        XCTAssertNil(world.averageStopFare(onLine: LineID(rawValue: 99)))
    }
}
