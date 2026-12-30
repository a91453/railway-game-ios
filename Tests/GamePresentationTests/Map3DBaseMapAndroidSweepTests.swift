import Foundation
import GameCore
import XCTest
@testable import GamePresentation

/// Decision 2423: what the 3D map reads of the base map's roads, bridges and
/// the water under them, locked for Android's port of it (`RealRoadMap3D.kt`,
/// whose `RealRoadMap3DTest` makes the same tiles, reads the same places and
/// locks the same values). Change one, change the other.
final class Map3DBaseMapAndroidSweepTests: XCTestCase {
    // MARK: Made-up tiles

    private struct Dice {
        var state: UInt32
        mutating func next(_ count: Int) -> Int {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Int((state >> 8) % UInt32(count))
        }
    }

    /// FNV-1a, 64 bits, of the lines given, each with its line feed.
    private struct Sweep {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var lines = 0
        mutating func add(_ bytes: some Sequence<UInt8>) { for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 } }
        mutating func line(_ text: String) {
            add(text.utf8)
            add([10])
            lines += 1
        }
        var text: String { String(hash, radix: 16) }
    }

    private enum Value { case string(String), float(Float), double(Double), int(Int64), uint(UInt64), sint(Int64), bool(Bool) }

    private struct Bytes {
        var out: [UInt8] = []
        mutating func varint(_ value: UInt64) {
            var left = value
            while left > 0x7F {
                out.append(UInt8(left & 0x7F) | 0x80)
                left >>= 7
            }
            out.append(UInt8(left))
        }
        mutating func number(_ field: Int, _ value: UInt64) {
            varint(UInt64(field << 3))
            varint(value)
        }
        mutating func bytes(_ field: Int, _ value: [UInt8]) {
            varint(UInt64(field << 3 | 2))
            varint(UInt64(value.count))
            out += value
        }
        mutating func value(_ value: Value) {
            switch value {
            case .string(let text): bytes(1, Array(text.utf8))
            case .float(let number):
                varint(2 << 3 | 5)
                for byte in 0..<4 { out.append(UInt8(truncatingIfNeeded: number.bitPattern >> (8 * UInt32(byte)))) }
            case .double(let number):
                varint(3 << 3 | 1)
                for byte in 0..<8 { out.append(UInt8(truncatingIfNeeded: number.bitPattern >> (8 * UInt64(byte)))) }
            case .int(let number): self.number(4, UInt64(bitPattern: number))
            case .uint(let number): self.number(5, number)
            case .sint(let number): self.number(6, UInt64(bitPattern: (number << 1) ^ (number >> 63)))
            case .bool(let yes): number(7, yes ? 1 : 0)
            }
        }
    }

    private typealias Spot = (x: Int, y: Int)

    /// A layer of a tile, its features one by one.
    private struct Layer {
        let name: String, extent: Int
        var features: [[UInt8]] = [], keys: [String] = [], values: [Value] = []

        /// `kind` 2 a line, 3 a polygon, whose `parts` are its rings.
        mutating func add(kind: Int, tags: [(String, Value?)], parts: [[Spot]]) {
            var packed = Bytes(), geometry = Bytes(), at: Spot = (0, 0)
            for case (let key, let value?) in tags {
                if !keys.contains(key) { keys.append(key) }
                packed.varint(UInt64(keys.firstIndex(of: key)!))
                packed.varint(UInt64(values.count))
                values.append(value)
            }
            func zigzag(_ value: Int) -> UInt64 { UInt64(UInt32(bitPattern: Int32(value << 1) ^ Int32(value >> 63))) }
            for part in parts {
                for (index, spot) in part.enumerated() {
                    if index == 0 { geometry.varint(1 << 3 | 1) }
                    if index == 1 { geometry.varint(UInt64(part.count - 1) << 3 | 2) }
                    geometry.varint(zigzag(spot.x - at.x))
                    geometry.varint(zigzag(spot.y - at.y))
                    at = spot
                }
                if kind == 3 { geometry.varint(1 << 3 | 7) }
            }
            var feature = Bytes()
            feature.bytes(2, packed.out)
            feature.number(3, UInt64(kind))
            feature.bytes(4, geometry.out)
            features.append(feature.out)
        }

        var bytes: [UInt8] {
            var layer = Bytes()
            layer.number(15, 2)
            layer.bytes(1, Array(name.utf8))
            for feature in features { layer.bytes(2, feature) }
            for key in keys { layer.bytes(3, Array(key.utf8)) }
            for value in values {
                var one = Bytes()
                one.value(value)
                layer.bytes(4, one.out)
            }
            layer.number(5, UInt64(extent))
            var tile = Bytes()
            tile.bytes(3, layer.out)
            return tile.out
        }
    }

    private static let columns = 20, rows = 10, west = 8_182, north = 8_187
    /// The tiles cut short, which nothing is read of.
    private static let cut: Set<Int> = [57, 141]

    /// Tile `number` of the sweep.
    private static func tile(_ number: Int) -> [UInt8] {
        var dice = Dice(state: 2_423 + UInt32(number) * 7_919)
        let extent = number % 10 == 9 ? 512 : 4_096
        func scaled(_ value: Int) -> Int { value * extent / 4_096 }
        func anywhere() -> Spot {
            let x = scaled(dice.next(4_497) - 200)
            return (x, scaled(dice.next(4_497) - 200))
        }

        var roads = Layer(name: "transportation", extent: extent)
        let classes: [String?] = ["motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service", "path", nil]
        var last: Spot = (0, 0)
        for _ in 0..<(8 + dice.next(8)) {
            let name = classes[dice.next(9)]
            let brunnel: String? = [0: "bridge", 1: "bridge", 2: "bridge", 3: "bridge", 4: "tunnel", 5: "ford"][dice.next(8)]
            let level: Value? = switch dice.next(12) {
            case 0: .int(1)
            case 1: .int(2)
            case 2: .int(3)
            case 3: .sint(-1)
            case 4: .uint(9)
            case 5: .float(2.5)
            case 6: .double(1.5)
            case 7: .string("3")
            case 8: .bool(true)
            case 9: .double(.infinity)
            case 10: .int(5)
            default: nil
            }
            let ramp: Value? = switch dice.next(6) {
            case 0: .int(1)
            case 1: .int(0)
            case 2: .bool(true)
            case 3: .string("yes")
            default: nil
            }
            let oneway: Value? = switch dice.next(6) {
            case 0: .int(1)
            case 1: .sint(-1)
            case 2: .int(0)
            case 3: .bool(true)
            default: nil
            }
            var parts: [[Spot]] = []
            for _ in 0..<(dice.next(5) == 0 ? 2 : 1) {
                var at = dice.next(4) == 0 ? last : anywhere()
                if dice.next(5) == 0 { at.x = dice.next(2) * extent }
                var part = [at]
                for _ in 0..<dice.next(7) {
                    let way = dice.next(6)
                    if way == 0 {
                        at = anywhere()
                    } else if way > 1 {
                        let x = scaled(dice.next(1_201) - 600), y = scaled(dice.next(1_201) - 600)
                        at = (way == 3 ? at.x : at.x + x, way == 2 ? at.y : at.y + y)
                    }
                    part.append(at)
                }
                last = at
                parts.append(part)
            }
            roads.add(kind: 2, tags: [("class", name.map { .string($0) }), ("brunnel", brunnel.map { .string($0) }), ("layer", level), ("ramp", ramp),
                                      ("oneway", oneway)], parts: parts)
        }

        var water = Layer(name: "water", extent: extent)
        let waters: [String?] = ["ocean", "lake", "pond", "river", "swimming_pool", "dock", nil]
        func ring(_ middle: Spot, _ half: Int, _ skew: Int) -> [Spot] {
            [(middle.x - half, middle.y - half), (middle.x + half + skew, middle.y - half), (middle.x + half, middle.y + half), (middle.x - half, middle.y + half)]
        }
        for _ in 0..<(3 + dice.next(3)) {
            let name = waters[dice.next(7)], middle = anywhere(), half = scaled(150 + dice.next(900)), skew = scaled(dice.next(300))
            var rings = [ring(middle, half, skew)]
            if dice.next(8) == 0 { rings[0].reverse() }
            if dice.next(2) == 0 { rings.append(ring(middle, half / 2, skew / 2).reversed()) }
            if dice.next(3) == 0 { rings.append(ring(anywhere(), half / 3, 0)) }
            if dice.next(6) == 0 { rings.insert([middle, (middle.x + half, middle.y)], at: 0) }
            water.add(kind: 3, tags: [("class", name.map { .string($0) })], parts: rings)
        }

        var ways = Layer(name: "waterway", extent: extent)
        let streams: [String?] = ["river", "canal", "stream", nil]
        for _ in 0..<5 {
            let name = streams[dice.next(4)], inTunnel = dice.next(5) == 0
            var line = [anywhere()]
            for _ in 0..<(1 + dice.next(4)) { line.append(anywhere()) }
            ways.add(kind: 2, tags: [("class", name.map { .string($0) }), ("brunnel", inTunnel ? .string("tunnel") : nil)], parts: [line])
        }

        var layers = [roads.bytes, water.bytes, ways.bytes]
        if number % 3 == 1 { layers.reverse() }
        if number % 4 == 0 {
            var other = Layer(name: "building", extent: extent)
            other.add(kind: 3, tags: [("class", .string("bridge"))], parts: [ring((99, 99), 9, 0)])
            layers.insert(other.bytes, at: 1)
        }
        let whole = layers.flatMap { $0 }
        return cut.contains(number) ? whole.dropLast(9) : whole
    }

    /// The sweep's tiles in a PMTiles v3 archive, nothing in it packed.
    private static func archive(_ tiles: [[UInt8]]) -> Data {
        let sorted = tiles.enumerated().map { number, bytes in
            (id: PMTilesArchive.tileID(zoom: BaseMapTiles.zoom, x: west + number % columns, y: north + number / columns), bytes: bytes)
        }.sorted { $0.id < $1.id }
        var root = Bytes()
        root.varint(UInt64(sorted.count))
        for (index, tile) in sorted.enumerated() { root.varint(tile.id - (index > 0 ? sorted[index - 1].id : 0)) }
        for _ in sorted { root.varint(1) }
        for tile in sorted { root.varint(UInt64(tile.bytes.count)) }
        for index in sorted.indices { root.varint(index == 0 ? 1 : 0) }
        var head = [UInt8](repeating: 0, count: 127)
        func put(_ at: Int, _ value: Int) { for byte in 0..<8 { head[at + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte)) } }
        head.replaceSubrange(0..<7, with: Array("PMTiles".utf8))
        head[7] = 3
        put(8, 127)
        put(16, root.out.count)
        put(40, 127 + root.out.count)
        put(56, 127 + root.out.count)
        (head[97], head[98], head[100], head[101]) = (1, 1, 14, 14)
        return Data(head + root.out + sorted.flatMap(\.bytes))
    }

    /// A map's roads, bridges, water under them and tunnels' ends, line by line, its numbers written as `text` does.
    private static func write(_ map: Map3DBaseMap, into sweep: inout Sweep, _ text: (Double) -> String) {
        func points(_ line: [Map3DBaseMap.Point]) -> String { line.map { " \(text($0.x)) \(text($0.z))" }.joined() }
        sweep.line("M \(map.roads.count) \(map.bridges.count) \(map.groundRoads.count) \(map.tunnelEnds.count)")
        for road in map.roads {
            let box = road.bounds
            sweep.line("R \(road.kind.rawValue) \(road.isRamp ? 1 : 0) \(road.bridgeLevel) \(road.oneway ? 1 : 0) "
                + "\(text(box.minX)) \(text(box.minZ)) \(text(box.maxX)) \(text(box.maxZ))\(points(road.points))")
        }
        for bridge in map.bridges {
            sweep.line("B \(bridge.kind.rawValue) \(bridge.isRamp ? 1 : 0) \(bridge.level)\(points(bridge.points))")
            sweep.line("W\(points(bridge.wet))")
        }
        for road in map.groundRoads { sweep.line("G \(road.kind.rawValue) \(road.isRamp ? 1 : 0)\(points(road.points))") }
        for end in map.tunnelEnds { sweep.line("T\(points([end.point]))") }
    }

    /// 200 tiles round latitude 0, longitude 0, where neither platform's
    /// `cos` and `log` have a last digit to differ in: read bit for bit.
    func testMadeUpTilesAreReadAsAndroidReadsThem() throws {
        let tiles = (0..<(Self.columns * Self.rows)).map(Self.tile)
        var made = Sweep()
        for tile in tiles { made.add(tile) }
        let base = try BaseMapTiles(data: Self.archive(tiles))
        let frame = RealWorldFrame(anchor: try XCTUnwrap(GeoAnchor(latitude: 0, longitude: 0)), bounds: .standard)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var sweep = Sweep(), wet = 0
        for number in 0...12 {
            // All but the outermost tiles, of which only the bridges are read; then pieces of it, each from an origin of its own.
            var box = (west: -21_900.25, north: -9_700.5, east: 21_900.75, south: 9_700.25), origin = (x: 0.0, y: 0.0)
            if number > 0 {
                var dice = Dice(state: 99 + UInt32(number))
                let x = Double(dice.next(36_001) - 18_000), z = Double(dice.next(18_001) - 9_000), half = Double(300 + dice.next(1_500))
                box = (x - half, z - half, x + half, z + half)
                origin.x = Double(dice.next(2_000_001) - 1_000_000)
                origin.y = Double(dice.next(2_000_001) - 1_000_000)
            }
            let region = WorldRegion(minX: frame.middleX + box.west * metre, minY: frame.middleY + box.north * metre,
                                     maxX: frame.middleX + box.east * metre, maxY: frame.middleY + box.south * metre)
            let map = Map3DBaseMap(tiles: base, frame: frame, region: region, originX: frame.middleX + origin.x, originY: frame.middleY + origin.y)
            Self.write(map, into: &sweep) { String($0.bitPattern, radix: 16) }
            wet += map.bridges.reduce(0) { $0 + $1.wet.count }
        }
        print("[2423] made-up tiles: bytes \(made.text), \(sweep.lines) lines, \(wet) wet, \(sweep.text)")
        XCTAssertEqual(made.text, "9b3a72469537f45c")
        XCTAssertEqual(sweep.lines, 4_972)
        XCTAssertEqual(wet, 23_744)
        XCTAssertEqual(sweep.text, "c893d6e295e6bbfc", "change Android's port and its test with it")
    }

    // MARK: The real maps

    private struct City {
        let folders: [String]
        let latitude: Int64, longitude: Int64
        let lines: Int, hash: String
    }

    /// A place in each of the five maps: 臺北車站, 中環, 天神, 梅田, Rovaniemi's station.
    private static let cities = [
        City(folders: [], latitude: 250_479_308, longitude: 1_215_170_046, lines: 8_139, hash: "a558306a2f12a3ba"),
        City(folders: ["hongkong"], latitude: 222_819_000, longitude: 1_141_582_000, lines: 6_158, hash: "d4599f197f4508f4"),
        City(folders: ["fukuoka", "fukuoka-kagoshima", "fukuoka-kumamoto", "fukuoka-miyazaki", "fukuoka-nagasaki", "fukuoka-oita", "fukuoka-saga",
                       "fukuoka-yamaguchi"], latitude: 335_914_000, longitude: 1_303_989_000, lines: 5_997, hash: "bcb9a50fd3eff8c3"),
        City(folders: ["kansai", "kansai-hyogo", "kansai-kyoto", "kansai-nara", "kansai-shiga", "kansai-wakayama"],
             latitude: 347_025_000, longitude: 1_354_959_000, lines: 8_119, hash: "90841879287a56f"),
        City(folders: ["rovaniemi"], latitude: 664_977_000, longitude: 257_066_000, lines: 1_298, hash: "b0c535fe3e05983a"),
    ]

    private static let packs = Map3DRealTrainsTests.resources.appendingPathComponent("MapPacks")

    /// How a new game's world lies over the Earth on the city's map, and the city's place in it, in whole world units.
    private static func frame(of city: City) throws -> (frame: RealWorldFrame, bounds: WorldBounds, x: Double, y: Double) {
        var anchor = WholeTaiwan.anchor, bounds = WholeTaiwan.bounds
        if let main = city.folders.first {
            let layout = try XCTUnwrap(MapPack.Layout(manifest: Data(contentsOf: packs.appendingPathComponent("\(main)/pack.json"))))
            (anchor, bounds) = (layout.anchor, layout.anchorBounds ?? layout.bounds)
        }
        let frame = RealWorldFrame(anchor: anchor, bounds: bounds)
        let at = frame.worldPosition(latitude: Double(city.latitude) / 1e7, longitude: Double(city.longitude) / 1e7)
        return (frame, bounds, at.x.rounded(), at.y.rounded())
    }

    /// 2 km square round each city's place, to the millimetre: the two
    /// platforms' `cos` and `log` may differ in their last digit.
    func testFiveCitiesAreReadAsAndroidReadsThem() throws {
        let taiwan = try Data(contentsOf: Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap/taiwan.pmtiles"), options: .alwaysMapped)
        for city in Self.cities {
            let files = try city.folders.map { try Data(contentsOf: Self.packs.appendingPathComponent("\($0)/basemap.pmtiles"), options: .alwaysMapped) }
            let (frame, bounds, x, y) = try Self.frame(of: city)
            let half = 1_000 * Double(WorldCoordinate.unitsPerMetre)
            let map = try Map3DBaseMap(tiles: BaseMapTiles(data: taiwan, cities: files), frame: frame,
                                       region: WorldRegion(minX: x - half, minY: y - half, maxX: x + half, maxY: y + half), originX: x, originY: y)
            var sweep = Sweep()
            let place = "F \(frame.anchor.latitude) \(frame.anchor.longitude) \(bounds.width) \(bounds.height) \(Int64(x)) \(Int64(y))"
            sweep.line(place)
            Self.write(map, into: &sweep) { String(Int64(($0 * 1_000).rounded())) }
            print("[2423] \(city.folders.first ?? "taiwan"): \(place), \(sweep.lines) lines, \(sweep.text)")
            XCTAssertEqual(sweep.lines, city.lines, "\(city.folders)")
            XCTAssertEqual(sweep.text, city.hash, "\(city.folders): change Android's port and its test with it")
        }
    }

    /// 20 places round each of the five: where `RealWorldFrame` lays them,
    /// metres from the city's. `RealRoadMap3DTest` reads this very table.
    func testTheFrameLaysPlacesWhereAndroidDoes() throws {
        XCTAssertEqual(Self.places.count, 100)
        for (number, place) in Self.places.enumerated() {
            let city = Self.cities[number / 20], (frame, _, x, y) = try Self.frame(of: city)
            var dice = Dice(state: 5_000 + UInt32(number))
            let latitude = city.latitude + Int64(dice.next(2_000_001) - 1_000_000), longitude = city.longitude + Int64(dice.next(2_000_001) - 1_000_000)
            let at = frame.worldPosition(latitude: Double(latitude) / 1e7, longitude: Double(longitude) / 1e7)
            let east = (at.x - x) / 64, south = (at.y - y) / 64
            XCTAssertEqual(east, place.east, accuracy: 1e-6, "\(number)")
            XCTAssertEqual(south, place.south, accuracy: 1e-6, "\(number)")
        }
    }

    private static let places: [(east: Double, south: Double)] = [
        (3855.8393859, 941.3814349),
        (-1022.2467528, 868.1812252),
        (-5900.3328914, 794.9806275),
        (1694.0525653, 721.7796417),
        (-3184.0335733, 648.5782677),
        (-8062.1197119, 575.3765057),
        (7459.7830196, 502.1743555),
        (2581.6968810, 428.9718173),
        (-2296.3892576, 355.7688908),
        (-7174.4855962, 282.5655762),
        (8347.4273354, 209.3618735),
        (3469.3411967, 136.1577825),
        (-1408.7551419, 62.9533033),
        (-6286.8412805, -10.2515640),
        (1307.5543762, -83.4568196),
        (-3570.5419625, -156.6737225),
        (-8448.6281011, -229.8797546),
        (7073.2848305, -303.0861750),
        (2195.1884919, -376.2929838),
        (-2682.8976467, -449.5001808),
        (-7631.7001320, -516.5435400),
        (8035.3500041, -588.8884828),
        (3111.6482245, -661.2337622),
        (-1812.0535551, -733.5793780),
        (-6735.7656300, -805.9253304),
        (929.6462440, -878.2716193),
        (-3994.0555356, -950.6182447),
        (-8917.7676105, -1022.9652067),
        (6749.2928209, -1095.3125053),
        (1825.5910414, -1167.6601405),
        (-3098.1210336, -1240.0081122),
        (-8021.8228131, -1312.3564206),
        (7645.2376183, -1384.7050655),
        (2721.5255433, -1457.0540471),
        (-2202.1762362, -1529.4144927),
        (-7125.8780158, -1601.7641476),
        (539.5235628, -1674.1141393),
        (-4384.1782167, -1746.4644676),
        (-9307.8799963, -1818.8151326),
        (6359.1701398, -1891.1661343),
        (1303.7775327, -1981.1267098),
        (-3168.2235892, -2054.1300290),
        (-7640.2340619, -2127.1338988),
        (6589.5294295, -2200.1383192),
        (2117.5283076, -2273.1432903),
        (-2354.4821651, -2346.1488121),
        (-6826.4832869, -2419.1548846),
        (135.7033025, -2492.1615078),
        (-4336.3071702, -2565.1686817),
        (-8808.3082921, -2638.1764064),
        (5421.4458484, -2711.1846818),
        (949.4447266, -2784.1935081),
        (-3522.5563952, -2857.2028851),
        (-7994.5668680, -2930.2128130),
        (6235.1966234, -3003.2345206),
        (1763.1955016, -3076.2455503),
        (-2708.8149712, -3149.2571308),
        (-7180.8160930, -3222.2692622),
        (-218.6295036, -3295.2819445),
        (-4690.6399763, -3368.2951777),
        (-8937.4703127, -3401.2056501),
        (4942.5987692, -3473.3697469),
        (580.4873164, -3545.5344115),
        (-3781.6150153, -3617.6996439),
        (-8143.7173470, -3689.8654440),
        (5736.3426138, -3762.0318120),
        (1374.2402821, -3834.1987479),
        (-2987.8620496, -3906.3662515),
        (-7349.9735024, -3978.5343231),
        (-558.8816560, -4050.7029626),
        (-4920.9839878, -4122.8721700),
        (8959.0759731, -4195.0419453),
        (4596.9736414, -4267.2122886),
        (234.8713096, -4339.3831998),
        (-4127.2401432, -4411.5657790),
        (-8489.3424749, -4483.7378263),
        (5390.7266070, -4555.9104416),
        (1028.6151542, -4628.0836250),
        (-3333.4871775, -4700.2573765),
        (-7695.5895092, -4772.4316960),
        (-439.2826492, -4853.4296700),
        (-2557.7695542, -4925.7817208),
        (4183.1875243, -4998.1356637),
        (2064.6961896, -5070.4914988),
        (-53.7907154, -5142.8492263),
        (-2172.2776204, -5215.2088463),
        (-4290.7689551, -5287.5703588),
        (2450.1881234, -5359.9337639),
        (331.7012185, -5432.2990619),
        (-1786.7901162, -5504.6662527),
        (-3905.2770212, -5577.0353365),
        (-607.1335910, -5649.4063134),
        (-2725.6249257, -5721.7791836),
        (4015.3321528, -5794.1650783),
        (1896.8452478, -5866.5417355),
        (-221.6460869, -5938.9202862),
        (-2340.1329919, -6011.3007305),
        (4400.8240866, -6083.6830686),
        (2282.3327519, -6156.0673006),
        (163.8458470, -6228.4534265),
    ]
}
