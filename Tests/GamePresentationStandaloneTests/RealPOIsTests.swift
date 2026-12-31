import GamePresentation
import XCTest

final class RealPOIsTests: XCTestCase {
    private typealias Matcher = RealPOIFootprintMatcher
    private typealias Site = RealPOIs.Site
    private typealias Point = RealPOIs.Position

    private func site(_ kind: RealPOIs.Kind, _ x: Double = 0, _ z: Double = 0) -> Site {
        Site(position: Point(x: x, z: z), kind: kind)
    }

    private func box(_ id: Int, _ x: Double = 0, area: Double = 200,
                     protected: Bool = false) -> RealPOIFootprintCandidate {
        .init(id: id, centerX: x, centerZ: 0, length: 20, width: 10, area: area,
              axisAngle: .pi / 2, isProtectedLandmark: protected)
    }

    func testFormatAndInclusiveWindow() throws {
        let kinds: [RealPOIs.Kind] = [.containerPort, .fishingHarbor, .gasStation, .campsite,
                                      .fireStation, .policeStation, .postOffice, .library, .townHall,
                                      .ferryTerminal, .marina]
        XCTAssertEqual(kinds, RealPOIs.Kind.allCases)
        XCTAssertEqual(kinds.map(\.rawValue), Array(0...10))
        XCTAssertEqual(kinds.filter(\.isHarbor), [.containerPort, .fishingHarbor, .ferryTerminal, .marina])
        let json = #"{"version":1,"pois":[9000000,18000000,8,2512345,12123456,2,-9000000,-18000000,1,1000000,-500000,9,1000000,-500000,10]}"#
        let data = try RealPOIs(data: Data(json.utf8))
        XCTAssertEqual(data.pois.map(\.kind), [.fishingHarbor, .ferryTerminal, .marina, .gasStation, .townHall])
        XCTAssertEqual(data.query(latitude: 25.12345...25.12345, longitude: 121...121.23456), [data.pois[3]])
        XCTAssertTrue(data.query(latitude: -90...90, longitude: 0...1).isEmpty)
    }

    func testCorruption() {
        for row in ["1", "1,2", "0,0,-1", "0,0,11", "9000001,0,0", "-9000001,0,0",
                    "0,18000001,0", "0,-18000001,0", "NaN,0,0", "0,1e999,0", "0,0,true", "0,0.1,0"] {
            XCTAssertThrowsError(try RealPOIs(data: Data("{\"version\":1,\"pois\":[\(row)]}".utf8)), row)
        }
        for json in ["{}", #"{"version":2,"pois":[]}"#, #"{"pois":[]}"#, #"{"version":1,"pois":null}"#] {
            XCTAssertThrowsError(try RealPOIs(data: Data(json.utf8)))
        }
    }

    func testKeelungAndZhengbinDockIsolation() {
        // Synthetic local offsets, including an equidistant basin.
        let port = site(.containerPort), fishing = site(.fishingHarbor, 800)
        let sites = [fishing, port, site(.library, 100)]
        func dock(_ x: Double, _ enabled: Bool = true) -> RealPOIs.Kind? {
            HarborDockClassifier.classify(isDock: enabled, at: Point(x: x, z: 0), sites: sites)
        }
        XCTAssertEqual(dock(100), .containerPort)
        XCTAssertEqual(dock(400), .fishingHarbor)
        XCTAssertEqual(dock(790), .fishingHarbor)
        XCTAssertNil(dock(0, false))
        XCTAssertNil(dock(-501))
        XCTAssertNil(dock(.nan))
        XCTAssertTrue(Matcher.match(sites: [port, fishing], buildings: [box(1)]).isEmpty)
    }

    func testFerryAndMarinaClassifyWaterButNeverReplaceFootprints() {
        let ferry = site(.ferryTerminal, 300), marina = site(.marina, -300)
        XCTAssertTrue(Matcher.match(sites: [ferry, marina], buildings: [box(1, 300), box(2, -300)]).isEmpty)
        let sites = [ferry, marina, site(.fishingHarbor, 900)]
        func dock(_ x: Double) -> RealPOIs.Kind? {
            HarborDockClassifier.classify(isDock: true, at: Point(x: x, z: 0), sites: sites)
        }
        XCTAssertEqual(dock(250), .ferryTerminal)
        XCTAssertEqual(dock(-250), .marina)
        XCTAssertEqual(dock(650), .fishingHarbor)
    }

    func testEqualDistanceOrderIsFerryMarinaFishingContainer() {
        let order: [RealPOIs.Kind] = [.ferryTerminal, .marina, .fishingHarbor, .containerPort]
        for (i, winner) in order.enumerated() {
            for loser in order[(i + 1)...] {
                for sites in [[site(winner, 100), site(loser, -100)], [site(loser, -100), site(winner, 100)]] {
                    XCTAssertEqual(HarborDockClassifier.classify(isDock: true, at: Point(x: 0, z: 0), sites: sites),
                                   winner, "\(winner) over \(loser)")
                }
            }
        }
    }

    func testOpenWaterNeedsOptIn() {
        // Victoria Harbour, Hakata and Osaka Bay are drawn as sea, not dock.
        let sites = [site(.ferryTerminal, 200), site(.containerPort, -450)]
        func classify(dock: Bool, open: Bool, allow: Bool, _ x: Double = 0) -> RealPOIs.Kind? {
            HarborDockClassifier.classify(isDock: dock, isOpenWater: open, allowOpenWater: allow,
                                          at: Point(x: x, z: 0), sites: sites)
        }
        XCTAssertNil(classify(dock: false, open: true, allow: false))
        XCTAssertNil(classify(dock: false, open: false, allow: true))
        XCTAssertEqual(classify(dock: false, open: true, allow: true), .ferryTerminal)
        XCTAssertEqual(classify(dock: false, open: true, allow: true, -300), .containerPort)
        XCTAssertNil(classify(dock: false, open: true, allow: true, 701))
        XCTAssertEqual(classify(dock: true, open: false, allow: false), .ferryTerminal)
        XCTAssertNil(HarborDockClassifier.classify(isDock: false, isOpenWater: true, allowOpenWater: true,
                                                   at: Point(x: .nan, z: 0), sites: sites))
    }

    func testOverseasWindowsKeepTheirOwnHarbours() throws {
        // The tool clips each pack to its extent; a window query applies the same bounds.
        let json = #"{"version":1,"pois":[2257467,11426793,0,2224450,11415300,1,2228700,11416000,9,"# +
            #"3361000,13040000,9,3157500,13056000,0,3477660,13465820,0,3466980,13521850,9,"# +
            #"3463000,13539000,0,6650000,2572000,10]}"#
        let data = try RealPOIs(data: Data(json.utf8))
        let hongKong = data.query(latitude: 22.15...22.5584, longitude: 113.82...114.45)
        XCTAssertEqual(hongKong.map(\.kind), [.fishingHarbor, .ferryTerminal])
        XCTAssertFalse(hongKong.contains { $0.latitude > 22.5584 })
        let keihanshin = data.query(latitude: 34.3...35.1, longitude: 135.0...135.8)
        XCTAssertEqual(keihanshin.map(\.kind), [.containerPort, .ferryTerminal])
        XCTAssertFalse(keihanshin.contains { $0.longitude < 135 })
        let kyushu = data.query(latitude: 31...34.5, longitude: 129.5...132)
        XCTAssertEqual(kyushu.map(\.kind), [.containerPort, .ferryTerminal])
        let rovaniemi = data.query(latitude: 66.4...66.6, longitude: 25.5...26)
        XCTAssertEqual(rovaniemi.map(\.kind), [.marina])
        XCTAssertTrue(data.pois.allSatisfy(\.kind.isHarbor))
    }

    func testRotatedBoundaryAndNearest() {
        for kind in [RealPOIs.Kind.gasStation, .fireStation, .policeStation, .postOffice, .library, .townHall] {
            let p = site(kind, 0, 9)
            XCTAssertEqual(Matcher.match(sites: [p], buildings: [box(2)])[p],
                           .replaceFootprint(buildingID: 2, position: site(kind).position, headingRadians: .pi / 2))
        }
        let p = site(.gasStation)
        XCTAssertEqual(Matcher.match(sites: [p], buildings: [box(1, 20), box(2, -19)])[p],
                       .replaceFootprint(buildingID: 2, position: Point(x: -19, z: 0), headingRadians: .pi / 2))
        XCTAssertEqual(Matcher.match(sites: [p], buildings: [box(1, 20)])[p],
                       .replaceFootprint(buildingID: 1, position: Point(x: 20, z: 0), headingRadians: .pi / 2))
        XCTAssertEqual(Matcher.match(sites: [p], buildings: [box(1, 20.01)])[p],
                       .standalone(position: p.position, headingRadians: 0))
    }

    func testProtectedAndInvalid() {
        let p = site(.gasStation)
        for b in [box(1, protected: true), box(2, area: 2501), box(3, area: 8), box(4, .infinity)] {
            XCTAssertTrue(Matcher.match(sites: [p], buildings: [b]).isEmpty)
        }
        XCTAssertTrue(Matcher.match(sites: [site(.library, .nan)], buildings: []).isEmpty)
    }

    func testUniqueIndependentOfOrder() {
        let near = site(.library), far = site(.policeStation, 8)
        let a = Matcher.match(sites: [far, near, near], buildings: [box(1), box(1)])
        XCTAssertEqual(a, Matcher.match(sites: [near, far], buildings: [box(1)]))
        XCTAssertEqual(a.count, 1)
        XCTAssertNotNil(a[near])
        XCTAssertEqual(Matcher.match(sites: [near], buildings: [box(2), box(1)]), a)
    }

    func testRoadHeadingAndClearance() {
        let road = Matcher.Segment(start: Point(x: -50, z: 4), end: Point(x: 50, z: 4), clearance: 2)
        let station = Matcher.Segment(start: Point(x: 0, z: -8), end: Point(x: 0, z: -8), clearance: 3)
        let camp = site(.campsite)
        XCTAssertTrue(Matcher.match(sites: [camp], buildings: [box(1)]).isEmpty)
        for p in [camp, site(.fireStation)] {
            XCTAssertEqual(Matcher.match(sites: [p], buildings: [], roads: [station, road])[p],
                           .standalone(position: p.position, headingRadians: .pi / 2))
            for exclusion in [station, road] {
                XCTAssertTrue(Matcher.match(sites: [p], buildings: [], exclusions: [exclusion]).isEmpty)
                XCTAssertTrue(Matcher.match(sites: [p], buildings: [box(1)], exclusions: [exclusion]).isEmpty)
            }
        }
    }
}
