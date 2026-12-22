import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1756: the placement audit's counts on Kansai's map, which
/// ``Map3DPlacementAuditTests/Country`` does not hold (its `japan` is
/// Fukuoka's map). The same measures, as
/// ``Map3DPlacementAuditTests/count(_:start:scope:owned:counted:last:part:)``
/// takes them: R3 and R4 over every line bought, R1 and R2 at every
/// station with a platform on the ground, D1 to D13 in the squares of
/// ``regions``. It only counts and prints until
/// ``Map3DPlacementAuditBaseline/wholeKansai`` has numbers to hold it to,
/// since no night runs it.
///
///     PLACEMENT_AUDIT_KANSAI=1 swift test --skip-build --filter Map3DPlacementAuditKansaiTests
///
/// `PLACEMENT_AUDIT_KANSAI=grades` stops after R3 and R4 (some minutes
/// instead of three quarters of an hour). `PLACEMENT_AUDIT_LOG=<path>`
/// keeps the lines as they are said.
@MainActor
final class Map3DPlacementAuditKansaiTests: XCTestCase {
    typealias Audit = Map3DPlacementAuditTests

    /// Squares 1.1 km across, as the audit's, round Kansai's busiest
    /// crossings of road, viaduct and track.
    static let regions: [Audit.Region] = [
        Audit.Region(country: .japan, name: "大阪站／梅田／阪神高速", latitude: 34.7025, longitude: 135.4959),
        Audit.Region(country: .japan, name: "新大阪站／新御堂筋", latitude: 34.7335, longitude: 135.5002),
        Audit.Region(country: .japan, name: "難波／湊町／阪神高速", latitude: 34.6660, longitude: 135.5010),
        Audit.Region(country: .japan, name: "天王寺／阿倍野", latitude: 34.6466, longitude: 135.5140),
        Audit.Region(country: .japan, name: "京都站／堀川通", latitude: 34.9858, longitude: 135.7588),
        Audit.Region(country: .japan, name: "神戶三宮／山手坡道", latitude: 34.6947, longitude: 135.1950),
        Audit.Region(country: .japan, name: "臨空城／關西機場聯絡橋", latitude: 34.4106, longitude: 135.2987),
    ]

    /// The places a game on Kansai's map begins round (Osaka, Kyoto,
    /// Kobe, Nara, Otsu, Wakayama).
    static let starts = 0..<6

    func testRegionsLieOnKansaisMap() throws {
        let ground = try KansaiRailwaysTests.ground()
        let world = GameWorld.newOverseasGame(ground, balance: Money(1))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        XCTAssertEqual(Set(Self.regions.map(\.name)).count, Self.regions.count)
        for region in Self.regions {
            let at = frame.worldPosition(latitude: region.latitude, longitude: region.longitude)
            XCTAssertTrue(at.x >= 0 && at.x <= Double(world.bounds.width) && at.y >= 0 && at.y <= Double(world.bounds.height), region.name)
        }
    }

    func testReport() throws {
        guard ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_KANSAI"] != nil else {
            throw XCTSkip("PLACEMENT_AUDIT_KANSAI=1 counts Kansai's map")
        }
        var totals: [String: Int] = [:]
        var owned: Set<String> = [], counted: Set<String> = [], seenStations: Set<String> = []
        let tiles = try Audit.tiles()
        for start in Self.starts {
            let session = try KansaiRailwaysTests.kansai(start: start, balance: Money(10_000_000_000_000), rules: .realistic)
            var grades: [String: Double] = [:]
            var refused: Set<String> = []
            while let bundle = session.realLineBundles.first(where: { bundle in
                !refused.contains(bundle.lines[0].id) && !bundle.lines.contains { owned.contains($0.id) }
            }) {
                if session.acquireRealLines(session.realLineBundleOffer(for: bundle)) {
                    for line in bundle.lines { grades[line.id] = line.rulingGrade }
                } else {
                    refused.insert(bundle.lines[0].id)
                    Audit.say("PLACEMENT-AUDIT kansai \(start) not bought: \(bundle.lines.map { $0.id }) \(session.message?.text ?? "")\n")
                }
            }
            Audit.say("PLACEMENT-AUDIT kansai \(start) bought \(grades.keys.sorted().joined(separator: " "))\n")
            owned.formUnion(grades.keys)
            guard !grades.isEmpty || start == Self.starts.last else { continue }
            let world = session.world
            let snapshot = world.railwaySnapshot()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let whole = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world,
                                           heights: session.heights)
            totals["R3", default: 0] += Audit.zeroGround(snapshot, world: world, builder: whole)
            let steep = Audit.overGrade(world: world, snapshot: snapshot, grades: grades)
            totals["R4", default: 0] += steep.count
            if !steep.isEmpty { Audit.say("PLACEMENT-AUDIT kansai \(start) R4: \(steep.joined(separator: ", "))\n") }
            // Which lines' edges they are (an edge two lines share names both).
            var steepOf: [String: Int] = [:]
            for acquisition in world.acquisitions where acquisition.kind == .railway {
                let own = Set((acquisition.track ?? []).map { "edge \($0) " })
                let number = steep.filter { text in own.contains { text.hasPrefix($0) } }.count
                if number > 0 { steepOf[acquisition.realLine] = number }
            }
            if !steepOf.isEmpty { Audit.say("PLACEMENT-AUDIT kansai \(start) R4 by line: \(steepOf.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))\n") }
            if ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_KANSAI"] == "grades" { continue }
            let platformed = Set(snapshot.platforms.filter { $0.structure == .surface }.map(\.platform.station))
            var named: [String] = []
            let began = Date()
            var measured = 0
            for station in world.stations where platformed.contains(station.id) {
                // A station two starts' games both lay counts once.
                guard seenStations.insert("\(station.name) \(station.point.x) \(station.point.y)").inserted else { continue }
                measured += 1
                let found = Audit.platforms(of: station.id, at: station.point, world: world, session: session, snapshot: snapshot)
                if found.floating { totals["R1", default: 0] += 1 }
                if found.buried { totals["R2", default: 0] += 1 }
                if found.floating || found.buried { named.append("\(station.name)\(found.floating ? " R1" : "")\(found.buried ? " R2" : "")") }
            }
            Audit.say("PLACEMENT-AUDIT kansai \(start) platforms \(measured) in \(String(format: "%.0f", Date().timeIntervalSince(began))) s\n")
            if !named.isEmpty { Audit.say("PLACEMENT-AUDIT kansai \(start) platforms: \(named.joined(separator: ", "))\n") }
            for region in Self.regions where !counted.contains(region.name) {
                let at = frame.worldPosition(latitude: region.latitude, longitude: region.longitude)
                let reach = Audit.half * Double(WorldCoordinate.unitsPerMetre)
                let tracked = snapshot.edges.contains { $0.geometry.points.contains { abs(Double($0.x) - at.x) <= reach && abs(Double($0.y) - at.y) <= reach } }
                guard tracked || start == Self.starts.last else { continue }
                counted.insert(region.name)
                var found = Audit.roads(in: region, world: world, session: session, snapshot: snapshot, frame: frame, tiles: tiles)
                found["R1"] = nil; found["R2"] = nil
                Audit.say("PLACEMENT-AUDIT kansai \(region.name): \(found.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))\n")
                for (category, number) in found { totals[category, default: 0] += number }
            }
        }
        for category in Map3DPlacementAuditBaseline.counted {
            Audit.say("PLACEMENT-AUDIT kansai \(category): \(totals[category] ?? 0)\n")
            if let baseline = Map3DPlacementAuditBaseline.wholeKansai?.byCategory[category] { XCTAssertEqual(totals[category] ?? 0, baseline, category) }
        }
    }
}
