import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): verifies the Kyushu Shinkansen
/// south extension (Shin-Yatsushiro, Shin-Minamata, Izumi, Sendai,
/// Kagoshima-Chuo), retirement of the temporary split `KS2` line and temporary
/// Kumamoto yard, multi-tier service (Mizuho / Sakura / Tsubame + Sendai
/// Tsubame 301), 260 km/h speed limit, and 2025-04-01 official JR Kyushu fares.
@MainActor
final class KyushuShinkansenSouthTests: XCTestCase {
    static let id = KyushuShinkansenTests.id
    static let southStops = ["新八代", "新水俁", "出水", "川內", "鹿兒島中央"]

    /// Decision 1082 retired the temporary `KS2` split line and the temporary
    /// Kumamoto yard (`熊本車輛基地`), unifying Hakata–Kagoshima-Chuo under `KS`
    /// with only the two real facilities: Kumamoto General Depot (Tomiai) and
    /// Sendai Sidings.
    func testTemporarySplitAndKumamotoYardAreRetired() throws {
        let railways = try FukuokaRailwaysTests.railways()
        // KS-OLD-SAVE-SOUTH: `KS2`'s runs stay only for a game on the map
        // laid before decision 1070 (`KyushuShinkansenOldMapTests`); on
        // today's map it is not sold.
        XCTAssertEqual(RealBranchLine.soldOnlyWhereShort["kyushushinkansen:KS2"], KyushuShinkansenTests.id, "KS2 retired into unified KS")
        XCTAssertTrue(railways.lines.filter { $0.lineKey == "kyushushinkansen|KS2" }.isEmpty)
        let sites = RealLineDepotSite.sites(of: KyushuShinkansenTests.id)
        // Decision 1279 added the Hakata General Depot, a real facility too,
        // for the sets that stay overnight at Hakata.
        XCTAssertEqual(sites.map(\.chinese), ["熊本綜合車輛所", "川內留置線", "博多綜合車輛所"])
        XCTAssertFalse(sites.contains { $0.chinese == "熊本車輛基地" }, "temporary Kumamoto yard removed")
        XCTAssertEqual(sites[0].beyond, nil)
        XCTAssertEqual(sites[1].stablesFor, "鹿兒島中央")
        XCTAssertEqual(sites[2].stablesFor, "博多")
    }

    /// The 108 daily runs cover all three real service tiers (Mizuho nonstop &
    /// Kurume/Sendai, Sakura rapid & standard & north-short, Tsubame full &
    /// north-short & south-short & Sendai Tsubame 301), and Kyushu Shinkansen
    /// uses 260 km/h while Sanyo Shinkansen keeps 300 km/h.
    func testServiceTiersAndSpeed() throws {
        let railways = try FukuokaRailwaysTests.railways()
        let runs = try XCTUnwrap(railways.metroRuns[Self.id])
        let real = runs.runs.filter { !$0.positioning }
        XCTAssertEqual(real.count, 108)

        let mizuhoNonstop = real.filter { $0.calls.count == 12 && $0.passes.count == 9 }
        let mizuhoKS = real.filter { $0.calls.count == 12 && $0.passes.count == 7 }
        let sakuraRapid = real.filter { $0.calls.count == 12 && $0.passes.count == 6 }
        let sakuraStd = real.filter { $0.calls.count == 12 && $0.passes.count == 3 }
        let sakuraKM = real.filter { $0.calls.count == 7 && $0.passes.count == 3 }
        let tsubameFull = real.filter { $0.calls.count == 12 && $0.passes.isEmpty }
        let tsubameKM = real.filter { $0.calls.count == 7 && $0.passes.isEmpty }
        let tsubameSO = real.filter { $0.calls.count == 6 && $0.passes.isEmpty }
        let tsubameSD = real.filter { $0.calls.count == 2 && $0.passes.isEmpty }

        XCTAssertEqual(mizuhoNonstop.count, 12, "6 Mizuho nonstop pairs")
        XCTAssertEqual(mizuhoKS.count, 4, "2 Mizuho Kurume/Sendai pairs")
        XCTAssertEqual(sakuraRapid.count, 12, "6 Sakura rapid pairs")
        XCTAssertEqual(sakuraStd.count, 32, "16 Sakura standard pairs")
        XCTAssertEqual(sakuraKM.count, 2, "1 Sakura Hakata–Kumamoto pair")
        XCTAssertEqual(tsubameFull.count, 12, "6 Tsubame full-line pairs")
        XCTAssertEqual(tsubameKM.count, 26, "13 Tsubame Hakata–Kumamoto pairs")
        XCTAssertEqual(tsubameSO.count, 6, "3 Tsubame Kumamoto–Kagoshima-Chuo pairs")
        XCTAssertEqual(tsubameSD.count, 2, "1 Tsubame Sendai–Kagoshima-Chuo pair (Tsubame 301)")
        XCTAssertEqual(
            mizuhoNonstop.count + mizuhoKS.count + sakuraRapid.count + sakuraStd.count + sakuraKM.count
                + tsubameFull.count + tsubameKM.count + tsubameSO.count + tsubameSD.count,
            108
        )

        let kyushuPerf = RealBranchLine.highSpeedPerformance(system: "kyushushinkansen")
        let sanyoPerf = RealBranchLine.highSpeedPerformance(system: "sanyoshinkansen")
        XCTAssertEqual(kyushuPerf.topSpeed, 260)
        XCTAssertEqual(sanyoPerf.topSpeed, 300)
        XCTAssertTrue(kyushuPerf.isHighSpeed)
        XCTAssertTrue(sanyoPerf.isHighSpeed)
    }

    /// Official 2025-04-01 JR Kyushu unreserved fares and operating distances
    /// (288.9 km Hakata–Kagoshima-Chuo, 256.8 km real).
    func testOfficialFaresAndOperatingDistance() throws {
        XCTAssertEqual(KyushuShinkansenFares.stations.count, 12)
        XCTAssertEqual(Double(KyushuShinkansenFares.stations.last?.operatingTenthsKm ?? 0) / 10.0, 288.9, accuracy: 0.05)
        XCTAssertEqual(Double(KyushuShinkansenFares.stations.last?.realTenthsKm ?? 0) / 10.0, 256.8, accuracy: 0.05)

        // All 23 official 2025-04-01 unreserved JPY fares from research pack `data/kyushu_shinkansen.json`.
        let expectedJpy: [(String, String, Int64)] = [
            ("博多", "新鳥栖", 1_530),
            ("博多", "久留米", 1_740),
            ("博多", "筑後船小屋", 2_690),
            ("博多", "新大牟田", 3_520),
            ("博多", "新玉名", 4_140),
            ("博多", "熊本", 5_310),
            ("博多", "新八代", 6_190),
            ("博多", "新水俁", 7_880),
            ("博多", "出水", 8_940),
            ("博多", "川內", 9_820),
            ("博多", "鹿兒島中央", 11_420),
            ("熊本", "新八代", 1_630),
            ("熊本", "新水俁", 3_740),
            ("熊本", "出水", 4_140),
            ("熊本", "川內", 5_750),
            ("熊本", "鹿兒島中央", 7_440),
            ("新八代", "川內", 4_140),
            ("新八代", "鹿兒島中央", 5_750),
            ("新水俁", "川內", 2_480),
            ("新水俁", "鹿兒島中央", 4_140),
            ("出水", "川內", 2_150),
            ("出水", "鹿兒島中央", 3_740),
            ("川內", "鹿兒島中央", 1_960),
        ]
        for (a, b, jpy) in expectedJpy {
            let i = try XCTUnwrap(KyushuShinkansenFares.stations.firstIndex { $0.chinese == a }, a)
            let j = try XCTUnwrap(KyushuShinkansenFares.stations.firstIndex { $0.chinese == b }, b)
            XCTAssertEqual(KyushuShinkansenFares.totalJPY(between: i, and: j), jpy, "\(a)-\(b)")
            XCTAssertEqual(KyushuShinkansenFares.totalJPY(between: j, and: i), jpy, "\(b)-\(a)")
            XCTAssertEqual(KyushuShinkansenFares.fare(between: a, and: b), KyushuShinkansenFares.money(fromJPY: jpy), "\(a)-\(b)")
        }
    }
}
