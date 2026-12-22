import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1781 (REAL-LINE-PLATFORM-LENGTH-TRUE-SCALE): real-line platforms
/// match real-world car lengths across every train type (not only high-speed
/// sets), TRA trunk stations adopt measured lengths from `tra_platforms.json`
/// with inter-station and end-bound safety clamping, and passing loops expand
/// dynamically so platforms remain straight without encroaching on turnouts.
@MainActor
final class RealLinePlatformLengthTests: XCTestCase {
    private let metre = WorldCoordinate.unitsPerMetre

    func testAllTrainTypesMatchRealCarLengthsWhenEnabledAndKeepLegacyWhenDisabled() {
        let cases: [(cars: Int, type: TrainType?, realMetres: Double, legacyMetres: Double)] = [
            // TRA 8-car trunk (20 m) and 3-car branch (20 m)
            (8, nil, 160.0, 144.0),
            (3, nil, 64.0, 64.0),
            // TRA 12-car EMU3000 and 14-car Push-Pull (20.3 m)
            (12, .emu3000, Double(15_588) / 64.0, 208.0),
            (14, .pushPull, Double(18_186) / 64.0, 240.0),
            // High-speed rail (25 m)
            (6, .highSpeed, 150.0, 112.0),
            (8, .highSpeed, 200.0, 144.0),
            (12, .highSpeed, 300.0, 208.0),
            (16, .highSpeed, 400.0, 272.0),
            // Type A heavy metro (22 m): Kaohsiung 3-car, Taipei 6-car
            (3, .a, 66.0, 64.0),
            (6, .a, 132.0, 112.0),
            // Type B medium/commuter (19.5 m): Kansai 6/7/8/10/12-car, Circular/Airport 4-car
            (4, .b, 80.0, 80.0),
            (6, .b, 117.0, 112.0),
            (7, .b, 136.5, 128.0),
            (8, .b, 156.0, 144.0),
            (10, .b, 195.0, 176.0),
            (12, .b, 234.0, 208.0),
            // Short stock stays unchanged: LRT, Wenhu APM, monorail, Alishan
            (2, .c, 48.0, 48.0),
            (4, .apm, 80.0, 80.0),
            (4, .monorail, 80.0, 80.0),
            (4, .alishan, 80.0, 80.0),
        ]
        for entry in cases {
            let legacy = RealBranchLine.platformLength(cars: entry.cars, of: entry.type, real: false)
            XCTAssertEqual(
                Double(legacy) / Double(metre), entry.legacyMetres, accuracy: 0.01,
                "legacy \(entry.cars) cars of \(String(describing: entry.type))"
            )
            let real = RealBranchLine.platformLength(cars: entry.cars, of: entry.type, real: true)
            XCTAssertEqual(
                Double(real) / Double(metre), entry.realMetres, accuracy: 0.01,
                "real \(entry.cars) cars of \(String(describing: entry.type))"
            )
            // No train overhang in real-car-length worlds.
            let trainEndToEnd = Int64(entry.cars) * Train.carPitch(of: entry.type, real: true)
            XCTAssertGreaterThanOrEqual(
                real, trainEndToEnd,
                "platform must hold all \(entry.cars) cars of \(String(describing: entry.type))"
            )
        }
    }

    func testTRATrunkStationsUseMeasuredLengthsFromTRAPlatformsJSON() throws {
        let railways = try BundledRealData.railways()
        let stationData = try XCTUnwrap(railways.stationData, "tra_platforms.json must load")

        let pingtung = RealBranchLine(
            network: RealBranchLine.pingtungNetwork, english: "Pingtung Line", chinese: "屏東線",
            stops: PingtungLineSaleTests.stops
        )
        let emu3000Length = Int64(12) * Train.carPitch(of: .emu3000, real: true)
        let pushPullLength = Int64(14) * Train.carPitch(of: .pushPull, real: true)
        let local8Length = Int64(8) * Train.carPitch(of: nil, real: true)

        // Major Pingtung stations hold 12-car EMU3000 (Chaozhou >= 250 m; Kaohsiung/Xinzuoying/Pingtung/Fangliao >= 305 m).
        let chaozhou = pingtung.platformLength(at: "潮州", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(chaozhou, emu3000Length, "Chaozhou holds 12-car EMU3000")
        XCTAssertEqual(Double(chaozhou) / Double(metre), 257.4, accuracy: 2.0)

        let kaohsiung = pingtung.platformLength(at: "高雄", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(kaohsiung, pushPullLength, "Kaohsiung holds 14-car Push-Pull")
        XCTAssertEqual(Double(kaohsiung) / Double(metre), 377.9, accuracy: 2.0)

        let xinzuoying = pingtung.platformLength(at: "新左營", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(xinzuoying, pushPullLength, "Xinzuoying holds 14-car Push-Pull")
        XCTAssertEqual(Double(xinzuoying) / Double(metre), 379.6, accuracy: 2.0)

        let pingtungStation = pingtung.platformLength(at: "屏東", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(pingtungStation, pushPullLength, "Pingtung holds 14-car Push-Pull")
        XCTAssertEqual(Double(pingtungStation) / Double(metre), 309.6, accuracy: 2.0)

        let fangliao = pingtung.platformLength(at: "枋寮", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(fangliao, pushPullLength, "Fangliao holds 14-car Push-Pull")
        XCTAssertEqual(Double(fangliao) / Double(metre), 325.3, accuracy: 2.0)

        // Short OSM outliers on TRA trunks never drop below the 8-car train length (160 m).
        for stop in PingtungLineSaleTests.stops {
            let length = pingtung.platformLength(at: stop, real: true, stationData: stationData)
            XCTAssertGreaterThanOrEqual(length, local8Length, "\(stop) must hold 8-car local without overhang")
            let legacy = pingtung.platformLength(at: stop, real: false, stationData: stationData)
            XCTAssertEqual(legacy, 9 * Train.carLength, "\(stop) legacy mode unchanged")
        }

        // Eastern trunk major hubs (Hualien, Taitung, Ruifang, Yilan, Luodong) & missing entry fallback (Xinma).
        let northLink = RealBranchLine(
            network: RealBranchLine.northLinkNetwork, english: "North-Link Line", chinese: "北迴線",
            stops: ["蘇澳新", "花蓮"]
        )
        let hualien = northLink.platformLength(at: "花蓮", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(hualien, pushPullLength)
        XCTAssertEqual(Double(hualien) / Double(metre), 332.3, accuracy: 2.0)

        let taitungLine = RealBranchLine(
            network: RealBranchLine.taitungNetwork, english: "Taitung Line", chinese: "臺東線",
            stops: ["臺東", "花蓮"]
        )
        let taitung = taitungLine.platformLength(at: "臺東", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(taitung, pushPullLength)
        XCTAssertEqual(Double(taitung) / Double(metre), 315.1, accuracy: 2.0)

        let yilan = RealBranchLine(
            network: RealBranchLine.yilanNetwork, english: "Yilan Line", chinese: "宜蘭線",
            stops: YilanLineSaleTests.stops
        )
        let xinma = yilan.platformLength(at: "新馬", real: true, stationData: stationData)
        XCTAssertGreaterThanOrEqual(xinma, local8Length, "Xinma falls back cleanly above 8-car length")

        // Short 3-car TRA branch lines keep 64 m (do not absorb co-located 373–391 m HSR platforms).
        let liujia = RealBranchLine(network: "LIUJIA", english: "Liujia Line", chinese: "六家線", stops: ["竹中", "六家"])
        XCTAssertEqual(liujia.platformLength(at: "六家", real: true, stationData: stationData), 4 * Train.carLength)
        let shalun = RealBranchLine(network: "SHALUN", english: "Shalun Line", chinese: "沙崙線", stops: ["中洲", "長榮大學", "沙崙"])
        XCTAssertEqual(shalun.platformLength(at: "沙崙", real: true, stationData: stationData), 4 * Train.carLength)
    }

    func testClampedPlatformLengthsPreventAdjacentOverlapAndPreserveTrainFloor() {
        let m = Double(metre)
        let base = 160 * metre
        let longTarget = 380 * metre
        let traLine = RealBranchLine(
            network: RealBranchLine.pingtungNetwork, english: "Pingtung Line", chinese: "屏東線",
            stops: ["A", "B", "C"]
        )
        func layout(_ index: Int, _ half: Double) -> RealLineLayout {
            traLine.stationLayout.holding(half: half).ends(of: traLine, at: traLine.stops[index])
        }

        // Case 1: Tight 520 m spacing between two 380 m platforms with 160 m clearance.
        let tight = RealLineAcquisition.clampedPlatformLengths(
            along: [500 * m, 1_020 * m],
            pathLength: 2_000 * m,
            baseLengths: [base, base],
            targetLengths: [longTarget, longTarget],
            deepestLevels: [0, 0],
            openEnds: [0, 0],
            leavingFirst: false,
            clearances: [160 * m],
            layoutForHalf: layout
        )
        XCTAssertGreaterThanOrEqual(tight[0], base)
        XCTAssertGreaterThanOrEqual(tight[1], base)
        let reach0 = Double(tight[0]) / 2 + RealWorldDemo.platformMargin
        let reach1 = Double(tight[1]) / 2 + RealWorldDemo.platformMargin
        XCTAssertLessThanOrEqual(reach0 + reach1 + 160 * m, 520 * m + 1.0, "clamped platforms stay clear of each other and turnout clearance")

        // Case 2: End station near path start (only 240 m to path start with 1-level loop overhead 91 m).
        let nearEnd = RealLineAcquisition.clampedPlatformLengths(
            along: [240 * m, 2_000 * m],
            pathLength: 3_000 * m,
            baseLengths: [base, base],
            targetLengths: [longTarget, longTarget],
            deepestLevels: [1, 1],
            openEnds: [0, 0],
            leavingFirst: false,
            clearances: [160 * m],
            layoutForHalf: layout
        )
        XCTAssertGreaterThanOrEqual(nearEnd[0], base)
        XCTAssertLessThan(nearEnd[0], longTarget, "clamped near start boundary")
        XCTAssertLessThanOrEqual(layout(0, Double(nearEnd[0]) / 2).reach(level: 1), 240 * m)
        XCTAssertEqual(nearEnd[1], longTarget, "unconstrained neighbour keeps full real length")

        // Case 3: Ample spacing preserves full target lengths unmodified.
        let ample = RealLineAcquisition.clampedPlatformLengths(
            along: [600 * m, 3_000 * m],
            pathLength: 4_000 * m,
            baseLengths: [base, base],
            targetLengths: [longTarget, 258 * metre],
            deepestLevels: [1, 2],
            openEnds: [0, 0],
            leavingFirst: false,
            clearances: [160 * m],
            layoutForHalf: layout
        )
        XCTAssertEqual(ample, [longTarget, 258 * metre])
    }

    func testPingtungLineAcquiredPlatformsMatchRealScaleAndLoopsStayStraight() throws {
        let session = try YilanLineSaleTests.game(at: 22.66, 120.49)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == RealBranchLine.pingtungLine })
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let line = try XCTUnwrap(world.acquisition(of: RealBranchLine.pingtungLine)?.line.flatMap { world.line(id: $0) })
        let local8Length = Int64(8) * Train.carPitch(of: nil, real: true)
        let emu3000Length = Int64(12) * Train.carPitch(of: .emu3000, real: true)

        let expectedMinMetres: [String: Double] = [
            "新左營": 375.0,
            "高雄": 374.0,
            "鳳山": 304.0,
            "屏東": 306.0,
            "潮州": 254.0,
            "枋寮": 322.0,
        ]
        for stationID in line.stops {
            let station = try XCTUnwrap(world.station(id: stationID))
            let platforms = world.network.platforms(of: stationID)
            XCTAssertFalse(platforms.isEmpty, station.name)
            for platform in platforms {
                let length = platform.end - platform.start
                XCTAssertGreaterThanOrEqual(length, local8Length, "\(station.name) platform \(Double(length) / Double(metre)) m < 160 m")
                if let minMetres = expectedMinMetres[station.name] {
                    XCTAssertGreaterThanOrEqual(
                        Double(length) / Double(metre), minMetres,
                        "\(station.name) real platform length should be >= \(minMetres) m"
                    )
                }
                if station.name == "潮州" || station.name == "高雄" || station.name == "新左營" || station.name == "屏東" {
                    XCTAssertGreaterThanOrEqual(length, emu3000Length, "\(station.name) must hold a 12-car EMU3000")
                }
            }
            if ["新左營", "高雄", "屏東", "潮州", "枋寮"].contains(station.name) {
                let offsets = LoopsStraightBesidePlatformsTests.offsets(of: stationID, in: world)
                for offset in offsets {
                    XCTAssertLessThanOrEqual(
                        offset.spread, 1.5,
                        "\(station.name): track \(offset.middle) m out strays \(offset.spread) m"
                    )
                }
            }
        }
    }

    /// Decision 1818 (L2-05): non-finite, non-positive or > 2,000 m platform
    /// lengths in `tra_platforms.json` (`estLenByTier` or station endpoint
    /// pairs) safely fall back to the default without trapping on `Int64(...)`.
    func testOutOfRangeAndNonFinitePlatformLengthsSafelyFallBackWithoutCrashing() throws {
        let base = 160 * metre

        // Direct Double -> Int64 conversion guard boundaries.
        for bad in [Double.nan, .infinity, -.infinity, -50.0, 0.0, 2_000.01, 1e30, 1e300] {
            XCTAssertFalse(RealStationData.isValidPlatformLengthMetres(bad), "\(bad)")
            XCTAssertEqual(RealBranchLine.measuredPlatformLengthUnits(metres: bad, base: base), base, "\(bad)")
        }
        XCTAssertTrue(RealStationData.isValidPlatformLengthMetres(2_000.0))
        XCTAssertEqual(RealBranchLine.measuredPlatformLengthUnits(metres: 2_000.0, base: base), 2_000 * metre)
        XCTAssertEqual(RealBranchLine.measuredPlatformLengthUnits(metres: 350.0, base: base), 350 * metre)
        XCTAssertEqual(RealBranchLine.measuredPlatformLengthUnits(metres: 80.0, base: base), base, "never shorter than base")

        // End-to-end JSON decode + RealBranchLine.platformLength(at:real:stationData:) resilience.
        let classesJSON = #"{"極大估算":"特等","負數估算":"一等","正常估算":"二等","超長月台":"三等","零長月台":"簡易","越界座標":"簡易","合法邊界":"特等"}"#
        let platformsJSON = """
        {
          "estLenByTier": [1e300, -100, 307, 0, 2000.5],
          "stations": {
            "超長月台": [[25.0, 121.5], [25.05, 121.5]],
            "零長月台": [[25.0, 121.5], [25.0, 121.5]],
            "越界座標": [[95.0, 121.5], [95.001, 121.5]],
            "合法邊界": [[25.0, 121.5], [25.003, 121.5]]
          },
          "derived": {
            "超長推導": [[22.6, 120.3], [22.7, 120.3]]
          }
        }
        """
        let data = try RealStationData(
            classes: Data(classesJSON.utf8),
            infos: Data("{}".utf8),
            codes: Data("{}".utf8),
            platforms: Data(platformsJSON.utf8),
            sections: Data(#"{"pairs":{}}"#.utf8)
        )

        // Invalid tiers return nil while valid tier indices remain aligned.
        XCTAssertNil(data.estimatedPlatformLength(forTier: 0))
        XCTAssertNil(data.estimatedPlatformLength(forTier: 1))
        XCTAssertEqual(data.estimatedPlatformLength(forTier: 2), 307)
        XCTAssertNil(data.estimatedPlatformLength(forTier: 3))
        XCTAssertNil(data.estimatedPlatformLength(forTier: 4))

        // Invalid station platforms are dropped on decode; valid one is kept.
        XCTAssertNil(data.platform(forStation: "超長月台"))
        XCTAssertNil(data.platform(forStation: "零長月台"))
        XCTAssertNil(data.platform(forStation: "越界座標"))
        XCTAssertNil(data.platform(forStation: "超長推導"))
        let valid = try XCTUnwrap(data.platform(forStation: "合法邊界"))
        XCTAssertGreaterThan(valid.lengthMetres, 300)
        XCTAssertLessThan(valid.lengthMetres, 360)

        let trunk = RealBranchLine(
            network: RealBranchLine.pingtungNetwork, english: "Pingtung Line", chinese: "屏東線",
            stops: ["極大估算", "負數估算", "正常估算", "超長月台", "零長月台", "越界座標", "合法邊界"]
        )
        let defaultLength = trunk.platformLength(real: true)
        XCTAssertEqual(trunk.platformLength(at: "極大估算", real: true, stationData: data), defaultLength)
        XCTAssertEqual(trunk.platformLength(at: "負數估算", real: true, stationData: data), defaultLength)
        XCTAssertEqual(trunk.platformLength(at: "正常估算", real: true, stationData: data), 307 * metre)
        XCTAssertEqual(trunk.platformLength(at: "超長月台", real: true, stationData: data), defaultLength)
        XCTAssertEqual(trunk.platformLength(at: "零長月台", real: true, stationData: data), defaultLength)
        XCTAssertEqual(trunk.platformLength(at: "越界座標", real: true, stationData: data), defaultLength)
        XCTAssertGreaterThan(trunk.platformLength(at: "合法邊界", real: true, stationData: data), defaultLength)
    }
}
