import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// PLACEMENT-AUDIT covers the original seventeen road and rail placement
/// categories plus D13 (decision 1439). It uses the scene's own data, each
/// country's lines all bought, the road audit's 21 regions built as the
/// scene builds them. The counts may not rise above
/// ``Map3DPlacementAuditBaseline/counts``, nor fall below it without the
/// same pull request lowering it, so that every fix shows and nothing
/// slips back.
///
/// What each count is (`R` the railway's, `D` the roads'):
/// - R1: a surface platform whose outer wall's foot stands more than
///   0.65 m over the open ground under its outer edge (stations). Since
///   the height plan's phase 3 the wall hangs to the ground, and the
///   foot is the wall's, not the fixed body's.
/// - R2: a surface platform whose outer edge's ground (a cutting's
///   floor where one is, and on the seam of two cuttings) is more than
///   0.05 m over its top (stations).
/// - R3: a 64 m cell under the track whose corner is at 0 m with no
///   water round that corner and a corner beside it over 20 m (cells).
/// - R4: a track edge steeper than its line's ruling grade (a depot's
///   lead: than the lead's 3 %; a flying junction onto another line's
///   track, decision 1281: than its ramp's 3.4 %) (edges).
/// - R5: a station or a stretch more than 3 m off OpenStreetMap: not
///   counted here (CI has no OpenStreetMap extract), the audit's number.
/// - D1: on a bridge, a rise over 12 m more than its class's grade × 12 m
///   + 0.5 m (stretches).
/// - D2: two road samples 2 m apart, not both on a bridge, more than 3 m
///   apart in height (stretches).
/// - D3: a viaduct's pier whose middle is inside a road's carriageway at
///   the road's own level (piers).
/// - D4: a road under a viaduct's girder, or under a road bridge's,
///   less than 4.6 m below it (crossings).
/// - D5: track lying in a road's carriageway (a street track, a level
///   crossing), off a viaduct and out of a tunnel, whose rails are more
///   than 0.05 m off the road's top there (stretches).
/// - D6: a platform's middle line, or a station's or a depot's building,
///   in a road's carriageway at its level (platforms and buildings).
/// - D7: a street light, utility pole, traffic or pedestrian signal or
///   bus stop whose foot is more than 0.10 m off the surface under it
///   (props): the highest carriageway or sidewalk the roads on the
///   ground draw there (a road raised clear overhead is not under it);
///   off every road, what the shared height layer says is drawn beside
///   a road (``Map3DScene/Builder/roadside(at:onDeck:)``: the ground,
///   as a lane has no sidewalk, or a plinth beside a filled road's
///   wall; decision 865's later note, STREET-FURNITURE-FOOT).
/// - D8: an arcade's parked scooters more than 0.10 m under the surface
///   there (rows).
/// - D9: a road tunnel's end with no portal, or with its portal more than
///   0.1 m off the road's bed (ends).
/// - D10: a road's bed more than 3 m over the ground, off a bridge
///   (stretches).
/// - D11: a road off a bridge steeper over 10 m than its class's grade
///   (stretches).
/// - D12: a road's width or lanes off OpenStreetMap: not counted here
///   (the base map keeps neither), the audit's number.
/// - D13: a railway pier, road bridge pier or ramp wall foot more than
///   0.10 m above the open ground at its final position (feet).
///
/// A stretch is a run of samples along one road (or track) breaking the
/// rule, so a long one counts once.
///
/// The source files whose changes move the counts, named so that a pull
/// request changing one runs this class (decision 1012,
/// `.github/scripts/affected-tests.py`): ``watchedSources``.
@MainActor
final class Map3DPlacementAuditTests: XCTestCase {
    enum Country: String, CaseIterable, Sendable {
        case taiwan, hongKong, japan, finland
    }

    struct Region: Sendable {
        let country: Country
        let name: String
        let latitude: Double
        let longitude: Double
        /// The place a new game on its map begins round (Fukuoka's map:
        /// 0 Fukuoka, 1 Saga, 2 Kumamoto, 3 Nagasaki), so that the sample
        /// plays that game: a game owns only the land round its start, and
        /// buys only the lines that reach it.
        var start = 0
    }

    /// The road audit's regions: each a square 1.1 km across round its
    /// middle (the audit's boxes).
    static let regions: [Region] = [
        Region(country: .taiwan, name: "內灣線竹東合興／台三線平交道", latitude: 24.7162, longitude: 121.1532),
        Region(country: .taiwan, name: "台中烏日／台74高架／高鐵", latitude: 24.1120, longitude: 120.6157),
        Region(country: .taiwan, name: "台北車站／市民高架／忠孝橋", latitude: 25.0478, longitude: 121.5168),
        Region(country: .taiwan, name: "國道一號林口坡／五楊高架", latitude: 25.0622, longitude: 121.3943),
        Region(country: .taiwan, name: "國道六號國姓高架橋／山區隧道", latitude: 23.9872, longitude: 120.7944),
        Region(country: .taiwan, name: "平溪線十分望古／山區平交道", latitude: 25.0410, longitude: 121.7757),
        Region(country: .taiwan, name: "木柵機廠／文湖線／國道三號隧道", latitude: 24.9970, longitude: 121.5764),
        Region(country: .taiwan, name: "淡海輕軌路面段／淡金路", latitude: 25.1824, longitude: 121.4459),
        Region(country: .taiwan, name: "高雄環狀輕軌共用路段／愛河", latitude: 22.6180, longitude: 120.2958),
        Region(country: .hongKong, name: "中環金鐘／半山陡坡／高架幹線", latitude: 22.2790, longitude: 114.1655),
        Region(country: .hongKong, name: "小蠔灣車廠／北大嶼山公路", latitude: 22.3042, longitude: 113.9813),
        Region(country: .hongKong, name: "青衣荔景／青馬大橋／長青隧道", latitude: 22.3527, longitude: 114.0971),
        Region(country: .hongKong, name: "黃竹坑車廠／南港島綫／香港仔隧道", latitude: 22.2479, longitude: 114.1685),
        Region(country: .japan, name: "佐賀／長崎本線平交道與幹道", latitude: 33.2642, longitude: 130.2989, start: 1),
        Region(country: .japan, name: "博多站／福岡都市高速／鹿兒島本線", latitude: 33.5900, longitude: 130.4204),
        Region(country: .japan, name: "天神／都市高速匝道／渡邊通", latitude: 33.5909, longitude: 130.3990),
        Region(country: .japan, name: "熊本市電共用路段／辛島町水道町", latitude: 32.8009, longitude: 130.7065, start: 2),
        Region(country: .japan, name: "熊本站／田崎橋／市電與新幹線", latitude: 32.7900, longitude: 130.6894, start: 2),
        Region(country: .japan, name: "長崎站／山坡道路與高架隧道口", latitude: 32.7526, longitude: 129.8715, start: 3),
        Region(country: .finland, name: "羅瓦涅米市中心／蠟燭橋／E75快速路", latitude: 66.5020, longitude: 25.7343),
        Region(country: .finland, name: "羅瓦涅米車站／VR平交道與巷弄", latitude: 66.4973, longitude: 25.7070),
    ]

    /// Half a region's side, metres.
    static let half: Double = 550

    /// What the counts read, for decision 1012's selection.
    static let watchedSources = [
        "Sources/GamePresentation/Map3DRoadBridge.swift",
        "Sources/GamePresentation/Map3DRoadBridgeBuilder.swift",
        "Sources/GamePresentation/Map3DRoadBridgePiers.swift",
        "Sources/GamePresentation/Map3DRoadOverpassControlPoints.swift",
        "Sources/GamePresentation/Map3DRoadOverpassControlPoints+HongKong.swift",
        "Sources/GamePresentation/Map3DRoadOverpassControlPoints+Kansai.swift",
        "Sources/GamePresentation/Map3DRoadOverpassControlPoints+Kyushu.swift",
        "Sources/GamePresentation/Map3DRoadOverpassControlPoints+Rovaniemi.swift",
        "Sources/GamePresentation/Map3DRoadBed.swift",
        "Sources/GamePresentation/StreetLevelGrid.swift",
        "Sources/GamePresentation/Map3DRoadGrade.swift",
        "Sources/GamePresentation/Map3DRoadSlope.swift",
        "Sources/GamePresentation/Map3DRoadTunnels.swift",
        "Sources/GamePresentation/Map3DRoadMarkings.swift",
        "Sources/GamePresentation/Map3DRealGround.swift",
        "Sources/GamePresentation/Map3DViaducts.swift",
        "Sources/GamePresentation/Map3DQuadTrackRender.swift",
        "Sources/GamePresentation/Map3DSurfaces.swift",
        "Sources/GamePresentation/Map3DScenePlatforms.swift",
        "Sources/GamePresentation/Map3DTrench.swift",
        "Sources/GamePresentation/Map3DTrackCover.swift",
        "Sources/GamePresentation/Map3DSceneTrack.swift",
        "Sources/GamePresentation/Map3DTramStreet.swift",
        "Sources/GamePresentation/Map3DTrackKinds.swift",
        "Sources/GamePresentation/Map3DFrontage.swift",
        "Sources/GamePresentation/Map3DStations.swift",
        "Sources/GamePresentation/Map3DSceneAssembly.swift",
        "Sources/GamePresentation/Map3DSceneGround.swift",
        "Sources/GamePresentation/Map3DLevelledGround.swift",
        "Sources/GamePresentation/RealLineAcquisition.swift",
        "Sources/GamePresentation/RealLineDepot.swift",
    ]

    // MARK: - The tests

    /// What one run counts: the regions, and in each country the lines
    /// bought (every one on sale when `nil`); with `stations`, every
    /// station's platforms each round its own (R1, R2), else only those
    /// the regions lay.
    struct Scope: Sendable {
        let regions: [String]
        let lines: [Country: Set<String>]?
        let stations: Bool
    }

    /// Each pull request's: two regions a country, the lines through them.
    static let sample = Scope(
        regions: ["國道一號林口坡／五楊高架", "淡海輕軌路面段／淡金路", "青衣荔景／青馬大橋／長青隧道", "黃竹坑車廠／南港島綫／香港仔隧道",
                  "熊本市電共用路段／辛島町水道町", "天神／都市高速匝道／渡邊通", "羅瓦涅米市中心／蠟燭橋／E75快速路", "羅瓦涅米車站／VR平交道與巷弄"],
        // Decision 1058: the Disneyland Resort Line and the Nanakuma Line
        // are sold by themselves; named so the sample is the lines it was.
        lines: [.taiwan: ["ntdlrt:V", "ntdlrt:VB"], .hongKong: ["hkmtr:AEL", "hkmtr:SIL", "hkmtr:DRL"],
                .japan: ["kumamotocity:A", "kumamotocity:B", "fksubway:K", "fksubway:N"], .finland: ["vr:KJA", "vr:MUL"]],
        stations: false
    )

    /// The nightly run's (`PLACEMENT_AUDIT=1`): every region, every line,
    /// every station.
    static let whole = Scope(regions: regions.map(\.name), lines: nil, stations: true)

    /// Each pull request's: ``sample`` against
    /// ``Map3DPlacementAuditBaseline/sample``.
    func testSampleHoldsItsBaseline() throws {
        try Self.check(Self.sample, baseline: Map3DPlacementAuditBaseline.sample, name: "sample")
    }

    /// A balanced shard of one country's whole placement audit
    /// (`PLACEMENT_AUDIT_PART=<index>/<total>`, 1-based).
    ///
    /// REVIEW-L46 P2-1 (`NIGHTLY-TAIWAN-AUDIT-TIMEOUT`): Taiwan's whole audit
    /// spends ~90% of its time in the per-station surface platform check
    /// (R1/R2) and ~8.5% in the road regions (D1–D11, D13). Splitting a country
    /// into `1/2` and `2/2` divides the surface stations across both shards
    /// weighted against the road regions (each region counts as
    /// ``regionStationWeight`` stations), while keeping R3, R4 and every road
    /// region intact in the last shard (`index == total`) so the whole-country
    /// baseline stays exact without splitting per-country baseline tables.
    struct AuditPart: Equatable, Sendable {
        let index: Int
        let total: Int

        /// Relative weight of one road region in surface-station equivalents
        /// (measured on Linux: ~88 s per region vs ~50 s per station).
        static let regionStationWeight = 2

        static func parse(_ raw: String?) throws -> AuditPart? {
            guard let raw, !raw.isEmpty else { return nil }
            let pieces = raw.split(separator: "/", omittingEmptySubsequences: false)
            guard pieces.count == 2,
                  let index = Int(pieces[0]),
                  let total = Int(pieces[1]),
                  total >= 2,
                  (1...total).contains(index) else {
                throw NSError(domain: "Map3DPlacementAuditTests", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid PLACEMENT_AUDIT_PART '\(raw)' (expected <1..N>/<N> with N >= 2)"
                ])
            }
            return AuditPart(index: index, total: total)
        }

        /// Whether this shard audits the whole-network railway checks (R3, R4)
        /// and every road region (D1–D11, D13).
        var includesRoadsAndRailway: Bool { index == total }

        /// The contiguous half-open slice of surface stations this shard audits.
        /// Across `index = 1...total`, the slices partition `0..<stationCount`
        /// with no gaps and no overlaps.
        func stationSlice(stationCount: Int, regionCount: Int) -> Range<Int> {
            guard stationCount > 0 else { return 0..<0 }
            let totalUnits = stationCount + regionCount * Self.regionStationWeight
            let lower = min(stationCount, (index - 1) * totalUnits / total)
            let upper = index == total ? stationCount : min(stationCount, index * totalUnits / total)
            return lower..<upper
        }
    }

    /// Nightly and by hand (`PLACEMENT_AUDIT=1`; on Linux Taiwan alone
    /// reached 152–180+ minutes before REVIEW-L46 P2-1 sharded it): ``whole``
    /// against ``Map3DPlacementAuditBaseline/whole``;
    /// `PLACEMENT_AUDIT_ONLY=<country>` (`taiwan`, `hongKong`, `japan`,
    /// `finland`) one country, or several with commas between, and optional
    /// `PLACEMENT_AUDIT_PART=<k>/<n>` to split one country across `n` balanced
    /// jobs as ci.yml's placement-audit matrix asks.
    func testWholeAuditHoldsItsBaseline() throws {
        guard ProcessInfo.processInfo.environment["PLACEMENT_AUDIT"] != nil else { throw XCTSkip("PLACEMENT_AUDIT=1 runs the whole audit") }
        let part = try AuditPart.parse(ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_PART"])
        try Self.check(Self.whole, baseline: Map3DPlacementAuditBaseline.whole, name: "whole", part: part)
    }

    /// REVIEW-L46 P2-1: `AuditPart` partitions surface stations and road/rail
    /// checks with 100% coverage, zero gaps, zero overlaps and balanced load.
    func testAuditPartPartitionCoversEveryStationAndRegionOnce() throws {
        XCTAssertNil(try AuditPart.parse(nil))
        XCTAssertNil(try AuditPart.parse(""))
        XCTAssertEqual(try AuditPart.parse("1/2"), AuditPart(index: 1, total: 2))
        XCTAssertEqual(try AuditPart.parse("2/2"), AuditPart(index: 2, total: 2))
        for invalid in ["0/2", "3/2", "1/1", "1/0", "abc", "1/2/3", "/2", "1/"] {
            XCTAssertThrowsError(try AuditPart.parse(invalid), "Expected '\(invalid)' to be rejected")
        }

        let taiwanRegions = Self.regions.filter { $0.country == .taiwan }.count
        XCTAssertGreaterThan(taiwanRegions, 0)

        for total in [2, 3] {
            for regionCount in [0, taiwanRegions] {
                for stationCount in [0, 1, 2, 10, 159, 160, 181] {
                    var covered: [Int] = []
                    var roadsOwners = 0
                    for index in 1...total {
                        let part = AuditPart(index: index, total: total)
                        let slice = part.stationSlice(stationCount: stationCount, regionCount: regionCount)
                        XCTAssertGreaterThanOrEqual(slice.lowerBound, 0)
                        XCTAssertLessThanOrEqual(slice.lowerBound, slice.upperBound)
                        XCTAssertLessThanOrEqual(slice.upperBound, stationCount)
                        covered.append(contentsOf: slice)
                        if part.includesRoadsAndRailway { roadsOwners += 1 }
                    }
                    XCTAssertEqual(covered, Array(0..<stationCount), "stations must be partitioned without gaps or overlaps")
                    XCTAssertEqual(roadsOwners, 1, "roads and whole-network railway checks must run in exactly one shard")
                }
            }
        }

        // Weighted balance check for Taiwan's two-way split: part 1 takes more
        // stations to offset part 2's road regions.
        let part1 = AuditPart(index: 1, total: 2)
        let part2 = AuditPart(index: 2, total: 2)
        let slice1 = part1.stationSlice(stationCount: 160, regionCount: taiwanRegions)
        let slice2 = part2.stationSlice(stationCount: 160, regionCount: taiwanRegions)
        let load1 = slice1.count
        let load2 = slice2.count + taiwanRegions * AuditPart.regionStationWeight
        XCTAssertLessThanOrEqual(abs(load1 - load2), 1)
        XCTAssertFalse(part1.includesRoadsAndRailway)
        XCTAssertTrue(part2.includesRoadsAndRailway)
    }

    static func check(_ scope: Scope, baseline: [String: [Country: Int]], name: String, part: AuditPart? = nil,
                      file: StaticString = #filePath, line: UInt = #line) throws {
        var counts: [String: [Country: Int]] = [:]
        // `PLACEMENT_AUDIT_ONLY=japan` counts one country (and holds only
        // it); `hongKong,finland` those two (ci.yml's placement-audit jobs).
        let only = (ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_ONLY"] ?? "").split(separator: ",")
            .compactMap { Country(rawValue: String($0)) }
        let countries = only.isEmpty ? Country.allCases : only
        if part != nil {
            XCTAssertEqual(countries.count, 1, "PLACEMENT_AUDIT_PART requires a single country in PLACEMENT_AUDIT_ONLY", file: file, line: line)
            XCTAssertTrue(scope.stations, "PLACEMENT_AUDIT_PART applies only to scopes that audit stations", file: file, line: line)
            for country in countries {
                XCTAssertEqual(baseline["R1"]?[country] ?? 0, 0,
                               "PLACEMENT_AUDIT_PART requires R1 baseline == 0 for \(country.rawValue) so per-shard checks match the whole",
                               file: file, line: line)
                XCTAssertEqual(baseline["R2"]?[country] ?? 0, 0,
                               "PLACEMENT_AUDIT_PART requires R2 baseline == 0 for \(country.rawValue) so per-shard checks match the whole",
                               file: file, line: line)
            }
        }
        let label = part.map { "\(name) (\($0.index)/\($0.total))" } ?? name
        for country in countries {
            let started = Date()
            let found = try count(country, scope: scope, part: part)
            for (category, number) in found { counts[category, default: [:]][country] = number }
            say("PLACEMENT-AUDIT \(label) \(country.rawValue) in \(String(format: "%.0f", Date().timeIntervalSince(started))) s\n")
        }
        let checkedCategories: Set<String> = (part?.includesRoadsAndRailway ?? true)
            ? Set(Map3DPlacementAuditBaseline.counted)
            : ["R1", "R2"]
        var over: [String] = [], under: [String] = []
        say("PLACEMENT-AUDIT \(label) category: taiwan hongKong japan finland (baseline)\n")
        for category in Map3DPlacementAuditBaseline.counted where checkedCategories.contains(category) {
            let measured = Country.allCases.map { counts[category]?[$0] ?? 0 }
            let allowed = Country.allCases.map { baseline[category]?[$0] ?? 0 }
            say("PLACEMENT-AUDIT \(label) \(category): \(measured.map(String.init).joined(separator: " ")) (\(allowed.map(String.init).joined(separator: " ")))\n")
            for (country, (now, budget)) in zip(Country.allCases, zip(measured, allowed)) where countries.contains(country) {
                if now > budget { over.append("\(category) \(country.rawValue) \(now) > \(budget)") }
                if now < budget { under.append("\(category) \(country.rawValue) \(now) < \(budget): lower it to \(now)") }
            }
        }
        if part?.includesRoadsAndRailway ?? true {
            for category in Map3DPlacementAuditBaseline.uncounted.keys.sorted() {
                say("PLACEMENT-AUDIT \(label) \(category): not counted (\(Map3DPlacementAuditBaseline.uncounted[category]!))\n")
            }
        }
        XCTAssertEqual(over, [], "\(label): more laid wrong than Map3DPlacementAuditBaseline.swift allows", file: file, line: line)
        XCTAssertEqual(under, [], "\(label): fewer than the baseline: lower it in Map3DPlacementAuditBaseline.swift in the same pull request",
                       file: file, line: line)
    }

    /// Writes `line` to the test's log at once (`PLACEMENT-AUDIT` lines,
    /// which the nightly job's summary keeps).
    ///
    /// HEALTH-161: and, with `PLACEMENT_AUDIT_LOG=<path>`, to that file as
    /// it is said, with the seconds since the first line. `swift test`
    /// on Linux prints a test's lines only when the test ends, so a job
    /// cancelled at its limit showed nothing of how far the audit came;
    /// ci.yml's placement-audit jobs print the file whatever happened.
    static func say(_ line: String) {
        FileHandle.standardError.write(Data(line.utf8))
        guard let path = ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_LOG"] else { return }
        let stamped = String(format: "%5.0f s  ", Date().timeIntervalSince(saidFirst)) + line
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(Data(stamped.utf8))
            try? handle.close()
        } else {
            _ = FileManager.default.createFile(atPath: path, contents: Data(stamped.utf8))
        }
    }

    /// When the first line was said (``say(_:)``).
    private static let saidFirst = Date()

    // MARK: - A country

    /// The game of `country` with the lines of `wanted` bought (every one
    /// on sale when `nil`), and each bought line's ruling grade by its id.
    /// The starts of `country`'s map that its games begin at.
    static func starts(of country: Country) -> [Int] { country == .japan ? [0, 1, 2, 3] : [0] }

    /// A new game on `country`'s map begun at `start`, with every line
    /// on sale bought (those `wanted` names, with all of them), but those
    /// already in `owned`, bought by an earlier start's game: so each
    /// line is counted once.
    static func game(_ country: Country, start: Int, buying wanted: Set<String>?, owned: Set<String>)
        throws -> (session: GameSession, grades: [String: Double]) {
        let session: GameSession
        switch country {
        case .taiwan:
            session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            // Decision 2255: with the water and the surveyed streets the game loads.
            session.water = try WaterGrid(data: RealWorldDataLoadTests.file("taiwan_water", "json"))
            session.heights?.streetLevels = try StreetLevelGrid(data: RealWorldDataLoadTests.file("taiwan_road_levels", "dat"))
        case .hongKong: session = try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic)
        case .japan: session = try FukuokaRailwaysTests.fukuoka(start: start, balance: Money(10_000_000_000_000))
        case .finland: session = try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic)
        }
        // As the game sells them (decision 862: lines sharing a station
        // in one purchase; Kumamoto's two trams together).
        var grades: [String: Double] = [:]
        var refused: Set<String> = []
        while let bundle = session.realLineBundles.first(where: { bundle in
            !refused.contains(bundle.lines[0].id) && !bundle.lines.contains { owned.contains($0.id) } && (wanted.map { wanted in bundle.lines.contains { wanted.contains($0.id) } } ?? true)
        }) {
            if session.acquireRealLines(session.realLineBundleOffer(for: bundle)) {
                for line in bundle.lines { grades[line.id] = line.rulingGrade }
            } else {
                refused.insert(bundle.lines[0].id)
                say("PLACEMENT-AUDIT \(country.rawValue) not bought: \(bundle.lines.map { $0.id }) \(session.message?.text ?? "")\n")
            }
        }
        return (session, grades)
    }

    static func count(_ country: Country, scope: Scope, part: AuditPart? = nil) throws -> [String: Int] {
        var counts: [String: Int] = [:]
        var owned: Set<String> = [], counted: Set<String> = []
        let run = starts(of: country).filter { start in
            scope.lines == nil || regions.contains { $0.country == country && $0.start == start && scope.regions.contains($0.name) }
        }
        for start in run {
            let (found, bought, laid) = try count(country, start: start, scope: scope, owned: owned, counted: counted, last: start == run.last, part: part)
            owned.formUnion(bought)
            counted.formUnion(laid)
            for (category, number) in found { counts[category, default: 0] += number }
        }
        return counts
    }

    /// The counts of the game on `country`'s map begun at `start`, the
    /// lines it bought and the regions it counted: each region of `scope`
    /// not yet `counted` with track of this game in it (the first game to
    /// buy a line through it), or with none in any game, the `last`.
    static func count(_ country: Country, start: Int, scope: Scope, owned: Set<String>, counted: Set<String>, last: Bool, part: AuditPart? = nil)
        throws -> (counts: [String: Int], bought: Set<String>, regions: Set<String>) {
        let (session, grades) = try game(country, start: start, buying: scope.lines?[country], owned: owned)
        say("PLACEMENT-AUDIT \(country.rawValue) \(start) bought \(grades.keys.sorted().joined(separator: " "))\n")
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var counts: [String: Int] = [:]
        let includesRoadsAndRailway = part?.includesRoadsAndRailway ?? true
        // The railway's, over the whole network (the lines this game bought).
        if includesRoadsAndRailway {
            let whole = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 1, maxY: 1), world: world,
                                           heights: session.heights)
            counts["R3"] = zeroGround(snapshot, world: world, builder: whole)
            let steep = overGrade(world: world, snapshot: snapshot, grades: grades)
            counts["R4"] = steep.count
            if !steep.isEmpty { say("PLACEMENT-AUDIT \(country.rawValue) R4: \(steep.joined(separator: ", "))\n") }
        }
        // The platforms of every station (R1, R2), each round its own.
        if scope.stations {
            let platformed = Set(snapshot.platforms.filter { $0.structure == .surface }.map(\.platform.station))
            let allSurfaceStations = world.stations.filter { platformed.contains($0.id) }
            let countryRegionCount = regions.filter { $0.country == country && scope.regions.contains($0.name) }.count
            let slice = part?.stationSlice(stationCount: allSurfaceStations.count, regionCount: countryRegionCount)
                ?? allSurfaceStations.startIndex..<allSurfaceStations.endIndex
            let platformStarted = Date()
            var floating = 0, buried = 0
            var named: [String] = []
            for station in allSurfaceStations[slice] {
                let found = platforms(of: station.id, at: station.point, world: world, session: session, snapshot: snapshot)
                if found.floating { floating += 1 }
                if found.buried { buried += 1 }
                if found.floating || found.buried { named.append("\(station.name)\(found.floating ? " R1" : "")\(found.buried ? " R2" : "")") }
            }
            say("PLACEMENT-AUDIT \(country.rawValue) platforms \(slice.lowerBound)..<\(slice.upperBound)/\(allSurfaceStations.count) in \(String(format: "%.0f", Date().timeIntervalSince(platformStarted))) s\n")
            if !named.isEmpty { say("PLACEMENT-AUDIT \(country.rawValue) platforms: \(named.joined(separator: ", "))\n") }
            counts["R1"] = floating
            counts["R2"] = buried
        }
        // The roads', region by region.
        var laid: Set<String> = []
        if includesRoadsAndRailway {
            let tiles = try Self.tiles()
            for region in regions where region.country == country && scope.regions.contains(region.name) && !counted.contains(region.name) {
                let at = frame.worldPosition(latitude: region.latitude, longitude: region.longitude)
                let reach = half * Double(WorldCoordinate.unitsPerMetre)
                let tracked = snapshot.edges.contains { $0.geometry.points.contains { abs(Double($0.x) - at.x) <= reach && abs(Double($0.y) - at.y) <= reach } }
                guard tracked || last else { continue }
                laid.insert(region.name)
                var found = roads(in: region, world: world, session: session, snapshot: snapshot, frame: frame, tiles: tiles)
                if scope.stations { found["R1"] = nil; found["R2"] = nil }
                say("PLACEMENT-AUDIT \(country.rawValue) \(region.name): \(found.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))\n")
                for (category, number) in found { counts[category, default: 0] += number }
            }
        }
        return (counts, Set(grades.keys), laid)
    }

    static func tiles() throws -> BaseMapTiles {
        let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")
        let cities = OverseasMap.allCases.compactMap { city in HongKongRailwaysTests.pack(city).map { (city, $0) } }
        let grounds = cities.compactMap { try? OverseasGround(city: $0.0, pack: $0.1) }
        return try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                cities: grounds.flatMap(\.baseMaps))
    }

    // MARK: - The railway (R1–R4)

    /// R3: the 64 m cells under the track with a corner at 0 m and no
    /// water round it (a hole, not the shore), and a corner round them
    /// over 20 m.
    static func zeroGround(_ snapshot: RailwaySnapshot, world: GameWorld, builder: Map3DScene.Builder) -> Int {
        let cell = Double(Land.cellLength)
        var found = Set<Map3DScene.ChunkKey>()
        var seen = Set<Map3DScene.ChunkKey>()
        for alignment in snapshot.edges where alignment.edge.structure != .tunnel {
            for point in alignment.geometry.points {
                let key = Map3DScene.ChunkKey(column: Int((Double(point.x) / cell).rounded(.down)), row: Int((Double(point.y) / cell).rounded(.down)))
                guard seen.insert(key).inserted else { continue }
                // A corner at 0 by the sea is the sea's; only one with land
                // all round it is a hole in the heights.
                let zero = [(0, 0), (0, 1), (1, 0), (1, 1)].contains { dr, dc in
                    let row = key.row + dr, column = key.column + dc
                    guard abs(builder.steadyCorner(row: row, column: column)) < 0.01 else { return false }
                    return ![(-1, -1), (-1, 0), (0, -1), (0, 0)].contains { world.isWater(row: row + $0.0, column: column + $0.1) }
                }
                guard zero else { continue }
                var highest = -Float.infinity
                for dr in -1...2 { for dc in -1...2 { highest = max(highest, builder.steadyCorner(row: key.row + dr, column: key.column + dc)) } }
                if highest > 20 { found.insert(key) }
            }
        }
        return found.count
    }

    /// R4: the edges steeper than the ruling grade of the lines laid on
    /// them (the gentlest of them), or near a depot, than its lead's, or
    /// of a line's own at its flying junction with another's track
    /// (decision 1281, on in the game since decision 1289), than the
    /// junction's ramp: it climbs over a track that may itself climb at
    /// the ruling grade (west of Tsing Yi, 25 in 1000 to the Lantau
    /// Link), so it gains on it, ``RealLineLaying/corridorFlyover``'s
    /// `steepest` at most, and a hundredth more in the shorter lane of
    /// a curve.
    static func overGrade(world: GameWorld, snapshot: RailwaySnapshot, grades: [String: Double]) -> [String] {
        var limit: [TrackEdgeID: Double] = [:]
        for acquisition in world.acquisitions where acquisition.kind == .railway {
            let grade = grades[acquisition.realLine] ?? RealWorldDemo.rulingGrade
            for edge in acquisition.track ?? [] { limit[edge] = min(limit[edge] ?? .infinity, grade) }
        }
        // The junctions: where a line laid onto another's track
        // (``SharedCorridorSpec``) meets it, and its own edges within a
        // junction's length of there (the climb's strides, the crossing,
        // the turnout).
        let fly = RealLineLaying.corridorFlyover
        let junction = Double(fly.strides) * fly.stride + fly.turnout + RealLineLaying.corridorApart.upperBound / RealLineLaying.corridorCrossing.halfTangent
        var ramps: Set<TrackEdgeID> = []
        for guest in world.acquisitions where guest.kind == .railway {
            let own = Set(guest.track ?? [])
            for spec in SharedCorridorSpec.declared(of: guest.realLine) {
                guard let host = world.acquisition(of: spec.host).map({ Set($0.track ?? []) }) else { continue }
                let joints = world.network.nodes.filter { node in
                    node.ends.contains { own.contains($0.edge) } && node.ends.contains { host.contains($0.edge) }
                }.map(\.position)
                guard !joints.isEmpty else { continue }
                for alignment in snapshot.edges where own.contains(alignment.edge.id) && !host.contains(alignment.edge.id) {
                    guard let first = alignment.geometry.points.first, let last = alignment.geometry.points.last else { continue }
                    let near = joints.contains { joint in
                        [first, last].contains { hypot(Double($0.x - joint.x), Double($0.y - joint.y)) <= junction }
                    }
                    if near { ramps.insert(alignment.edge.id) }
                }
            }
        }
        let depots = world.stations.filter(\.isDepot).map(\.point)
        let reach = 800 * Double(WorldCoordinate.unitsPerMetre)
        func nearDepot(_ c: WorldCoordinate) -> Bool {
            depots.contains { hypot(Double($0.x - c.x), Double($0.y - c.y)) <= reach }
        }
        var found: [String] = []
        for alignment in snapshot.edges {
            guard let first = alignment.geometry.points.first, let last = alignment.geometry.points.last else { continue }
            var allowed = limit[alignment.edge.id] ?? RealWorldDemo.rulingGrade
            if nearDepot(first) || nearDepot(last) { allowed = max(allowed, RealLineDepotLayout.grade) }
            if ramps.contains(alignment.edge.id) { allowed = max(allowed, fly.steepest * 1.01) }
            let grade = alignment.steepestGrade
            let steepest = abs(Double(grade.rise)) / Double(grade.run)
            if steepest > allowed + 1e-4 {
                found.append("edge \(alignment.edge.id) \(String(format: "%.1f", steepest * 1000))‰ over \(String(format: "%.1f", allowed * 1000))‰")
            }
        }
        return found
    }

    /// R1, R2: whether a surface platform of `station` floats over the
    /// ground under its outer edge, or is cut into by it, in a scene
    /// round the station.
    static func platforms(of station: StationID, at point: PlanPoint, world: GameWorld, session: GameSession,
                          snapshot: RailwaySnapshot) -> (floating: Bool, buried: Bool) {
        let reach = 300 * Double(WorldCoordinate.unitsPerMetre)
        let x = Double(point.x), y = Double(point.y)
        let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
        var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: session.heights)
        // The whole map's water, as the scene has it (decision 1057).
        builder.state.water.grid = session.water
        builder.levelGround(under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addTrenches()
        builder.addPlatforms(snapshot)
        let found = platformFaults(&builder, snapshot: snapshot)
        return (found.floating.contains(station), found.buried.contains(station))
    }

    /// How far either side of a platform's outer edge the ground is asked
    /// whether it is cut away, for an edge on the seam of two trenches.
    static let seam: Float = 0.1

    /// R1, R2: the stations of the surface platforms `builder` has laid
    /// whose outer wall's foot (the height plan's phase 3: the wall hangs
    /// to the ground, ``Map3DScene/Builder/LaidPlatform/drops``) stands
    /// over the open ground under their outer edge
    /// (``Map3DScene/Builder/openGround(x:z:)``: a cutting's floor where
    /// one is), and those whose outer edge's ground is over their top.
    static func platformFaults(_ builder: inout Map3DScene.Builder, snapshot: RailwaySnapshot)
        -> (floating: Set<StationID>, buried: Set<StationID>) {
        let guided = builder.guideways(of: snapshot).edges
        var floating = Set<StationID>(), buried = Set<StationID>()
        for laid in builder.state.platforms.laidPlatforms where laid.structure == .surface {
            let rise = laid.tramStop ? Map3DTramStop.top - Map3DScene.Builder.platformHeight
                : laid.edge.flatMap { guided[$0] }.map { $0.platformTop - Map3DScene.Builder.platformHeight } ?? 0
            let across = Map3DMesh.acrossDirections(laid.line)
            let outer = laid.offset + (laid.offset >= 0 ? 1 : -1) * laid.width / 2
            // Height plan, phase 3: its outer wall hangs to the ground
            // (`drops`); a tram stop's and a platform's laid without
            // keep the fixed body.
            let walls = laid.drops.map { laid.offset >= 0 ? $0.right : $0.left }
            for (index, (point, side)) in zip(laid.line, across).enumerated() {
                let edge = point + side * outer
                guard builder.contains(x: builder.originX + Double(edge.x) * Map3DScene.Builder.metre,
                                       y: builder.originY + Double(edge.z) * Map3DScene.Builder.metre) else { continue }
                let top = point.y + Map3DScene.Builder.platformHeight
                let bottom = walls.map { top - $0[index] } ?? point.y - rise - Map3DScene.Builder.bedDrop
                var ground = builder.openGround(x: edge.x, z: edge.z)
                // An island's outer edge is the line two tracks' trenches
                // meet on, in neither's ring: cut away all the same when
                // both sides of it are.
                let beside = [-1, 1].map { edge + side * (Float($0) * Self.seam) }
                if beside.allSatisfy({ builder.cutting(at: Map3DBaseMap.Point(x: Double($0.x), z: Double($0.z))) != nil }) {
                    for near in beside { ground = min(ground, builder.openGround(x: near.x, z: near.z)) }
                }
                if bottom - ground > 0.65 { floating.insert(laid.station) }
                if ground - top > 0.05 { buried.insert(laid.station) }
            }
        }
        return (floating, buried)
    }

    // MARK: - The roads (D1–D11, D13)

    typealias Point = Map3DBaseMap.Point

    /// A road's middle every ``step`` metres: where, which way, its top,
    /// its bed and whether it is on a bridge there.
    struct Sample {
        let at: Point
        let along: (x: Double, z: Double)
        let top: Float
        let bed: Float
        let onBridge: Bool
        var inside: Bool { abs(at.x) <= 550 && abs(at.z) <= 550 }
    }

    static let step: Double = 2

    /// The grade each class of road may climb (the road audit's):
    /// freeway 5 % (a link road 7 %), expressway 6 % (7 %), arterial 7 %
    /// (8 %), ordinary road 9 % (10 %), lane 12 %.
    static func grade(_ kind: Map3DBaseMap.RoadKind, ramp: Bool) -> Float {
        switch kind {
        case .motorway: ramp ? 0.07 : 0.05
        case .trunk: ramp ? 0.07 : 0.06
        case .primary, .secondary: ramp ? 0.08 : 0.07
        case .tertiary: ramp ? 0.10 : 0.09
        case .minor, .service: 0.12
        }
    }

    static func samples(of road: Map3DBaseMap.Road, builder: inout Map3DScene.Builder) -> [Sample] {
        var found: [Sample] = []
        let onDeck = road.bridgeLevel > 0, lift = Map3DScene.Builder.lift(of: road.kind)
        var next = 0.0
        for (a, b) in zip(road.points, road.points.dropFirst()) {
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            let along = (x: dx / length, z: dz / length)
            while next <= length {
                let p = Point(x: a.x + along.x * next, z: a.z + along.z * next)
                let raised = builder.roadRise(at: p, along: along, onDeck: onDeck)
                let bed = builder.roadGround(at: p, along: along, onDeck: onDeck)
                found.append(Sample(at: p, along: along, top: bed + lift + raised.rise, bed: bed, onBridge: onDeck || raised.onBridge))
                next += step
            }
            next -= length
        }
        return found
    }

    /// How many runs of `true` `flags` holds.
    static func runs(_ flags: [Bool]) -> Int {
        zip([false] + flags, flags).filter { !$0.0 && $0.1 }.count
    }

    /// The roads' segments by 16 m square, for finding the road under a point.
    struct RoadIndex {
        struct Segment { let road: Int; let a: Point; let b: Point }
        var segments: [Segment] = []
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        static let cell: Double = 16

        init(_ roads: [Map3DBaseMap.Road], pad: Double = 16) {
            for (number, road) in roads.enumerated() {
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    let index = segments.count
                    segments.append(Segment(road: number, a: a, b: b))
                    let low = Self.key(min(a.x, b.x) - pad, min(a.z, b.z) - pad), high = Self.key(max(a.x, b.x) + pad, max(a.z, b.z) + pad)
                    guard high.column - low.column < 200, high.row - low.row < 200 else { continue }
                    for row in low.row...high.row {
                        for column in low.column...high.column { cells[Map3DScene.ChunkKey(column: column, row: row), default: []].append(index) }
                    }
                }
            }
        }

        static func key(_ x: Double, _ z: Double) -> Map3DScene.ChunkKey {
            Map3DScene.ChunkKey(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
        }

        func near(_ p: Point) -> [Segment] { (cells[Self.key(p.x, p.z)] ?? []).map { segments[$0] } }
    }

    /// The road surface under `p` (the carriageway's or a sidewalk's, of
    /// the roads on the ground there), and whether it is a carriageway:
    /// the nearest road's, or with `highest` the highest one drawn there
    /// (where two roads' surfaces overlap, the one that shows), passing
    /// over a road raised clear overhead
    /// (``Map3DScene/Builder/overhead``).
    static func surface(at p: Point, roads: [Map3DBaseMap.Road], index: RoadIndex, builder: inout Map3DScene.Builder, highest: Bool = false)
        -> (height: Float, carriageway: Bool)? {
        var best: (height: Float, carriageway: Bool, distance: Double)?
        for segment in index.near(p) {
            let road = roads[segment.road]
            guard road.bridgeLevel == 0 else { continue }
            let on = Map3DRoadBridges.nearest(p, segment.a, segment.b)
            let half = Double(road.kind.width(ramp: road.isRamp)) / 2
            let side = road.isRamp ? 0 : Double(Map3DScene.Builder.sidewalk(of: road.kind))
            guard on.distance <= half + side, highest || on.distance < best?.distance ?? .infinity else { continue }
            let dx = segment.b.x - segment.a.x, dz = segment.b.z - segment.a.z, length = (dx * dx + dz * dz).squareRoot()
            let along = length > 0.01 ? (x: dx / length, z: dz / length) : nil
            let raised = builder.roadRise(at: on.point, along: along, onDeck: false)
            guard !raised.onBridge else { continue }
            let bed = builder.roadGround(at: on.point, along: along, onDeck: false) + raised.rise
            let carriageway = on.distance <= half
            let height = bed + (carriageway ? Map3DScene.Builder.lift(of: road.kind) : Map3DScene.Builder.sidewalkLift)
            if highest {
                guard raised.rise < Map3DScene.Builder.overhead else { continue }
                if let best, height <= best.height { continue }
            }
            best = (height, carriageway, on.distance)
        }
        return best.map { ($0.height, $0.carriageway) }
    }

    static func roads(in region: Region, world: GameWorld, session: GameSession, snapshot: RailwaySnapshot, frame: RealWorldFrame,
                      tiles: BaseMapTiles) -> [String: Int] {
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = half * metre
        let at = frame.worldPosition(latitude: region.latitude, longitude: region.longitude)
        let worldRegion = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: worldRegion, world: world, heights: session.heights)
        builder.state.water.grid = session.water
        // Decision 1176: the surveyed levels the roads' beds aim at.
        if let grid = session.heights?.streetLevels {
            builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: frame, originX: at.x, originY: at.y)
        }
        // As ``Map3DScene`` builds it (Map3DSceneAssembly.swift).
        builder.levelGround(under: snapshot)
        var real = Map3DBaseMap(tiles: tiles, frame: frame, region: worldRegion, originX: at.x, originY: at.y,
                                names: builder.look.streets.hasStreetNameSigns)
        real = real.leavingOut(builder.landmarkDecks(frame: frame))
        builder.state.roadGrade = builder.gradeMotorways(of: real)
        builder.state.roadside.streetFrontage = true
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addBaseMap(real)
        let cleared = builder.addTrack(snapshot)
        builder.addTrenches()
        builder.addPortals(snapshot)
        builder.state.elevated.viaducts.owned = false
        let realTrains = Map3DScene.realTrains(world: world, railways: session.railways, snapshot: snapshot, builder: &builder)
        builder.state.elevated.viaducts.owned = true
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addRealLevelCrossings()
        builder.addViaducts()
        let stationCells = builder.addStations(snapshot, frame: frame, shops: false)
        builder.removeProps(on: cleared.union(stationCells))
        builder.addCity(CitySkyline(world: world), clearOf: cleared.union(stationCells), takenBy: [], besideRoads: [], thinlyBuilt: [])

        let roads = real.roads
        let index = RoadIndex(roads)
        var counts: [String: Int] = [:]
        func add(_ category: String, _ number: Int) { counts[category, default: 0] += number }
        // R1, R2: the platforms laid here.
        let faults = platformFaults(&builder, snapshot: snapshot)
        add("R1", faults.floating.count)
        add("R2", faults.buried.count)
        // D1, D2, D10, D11: along each road.
        var sampled: [[Sample]] = []
        for road in roads {
            let line = samples(of: road, builder: &builder)
            sampled.append(line)
            guard line.count >= 2 else { continue }
            let limit = grade(road.kind, ramp: road.isRamp)
            let window = 6, short = 5 // 12 m, 10 m
            add("D1", runs(line.indices.map { i in
                guard i + window < line.count, line[i].inside, line[i].onBridge, line[i + window].onBridge else { return false }
                return abs(line[i + window].top - line[i].top) > limit * 12 + 0.5
            }))
            add("D2", runs(line.indices.map { i in
                guard i + 1 < line.count, line[i].inside, !(line[i].onBridge && line[i + 1].onBridge) else { return false }
                return abs(line[i + 1].top - line[i].top) > 3
            }))
            add("D10", runs(line.map { sample in
                sample.inside && !sample.onBridge && sample.bed - builder.drawnGround(x: Float(sample.at.x), z: Float(sample.at.z)) > 3
            }))
            add("D11", runs(line.indices.map { i in
                guard i + short < line.count, line[i].inside, !line[i].onBridge, !line[i + short].onBridge else { return false }
                return abs(line[i + short].top - line[i].top) > limit * 10
            }))
        }
        // D3: the viaducts' piers in a carriageway at its level.
        var inRoad = 0
        for pier in builder.state.elevated.piers where abs(Double(pier.x)) <= half && abs(Double(pier.z)) <= half {
            let p = Point(x: Double(pier.x), z: Double(pier.z))
            if let under = surface(at: p, roads: roads, index: index, builder: &builder), under.carriageway, abs(under.height - pier.y) < 2 {
                inRoad += 1
            }
        }
        add("D3", inRoad)
        // D4: a road under a viaduct's girder or a road bridge's with
        // less than 4.6 m to it.
        var low = Set<Map3DScene.ChunkKey>()
        func spot(_ p: Point) -> Map3DScene.ChunkKey { Map3DScene.ChunkKey(column: Int((p.x / 5).rounded(.down)), row: Int((p.z / 5).rounded(.down))) }
        let viaducts = builder.trackCover.pieces.filter { $0.isViaduct && !$0.isTunnel }
        for (number, road) in roads.enumerated() {
            for (a, b) in zip(road.points, road.points.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
                guard length > 0.01 else { continue }
                let along = (x: dx / length, z: dz / length)
                func top(_ p: Point) -> Float {
                    let onDeck = road.bridgeLevel > 0
                    return builder.roadGround(at: p, along: along, onDeck: onDeck) + Map3DScene.Builder.lift(of: road.kind)
                        + builder.roadRise(at: p, along: along, onDeck: onDeck).rise
                }
                for piece in viaducts {
                    let c = Point(x: Double(piece.a.x), z: Double(piece.a.z)), d = Point(x: Double(piece.b.x), z: Double(piece.b.z))
                    guard let share = Map3DRoadBridges.crossing(a, b, c, d) else { continue }
                    let p = Point(x: a.x + dx * share, z: a.z + dz * share)
                    guard abs(p.x) <= half, abs(p.z) <= half else { continue }
                    let trackLength = (piece.b - piece.a).length
                    let t = trackLength > 0 ? Float(((p.x - c.x) * (d.x - c.x) + (p.z - c.z) * (d.z - c.z)) / Double(trackLength * trackLength)) : 0
                    let bed = piece.a.y + (piece.b.y - piece.a.y) * min(max(t, 0), 1) - Map3DScene.Builder.bedDrop
                    let road = top(p)
                    if road < bed, bed - piece.girderDepth - road < 4.6 { low.insert(spot(p)) }
                }
                guard road.bridgeLevel > 0 else { continue }
                // Over another road.
                for segment in index.near(a) + index.near(b) where segment.road != number {
                    guard let share = Map3DRoadBridges.crossing(a, b, segment.a, segment.b) else { continue }
                    let p = Point(x: a.x + dx * share, z: a.z + dz * share)
                    guard abs(p.x) <= half, abs(p.z) <= half else { continue }
                    let other = roads[segment.road]
                    let otherLength = ((segment.b.x - segment.a.x) * (segment.b.x - segment.a.x) + (segment.b.z - segment.a.z) * (segment.b.z - segment.a.z)).squareRoot()
                    guard otherLength > 0.01 else { continue }
                    let otherAlong = (x: (segment.b.x - segment.a.x) / otherLength, z: (segment.b.z - segment.a.z) / otherLength)
                    let lower = builder.roadGround(at: p, along: otherAlong, onDeck: other.bridgeLevel > 0) + Map3DScene.Builder.lift(of: other.kind)
                        + builder.roadRise(at: p, along: otherAlong, onDeck: other.bridgeLevel > 0).rise
                    let upper = top(p)
                    if upper - lower > 1, upper - Map3DScene.Builder.lift(of: road.kind) - Map3DElevatedLook.roadBridge.girderDepth - lower < 4.6 {
                        low.insert(spot(p))
                    }
                }
            }
        }
        add("D4", low.count)
        // D5: track in a carriageway (a street track's, a level
        // crossing's) off the road's top there, using the actual drawn rail
        // lines (decision 1196: street-flushed embedded rails follow Map3DRoadBed).
        for (line, kind) in builder.state.track.trackLines where kind != .tunnel {
            guard line.contains(where: { abs($0.x) <= Float(half) + 50 && abs($0.z) <= Float(half) + 50 }),
                  let path = Map3DStreetLife.Path(line) else { continue }
            var flags: [Bool] = []
            for distance in stride(from: Float(0), through: path.length, by: 5) {
                let rail = path.at(distance).point
                let p = Point(x: Double(rail.x), z: Double(rail.z))
                // On a viaduct or in a tunnel the street is not under it.
                guard abs(p.x) <= half, abs(p.z) <= half, abs(rail.y - builder.drawnGround(x: rail.x, z: rail.z)) < 3,
                      let under = surface(at: p, roads: roads, index: index, builder: &builder, highest: true), under.carriageway else {
                    flags.append(false)
                    continue
                }
                flags.append(abs(rail.y - under.height) > 0.05)
            }
            add("D5", runs(flags))
        }
        // D6: a platform or a station's building in a carriageway at its level.
        var cut = 0
        for laid in builder.state.platforms.laidPlatforms where laid.structure != .tunnel {
            let across = Map3DMesh.acrossDirections(laid.line)
            let hit = zip(laid.line, across).contains { point, side in
                let middle = point + side * laid.offset
                let p = Point(x: Double(middle.x), z: Double(middle.z))
                guard abs(p.x) <= half, abs(p.z) <= half else { return false }
                guard let under = surface(at: p, roads: roads, index: index, builder: &builder), under.carriageway else { return false }
                return abs(under.height - (point.y + Map3DScene.Builder.platformHeight)) < 1.5
            }
            if hit { cut += 1 }
        }
        let buildings = builder.state.stations.houseFootprints.map { (corners: $0, base: $0.map(\.y).min() ?? 0) }
            + builder.state.stations.depotSheds.values.map { (corners: $0.corners, base: $0.base) }
        for building in buildings where building.corners.count >= 3 {
            let ring = building.corners.map { Point(x: Double($0.x), z: Double($0.z)) }
            let hit = sampled.enumerated().contains { number, line in
                roads[number].bridgeLevel == 0 && line.contains { sample in
                    sample.inside && !sample.onBridge && abs(sample.top - building.base) < 3 && Self.holds(ring, sample.at)
                }
            }
            if hit { cut += 1 }
        }
        add("D6", cut)
        // D7: street furniture off the surface under it.
        var off = 0
        let furniture = Self.furniture
        for instance in builder.props.values.joined() where furniture.contains(instance.model) {
            let foot = Map3DPoint(instance.transform[12], instance.transform[13], instance.transform[14])
            let p = Point(x: Double(foot.x), z: Double(foot.z))
            guard abs(p.x) <= half, abs(p.z) <= half else { continue }
            let under = surface(at: p, roads: roads, index: index, builder: &builder, highest: true)?.height
                ?? builder.roadside(at: p, onDeck: false)?.height ?? builder.drawnGround(x: foot.x, z: foot.z)
            if abs(foot.y - under) > 0.10 { off += 1 }
        }
        add("D7", off)
        // D8: the arcades' parked scooters under the surface there.
        var sunk = 0
        if builder.look.buildings.hasArcades {
            for laid in builder.state.roadside.frontage.laid.values {
                for lot in laid.houses where lot.shops {
                    let r = { (extra: Int32) in map3DRandom(lot.seed.0, lot.seed.1, salt: lot.salt + extra) }
                    guard r(5) < 0.8, r(300) < 0.5 else { continue }
                    let house = lot.house
                    guard let out = Map3DPoint(house.front.x, 0, house.front.z).normalized else { continue }
                    let floor = builder.ground(at: house.middle)
                    let front = house.middle + out * (house.depth / 2)
                    let across = Map3DPoint(-out.z, 0, out.x)
                    let sinks = [Float(-0.3), 0, 0.3].contains { share in
                        let foot = front - out * 1.1 + across * (share * house.width)
                        let p = Point(x: Double(foot.x), z: Double(foot.z))
                        guard abs(p.x) <= half, abs(p.z) <= half else { return false }
                        let under = surface(at: p, roads: roads, index: index, builder: &builder)?.height ?? builder.drawnGround(x: foot.x, z: foot.z)
                        return under - floor > 0.10
                    }
                    if sinks { sunk += 1 }
                }
            }
        }
        add("D8", sunk)
        // D9: the road tunnels' ends with no portal, or one off the road's bed.
        let portals = builder.roadPortals(real.tunnelEnds, areas: real.areas)
        var open = 0
        for end in real.tunnelEnds where abs(end.point.x) <= half && abs(end.point.z) <= half {
            let nearest = portals.min { one, other in
                hypot(Double(one.point.x) - end.point.x, Double(one.point.z) - end.point.z)
                    < hypot(Double(other.point.x) - end.point.x, Double(other.point.z) - end.point.z)
            }
            guard let nearest, hypot(Double(nearest.point.x) - end.point.x, Double(nearest.point.z) - end.point.z) <= 20 else {
                open += 1
                continue
            }
            if abs(builder.roadGround(at: end.point, onDeck: false) - nearest.point.y) > 0.1 { open += 1 }
        }
        add("D9", open)
        add("D13", floatingFeet(&builder))
        return counts
    }

    /// D13 counts each leg and each wall sample. A buried foot is fine.
    static func floatingFeet(_ builder: inout Map3DScene.Builder) -> Int {
        let elevated = builder.state.elevated
        var count = 0
        for feet in [elevated.piers, elevated.roadBridgePiers, elevated.rampWallFeet] {
            for foot in feet where abs(Double(foot.x)) <= half && abs(Double(foot.z)) <= half {
                if foot.y > builder.openGround(x: foot.x, z: foot.z) + 0.10 { count += 1 }
            }
        }
        return count
    }

    /// Whether ring `ring` (any turning) holds `p`.
    static func holds(_ ring: [Point], _ p: Point) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// D7's props: the street lights, utility poles, traffic and
    /// pedestrian signals and bus stops of every country's streets (a
    /// pedestrian signal's countdown digits are its own).
    static let furniture: Set<Int> = Set(Map3DModelCatalog.standard.names.enumerated().compactMap { index, name in
        isFurniture(name) ? index : nil
    })

    static func isFurniture(_ name: String) -> Bool {
        let kinds = ["prop-lamp", "prop-pole", "prop-signal", "prop-busStop", "scenery-busStopPole", "walk-", "hk-signal",
                     "fi-lamp", "fi-signal", "fi-walk", "fi-bus-stop", "fi-shelter", "jp-pole", "jp-walk", "jp-signal", "jp-bus-stop"]
        return kinds.contains { name.hasPrefix($0) } && !name.hasPrefix("walk-ones") && !name.hasPrefix("walk-tens")
    }
}
