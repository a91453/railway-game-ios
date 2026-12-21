import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1694: run only with `REAL_DEPOT_DUMP=<file.json>` and
/// `REAL_DEPOT_DUMP_SITE=<name>`: the line bought on its real map, and the
/// game's track within `REAL_DEPOT_DUMP_REACH` metres (1,500) of the depot
/// (or of `REAL_DEPOT_DUMP_AT=<lat,lon>`), each edge with its heights over
/// the sea and over the ground, its platforms and its stations, as
/// latitude and longitude; `tools/rail-depots/plot_real_depot.py` draws it
/// over the real tracks `extract_real_depot_tracks.py` read. A name of
/// ``RealDepotOSMAlignmentTests/sites`` is laid on its real tracks; one of
/// ``asLaidNow`` (and any name with `REAL_DEPOT_DUMP_NOW=1`) as the game
/// lays it today, to see how far a depot not yet moved is from the real one.
@MainActor
final class RealDepotTrackDumpTests: XCTestCase {
    /// Depots still laid as yards of the game's own, to compare with
    /// their real tracks.
    static let asLaidNow: [String: (site: RealLineDepotSite, game: @MainActor () throws -> GameSession, lines: [String])] = [
        "chaozhou": (RealLineDepotSite.chaozhou, { try YilanLineSaleTests.game(at: 22.66, 120.49) }, [RealBranchLine.pingtungLine]),
        "fangliao": (RealLineDepotSite.fangliao, { try SouthLinkLineSaleTests.game() }, [RealBranchLine.southLinkLine]),
        "ankeng": (RealLineDepotSite.ankeng, { try RealLineAcquisitionTests.game(round: "ntalrt:K", side: 1 << 21, heights: true) }, ["ntalrt:K"]),
        "danhai": (RealLineDepotSite.danhai, { try RealLineAcquisitionTests.game(round: "ntdlrt:V", side: 1 << 21, heights: true) }, ["ntdlrt:V"]),
        "kikugaoka": (RealLineDepotSite.kikugaoka, { try KitakyushuMonorailSaleTests.kokuraSession() }, [KitakyushuMonorailSaleTests.id]),
        "ishiyagawa": (RealLineDepotSite.ishiyagawa, { try KansaiRailwaysTests.kansai(rules: .realistic) }, KansaiWave2AHanshinKintetsuTests.ids),
        // Decision 1767: Taitung's and Hualien's, and Tomiai's lead.
        "taitung": (
            RealLineDepotSite.taitung,
            { try RealLineAcquisitionTests.game(round: "臺東線", balance: Money(1_000_000_000_000), side: 1 << 24, heights: true) }, [RealBranchLine.taitungLine]
        ),
        "hualien": (
            RealLineDepotSite.hualien,
            { try RealLineAcquisitionTests.game(round: "北迴線", balance: Money(1_000_000_000_000), side: 1 << 23, heights: true) }, [RealBranchLine.northLinkLine]
        ),
        "tomiai": (RealLineDepotSite.tomiai, { try TimetableCheckupAllBoughtTests.fukuoka(rules: .realistic) }, ["kyushushinkansen:KS"]),
    ]

    func testDumpTheDepotTrack() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["REAL_DEPOT_DUMP"], let name = environment["REAL_DEPOT_DUMP_SITE"] else {
            throw XCTSkip("REAL_DEPOT_DUMP=<file.json> REAL_DEPOT_DUMP_SITE=<site> writes the track round a depot")
        }
        let bought: RealDepotOSMAlignmentTests.Bought
        if environment["REAL_DEPOT_DUMP_NOW"] == nil, RealDepotOSMAlignmentTests.sites[name] != nil {
            bought = try RealDepotOSMAlignmentTests.bought(name)
        } else {
            bought = try RealDepotOSMAlignmentTests.bought(try XCTUnwrap(Self.asLaidNow[name], "\(name) is not one of \(Self.asLaidNow.keys.sorted())"), onRealTracks: false)
        }
        let reach = environment["REAL_DEPOT_DUMP_REACH"].flatMap(Double.init) ?? 1_500
        let at = environment["REAL_DEPOT_DUMP_AT"].map { $0.split(separator: ",").compactMap { Double($0) } }
        let dump = RealDepotOSMAlignmentTests.dump(bought, reach: reach, at: at.flatMap { $0.count == 2 ? ($0[0], $0[1]) : nil })
        let data = try JSONSerialization.data(withJSONObject: dump, options: [.sortedKeys])
        try data.write(to: URL(fileURLWithPath: path))
    }
}
