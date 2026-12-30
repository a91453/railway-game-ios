@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2429: the trees by latitude and elevation (``Map3DBiomeTrees``),
/// one species for a stretch of avenue, and the scene's latitude.
/// `Map3DBiomeTreesEngineTest` makes the golden table's lines the same way
/// and pins the same hash.
final class Map3DBiomeTreesTests: XCTestCase {
    private typealias Biome = Map3DBiomeTrees
    private typealias Tree = Map3DNatureTrees.Unit
    private static let regions: [Map3DStreetRegion] = [.taiwan, .hongKong, .finland, .japan]
    private static let draws: [Float] = (0..<1_000).map { Float($0) / 1_000 }

    private static func street(_ region: Map3DStreetRegion, _ latitude: Double, _ elevation: Float) -> [Tree?: Int] {
        Dictionary(draws.map { (Biome.streetSpecies(region: region, latitude: latitude, elevation: elevation, snow: false, random: $0), 1) }, uniquingKeysWith: +)
    }

    private static func forest(_ region: Map3DStreetRegion, _ latitude: Double, _ elevation: Float) -> [Tree?: Int] {
        Dictionary(draws.map { (Biome.forestBroadleafSpecies(region: region, latitude: latitude, elevation: elevation, snow: false, random: $0), 1) }, uniquingKeysWith: +)
    }

    // MARK: - The rules

    func testWarmthAndTheTimberline() {
        XCTAssertEqual(Biome.effectiveLatitude(latitude: 24, elevation: 1_450), 34, accuracy: 1e-9)
        XCTAssertEqual(Biome.effectiveLatitude(latitude: -24, elevation: -30), 24, "south as north, below the sea as at it")
        XCTAssertEqual(Biome.timberlineStart(latitude: 22.3), 3_200)
        XCTAssertEqual(Biome.timberlineStart(latitude: 24), 3_200)
        XCTAssertEqual(Biome.timberlineStart(latitude: 34.7), 2_536.6, accuracy: 0.01)
        XCTAssertEqual(Biome.timberlineStart(latitude: 66.5), 565, accuracy: 0.01)
        XCTAssertEqual(Biome.timberlineStart(latitude: 90), 420, "held at the pole")

        XCTAssertEqual(Biome.timberlineDensity(latitude: 24, elevation: 3_200), 1)
        XCTAssertEqual(Biome.timberlineDensity(latitude: 24, elevation: 3_425), 0.575, accuracy: 1e-5)
        XCTAssertEqual(Biome.timberlineDensity(latitude: 24, elevation: 3_650), 0.15, accuracy: 1e-5)
        XCTAssertEqual(Biome.timberlineDensity(latitude: 24, elevation: 9_000), 0.15, accuracy: 1e-5)
        XCTAssertEqual(Biome.timberlineScale(latitude: 24, elevation: 3_000), 1)
        XCTAssertEqual(Biome.timberlineScale(latitude: 24, elevation: 3_300), 0.81, accuracy: 1e-5)
        XCTAssertEqual(Biome.timberlineScale(latitude: 24, elevation: 3_600), 0.62, accuracy: 1e-5)
        XCTAssertEqual(Biome.timberlineScale(latitude: 24, elevation: 9_000), 0.62, accuracy: 1e-5)
        // Rovaniemi's hills stand under theirs.
        XCTAssertEqual(Biome.timberlineDensity(latitude: 66.5, elevation: 200), 1)
        XCTAssertEqual(Biome.timberlineScale(latitude: 66.5, elevation: 200), 1)
    }

    func testConifersGrowWithLatitudeAndElevation() {
        XCTAssertEqual(Biome.coniferShare(latitude: 22.3, elevation: 0), 0.05)
        XCTAssertEqual(Biome.coniferShare(latitude: 32, elevation: 0), 0.30, accuracy: 1e-6)
        XCTAssertEqual(Biome.coniferShare(latitude: 24, elevation: 2_610), 0.78, accuracy: 1e-6)
        // The Arctic Circle's taiga, which was 0 at Rovaniemi's 80–200 m.
        for elevation: Float in [0, 80, 200] { XCTAssertEqual(Biome.coniferShare(latitude: 66.5, elevation: elevation), 0.82) }
        // Never fewer further up or further from the equator, and within the
        // woods' own share.
        for region in Self.regions {
            let latitude = Biome.defaultLatitude(for: region)
            let shares = stride(from: Float(0), through: 4_000, by: 50).map { Biome.coniferShare(latitude: latitude, elevation: $0) }
            XCTAssertEqual(shares, shares.sorted())
            XCTAssertLessThan(shares.last ?? 1, Map3DScene.Builder.woodShare)
        }
        let north = stride(from: 0.0, through: 90, by: 0.25).map { Biome.coniferShare(latitude: $0, elevation: 0) }
        XCTAssertEqual(north, north.sorted())
    }

    func testWhereAForestsSpeciesGrow() {
        // Taiwan's lowland: more than half classic trees, 6–10% palms.
        let lowland = Self.forest(.taiwan, 24, 50)
        XCTAssertGreaterThan(lowland[nil] ?? 0, 500)
        XCTAssertTrue(60...100 ~= lowland[.palm] ?? 0)
        XCTAssertTrue(60...105 ~= Self.forest(.hongKong, 22.3, 50)[.palm] ?? 0)
        // No palm from 300 m, nor anywhere in Japan or Finland.
        for elevation in stride(from: Float(0), through: 4_000, by: 25) {
            for region in Self.regions {
                for latitude in [22.3, 24, 25.1, 31.6, 33.6, 34.7, 43, 66.5] {
                    let found = Self.forest(region, latitude, elevation)
                    let eff = Biome.effectiveLatitude(latitude: latitude, elevation: elevation)
                    if elevation >= 300 || eff >= 27.5 || region == .japan || region == .finland { XCTAssertNil(found[.palm], "\(region) \(latitude) \(elevation)") }
                    if elevation >= 900 || eff >= 36 {
                        XCTAssertNil(found[.sakura], "\(region) \(latitude) \(elevation)")
                        XCTAssertNil(found[.icho], "\(region) \(latitude) \(elevation)")
                    }
                    if region == .finland || eff >= 55 { XCTAssertEqual(Set(found.keys), [nil, .spruce, .broadleaf]) }
                }
            }
        }
    }

    func testWhichStreetsHavePalms() {
        XCTAssertEqual(Set(Self.street(.hongKong, 22.3, 10).keys), [nil, .broadleaf, .palm])
        XCTAssertEqual(Set(Self.street(.hongKong, 22.3, 250).keys), [nil, .broadleaf, .cypress])
        // Taiwan's plains keep 40–48% classic trees, the south more palms.
        let taipei = Self.street(.taiwan, 25.05, 10), kaohsiung = Self.street(.taiwan, 22.64, 10)
        for city in [taipei, kaohsiung] { XCTAssertTrue(400...480 ~= city[nil] ?? 0) }
        XCTAssertGreaterThan(kaohsiung[.palm] ?? 0, taipei[.palm] ?? 0)
        XCTAssertGreaterThan(taipei[.palm] ?? 0, 0)
        XCTAssertNil(Self.street(.taiwan, 23.5, 350)[.palm])
        XCTAssertNil(Self.street(.taiwan, 51.5, 10)[.palm], "London's, drawn as Taiwan's streets")
        // Japan: Kagoshima's seaside alone.
        XCTAssertGreaterThan(Self.street(.japan, 31.6, 5)[.palm] ?? 0, 0)
        for (latitude, elevation) in [(33.59, Float(5)), (34.7, 5), (35.0, 50), (32.5, 5), (31.6, 100)] {
            XCTAssertNil(Self.street(.japan, latitude, elevation)[.palm], "\(latitude) \(elevation)")
        }
        XCTAssertEqual(Set(Self.street(.finland, 66.5, 90).keys), [nil, .spruce, .broadleaf, .cypress])
    }

    func testASnowMapsTreesStayTheFrostedOnes() {
        for region in Self.regions {
            for random in Self.draws {
                XCTAssertNil(Biome.streetSpecies(region: region, latitude: 66.5, elevation: 90, snow: true, random: random))
                XCTAssertNil(Biome.forestBroadleafSpecies(region: region, latitude: 66.5, elevation: 90, snow: true, random: random))
            }
        }
    }

    // MARK: - One species an avenue

    /// A road's direction, either way along it, is one of four axes.
    func testARoadsAxisIsTheSameBothWays() {
        for degree in 0..<360 {
            let angle = Double(degree) * .pi / 180, x = cos(angle), z = sin(angle)
            let bucket = Biome.bearingBucket(alongX: x, alongZ: z)
            XCTAssertEqual(bucket, Biome.bearingBucket(alongX: -x, alongZ: -z), "\(degree)°")
            if degree % 45 != 22, degree % 45 != 23 { XCTAssertEqual(bucket, Int((Double(degree) / 45).rounded()) % 4, "\(degree)°") }
        }
        XCTAssertEqual(Biome.bearingBucket(alongX: 0, alongZ: 0), 0)
    }

    /// Nothing a map can hold stops it, and it is always 0 up to 1.
    func testAnAvenuesNumberHasNoBadInput() {
        for x in [0, -0.0, .nan, .infinity, -.infinity, 1e300, -1e300, 2_147_483_647 * 320] {
            for along in [(0.0, 0.0), (1, 0), (.nan, .nan), (-0.0, -1)] {
                for name in [nil, "", "御堂筋"] {
                    let random = Biome.streetAvenueRandom(worldX: x, worldZ: -x, alongX: along.0, alongZ: along.1, kindRaw: .max, roadName: name)
                    XCTAssertTrue(random >= 0 && random < 1, "\(x) \(along) \(random)")
                }
            }
        }
        // No name and an empty one are the same road.
        XCTAssertEqual(Biome.streetAvenueRandom(worldX: 900, worldZ: 70, alongX: 1, alongZ: 0, kindRaw: 4, roadName: nil),
                       Biome.streetAvenueRandom(worldX: 900, worldZ: 70, alongX: 1, alongZ: 0, kindRaw: 4, roadName: ""))
    }

    /// Neighbouring stretches draw apart, evenly (a plain FNV-1a of the
    /// stretch's number last would hardly change).
    func testStretchesDrawEvenly() {
        for name in [nil, "Koskikatu"] {
            var tenths = [Int](repeating: 0, count: 10), alike = 0, last: Float = -1
            for index in 0..<4_000 {
                let random = Biome.streetAvenueRandom(worldX: Double(index - 2_000) * 512 + 1, worldZ: 10, alongX: 1, alongZ: 0, kindRaw: 4, roadName: name)
                tenths[Int(random * 10)] += 1
                if abs(random - last) < 0.02 { alike += 1 }
                last = random
            }
            XCTAssertGreaterThan(tenths.min() ?? 0, 330, "\(tenths)")
            XCTAssertLessThan(tenths.max() ?? 4_000, 470, "\(tenths)")
            XCTAssertLessThan(alike, 240)
        }
    }

    // MARK: - The same on Android

    /// Vigna's splitmix64, as the Kotlin test's.
    private struct SplitMix {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func double(_ low: Double, _ high: Double) -> Double { low + (high - low) * (Double(next() >> 11) / 9_007_199_254_740_992) }
    }

    static func goldenLines() -> [String] {
        func hex(_ value: Double) -> String { value.isNaN ? "nan" : String(value.bitPattern, radix: 16) }
        func hex(_ value: Float) -> String { value.isNaN ? "nan" : String(value.bitPattern, radix: 16) }
        var rng = SplitMix(state: 2_429), lines: [String] = []
        for (name, region) in zip(["taiwan", "hongKong", "finland", "japan"], regions) {
            lines.append("D|\(name)|\(hex(Biome.defaultLatitude(for: region)))")
            for index in 0..<500 {
                let latitude = rng.double(index % 5 == 0 ? -70 : 20, index % 3 == 0 ? 70 : 37)
                let elevation = Float(rng.double(-50, index % 2 == 0 ? 500 : 4_200)), random = Float(rng.double(0, 1))
                let wood = Biome.forestBroadleafSpecies(region: region, latitude: latitude, elevation: elevation, snow: false, random: random)
                let street = Biome.streetSpecies(region: region, latitude: latitude, elevation: elevation, snow: false, random: random)
                lines.append(["R", name, String(index), hex(Biome.effectiveLatitude(latitude: latitude, elevation: elevation)),
                              hex(Biome.timberlineStart(latitude: latitude)), hex(Biome.timberlineDensity(latitude: latitude, elevation: elevation)),
                              hex(Biome.timberlineScale(latitude: latitude, elevation: elevation)), hex(Biome.coniferShare(latitude: latitude, elevation: elevation)),
                              wood?.modelName ?? "nil", street?.modelName ?? "nil"].joined(separator: "|"))
            }
        }
        let names: [String?] = [nil, "", "Koskikatu", "Ounasjoentie", "Jätkänkynttilä", "御堂筋", "中山北路二段"]
        for index in 0..<1_000 {
            let x = rng.double(-300_000, 300_000), z = rng.double(-300_000, 300_000)
            var ax = rng.double(-1, 1), az = rng.double(-1, 1)
            if index % 10 == 0 { ax = 0 }
            if index % 15 == 0 { az = 0 }
            let length = (ax * ax + az * az).squareRoot()
            if length > 0 { (ax, az) = (ax / length, az / length) }
            let name = names[index % names.count], kind = 3 + index % 3
            lines.append("A|\(index)|\(Biome.bearingBucket(alongX: ax, alongZ: az))|"
                + hex(Biome.streetAvenueRandom(worldX: x, worldZ: z, alongX: ax, alongZ: az, kindRaw: kind, roadName: name)))
        }
        for (index, x) in [Double.nan, .infinity, -.infinity, 1e300, -1e300, -0.0, 47.999, 48, -48, 320, -320].enumerated() {
            lines.append("E|\(index)|" + names.map { hex(Biome.streetAvenueRandom(worldX: x, worldZ: x, alongX: 0, alongZ: -1, kindRaw: 5, roadName: $0)) }.joined(separator: ","))
        }
        return lines
    }

    func testTheGoldenTableIsAndroidsToo() {
        let lines = Self.goldenLines()
        XCTAssertEqual(lines.count, 3_015)
        XCTAssertEqual(String(Biome.hash(lines.joined(separator: "\n")), radix: 16), "e105d5652b6194c9")
    }

    // MARK: - In the scene

    /// Further south (scene z down the map) is a lower latitude, the
    /// anchor's at the middle; a blank map has its region's.
    func testTheScenesLatitude() throws {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let region = WorldRegion(bounds: world.bounds)
        let builder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: region, world: world)
        XCTAssertEqual(builder.sceneLatitude(atZ: 0), 25.0478, accuracy: 1e-6)
        XCTAssertEqual(builder.sceneLatitude(atZ: 1_113), 25.0378, accuracy: 1e-4)
        XCTAssertEqual(builder.sceneLatitude(atZ: -1_113), 25.0578, accuracy: 1e-4)
        // Wherever the scene's origin is.
        let moved = Map3DScene.Builder(originX: frame.middleX + 9_000, originY: frame.middleY + 64_000, region: region, world: world)
        XCTAssertEqual(moved.sceneLatitude(atZ: 113), builder.sceneLatitude(atZ: 1_113), accuracy: 1e-9)
        let blank = GameWorld.newGame()
        XCTAssertEqual(Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: blank.bounds), world: blank).sceneLatitude(atZ: 500), 24)
    }

    private static func road(_ points: [(Double, Double)], oneway: Bool) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: .primary, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) },
                          bounds: Map3DBaseMap.Bounds(minX: -5_000, minZ: -5_000, maxX: 5_000, maxZ: 5_000), oneway: oneway)
    }

    private static let treeModels = Set([Map3DScene.Builder.propModels[.tree]].compactMap { $0 } + Map3DNatureTrees.treeUnits.compactMap { Map3DScene.Builder.natureTreeModels[$0] })

    /// Both sides of a street, and both carriageways of a divided one, have
    /// one species along a stretch, wherever the road lies against the 48 m
    /// corridors.
    func testAnAvenuesTwoSidesAndCarriagewaysMatch() throws {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var species = Set<Int>()
        for offset in stride(from: 0.0, to: 48, by: 6) {
            // Traffic on the right: westward north of eastward.
            for roads in [[Self.road([(-1_000, offset), (1_000, offset)], oneway: false)],
                          [Self.road([(-1_000, offset + 11), (1_000, offset + 11)], oneway: true), Self.road([(1_000, offset - 11), (-1_000, offset - 11)], oneway: true)]] {
                var builder = Map3DScene.Builder(originX: frame.middleX, originY: frame.middleY, region: WorldRegion(bounds: world.bounds), world: world)
                builder.addStreetProps(roads)
                let trees = builder.props.values.flatMap { $0 }.filter { Self.treeModels.contains($0.model) }
                XCTAssertGreaterThan(trees.count, 200)
                let east = frame.middleX / Map3DScene.Builder.metre
                let stretches = Dictionary(grouping: trees) { Int(((Double($0.transform[12]) + east) / 320).rounded(.down)) }
                for (stretch, trees) in stretches {
                    XCTAssertEqual(Set(trees.map(\.model)).count, 1, "\(roads.count) roads at \(offset) m, stretch \(stretch)")
                    species.formUnion(trees.map(\.model))
                    // The trees still differ in size.
                    if trees.count > 10 { XCTAssertGreaterThan(Set(trees.map { $0.transform[9] }).count, 5) }
                }
            }
        }
        XCTAssertGreaterThan(species.count, 3, "and different ones on different stretches")
    }

    /// On five real maps, how often a street tree's nearest one is of its
    /// species, and which species there are.
    func testRealStreetsHaveRowsOfOneSpecies() throws {
        for (name, map, latitude, longitude, palms) in [("Taipei", "taiwan", 25.0418, 121.5440, true), ("Kaohsiung", "taiwan", 22.6273, 120.3014, true),
                                                        ("Kowloon", "hongkong", 22.3193, 114.1694, true), ("Fukuoka", "fukuoka", 33.5902, 130.4017, false),
                                                        ("Kyoto", "kansai", 35.0036, 135.7595, false)] {
            var (builder, frame) = try Map3DPlacementAuditLandmarksTests.scene(map: map, latitude: latitude, longitude: longitude, half: 700)
            // A map's own base map, then those of its parts (Kyoto's).
            let files = map == "taiwan" ? [try Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped)]
                : try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas[map]).get().baseMaps
            let tiles = try BaseMapTiles(data: XCTUnwrap(files.first), cities: Array(files.dropFirst()))
            _ = builder.addBaseMap(Map3DBaseMap(tiles: tiles, frame: frame, region: builder.region, originX: builder.originX, originY: builder.originY))
            let trees = builder.props.values.flatMap { $0 }.filter { Self.treeModels.contains($0.model) }
            guard trees.count > 300 else { XCTFail("\(name): \(trees.count) trees"); continue }
            // Each tree's nearest, looked for in the 32 m squares round it.
            let feet = trees.map { (x: $0.transform[12], z: $0.transform[14], model: $0.model) }
            func square(_ value: Float) -> Int { Int((value / 32).rounded(.down)) }
            let squares = Dictionary(grouping: feet.indices) { Map3DScene.ChunkKey(column: square(feet[$0].x), row: square(feet[$0].z)) }
            var alike = 0
            for (index, tree) in feet.enumerated() {
                var nearest = (distance: Float.infinity, model: -1)
                for column in square(tree.x) - 1...square(tree.x) + 1 {
                    for row in square(tree.z) - 1...square(tree.z) + 1 {
                        for other in squares[Map3DScene.ChunkKey(column: column, row: row)] ?? [] where other != index {
                            let dx = feet[other].x - tree.x, dz = feet[other].z - tree.z
                            if dx * dx + dz * dz < nearest.distance { nearest = (dx * dx + dz * dz, feet[other].model) }
                        }
                    }
                }
                if nearest.model == tree.model { alike += 1 }
            }
            let share = Double(alike) / Double(trees.count)
            let palm = trees.filter { $0.model == Map3DScene.Builder.natureTreeModels[.palm] }.count
            print("DECISION-2429 streets \(name): \(trees.count) trees, \(Int(share * 100))% beside their own species, \(palm) palms")
            XCTAssertGreaterThan(share, 0.85, name)
            if !palms { XCTAssertEqual(palm, 0, name) }
        }
    }

    /// The woods of real places: no palm in the hills, more conifers higher
    /// and further north, few trees over the timberline.
    func testRealWoodsByLatitudeAndElevation() throws {
        let conifers = Set(Map3DSceneryProp.conifers.compactMap { Map3DScene.Builder.sceneryModels[$0] }
            + [Tree.spruce, .cypress].compactMap { Map3DScene.Builder.natureTreeModels[$0] })
        let palm = try XCTUnwrap(Map3DScene.Builder.natureTreeModels[.palm])
        /// A wood 1.9 km square on the real ground there.
        func wood(_ name: String, _ map: String, _ latitude: Double, _ longitude: Double) throws -> (count: Int, spots: Int, conifers: Double, palms: Int, height: Float) {
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: map, latitude: latitude, longitude: longitude, half: 1_000)
            let models = Map3DSceneryProp.conifers.compactMap { Map3DScene.Builder.sceneryModels[$0] }, tree = Map3DScene.Builder.propModels[.tree]
            var trees: [Map3DInstance] = [], spots = 0, heights: Float = 0
            for column in Int32(-60)..<60 {
                for row in Int32(-60)..<60 {
                    let x = Float(column) * 16, z = Float(row) * 16, height = builder.drawnGround(x: x, z: z)
                    spots += 1
                    heights += height
                    if let tree = builder.woodTree(seed: (column, row), x: x, z: z, height: height, conifers: models, broadleaf: tree) { trees.append(tree) }
                }
            }
            let share = Double(trees.filter { conifers.contains($0.model) }.count) / Double(trees.count)
            let palms = trees.filter { $0.model == palm }.count
            print("DECISION-2429 wood \(name): mean \(Int(heights / Float(spots))) m, \(trees.count) of \(spots) spots, \(Int(share * 100))% conifers, \(palms) palms")
            return (trees.count, spots, share, palms, heights / Float(spots))
        }
        let plain = try wood("Pingtung plain", "taiwan", 22.60, 120.55)
        let alishan = try wood("Alishan", "taiwan", 23.5106, 120.8045)
        let yushan = try wood("Yushan", "taiwan", 23.4700, 120.9573)
        let kansai = try wood("Mount Hiei", "kansai", 35.0650, 135.8300)
        let lapland = try wood("Ounasvaara", "rovaniemi", 66.5030, 25.7900)
        XCTAssertGreaterThan(plain.palms, 0)
        for high in [alishan, yushan, kansai, lapland] { XCTAssertEqual(high.palms, 0) }
        XCTAssertLessThan(plain.conifers, 0.2)
        XCTAssertGreaterThan(alishan.conifers, 0.6)
        XCTAssertGreaterThan(kansai.conifers, plain.conifers)
        XCTAssertEqual(lapland.conifers, 0.82, accuracy: 0.02, "and the rest frosted birch")
        XCTAssertLessThan(Double(yushan.count) / Double(yushan.spots), 0.75 * Double(alishan.count) / Double(alishan.spots))
    }
}
