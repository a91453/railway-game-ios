import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1999: the real place under the network overview: that it lies
/// where the game's own things do on all five real maps, at every zoom, that
/// a map with no real place has none, and that it costs a bounded amount;
/// decision 2175: that a map in parts is drawn whole as far as they reach;
/// decision 2186: that the first part alone has all of it from far out, and
/// that Japan's places are in Japanese in a Japanese interface.
final class NetworkOverviewBackdropTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let resources = root.appendingPathComponent("RailwayGameApp/Resources")
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    private static let sizes = [ScreenSize(width: 390, height: 300), ScreenSize(width: 402, height: 720), ScreenSize(width: 340, height: 700),
                                ScreenSize(width: 1_024, height: 900)]

    private struct Region {
        let name: String
        let folder: String?
        /// Places by latitude and longitude: in the sea, a lake or a river,
        /// and on land beside it.
        let wet: [(Double, Double)]
        let dry: [(Double, Double)]
        /// Where the map is looked at closely.
        let town: (Double, Double)
    }

    private static let regions = [
        // The strait and the Pacific; Taipei Main Station, Taichung, Hualien.
        Region(name: "Taiwan", folder: nil, wet: [(24.4, 120.2), (23.5, 121.8), (22.55, 120.2)],
               dry: [(25.0479, 121.517), (24.137, 120.6869), (23.9926, 121.601)], town: (25.0479, 121.517)),
        // Victoria Harbour, the sea south of the island; Tsim Sha Tsui, the Peak.
        Region(name: "Hong Kong", folder: "hongkong", wet: [(22.2905, 114.1640), (22.18, 114.2)],
               dry: [(22.302, 114.172), (22.271, 114.150)], town: (22.302, 114.172)),
        // Hakata Bay, the Ariake Sea; Hakata Station, Kumamoto Castle.
        Region(name: "Kyushu", folder: "fukuoka", wet: [(33.63, 130.32), (32.95, 130.35)],
               dry: [(33.5897, 130.4207), (32.8062, 130.7058)], town: (33.5897, 130.4207)),
        // Osaka Bay, Lake Biwa; Kyoto and Osaka stations.
        Region(name: "Kansai", folder: "kansai", wet: [(34.55, 135.25), (35.25, 136.08)],
               dry: [(34.9858, 135.7588), (34.7025, 135.4959)], town: (34.7025, 135.4959)),
        // The Kemijoki below the town; the station.
        Region(name: "Rovaniemi", folder: "rovaniemi", wet: [(66.4975, 25.7400)], dry: [(66.4977, 25.7046)], town: (66.5, 25.72)),
    ]

    private static func mapped(_ file: URL) throws -> Data { try Data(contentsOf: file, options: .alwaysMapped) }

    private static func packs() throws -> URL { resources.appendingPathComponent("MapPacks") }

    /// The base map as the app holds it on `region`'s map: Taiwan's file and
    /// those of the city's parts, or only of its `main` one.
    private static func baseMap(_ region: Region, onlyMain: Bool = false) throws -> BaseMapTiles {
        let folders = try region.folder.map { folder in
            try FileManager.default.contentsOfDirectory(atPath: packs().path).filter { $0 == folder || (!onlyMain && $0.hasPrefix(folder + "-")) }.sorted()
        } ?? []
        return try BaseMapTiles(data: mapped(resources.appendingPathComponent("BaseMap/taiwan.pmtiles")),
                                cities: folders.map { try mapped(packs().appendingPathComponent("\($0)/basemap.pmtiles")) })
    }

    private static func place(_ region: Region) throws -> (frame: RealWorldFrame, region: WorldRegion) {
        guard let folder = region.folder else {
            return (RealWorldFrame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds), WorldRegion(bounds: WholeTaiwan.bounds))
        }
        let extent = try MapPack.extent(ofManifest: Data(contentsOf: packs().appendingPathComponent("\(folder)/pack.json")))
        let anchor = try XCTUnwrap(extent.anchor), bounds = try XCTUnwrap(extent.bounds)
        return (RealWorldFrame(anchor: anchor, bounds: bounds), WorldRegion(bounds: bounds))
    }

    private static func backdrop(_ region: Region, onlyMain: Bool = false, population: PopulationGrid? = nil) throws -> NetworkOverviewBackdrop {
        let place = try place(region)
        return try XCTUnwrap(NetworkOverviewBackdrop(baseMap: baseMap(region, onlyMain: onlyMain), frame: place.frame, region: place.region,
                                                     population: population), region.name)
    }

    /// Whether the world point is under one of `tiles`' water, by the
    /// winding rule it is filled with.
    private func isWet(_ x: Double, _ y: Double, in tiles: [NetworkOverviewBackdrop.Tile], of backdrop: NetworkOverviewBackdrop) -> Bool {
        tiles.contains { tile in
            let area = backdrop.area(of: tile.id), side = NetworkOverviewBackdrop.Tile.side
            let at = (x: (x - area.minX) / area.width * side, y: (y - area.minY) / area.height * side)
            var winding = 0
            for ring in tile.water {
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    let a = (x: Double(a.x), y: Double(a.y)), b = (x: Double(b.x), y: Double(b.y))
                    guard (a.y <= at.y) != (b.y <= at.y) else { continue }
                    if a.x + (at.y - a.y) / (b.y - a.y) * (b.x - a.x) > at.x { winding += b.y > a.y ? 1 : -1 }
                }
            }
            return winding != 0
        }
    }

    // MARK: - Where it lies

    func testATileLiesInTheWorldWhereItsPlaceOnTheEarthDoes() throws {
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), frame = try Self.place(region).frame
            for zoom in 0...14 {
                let count = Double(1 << zoom)
                let x = Int((region.town.1 + 180) / 360 * count)
                let sine = sin(region.town.0 * .pi / 180)
                let y = Int((0.5 - log((1 + sine) / (1 - sine)) / (4 * .pi)) * count)
                let area = backdrop.area(of: .init(zoom: zoom, x: x, y: y))
                // The tile's corners by the tiles' own definition, laid down
                // as the game lays a station down.
                func corner(_ x: Int, _ y: Int) -> (x: Double, y: Double) {
                    let latitude = atan(sinh(.pi * (1 - 2 * Double(y) / count))) * 180 / .pi
                    let at = frame.worldPosition(latitude: latitude, longitude: Double(x) / count * 360 - 180)
                    return (at.x, at.y)
                }
                let first = corner(x, y), last = corner(x + 1, y + 1)
                // To a centimetre or so, from the whole Earth down.
                XCTAssertEqual(area.minX, first.x, accuracy: 1, "\(region.name) \(zoom)")
                XCTAssertEqual(area.minY, first.y, accuracy: 1, "\(region.name) \(zoom)")
                XCTAssertEqual(area.maxX, last.x, accuracy: 1, "\(region.name) \(zoom)")
                XCTAssertEqual(area.maxY, last.y, accuracy: 1, "\(region.name) \(zoom)")
            }
        }
    }

    func testTheSeaIsWhereTheSeaIsAndTheStationsStandOnLandFarOutAndCloseUp() throws {
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), place = try Self.place(region)
            for (places, wet) in [(region.wet, true), (region.dry, false)] {
                for at in places {
                    let point = place.frame.worldPosition(latitude: at.0, longitude: at.1)
                    // A river is a line, not water, far out.
                    let magnifications: [Double] = region.name == "Rovaniemi" ? [16, 64] : [1, 4, 16, 64]
                    for magnification in magnifications {
                        var view = NetworkOverviewProjection(region: place.region, size: Self.sizes[1]).zoomed(by: magnification)
                        let on = view.screenPoint(worldX: point.x, worldY: point.y)
                        view = view.panned(byX: 201 - on.x, y: 360 - on.y)
                        let tiles = backdrop.tiles(for: view).map(backdrop.read)
                        XCTAssertEqual(isWet(point.x, point.y, in: tiles, of: backdrop), wet, "\(region.name) \(at) at \(magnification)")
                    }
                }
            }
        }
    }

    func testEveryRealMapHasCoastRoadsAndTownsWhenItIsOpened() throws {
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), place = try Self.place(region)
            let whole = NetworkOverviewProjection(region: place.region, size: Self.sizes[1])
            let tiles = backdrop.tiles(for: whole).map(backdrop.read)
            XCTAssertFalse(tiles.allSatisfy(\.water.isEmpty), "\(region.name): water")
            XCTAssertFalse(tiles.allSatisfy { ($0.roads[.motorway] ?? []).isEmpty }, "\(region.name): main roads")
            XCTAssertFalse(tiles.allSatisfy(\.places.isEmpty), "\(region.name): places")
        }
    }

    /// With the first part, which has the far tiles, damaged: they are made
    /// of the closer tiles of the others.
    func testAMapWithoutItsFarTilesIsDrawnFarOutFromItsCloserOnes() throws {
        let backdrop = try Self.backdrop(Self.regions[3], parts: Self.partFolders("kansai"), damaged: ["kansai"])
        let tiles = backdrop.wholeMap.map(backdrop.read)
        // Maizuru's bay and Kyoto.
        for (at, wet) in [((35.60, 135.35), true), ((35.0116, 135.7681), false)] {
            let point = backdrop.frame.worldPosition(latitude: at.0, longitude: at.1)
            XCTAssertEqual(isWet(point.x, point.y, in: tiles, of: backdrop), wet, "\(at)")
        }
        XCTAssertTrue(tiles.contains { $0.places.contains { $0.name(in: .traditionalChinese) == "京都市" } })
    }

    // MARK: - A map in parts (decisions 2175 and 2186)

    /// Cities far apart on the two maps that come in parts, with the sea or
    /// the lake beside each.
    private static let cities = [
        "Kansai": [("大阪市", 34.6937, 135.5023), ("京都市", 35.0116, 135.7681), ("神戶市", 34.6901, 135.1955), ("奈良市", 34.6851, 135.8048),
                   ("大津市", 35.0045, 135.8686), ("和歌山市", 34.2306, 135.1708)],
        "Kyushu": [("福岡市", 33.5902, 130.4017), ("熊本市", 32.8032, 130.7079), ("長崎市", 32.7503, 129.8779), ("鹿兒島市", 31.5969, 130.5571),
                   ("大分市", 33.2396, 131.6093), ("宮崎市", 31.9077, 131.4202)],
    ]

    /// The iPad's overview, upright and on its side.
    private static let iPads = [ScreenSize(width: 820, height: 1_000), ScreenSize(width: 1_180, height: 760)]

    private static func partFolders(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: packs().path).filter { $0.hasPrefix(folder + "-") }.sorted()
    }

    /// `region`'s backdrop with only `parts` beside its own file downloaded,
    /// those `damaged` with nothing in them that can be read.
    private static func backdrop(_ region: Region, parts: [String], damaged: Set<String> = []) throws -> NetworkOverviewBackdrop {
        let place = try place(region), folder = try XCTUnwrap(region.folder)
        let cities = try ([folder] + parts).map { name in
            var data = try mapped(packs().appendingPathComponent("\(name)/basemap.pmtiles"))
            if damaged.contains(name) {
                let start = data.startIndex + (try PMTilesArchive(data: data)).tileDataOffset
                data = data[..<start] + Data(count: data.endIndex - start)
            }
            return data
        }
        let tiles = try BaseMapTiles(data: mapped(resources.appendingPathComponent("BaseMap/taiwan.pmtiles")), cities: cities)
        return try XCTUnwrap(NetworkOverviewBackdrop(baseMap: tiles, frame: place.frame, region: place.region, population: nil), region.name)
    }

    /// The cities of ``cities`` whose name and main roads are on `tiles`.
    private func drawn(_ region: Region, on tiles: [NetworkOverviewBackdrop.Tile], of backdrop: NetworkOverviewBackdrop) throws -> Set<String> {
        let frame = try Self.place(region).frame, reach = 15_000 * Self.metre
        return Set(try XCTUnwrap(Self.cities[region.name]).filter { city in
            let at = frame.worldPosition(latitude: city.1, longitude: city.2)
            func isNear(_ x: Double, _ y: Double) -> Bool { abs(x - at.x) < reach && abs(y - at.y) < reach }
            return tiles.contains { tile in tile.places.contains { $0.name(in: .traditionalChinese) == city.0 && isNear($0.point.x, $0.point.y) } }
                && tiles.contains { tile in
                    let area = backdrop.area(of: tile.id), unit = area.width / NetworkOverviewBackdrop.Tile.side
                    return (tile.roads[.motorway] ?? []).joined().contains { isNear(area.minX + Double($0.x) * unit, area.minY + Double($0.y) * unit) }
                }
        }.map(\.0))
    }

    private func assertNoPlaceTwice(_ tiles: [NetworkOverviewBackdrop.Tile], _ message: String) {
        var points: [String: [MiniMap.WorldPoint]] = [:]
        for place in tiles.flatMap(\.places) {
            let name = place.name(in: .traditionalChinese)
            for other in points[name] ?? [] {
                XCTAssertGreaterThan(max(abs(other.x - place.point.x), abs(other.y - place.point.y)), 500 * Self.metre, "\(name) twice: \(message)")
            }
            points[name, default: []].append(place.point)
        }
    }

    /// The tiles `archive` lists, by their number along the curve.
    private static func ids(in archive: PMTilesArchive) throws -> [UInt64] {
        func ids(_ directory: [PMTilesArchive.Entry]) throws -> [UInt64] {
            try directory.flatMap { entry in
                entry.runLength > 0 ? (0..<UInt64(entry.runLength)).map { entry.tileID + $0 }
                    : try ids(archive.entries(offset: archive.leafOffset + entry.offset, length: entry.length))
            }
        }
        return try ids(archive.entries(offset: archive.rootOffset, length: archive.rootLength))
    }

    /// Every tile there is, not only those looked at: none in two packs, and
    /// those of zooms 0 to 8 all in the one always downloaded.
    func testTheFarTilesAreAllInTheFirstPartAndNoTileIsInTwo() throws {
        let closer = PMTilesArchive.tileID(zoom: 9, x: 0, y: 0)
        for (region, far) in [(Self.regions[3], 99), (Self.regions[2], 138)] {
            let archives = try Self.backdrop(region).archives
            var seen: Set<UInt64> = [], twice = 0
            for (number, archive) in archives.enumerated() {
                let ids = try Self.ids(in: archive)
                for id in ids where !seen.insert(id).inserted { twice += 1 }
                XCTAssertEqual(ids.count { $0 < closer }, number == 0 ? far : 0, "\(region.name) \(number)")
                XCTAssertEqual(archive.minimumZoom, number == 0 ? 0 : 9, "\(region.name) \(number)")
                XCTAssertEqual(archive.maximumZoom, 14)
            }
            XCTAssertEqual(twice, 0, region.name)
        }
    }

    /// How every new game in Osaka or Fukuoka begins: the other prefectures
    /// not downloaded.
    func testTheFirstPartAloneShowsTheWholeMapFromFarOut() throws {
        for region in Self.regions {
            guard let cities = Self.cities[region.name] else { continue }
            let alone = try Self.backdrop(region, onlyMain: true), whole = try Self.backdrop(region)
            let base = try XCTUnwrap(alone.archives.first)
            XCTAssertEqual(alone.archives.count, 1)
            // MapLibre asks a file for no tile outside its bounds: the first
            // part's reach over the whole map.
            for city in cities {
                XCTAssertTrue(base.covers(latitudeE7: Int64(city.1 * 1e7), longitudeE7: Int64(city.2 * 1e7)), city.0)
            }
            var ids = alone.wholeMap
            while let zoom = ids.first?.zoom, zoom <= 8 {
                for id in ids {
                    XCTAssertNotNil(try base.tile(zoom: id.zoom, x: id.x, y: id.y), "\(region.name) \(id)")
                    let (one, all) = (alone.read(id), whole.read(id))
                    XCTAssertEqual(one.water, all.water, "\(id)")
                    XCTAssertEqual(one.roads, all.roads, "\(id)")
                    XCTAssertEqual(Set(one.places), Set(all.places), "\(id)")
                }
                ids = ids.flatMap(\.children).filter { alone.area(of: $0).intersects(alone.region) }
            }
            for size in Self.sizes + Self.iPads {
                let view = NetworkOverviewProjection(region: alone.region, size: size)
                let tiles = alone.tiles(for: view).map(alone.read)
                XCTAssertTrue(tiles.allSatisfy { !$0.water.isEmpty }, "\(region.name) \(size): the sea or a lake on each")
                XCTAssertEqual(try drawn(region, on: tiles, of: alone), Set(cities.map(\.0)), "\(region.name) \(size)")
                assertNoPlaceTwice(tiles, "\(region.name) \(size)")
            }
        }
    }

    /// What reading a tile from the first part that has it rests on.
    func testNoTileIsInTwoParts() throws {
        for region in Self.regions where Self.cities[region.name] != nil {
            let backdrop = try Self.backdrop(region)
            XCTAssertEqual(backdrop.archives.count, region.name == "Kansai" ? 6 : 8)
            var ids = backdrop.wholeMap
            while let zoom = ids.first?.zoom, zoom <= 11 {
                for id in ids {
                    let holders = try backdrop.archives.count { try $0.tile(zoom: id.zoom, x: id.x, y: id.y) != nil }
                    XCTAssertEqual(holders, 1, "\(region.name) \(id)")
                }
                ids = ids.flatMap(\.children).filter { backdrop.area(of: $0).intersects(backdrop.region) }
            }
        }
    }

    func testAMapWithAllItsPartsShowsEveryCityBeforeAnythingIsBuilt() throws {
        for region in Self.regions {
            guard let cities = Self.cities[region.name] else { continue }
            let backdrop = try Self.backdrop(region)
            for size in Self.sizes + Self.iPads {
                let view = NetworkOverviewProjection(region: backdrop.region, size: size)
                let tiles = backdrop.tiles(for: view).map(backdrop.read)
                XCTAssertTrue(tiles.allSatisfy { !$0.water.isEmpty }, "\(region.name) \(size): the sea or a lake on each")
                XCTAssertEqual(try drawn(region, on: tiles, of: backdrop), Set(cities.map(\.0)), "\(region.name) \(size)")
                assertNoPlaceTwice(tiles, "\(region.name) \(size)")
            }
            let whole = backdrop.wholeMap.map(backdrop.read)
            XCTAssertEqual(try drawn(region, on: whole, of: backdrop), Set(cities.map(\.0)), "\(region.name): the whole map's")
        }
    }

    /// With Shiga's part and not Kyoto's: where only Kyoto's has the closer
    /// tiles, the far ones (since decision 2186 all in the first part) are
    /// drawn in their place.
    func testWhereAPartIsMissingTheLargerTileIsDrawn() throws {
        let region = Self.regions[3], backdrop = try Self.backdrop(region, parts: ["kansai-shiga"])
        for size in Self.sizes + Self.iPads {
            let view = NetworkOverviewProjection(region: backdrop.region, size: size)
            let tiles = backdrop.tiles(for: view).map(backdrop.read)
            XCTAssertEqual(try drawn(region, on: tiles, of: backdrop), ["大阪市", "京都市", "神戶市", "奈良市", "大津市", "和歌山市"], "\(size)")
            assertNoPlaceTwice(tiles, "\(size)")
            XCTAssertLessThanOrEqual(tiles.reduce(0) { $0 + $1.pointCount }, 40_000)
            // Maizuru's bay, on a tile of Kyoto's; Nara's hills, of Nara's.
            for (at, wet) in [((35.60, 135.35), true), ((34.45, 135.95), false)] {
                let point = backdrop.frame.worldPosition(latitude: at.0, longitude: at.1)
                XCTAssertEqual(isWet(point.x, point.y, in: tiles, of: backdrop), wet, "\(at) \(size)")
            }
        }
        // Close up as well, all of a tile from far out.
        let kyoto = backdrop.frame.worldPosition(latitude: 35.0116, longitude: 135.7681)
        var view = NetworkOverviewProjection(region: backdrop.region, size: Self.sizes[1]).zoomed(by: 12)
        let on = view.screenPoint(worldX: kyoto.x, worldY: kyoto.y)
        view = view.panned(byX: 201 - on.x, y: 360 - on.y)
        XCTAssertTrue(try drawn(region, on: backdrop.tiles(for: view).map(backdrop.read), of: backdrop).contains("京都市"))
    }

    /// Whichever parts there are, none takes away what the others show.
    func testEveryPartAddsToTheMapAndOneDamagedIsAsOneMissing() throws {
        for region in Self.regions where Self.cities[region.name] != nil {
            let folder = try XCTUnwrap(region.folder)
            let view = NetworkOverviewProjection(region: try Self.place(region).region, size: Self.iPads[0])
            func seen(_ parts: [String], damaged: Set<String> = []) throws -> Set<String> {
                let backdrop = try Self.backdrop(region, parts: parts, damaged: damaged)
                let tiles = backdrop.tiles(for: view).map(backdrop.read)
                assertNoPlaceTwice(tiles, "\(parts) \(damaged)")
                for city in Self.cities[region.name] ?? [] {
                    let at = backdrop.frame.worldPosition(latitude: city.1, longitude: city.2)
                    XCTAssertFalse(isWet(at.x, at.y, in: tiles, of: backdrop), "\(city.0) is no sea: \(parts) \(damaged)")
                }
                return try drawn(region, on: tiles, of: backdrop)
            }
            let all = try Self.partFolders(folder)
            let base = try seen([])
            XCTAssertTrue(base.contains(region.name == "Kansai" ? "大阪市" : "福岡市"), "\(base)")
            for part in all {
                XCTAssertTrue(try seen([part]).isSuperset(of: base), part)
                let without = all.filter { $0 != part }
                XCTAssertEqual(try seen(all, damaged: [part]), try seen(without), part)
            }
        }
    }

    func testWhatIsCutToASquareStaysInItAndClosed() {
        typealias Point = NetworkOverviewBackdrop.Point
        func points(_ values: [(Float, Float)]) -> [Point] { values.map { Point(x: $0.0, y: $0.1) } }
        let square = NetworkOverviewBackdrop.Square(corner: Point(x: 0, y: 0), side: 100)
        // In, out and in again; past a corner; along it all.
        XCTAssertEqual(NetworkOverviewBackdrop.cut(points([(50, 50), (150, 50), (150, 80), (50, 80)]), to: square),
                       [points([(50, 50), (100, 50)]), points([(100, 80), (50, 80)])])
        XCTAssertEqual(NetworkOverviewBackdrop.cut(points([(-50, 10), (150, 10)]), to: square), [points([(0, 10), (100, 10)])])
        XCTAssertTrue(NetworkOverviewBackdrop.cut(points([(-50, 40), (40, -60)]), to: square).isEmpty)
        XCTAssertTrue(NetworkOverviewBackdrop.cut(points([(-50, -10), (150, -10)]), to: square).isEmpty)
        let around = NetworkOverviewBackdrop.cutRing(points([(-50, -50), (150, -50), (150, 150), (-50, 150), (-50, -50)]), to: square)
        XCTAssertEqual(around.first, around.last)
        XCTAssertEqual(Set(around), Set(points([(0, 0), (100, 0), (100, 100), (0, 100)])))
        XCTAssertTrue(NetworkOverviewBackdrop.cutRing(points([(200, 0), (300, 0), (300, 90), (200, 0)]), to: square).isEmpty)
    }

    // MARK: - Where there is none

    func testAMapWithNoRealPlaceOrNoFileKeepsItsPlainGround() throws {
        let taiwan = try Self.baseMap(Self.regions[0])
        XCTAssertNil(NetworkOverviewBackdrop(baseMap: taiwan, world: .newGame(eventSeed: 1), population: nil), "a blank map")
        let real = GameWorld.newWholeTaiwanGame()
        XCTAssertNil(NetworkOverviewBackdrop(baseMap: nil, world: real, population: nil), "no file")
        XCTAssertNotNil(NetworkOverviewBackdrop(baseMap: taiwan, world: real, population: nil))
        // A real place the app has no base map of, and Kyushu's without its
        // download: Taiwan's file, which reaches over it far out, is not it.
        let london = try XCTUnwrap(GeoAnchor(latitudeDegrees: 51.5, longitudeDegrees: -0.12))
        let place = try Self.place(Self.regions[2])
        for (frame, region) in [(RealWorldFrame(anchor: london, bounds: .standard), WorldRegion(bounds: .standard)), (place.frame, place.region)] {
            XCTAssertNil(NetworkOverviewBackdrop(baseMap: taiwan, frame: frame, region: region, population: nil))
        }
    }

    // MARK: - What it costs

    func testAViewTakesFewTilesNoLargerThanTheyAreDrawnFor() throws {
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), place = try Self.place(region)
            XCTAssertLessThanOrEqual(backdrop.wholeMap.count, 4, region.name)
            for size in Self.sizes {
                var view = NetworkOverviewProjection(region: place.region, size: size)
                while true {
                    let tiles = backdrop.tiles(for: view), zoom = backdrop.zoom(pointsPerUnit: view.pointsPerUnit)
                    let side = backdrop.area(of: .init(zoom: zoom, x: 0, y: 0)).width * view.pointsPerUnit
                    XCTAssertGreaterThan(side, 319.9, region.name)
                    if zoom < 14 { XCTAssertLessThanOrEqual(side, 640.1, region.name) }
                    let across = 1.5 * size.width / side + 2, down = 1.5 * size.height / side + 2
                    XCTAssertLessThanOrEqual(Double(tiles.count), across * down, "\(region.name) \(size) \(zoom)")
                    XCTAssertEqual(Set(tiles).count, tiles.count)
                    // All of the map in view is on one of them.
                    let seen = view.visibleRegion
                    for (x, y) in [(seen.minX, seen.minY), (seen.maxX, seen.minY), (seen.minX, seen.maxY), (seen.maxX, seen.maxY)] {
                        let at = (x: min(max(x, place.region.minX), place.region.maxX), y: min(max(y, place.region.minY), place.region.maxY))
                        XCTAssertTrue(tiles.contains {
                            let area = backdrop.area(of: $0)
                            return area.minX - 1...area.maxX + 1 ~= at.x && area.minY - 1...area.maxY + 1 ~= at.y
                        }, "\(region.name) \(zoom)")
                    }
                    guard view.canZoomIn else { break }
                    view = view.zoomed(by: 1.6)
                }
            }
        }
    }

    /// What is drawn again in every frame of a drag, over the densest part
    /// of each map.
    func testAFrameDrawsABoundedNumberOfPoints() throws {
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), place = try Self.place(region)
            let town = place.frame.worldPosition(latitude: region.town.0, longitude: region.town.1)
            var view = NetworkOverviewProjection(region: place.region, size: Self.sizes[1])
            var read: [NetworkOverviewBackdrop.TileID: Int] = [:]
            while true {
                let on = view.screenPoint(worldX: town.x, worldY: town.y)
                let centred = view.panned(byX: view.size.width / 2 - on.x, y: view.size.height / 2 - on.y)
                var points = 0
                for id in backdrop.tiles(for: centred) where backdrop.area(of: id).intersects(centred.visibleRegion) {
                    let count = read[id] ?? backdrop.read(id).pointCount
                    read[id] = count
                    points += count
                }
                if ProcessInfo.processInfo.environment["BACKDROP_REPORT"] != nil {
                    print("BACKDROP \(region.name) zoom \(backdrop.zoom(pointsPerUnit: view.pointsPerUnit)) points \(points)")
                }
                XCTAssertLessThanOrEqual(points, 40_000, "\(region.name) at \(backdrop.zoom(pointsPerUnit: view.pointsPerUnit))")
                guard view.canZoomIn else { break }
                view = view.zoomed(by: 2)
            }
        }
    }

    /// Where a tile is cut its water has an edge that is no coast: drawn,
    /// it is a line across the land beside it.
    func testNoCoastIsDrawnAlongATilesCut() throws {
        typealias Point = NetworkOverviewBackdrop.Point
        func points(_ values: [(Float, Float)]) -> [Point] { values.map { Point(x: $0.0, y: $0.1) } }
        // A river's mouth, cut 64 past the tile's left and lower edges.
        let ring = points([(-64, 100), (500, 200), (600, 4_160), (-64, 4_160), (-64, 100)])
        XCTAssertEqual(NetworkOverviewBackdrop.edges(of: ring, within: .init(corner: Point(x: 0, y: 0), side: 4_096)), [points([(-64, 100), (500, 200), (600, 4_160)])])
        for region in Self.regions {
            let backdrop = try Self.backdrop(region), place = try Self.place(region)
            for id in backdrop.tiles(for: NetworkOverviewProjection(region: place.region, size: Self.sizes[1])) {
                for edge in backdrop.read(id).coast {
                    for (a, b) in zip(edge, edge.dropFirst()) {
                        XCTAssertFalse(max(a.x, b.x) < 0 || max(a.y, b.y) < 0 || min(a.x, b.x) > 4_096 || min(a.y, b.y) > 4_096, "\(region.name) \(id)")
                    }
                }
            }
        }
    }

    func testTheTilesKeptAreBoundedAndThoseInViewStay() {
        typealias ID = NetworkOverviewBackdrop.TileID
        let whole = ID(zoom: 6, x: 53, y: 27)
        var tiles = NetworkOverviewBackdropTiles<Int>(wholeMap: [whole])
        tiles.keep(0, points: 1_000, as: whole, shown: [])
        let view = (0..<4).map { ID(zoom: 9, x: 53 * 8 + $0, y: 27 * 8) }
        XCTAssertEqual(tiles.pieces(for: view).map(\.id), [whole], "the larger tile stands in, drawn once for all four")
        XCTAssertEqual(tiles.pieces(for: view).map(\.within), [view])
        tiles.keep(2, points: 9_000, as: view[2], shown: view)
        XCTAssertEqual(tiles.pieces(for: view).map(\.id), [whole, view[2]])
        XCTAssertEqual(tiles.pieces(for: view).map(\.within), [[view[0], view[1], view[3]], []])
        for (number, id) in view.enumerated() { tiles.keep(number, points: 9_000, as: id, shown: view) }
        XCTAssertEqual(tiles.pieces(for: view).map(\.drawing), [0, 1, 2, 3])
        XCTAssertTrue(tiles.pieces(for: view).allSatisfy(\.within.isEmpty))
        for number in 0..<200 {
            tiles.keep(number, points: 9_000, as: ID(zoom: 12, x: number, y: 0), shown: view)
            XCTAssertLessThanOrEqual(tiles.pointCount, NetworkOverviewBackdropTiles<Int>.mostPoints)
        }
        XCTAssertTrue((view + [whole]).allSatisfy(tiles.has))
        XCTAssertFalse(tiles.has(ID(zoom: 12, x: 0, y: 0)), "the longest unseen goes first")
        XCTAssertTrue(tiles.has(ID(zoom: 12, x: 199, y: 0)))
        XCTAssertTrue(tiles.pieces(for: [ID(zoom: 6, x: 0, y: 0)]).isEmpty, "nothing read there yet")
    }

    func testRoadsCutAtEveryBridgeAreJoinedAndStraightened() {
        func line(_ points: (Float, Float)...) -> [NetworkOverviewBackdrop.Point] { points.map { .init(x: $0.0, y: $0.1) } }
        let road = NetworkOverviewBackdrop.joined([
            line((100, 0), (200, 1)), line((0, 0), (100, 0)), line((300, 0), (200, 1)), line((300, 0), (300, 200)),
        ])
        XCTAssertEqual(road.count, 1)
        XCTAssertEqual(Set([road[0].first!, road[0].last!]), Set(line((0, 0), (300, 200))))
        XCTAssertEqual(road[0].count, 3, "what bends stays")
        // At a junction nothing is joined; a ring stays a ring.
        XCTAssertEqual(NetworkOverviewBackdrop.joined([line((0, 0), (9, 9)), line((9, 9), (20, 0)), line((9, 9), (9, 30))]).count, 3)
        let ring = NetworkOverviewBackdrop.joined([line((0, 0), (90, 0), (90, 90)), line((90, 90), (0, 90), (0, 0))])
        XCTAssertEqual(ring.map(\.count), [5])
    }

    // MARK: - The names

    private static func place(_ name: String, _ kind: NetworkOverviewPlace.Kind, x: Double, y: Double, people: Int) -> NetworkOverviewPlace {
        NetworkOverviewPlace(kind: kind, point: .init(x: x * metre, y: y * metre), weight: people,
                             names: [.english: name, .traditionalChinese: name, .japanese: name])
    }

    func testTheLargerPlaceIsNamedFirstWithRoomRoundItAndClearOfTheStations() {
        let projection = NetworkOverviewProjection(
            region: WorldRegion(minX: 0, minY: 0, maxX: 40_000 * Self.metre, maxY: 40_000 * Self.metre), size: ScreenSize(width: 432, height: 432)
        )
        let ranked = NetworkOverviewPlaceNames.ranked([
            Self.place("Sakai", .city, x: 20_500, y: 20_500, people: 300), Self.place("Osaka", .city, x: 20_000, y: 20_000, people: 900),
            Self.place("Town", .town, x: 8_000, y: 8_000, people: 5_000), Self.place("Osaka", .city, x: 20_000, y: 20_000, people: 900),
            Self.place("Hamlet", .village, x: 30_000, y: 8_000, people: 9_000),
        ])
        XCTAssertEqual(ranked.map { $0.name(in: .english) }, ["Osaka", "Sakai", "Town", "Hamlet"], "one from two tiles is one")
        func labels(names: [NetworkOverviewNames.Label] = [], stations: [MiniMap.StationMark] = [], isQuiet: Bool = false) -> [NetworkOverviewPlaceNames.Label] {
            NetworkOverviewPlaceNames.labels(of: ranked, names: names, stations: stations, projection: projection, isQuiet: isQuiet, in: .english)
        }
        XCTAssertEqual(labels().map(\.name), ["Osaka", "Town"], "no room for the one beside it, and too far out for a village")
        XCTAssertEqual(labels(isQuiet: true).map(\.name), ["Osaka"], "under a layer the cities alone")
        let middle = projection.screenPoint(worldX: 20_000 * Self.metre, worldY: 20_000 * Self.metre)
        XCTAssertEqual(labels()[0].point, middle)
        // A station where the city is: the name stands beside its dot.
        let station = MiniMap.StationMark(id: StationID(rawValue: 1), name: "S", point: .init(x: 20_000 * Self.metre, y: 20_000 * Self.metre))
        let moved = labels(stations: [station])[0].point
        XCTAssertGreaterThan(abs(moved.y - middle.y), 8)
        // Its name there: never one over the other.
        let name = NetworkOverviewNames.Label(id: StationID(rawValue: 1), name: "Osaka Station", point: ScreenPoint(x: middle.x + 6, y: middle.y))
        for label in labels(names: [name], stations: [station]) where label.name == "Osaka" {
            XCTAssertFalse(abs(label.point.y - name.point.y) < 15 && label.point.x > name.point.x - 20)
        }
    }

    /// Where 臺北市 and 新北市 have no room for both.
    func testTaipeiIsNamedOnTheWholeOfTaiwan() throws {
        let region = Self.regions[0], place = try Self.place(region), backdrop = try Self.backdrop(region)
        let view = NetworkOverviewProjection(region: place.region, size: Self.sizes[1])
        let ranked = NetworkOverviewPlaceNames.ranked(backdrop.tiles(for: view).map(backdrop.read).flatMap(\.places))
        for (language, name) in [(DisplayLanguage.traditionalChinese, "臺北市"), (.english, "Taipei")] {
            let names = NetworkOverviewPlaceNames.labels(of: ranked, names: [], stations: [], projection: view, isQuiet: true, in: language).map(\.name)
            XCTAssertEqual(names.first, name)
        }
    }

    func testOsakaKyotoAndKobeAreNamedOverTheCitiesRoundThem() throws {
        let region = Self.regions[3], place = try Self.place(region)
        let population = try PopulationGrid(data: Data(contentsOf: Self.packs().appendingPathComponent("kansai/population.json")))
        let backdrop = try Self.backdrop(region, population: population)
        let view = NetworkOverviewProjection(region: place.region, size: Self.sizes[1])
        let ranked = NetworkOverviewPlaceNames.ranked(backdrop.tiles(for: view).map(backdrop.read).flatMap(\.places))
        func names(_ language: DisplayLanguage) -> Set<String> {
            Set(NetworkOverviewPlaceNames.labels(of: ranked, names: [], stations: [], projection: view, isQuiet: false, in: language).map(\.name))
        }
        XCTAssertTrue(names(.traditionalChinese).isSuperset(of: ["大阪市", "京都市", "神戶市", "奈良市", "和歌山市"]), "\(names(.traditionalChinese))")
        XCTAssertTrue(names(.english).isSuperset(of: ["Osaka", "Kyoto", "Kobe"]), "\(names(.english))")
        XCTAssertFalse(ranked.contains { $0.name(in: .japanese).hasSuffix("郡") })
        for language in DisplayLanguage.allCases { XCTAssertLessThanOrEqual(names(language).count, NetworkOverviewPlaceNames.most) }
    }

    /// Decision 2186: the tiles of Japan have no `name:ja`, and 大阪市 was
    /// Osaka in a Japanese interface.
    func testAJapaneseInterfaceNamesJapansPlacesInJapaneseAndTheOthersAsBefore() throws {
        func names(_ region: Region) throws -> [DisplayLanguage: Set<String>] {
            let backdrop = try Self.backdrop(region)
            let view = NetworkOverviewProjection(region: backdrop.region, size: Self.sizes[1])
            let places = backdrop.tiles(for: view).map(backdrop.read).flatMap(\.places)
            return Dictionary(uniqueKeysWithValues: DisplayLanguage.allCases.map { language in (language, Set(places.map { $0.name(in: language) })) })
        }
        for (region, japanese, english, chinese) in [
            (Self.regions[3], ["大阪市", "京都市", "神戸市", "奈良市"], ["Osaka", "Kyoto", "Kobe", "Nara"], ["大阪市", "京都市", "神戶市", "奈良市"]),
            (Self.regions[2], ["福岡市", "熊本市", "長崎市", "鹿児島市"], ["Fukuoka", "Kumamoto", "Nagasaki", "Kagoshima"], ["福岡市", "熊本市", "長崎市", "鹿兒島市"]),
        ] {
            let names = try names(region)
            XCTAssertTrue(try XCTUnwrap(names[.japanese]).isSuperset(of: japanese), "\(region.name) \(names[.japanese] ?? [])")
            XCTAssertTrue(try XCTUnwrap(names[.japanese]).isDisjoint(with: english), region.name)
            XCTAssertTrue(try XCTUnwrap(names[.english]).isSuperset(of: english), "\(region.name) \(names[.english] ?? [])")
            XCTAssertTrue(try XCTUnwrap(names[.traditionalChinese]).isSuperset(of: chinese), "\(region.name) \(names[.traditionalChinese] ?? [])")
        }
        for (region, name) in [(Self.regions[0], "Taipei"), (Self.regions[1], "Hong Kong"), (Self.regions[4], "Rovaniemi")] {
            let names = try names(region)
            XCTAssertTrue(try XCTUnwrap(names[.japanese]).contains(name), "\(region.name) \(names[.japanese] ?? [])")
            XCTAssertEqual(names[.japanese], names[.english], "\(region.name): its tiles have no Japanese names")
        }
    }

    // MARK: - The colours

    func testTheBackdropIsFaintItsNamesAreReadAndItsCoastIsNotColourAlone() {
        for isDark in [false, true] {
            let plain = NetworkOverviewBackdropStyle(isDark: isDark), quiet = NetworkOverviewBackdropStyle(isDark: isDark, isQuiet: true)
            let strong = NetworkOverviewBackdropStyle(isDark: isDark, isQuiet: true, isStrong: true)
            for style in [plain, quiet, strong] {
                XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(style.name, style.land), 4.5, "dark \(isDark)")
                XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(style.name, style.water), 4.5, "dark \(isDark)")
                for road in NetworkOverviewBackdrop.Road.allCases {
                    // A line stands out by 3 to 1; no road comes near it.
                    XCTAssertLessThan(LineBadge.contrastRatio(style.color(of: road), style.land), 2, "\(road) dark \(isDark)")
                }
            }
            XCTAssertGreaterThan(LineBadge.contrastRatio(plain.water, plain.land), 1.2, "land and sea are told apart")
            XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(strong.coast, strong.land), 3)
            XCTAssertLessThan(LineBadge.contrastRatio(quiet.water, quiet.land), LineBadge.contrastRatio(plain.water, plain.land))
            for road in NetworkOverviewBackdrop.Road.allCases {
                XCTAssertLessThan(LineBadge.contrastRatio(quiet.color(of: road), quiet.land), LineBadge.contrastRatio(plain.color(of: road), plain.land))
            }
        }
        XCTAssertEqual(NetworkOverviewBackdropStyle.mixed(0xFF0000, 0x0000FF, share: 0.5), 0x800080)
    }

    // MARK: - In the app

    func testTheAppDrawsItInTheOverviewsOwnCanvasAndReadsItOffTheMainThread() throws {
        func source(_ file: String) throws -> String {
            try String(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Views/\(file)"), encoding: .utf8)
        }
        let canvas = try XCTUnwrap(source("MiniMapView.swift").components(separatedBy: "private struct NetworkOverviewCanvas: View, Equatable {").last)
        let backdrop = try XCTUnwrap(canvas.range(of: "NetworkOverviewBackdropArt.draw(")), layer = try XCTUnwrap(canvas.range(of: "MapArt.drawBase("))
        let names = try XCTUnwrap(canvas.range(of: "NetworkOverviewBackdropArt.drawNames(")), track = try XCTUnwrap(canvas.range(of: "MiniMapArt.drawTrack("))
        XCTAssertLessThan(backdrop.lowerBound, layer.lowerBound, "under the layers")
        XCTAssertLessThan(names.lowerBound, track.lowerBound, "its names under the network")
        XCTAssertTrue(canvas.contains("backdrop == nil ? Palette.land"), "the plain ground without it")
        let view = try source("NetworkOverviewBackdropView.swift")
        XCTAssertTrue(view.contains("@concurrent static func read("))
        XCTAssertEqual(view.components(separatedBy: "source.read(").count, 2, "read nowhere else")
    }
}
