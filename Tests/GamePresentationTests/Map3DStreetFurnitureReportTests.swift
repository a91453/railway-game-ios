import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// The street furniture of real scenes against what is drawn under it
/// (the road height plan's phase 4, D7): each prop's foot against the
/// surfaces of the scene's own meshes at its place, found by a ray down
/// through them, so the answer is what a player sees, not what a lookup
/// says. Only on request: `MAP3D_FURNITURE_REPORT=taiwan` (or `hongkong`,
/// `fukuoka`, `rovaniemi`), `MAP3D_FURNITURE_AT=name:lat:lon;…` for other
/// places, `MAP3D_FURNITURE_OUT=path` for every fault as a table.
@MainActor
final class Map3DStreetFurnitureReportTests: XCTestCase {
    /// The surfaces of a scene's chunks: their triangles facing up, by the
    /// 4 m square they reach.
    struct Surfaces {
        var triangles: [(a: Map3DPoint, b: Map3DPoint, c: Map3DPoint, colour: UInt32)] = []
        var cells: [Int64: [Int32]] = [:]
        static let cell: Float = 4

        static func key(_ column: Int, _ row: Int) -> Int64 { Int64(column) << 32 ^ (Int64(row) & 0xFFFF_FFFF) }

        mutating func add(_ mesh: Map3DMesh, indices: Range<Int>) {
            var index = indices.lowerBound
            while index + 2 < indices.upperBound {
                defer { index += 3 }
                let va = mesh.vertices[Int(mesh.indices[index])], vb = mesh.vertices[Int(mesh.indices[index + 1])], vc = mesh.vertices[Int(mesh.indices[index + 2])]
                let a = va.position, b = vb.position, c = vc.position
                let normal = (b - a).cross(c - a)
                let flat = Map3DPoint(normal.x, 0, normal.z).length
                // Facing up or down, not a wall.
                guard abs(normal.y) > flat * 0.5, abs(normal.y) > 1e-6 else { continue }
                let number = Int32(triangles.count)
                triangles.append((a, b, c, va.color))
                let minX = min(a.x, b.x, c.x), maxX = max(a.x, b.x, c.x), minZ = min(a.z, b.z, c.z), maxZ = max(a.z, b.z, c.z)
                for column in Int((minX / Self.cell).rounded(.down))...Int((maxX / Self.cell).rounded(.down)) {
                    for row in Int((minZ / Self.cell).rounded(.down))...Int((maxZ / Self.cell).rounded(.down)) {
                        cells[Self.key(column, row), default: []].append(number)
                    }
                }
            }
        }

        /// Every surface over or under (`x`, `z`): its height and colour.
        func heights(x: Float, z: Float) -> [(height: Float, colour: UInt32)] {
            var found: [(Float, UInt32)] = []
            for number in cells[Self.key(Int((x / Self.cell).rounded(.down)), Int((z / Self.cell).rounded(.down)))] ?? [] {
                let t = triangles[Int(number)]
                let d = (t.b.z - t.c.z) * (t.a.x - t.c.x) + (t.c.x - t.b.x) * (t.a.z - t.c.z)
                guard abs(d) > 1e-9 else { continue }
                let u = ((t.b.z - t.c.z) * (x - t.c.x) + (t.c.x - t.b.x) * (z - t.c.z)) / d
                let v = ((t.c.z - t.a.z) * (x - t.c.x) + (t.a.x - t.c.x) * (z - t.c.z)) / d
                let w = 1 - u - v
                guard u >= -1e-4, v >= -1e-4, w >= -1e-4 else { continue }
                found.append((u * t.a.y + v * t.b.y + w * t.c.y, t.colour))
            }
            return found
        }
    }

    /// One prop against the surfaces at its foot.
    struct Standing {
        let name: String
        let foot: Map3DPoint
        /// How far its foot is over the highest surface at or under it,
        /// metres; `nil` with nothing under it.
        let over: Float?
        /// The colour of that surface.
        let on: UInt32?
        /// How far the highest surface within `tall` metres over its foot
        /// is over it (it stands in the ground, or under a road), or 0.
        let under: Float
        let covering: UInt32?
        /// Whether it stands in a road's lanes: asphalt is the surface at
        /// its foot, or lies within 0.15 m over it.
        let inLane: Bool
        /// Every surface within 12 m of its foot's height: how far over
        /// it (under it, negative) and its colour.
        let stack: String
    }

    static let asphalt = Set(Map3DBaseMap.RoadKind.allCases.map { Map3DPalette.road($0) & 0xFFFFFF })
    /// The land cover's patches, drawn a little over the ground: a tree
    /// of a wood or a park stands on the ground under one, which is not
    /// a fault of the street's.
    static let covers = Set(Map3DBaseMap.Cover.allCases.map { Map3DPalette.cover($0) & 0xFFFFFF })

    static func standing(of scene: Map3DScene, tall: Float = 3) -> [Standing] {
        var surfaces = Surfaces()
        for chunk in scene.chunks { surfaces.add(chunk.mesh, indices: 0..<chunk.baseIndexCount) }
        let names = Map3DModelCatalog.standard.names
        var result: [Standing] = []
        for chunk in scene.chunks {
            for prop in chunk.props where names.indices.contains(prop.model) {
                let foot = Map3DPoint(prop.transform[12], prop.transform[13], prop.transform[14])
                let all = surfaces.heights(x: foot.x, z: foot.z)
                let below = all.filter { $0.height <= foot.y + 0.02 }.max { $0.height < $1.height }
                let above = all.filter { $0.height > foot.y + 0.02 && $0.height <= foot.y + tall && !covers.contains($0.colour & 0xFFFFFF) }
                    .max { $0.height < $1.height }
                let inLane = below.map { asphalt.contains($0.colour & 0xFFFFFF) && foot.y - $0.height <= 0.10 } ?? false
                    || all.contains { $0.height > foot.y + 0.02 && $0.height <= foot.y + 0.15 && asphalt.contains($0.colour & 0xFFFFFF) }
                result.append(Standing(name: names[prop.model], foot: foot, over: below.map { foot.y - $0.height }, on: below?.colour,
                                       under: above.map { $0.height - foot.y } ?? 0, covering: above?.colour, inLane: inLane,
                                       stack: all.filter { abs($0.height - foot.y) < 12 }.sorted { $0.height > $1.height }
                                           .map { String(format: "%+.2f:%06X", $0.height - foot.y, $0.colour & 0xFFFFFF) }.joined(separator: " ")))
            }
        }
        return result
    }

    /// The kind of street furniture a model is, or `nil` for anything else.
    static func kind(of name: String) -> String? {
        if name.hasPrefix("walk-") || name.contains("-walk") { return "walk" }
        if name.contains("signal") { return "signal" }
        if name.contains("lamp") { return "lamp" }
        if name.contains("pole") && !name.contains("bus") { return "pole" }
        if name.contains("bus-stop") || name == "prop-busStop" || name.contains("shelter") { return "stop" }
        if name == "prop-tree" || name.hasPrefix("prop-tree-") { return "tree" }
        if name.contains("sign") { return "sign" }
        if name.hasPrefix("prop-") || name.hasPrefix("fi-") || name.hasPrefix("jp-") || name.hasPrefix("meshy-") || name.hasPrefix("bicycle") || name.hasPrefix("bike") { return "other" }
        return nil
    }

    func testReport() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let map = environment["MAP3D_FURNITURE_REPORT"] else { throw XCTSkip("set MAP3D_FURNITURE_REPORT") }
        let session: GameSession
        var places: [(name: String, latitude: Double, longitude: Double)]
        switch map {
        case "hongkong":
            session = try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic)
            places = [("Admiralty", 22.2775, 114.1650), ("Wong Chuk Hang", 22.2495, 114.1680), ("Tsing Yi Lai King", 22.3520, 114.0990),
                      ("Siu Ho Wan", 22.3050, 114.0200)]
        case "rovaniemi":
            session = try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic)
            places = [("Rovaniemi centre", 66.5000, 25.7250), ("Rovaniemi station", 66.4960, 25.7130)]
        case "fukuoka":
            session = try FukuokaRailwaysTests.fukuoka()
            places = [("Hakata", 33.5897, 130.4207), ("Tenjin", 33.5877, 130.4007), ("Saga", 33.2640, 130.2970),
                      ("Kumamoto Karashimacho", 32.8000, 130.7060), ("Kumamoto station", 32.7900, 130.6890), ("Nagasaki", 32.7530, 129.8720)]
        default:
            session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            places = [("Taipei Main Station", 25.0478, 121.5170), ("Linkou", 25.0622, 121.3948), ("Danhai", 25.1800, 121.4440),
                      ("Muzha", 24.9985, 121.5750), ("Shifen", 25.0376, 121.7737), ("Hexing", 24.7174, 121.1533),
                      ("Wuri", 24.1115, 120.6150), ("Kaohsiung", 22.6180, 120.2960), ("Guoxing", 23.9870, 120.7960)]
        }
        if let given = environment["MAP3D_FURNITURE_AT"] {
            places = given.split(separator: ";").compactMap { part in
                let fields = part.split(separator: ":")
                guard fields.count == 3, let latitude = Double(fields[1]), let longitude = Double(fields[2]) else { return nil }
                return (String(fields[0]), latitude, longitude)
            }
        }
        let world = session.world
        let resources = Map3DRealTrainsTests.resources, base = resources.appendingPathComponent("BaseMap")
        let overseas = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) || $0.packFolder == map }
        let cities = overseas.compactMap { city in HongKongRailwaysTests.pack(city).map { (city, $0) } }
        let packs = cities.map(\.1)
        let grounds = cities.compactMap { try? OverseasGround(city: $0.0, pack: $0.1) }
        let ground = grounds.first { $0.holds(world) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                     cities: grounds.compactMap(\.baseMap))
        let city = CityTileArea.areas(in: base.appendingPathComponent("city"))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                            cities: packs.compactMap(\.buildingsFile).compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
        let heights = try session.heights ?? ground?.heights ?? HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        let landCover = try ground?.landCover ?? LandCoverGrid(data: RealWorldDataLoadTests.file("taiwan_landcover", "dat"))
        let snapshot = world.railwaySnapshot(), skyline = CitySkyline(world: world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var table = "map\tplace\tkind\tmodel\tlatitude\tlongitude\tfoot\tover\ton\tunder\tcovering\tlane\tstack\tx\tz\n"
        var totals: [String: (all: Int, floating: Int, sunk: Int, nothing: Int, lane: Int)] = [:]
        for place in places {
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            let scene = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: (x: at.x, y: at.y), baseMap: tiles, cityTiles: city,
                                   footprints: footprints, heights: heights, landCover: landCover, railways: session.railways)
            var counts: [String: (all: Int, floating: Int, sunk: Int, nothing: Int, lane: Int)] = [:]
            var colours: [String: Int] = [:]
            for one in Self.standing(of: scene) {
                guard let kind = Self.kind(of: one.name) else { continue }
                var count = counts[kind] ?? (0, 0, 0, 0, 0)
                count.all += 1
                let floating = (one.over ?? 0) > 0.10, sunk = one.under > 0.10
                if one.over == nil { count.nothing += 1 }
                if floating { count.floating += 1 }
                if sunk { count.sunk += 1 }
                if one.inLane { count.lane += 1 }
                counts[kind] = count
                colours[String(format: "%06X", (one.on ?? 0) & 0xFFFFFF), default: 0] += 1
                if floating || sunk || one.over == nil || one.inLane {
                    let metre = Double(WorldCoordinate.unitsPerMetre)
                    let where_ = frame.coordinate(worldX: scene.originX + Double(one.foot.x) * metre, worldY: scene.originY + Double(one.foot.z) * metre)
                    table += "\(map)\t\(place.name)\t\(kind)\t\(one.name)\t\(String(format: "%.5f", where_.latitude))\t\(String(format: "%.5f", where_.longitude))\t"
                        + "\(String(format: "%.2f", one.foot.y))\t\(one.over.map { String(format: "%.2f", $0) } ?? "-")\t"
                        + "\(String(format: "%06X", (one.on ?? 0) & 0xFFFFFF))\t\(String(format: "%.2f", one.under))\t\(String(format: "%06X", (one.covering ?? 0) & 0xFFFFFF))\t\(one.inLane ? 1 : 0)\t\(one.stack)\t\(one.foot.x)\t\(one.foot.z)\n"
                }
            }
            for (kind, count) in counts.sorted(by: { $0.key < $1.key }) {
                print("MAP3D-FURNITURE \(map) \(place.name): \(kind) \(count.all), floating \(count.floating), sunk \(count.sunk), nothing under \(count.nothing), in a lane \(count.lane)")
                var total = totals[kind] ?? (0, 0, 0, 0, 0)
                total = (total.all + count.all, total.floating + count.floating, total.sunk + count.sunk, total.nothing + count.nothing, total.lane + count.lane)
                totals[kind] = total
            }
            print("MAP3D-FURNITURE \(map) \(place.name): stands on " + colours.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
        for (kind, total) in totals.sorted(by: { $0.key < $1.key }) {
            print("MAP3D-FURNITURE \(map) TOTAL: \(kind) \(total.all), floating \(total.floating), sunk \(total.sunk), nothing under \(total.nothing), in a lane \(total.lane)")
        }
        if let out = environment["MAP3D_FURNITURE_OUT"] { try table.write(toFile: out, atomically: true, encoding: .utf8) }
    }
}
