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
                                      .fireStation, .policeStation, .postOffice, .library, .townHall]
        XCTAssertEqual(kinds, RealPOIs.Kind.allCases)
        XCTAssertEqual(kinds.map(\.rawValue), Array(0...8))
        let json = #"{"version":1,"pois":[9000000,18000000,8,2512345,12123456,2,-9000000,-18000000,1]}"#
        let data = try RealPOIs(data: Data(json.utf8))
        XCTAssertEqual(data.pois.map(\.kind), [.fishingHarbor, .gasStation, .townHall])
        XCTAssertEqual(data.query(latitude: 25.12345...25.12345, longitude: 121...121.23456), [data.pois[1]])
        XCTAssertTrue(data.query(latitude: -90...90, longitude: 0...1).isEmpty)
    }

    func testCorruption() {
        for row in ["1", "1,2", "0,0,-1", "0,0,9", "9000001,0,0", "-9000001,0,0",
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
