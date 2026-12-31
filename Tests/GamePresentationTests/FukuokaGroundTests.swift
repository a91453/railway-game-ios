import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// FUKUOKA-GROUND (decision 854, later): Fukuoka's map pack has its own
/// ground, the Geospatial Information Authority of Japan's bare-earth
/// heights, OpenStreetMap's sea, rivers and ponds
/// (`tools/fukuoka-map/build_fukuoka_ground.py`), and since decision 1000
/// Japan's census grids of residents and workers
/// (`tools/census-grid/japan_census_grid.py`).
@MainActor
final class FukuokaGroundTests: XCTestCase {
    private func ground() throws -> (heights: HeightGrid, water: WaterGrid) {
        let ground = try FukuokaRailwaysTests.ground()
        return (try XCTUnwrap(ground.heights), try XCTUnwrap(ground.water))
    }

    /// The highest of the ground within some 160 m of a place, every 27 m.
    private func top(_ heights: HeightGrid, _ latitude: Double, _ longitude: Double) -> Double {
        var best = -Double.infinity
        for row in -6...6 {
            for column in -6...6 {
                best = max(best, heights.height(latitude: latitude + Double(row) * 0.00025, longitude: longitude + Double(column) * 0.00025))
            }
        }
        return best
    }

    /// Atagoyama stands where it is (68 m; each cell is the mean of its
    /// 50 m, so its sharp top is lower), and the city's centre is low,
    /// bare ground, not the tops of its buildings.
    func testTheGroundIsTheBareEarth() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 33.5856, 130.3347), 68, accuracy: 25, "Atagoyama")
        for (name, latitude, longitude) in [
            ("Hakata Station", 33.5897, 130.4207), ("Tenjin", 33.5913, 130.3990), ("Nakasu-Kawabata", 33.5944, 130.4065),
            ("Fukuoka Airport", 33.5859, 130.4500),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue((0...20).contains(heights.height(latitude: latitude, longitude: longitude)), name)
        }
    }

    /// Hakata Bay is sea at 0 m: the coast the extract cuts open is closed
    /// along its edge, the land on the right side of it.
    func testHakataBayIsSea() throws {
        let (heights, water) = try ground()
        XCTAssertTrue(water.isWater(latitude: 33.6400, longitude: 130.3600), "Hakata Bay")
        XCTAssertEqual(heights.height(latitude: 33.6400, longitude: 130.3600), 0, "the middle of Hakata Bay")
        XCTAssertTrue(water.hasLand(nearLatitude: 33.6400, longitude: 130.3600, within: 4_000), "the bay's shores")
        XCTAssertFalse(water.isWater(latitude: 33.5300, longitude: 130.4700), "the south-east corner, inland")
    }

    /// The people, the 2020 census's: some 14.0 million on the map of Fukuoka,
    /// Saga, Kumamoto, Nagasaki, Kagoshima and Yamaguchi Prefectures and the
    /// corners of their neighbours (decisions 991, 997, 1070 and 1115; Oita
    /// most of them), some 1.7 million of them on the map as it was first,
    /// Fukuoka's 17.6 by 22.2 km.
    func testThePeople() throws {
        let population = try XCTUnwrap(try FukuokaRailwaysTests.ground().population)
        XCTAssertTrue((13_000_000...15_000_000).contains(population.total), "\(population.total)")
        let fukuoka = population.cells(north: 33.72, south: 33.52, west: 130.29, east: 130.48)
            .filter { (33.52...33.72).contains($0.centerLatitude) && (130.29...130.48).contains($0.centerLongitude) }
            .reduce(0) { $0 + $1.count }
        XCTAssertTrue((1_400_000...2_000_000).contains(fukuoka), "\(fukuoka)")
    }

    /// Decision 1000: the jobs, the 2021 economic census's, some 6.6
    /// million of them; within 800 m of Tenjin and of Hakata many more
    /// work than live, and round Meinohama many more live than work.
    func testTheJobs() throws {
        let population = try XCTUnwrap(try FukuokaRailwaysTests.ground().population)
        XCTAssertTrue(population.hasJobs)
        XCTAssertTrue((6_000_000...7_200_000).contains(population.totalJobs), "\(population.totalJobs)")
        func around(_ latitude: Double, _ longitude: Double) throws -> (residents: Int, jobs: Int) {
            let radius = StationDemand.catchmentRadius
            let residents = try XCTUnwrap(population.people(within: radius, ofLatitude: latitude, longitude: longitude))
            let jobs = population.jobs.values.reduce(0.0) { $0 + $1.count(within: radius, ofLatitude: latitude, longitude: longitude) }
            return (residents, Int(jobs.rounded()))
        }
        for (name, latitude, longitude) in [("Tenjin", 33.5913, 130.3990), ("Hakata", 33.5897, 130.4207)] {
            let (residents, jobs) = try around(latitude, longitude)
            XCTAssertGreaterThan(jobs, 3 * residents, "\(name): \(residents) residents, \(jobs) jobs")
        }
        let (residents, jobs) = try around(33.5838, 130.3243)
        XCTAssertGreaterThan(residents, 2 * jobs, "Meinohama: \(residents) residents, \(jobs) jobs")
    }

    /// KUMAMOTO-GROUND: the ground reaches Kumamoto. Kinpozan (665 m)
    /// stands west of the city, the city's centre and the Chikugo plain
    /// are low and dry, the Ariake Sea is sea, and Aso Kumamoto Airport
    /// is on its plateau (some 190 m).
    func testTheGroundReachesKumamoto() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 32.8140, 130.6388), 665, accuracy: 25, "Kinpozan")
        for (name, latitude, longitude, range) in [
            ("Kumamoto Station", 32.7900, 130.6890, 0.0...30.0), ("Kumamoto Castle's town", 32.8030, 130.7080, 0...40),
            ("Kurume Station", 33.3203, 130.5014, 0...30), ("Shin-Tosu Station", 33.3706, 130.4905, 0...40),
            ("Aso Kumamoto Airport", 32.8373, 130.8551, 150...230),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue(range.contains(heights.height(latitude: latitude, longitude: longitude)), "\(name): \(heights.height(latitude: latitude, longitude: longitude))")
        }
        XCTAssertTrue(water.isWater(latitude: 32.9000, longitude: 130.3500), "the Ariake Sea")
        XCTAssertEqual(heights.height(latitude: 32.9000, longitude: 130.3500), 0, "the Ariake Sea")
    }

    /// Decision 997: the ground reaches Nagasaki Prefecture, west to
    /// Hirado. Inasayama (333 m) stands over Nagasaki's harbour, the towns
    /// by the stations are low and dry, and Omura Bay is sea.
    func testTheGroundReachesNagasaki() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 32.7539, 129.8492), 333, accuracy: 25, "Inasayama")
        for (name, latitude, longitude, range) in [
            ("Nagasaki Station", 32.7523, 129.8695, 0.0...30.0), ("Sasebo Station", 33.1660, 129.7240, 0...30),
            ("Isahaya Station", 32.8518, 130.0415, 0...30), ("Hirado's harbour town", 33.3687, 129.5537, 0...40),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue(range.contains(heights.height(latitude: latitude, longitude: longitude)), "\(name): \(heights.height(latitude: latitude, longitude: longitude))")
        }
        XCTAssertTrue(water.isWater(latitude: 32.9500, longitude: 129.8500), "Omura Bay")
        XCTAssertEqual(heights.height(latitude: 32.9500, longitude: 129.8500), 0, "Omura Bay")
    }

    /// Decision 1070: the ground reaches Kagoshima Prefecture's mainland,
    /// south to Cape Sata. Mount Kaimon (924 m) rises at the tip of the
    /// Satsuma Peninsula, the towns by the stations are low and dry,
    /// Kagoshima Airport sits on its plateau (~270 m), and Kinko Bay is sea.
    func testTheGroundReachesKagoshima() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 31.1800, 130.5284), 924, accuracy: 40, "Mount Kaimon")
        for (name, latitude, longitude, range) in [
            ("Kagoshima-Chuo Station", 31.5838, 130.5414, 0.0...30.0), ("Ibusuki Station", 31.2368, 130.6427, 0...30),
            ("Kokubu Station", 31.7437, 130.7634, 0...30), ("Nishi-Oyama Station", 31.1903, 130.5765, 20...100),
            ("Kagoshima Airport", 31.8012, 130.7160, 230...310),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue(range.contains(heights.height(latitude: latitude, longitude: longitude)), "\(name): \(heights.height(latitude: latitude, longitude: longitude))")
        }
        XCTAssertTrue(water.isWater(latitude: 31.5000, longitude: 130.6500), "Kinko Bay")
        XCTAssertEqual(heights.height(latitude: 31.5000, longitude: 130.6500), 0, "Kinko Bay")
    }

    /// Decision 1115: the ground reaches Yamaguchi Prefecture, north to Hagi
    /// and east to Iwakuni. Mount Jakuchi (1,337 m) is its highest, Mount
    /// Hinoyama (268 m) stands over the Kanmon Strait, the towns by the
    /// stations are low and dry, Akiyoshidai is a plateau, and the strait
    /// and the Suo-nada are sea.
    func testTheGroundReachesYamaguchi() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 33.97439, 130.96065), 268, accuracy: 40, "Mount Hinoyama")
        XCTAssertEqual(top(heights, 34.46736, 132.05440), 1337, accuracy: 60, "Mount Jakuchi")
        for (name, latitude, longitude, range) in [
            ("Shimonoseki Station", 33.9497, 130.9220, 0.0...30.0), ("Shin-Yamaguchi Station", 34.0941, 131.3965, 0...40),
            ("Yamaguchi Station", 34.1727, 131.4805, 0...60), ("Higashi-Hagi Station", 34.4170, 131.4105, 0...30),
            ("Iwakuni Station", 34.1720, 132.2255, 0...30), ("Akiyoshidai", 34.2527, 131.3097, 150...450),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue(range.contains(heights.height(latitude: latitude, longitude: longitude)), "\(name): \(heights.height(latitude: latitude, longitude: longitude))")
        }
        for (name, latitude, longitude) in [("Kanmon Strait", 33.9590, 130.9560), ("Suo-nada", 33.8500, 131.5000)] {
            XCTAssertTrue(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertEqual(heights.height(latitude: latitude, longitude: longitude), 0, name)
        }
    }

    /// Decision 1128: Oita and Miyazaki Prefectures, in the map since
    /// decisions 1070 and 1115, are whole on it. Nakadake of the Kuju
    /// mountains (1,791 m) is Kyushu's mainland's highest, Mount Sobo
    /// (1,756 m) is on their border; the towns by the stations are low
    /// and dry, and Beppu Bay and the Hyuga-nada are sea.
    func testTheGroundReachesOitaAndMiyazaki() throws {
        let (heights, water) = try ground()
        XCTAssertEqual(top(heights, 33.08636, 131.24914), 1791, accuracy: 60, "Nakadake")
        XCTAssertEqual(top(heights, 32.82833, 131.34722), 1756, accuracy: 60, "Mount Sobo")
        for (name, latitude, longitude, range) in [
            ("Oita Station", 33.2328, 131.6065, 0.0...30.0), ("Beppu Station", 33.2795, 131.5003, 0...40),
            ("Nobeoka Station", 32.5878, 131.6650, 0...30), ("Miyazaki Station", 31.9156, 131.4321, 0...30),
            ("Miyakonojo Station", 31.7228, 131.0658, 100...200), ("Yufuin Station", 33.2655, 131.3557, 400...500),
        ] {
            XCTAssertFalse(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertTrue(range.contains(heights.height(latitude: latitude, longitude: longitude)), "\(name): \(heights.height(latitude: latitude, longitude: longitude))")
        }
        for (name, latitude, longitude) in [("Beppu Bay", 33.3000, 131.6000), ("Hyuga-nada", 32.2000, 131.7000)] {
            XCTAssertTrue(water.isWater(latitude: latitude, longitude: longitude), name)
            XCTAssertEqual(heights.height(latitude: latitude, longitude: longitude), 0, name)
        }
    }

    /// The ground across the edges the map had (33.52°N and 130.48°E) has
    /// no step: the heights either side of each, 60 m apart, differ by
    /// what a slope does, nowhere by a wall.
    func testTheOldEdgesHaveNoStep() throws {
        let (heights, water) = try ground()
        var worst = 0.0
        for index in 0..<400 {
            let longitude = 130.29 + (130.48 - 130.29) * (Double(index) + 0.5) / 400
            let latitude = 33.52 + (33.72 - 33.52) * (Double(index) + 0.5) / 400
            for (a, b) in [((33.5203, longitude), (33.5197, longitude)), ((latitude, 130.4797), (latitude, 130.4803))] {
                guard !water.isWater(latitude: a.0, longitude: a.1), !water.isWater(latitude: b.0, longitude: b.1) else { continue }
                worst = max(worst, abs(heights.height(latitude: a.0, longitude: a.1) - heights.height(latitude: b.0, longitude: b.1)))
            }
        }
        // 60 m apart on Aburayama's and Sangun's slopes: at most 1 in 1.
        XCTAssertLessThan(worst, 60, "the steepest 60 m across an old edge")
    }

    /// The pack lists its ground and credits where it comes from.
    func testThePackListsItsGround() throws {
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka))
        let manifest = try JSONSerialization.jsonObject(with: pack.file("pack", "json")) as? [String: Any]
        let files = try XCTUnwrap(manifest?["files"] as? [String: Any])
        for name in ["population.json", "basemap.pmtiles", "heights.dat", "water.json", "terrain.pmtiles", "airfields.json", "no_build.json", "place_names.json"] {
            XCTAssertNotNil(files[name], name)
        }
        let licences = try XCTUnwrap(manifest?["licences"] as? [String: String])
        XCTAssertTrue(licences.values.contains { $0.contains("国土地理院の標高タイルを加工して作成") })
        XCTAssertTrue(licences.values.contains { $0.contains("「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成") })
        XCTAssertFalse(licences.keys.contains("WorldPop"), "the map's people are the census's now")
        for language in DisplayLanguage.allCases {
            let section = try XCTUnwrap(DataSourceCredits.sections(in: language, overseas: [.fukuoka]).first { $0.id == "fukuokaRailways" })
            XCTAssertEqual(section.credits.map(\.id), ["fukuokaSubway", "kyushuShinkansen", "nishiKyushuShinkansen", "relayKamome", "hohiLine", "nippoLine", "sanyoShinkansen", "kumamotoTram", "nagasakiTram", "kagoshimaTram", "kitakyushuMonorail", "fukuokaMap", "fukuokaBuildings", "fukuokaTerrain", "fukuokaStreetLevels", "fukuokaPopulation", "fukuokaWeather", "fukuokaAirport", "kyushuAirports", "fukuokaPlaceNames"])
        }
    }
}
