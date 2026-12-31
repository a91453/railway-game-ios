import Foundation
import GameCore

/// The app's base map of Taiwan (`taiwan.pmtiles`, decision 151) for the 3D
/// map (decision 234): the 2D map's MapLibre draws the same file.
public struct BaseMapTiles: Sendable {
    let archive: PMTilesArchive
    /// Decision 712: the base maps of the cities outside Taiwan
    /// (`MapPacks/<city>/basemap.pmtiles`, the same layers), read where
    /// Taiwan's file has no tile.
    let cities: [PMTilesArchive]

    /// Decision 1359: select the region before mapping any overseas archive.
    /// A pack's extent covers all its parts, even when the anchor is outside
    /// its main PMTiles file. Keep the existing order and activeParts filter.
    public static func cityPacks(for world: GameWorld, from packs: [MapPack]) -> [MapPack] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let region = WorldRegion(bounds: world.bounds)
        let sw = frame.coordinate(worldX: region.minX, worldY: region.maxY)
        let ne = frame.coordinate(worldX: region.maxX, worldY: region.minY)
        let matches = packs.filter { pack in
            guard let box = try? pack.extent() else { return false }
            return box.south <= ne.latitude && box.north >= sw.latitude
                && box.west <= ne.longitude && box.east >= sw.longitude
        }
        // Taiwan uses the bundled archives. For an unidentified real-world
        // map preserve the old lookup across all installed regions.
        if matches.isEmpty, !RoadsOffer.isTaiwanBaseMap(at: frame.anchor) { return packs }
        return matches
    }

    /// The base map in `data`, the file's bytes (best mapped, not read),
    /// with those of `cities`; a city's file that cannot be read is left
    /// out.
    public init(data: Data, cities: [Data] = []) throws {
        archive = try PMTilesArchive(data: data)
        self.cities = cities.compactMap { try? PMTilesArchive(data: $0) }
    }

    /// The tile's bytes: Taiwan's, else the first city's that has it; `nil`
    /// where no file has the tile.
    func tile(zoom: Int, x: Int, y: Int) throws(PMTilesArchive.Failure) -> [UInt8]? {
        if let bytes = try archive.tile(zoom: zoom, x: x, y: y) { return bytes }
        for city in cities {
            if let bytes = try city.tile(zoom: zoom, x: x, y: y) { return bytes }
        }
        return nil
    }

    /// The zoom the 3D map reads: the base map's most detailed, the only
    /// one with every road (`tools/basemap/build_basemap.py`'s `ROADS`).
    static let zoom = 14

    /// Whether the base map has roads round `anchor`: Taiwan's archive
    /// (restricted to Taiwan, Penghu, Kinmen and Matsu so the mainland coast
    /// inside its tile box is excluded), or any loaded overseas city's
    /// archive whose header bounds cover `anchor`.
    func hasRoads(at anchor: GeoAnchor) -> Bool {
        RoadsOffer.isTaiwanBaseMap(at: anchor) || cities.contains { $0.covers(latitudeE7: anchor.latitude, longitudeE7: anchor.longitude) }
    }

    /// Whether the base map has roads for `world` (framed by `frame`):
    /// Taiwan's archive at its anchor, or any loaded overseas city's archive
    /// intersecting `world`'s geographic bounds (so split prefecture packs
    /// like Fukuoka + Kumamoto + Kagoshima match even when a single pack
    /// does not cover the whole map's midpoint).
    func hasRoads(for world: GameWorld, frame: RealWorldFrame) -> Bool {
        if RoadsOffer.isTaiwanBaseMap(at: frame.anchor) { return true }
        guard !cities.isEmpty else { return false }
        let region = WorldRegion(bounds: world.bounds)
        let sw = frame.coordinate(worldX: region.minX, worldY: region.maxY)
        let ne = frame.coordinate(worldX: region.maxX, worldY: region.minY)
        return cities.contains {
            $0.intersects(southLatitude: sw.latitude, northLatitude: ne.latitude, westLongitude: sw.longitude, eastLongitude: ne.longitude)
        }
    }
}

/// What the base map holds round a 3D scene, in the scene's metres (x east,
/// z south of its origin): roads, rivers and streams, and the land's cover.
///
/// Read as the reference's location modeler reads OpenFreeMap's tiles for
/// its far zone (`RKFAR.build` in
/// `Railway/location_modeler_reference_clean/source/js/app.js`): the
/// OpenMapTiles classes, tunnels left out, each tile's features kept to the
/// tile itself so the tiles' overlap is not drawn twice. Decision 391: the
/// road bridges (`brunnel`, `layer`), and those of the tiles round it, so
/// a scene built apart raises them as the whole one does.
struct Map3DBaseMap: Sendable {
    /// The land's cover, in the order it is laid: each over the ones
    /// before it where they overlap. Decision 393: farmland first, under
    /// every other.
    enum Cover: Int, CaseIterable, Sendable {
        case farmland, grass, sand, wetland, wood, park, water
    }

    /// A road's class (the tiles' `class`), from the least.
    enum RoadKind: Int, CaseIterable, Sendable {
        case service, minor, tertiary, secondary, primary, trunk, motorway
    }

    enum WaterwayKind: Int, Sendable {
        case stream, canal, river
    }

    /// The rectangle a tile's features are kept to, in scene metres.
    struct Bounds: Hashable, Sendable {
        let minX: Double, minZ: Double, maxX: Double, maxZ: Double
    }

    struct Point: Hashable, Sendable {
        let x: Double, z: Double
    }

    struct Area: Sendable {
        let cover: Cover
        /// The outer ring, then its holes.
        let rings: [[Point]]
        let bounds: Bounds
        /// Decision 822: the tiles' sea (water `class` `ocean`), whose
        /// holes are the land; a river's or a lake's are its islands.
        var isSea = false
        /// RIVER-BRIDGE-CLEARANCE: the tiles' lake or pond (water `class`
        /// `lake`, `pond`): a park's bridge over one lies low on it.
        var isLake = false
        /// Decision 1202: a sheltered inner harbor dock or basin (water
        /// `class` `dock`), calm enough for small mallard flocks clear of
        /// ferry lanes.
        var isDock = false
        /// Decision 331's seventh later note: the park layer's nature
        /// reserve or national park (`class` `nature_reserve`,
        /// `national_park`), not a park people use: its outline takes in
        /// rivers, the sea and hills (the Tamsui's mouth), so no park
        /// scene goes in it.
        var isReserve = false
    }

    struct Road: Sendable {
        let kind: RoadKind
        /// A link road (the tiles' `ramp`).
        let isRamp: Bool
        let points: [Point]
        let bounds: Bounds
        /// Decision 391: on a bridge, its level (the tiles' `layer`, 1
        /// when it has none); 0 off one.
        var bridgeLevel = 0
        /// Decision 846's second later note: the tiles' `oneway` 1:
        /// traffic takes it only the way its points run (decision 474).
        var oneway = false
        /// Decision 846's third later note: its name (the tiles'
        /// `transportation_name` `name` along the same line), read only
        /// where the map's street name signs need it (``init(tiles:frame:region:originX:originY:names:)``).
        var name: String?
    }

    /// Decision 391: a road bridge kept to its tile's own square, whole
    /// tiles round the scene's region too, so the tiles' bridges meet end
    /// to end where they cross a tile's edge.
    struct Bridge: Sendable {
        let kind: RoadKind
        let level: Int
        let points: [Point]
        /// ROAD-RAMP-HEIGHT: a link road's bridge (the tiles' `ramp`).
        var isRamp = false
        /// Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): every
        /// ``wetSpacing`` metres along it, the points over water (its
        /// tile's sea, river or lake, or within a river's or a canal's
        /// width of its line; not a stream's), from its own tile's
        /// features, so a chunk built apart finds the same.
        var wet: [Point] = []
    }

    /// Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): how far apart along a
    /// bridge its points over water are looked for, metres.
    static let wetSpacing: Double = 10

    /// Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): the points of the
    /// line `points`, every ``wetSpacing`` metres from its first, over
    /// water: inside one of `areas` (rings: an outer ring, then its holes;
    /// a sea's or a river's, a sea's holes, its land, not), or within half its width of one of `waterways` that is a
    /// river or a canal. A stream's bridge (a ditch, a brook) stays at
    /// the ground.
    static func wetPoints(along points: [Point], areas: [[[Point]]], waterways: [Waterway]) -> [Point] {
        guard points.count >= 2, !areas.isEmpty || !waterways.isEmpty else { return [] }
        func inside(_ p: Point, _ rings: [[Point]]) -> Bool {
            var odd = false
            for ring in rings where ring.count >= 3 {
                var j = ring.count - 1
                for i in ring.indices {
                    let a = ring[i], b = ring[j]
                    if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { odd.toggle() }
                    j = i
                }
            }
            return odd
        }
        let box = (minX: points.map(\.x).min()!, minZ: points.map(\.z).min()!, maxX: points.map(\.x).max()!, maxZ: points.map(\.z).max()!)
        let near = areas.filter { rings in
            guard let outer = rings.first, !outer.isEmpty else { return false }
            return outer.map(\.x).min()! <= box.maxX && outer.map(\.x).max()! >= box.minX
                && outer.map(\.z).min()! <= box.maxZ && outer.map(\.z).max()! >= box.minZ
        }
        let channels = waterways.filter { way in
            let pad = Double(way.kind.width) / 2
            return way.kind != .stream && zip(way.points, way.points.dropFirst()).contains { a, b in
                min(a.x, b.x) <= box.maxX + pad && max(a.x, b.x) >= box.minX - pad && min(a.z, b.z) <= box.maxZ + pad && max(a.z, b.z) >= box.minZ - pad
            }
        }
        guard !near.isEmpty || !channels.isEmpty else { return [] }
        var wet: [Point] = []
        var travelled = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let dx = b.x - a.x, dz = b.z - a.z, length = (dx * dx + dz * dz).squareRoot()
            guard length > 0.01 else { continue }
            var along = (wetSpacing - travelled.truncatingRemainder(dividingBy: wetSpacing)).truncatingRemainder(dividingBy: wetSpacing)
            while along <= length {
                let p = Point(x: a.x + dx * along / length, z: a.z + dz * along / length)
                let overWater = near.contains { inside(p, $0) } || channels.contains { way in
                    let half = Double(way.kind.width) / 2
                    return zip(way.points, way.points.dropFirst()).contains { Map3DRoadBridges.nearest(p, $0.0, $0.1).distance <= half }
                }
                if overWater { wet.append(p) }
                along += wetSpacing
            }
            travelled += length
        }
        return wet
    }

    struct Waterway: Sendable {
        let kind: WaterwayKind
        let points: [Point]
        let bounds: Bounds
    }

    /// Decision 611: where a road tunnel (the tiles' `brunnel` `tunnel`)
    /// opens: its end inside its own tile that no other tunnel's end
    /// meets (a tunnel cut at a tile's edge or drawn in two ways goes on),
    /// with the tunnel's line from it inward.
    struct TunnelEnd: Sendable {
        let kind: RoadKind
        let isRamp: Bool
        /// The tiles' `oneway` 1: traffic takes the tunnel one way.
        let oneway: Bool
        let point: Point
        /// The tunnel's points from ``point`` inward, at most
        /// ``tunnelReach`` metres of it.
        let inward: [Point]
    }

    /// Decision 611: how much of a tunnel's line in from its end is kept.
    static let tunnelReach: Double = 60

    /// Decision 2259: a tile's water, whole, and the tile's own square: what
    /// the shorelines are read from (``Map3DWaterShore``).
    struct WaterOutline: Sendable {
        /// The outer ring, then its holes.
        let rings: [[Point]]
        let tile: Bounds
        /// The outer ring's box; `nil` with no outer ring.
        let box: Bounds?

        init(rings: [[Point]], tile: Bounds) {
            self.rings = rings
            self.tile = tile
            guard let outer = rings.first, let first = outer.first else {
                box = nil
                return
            }
            var low = first, high = first
            for p in outer {
                low = Point(x: min(low.x, p.x), z: min(low.z, p.z))
                high = Point(x: max(high.x, p.x), z: max(high.z, p.z))
            }
            box = Bounds(minX: low.x, minZ: low.z, maxX: high.x, maxZ: high.z)
        }
    }

    var areas: [Area] = []
    /// Decision 2259: the water of the tiles as far round as ``bridges``,
    /// so a region built apart finds the shores just past its own edge.
    var waterOutlines: [WaterOutline] = []
    var roads: [Road] = []
    var tunnelEnds: [TunnelEnd] = []
    var waterways: [Waterway] = []
    var bridges: [Bridge] = []
    /// Decision 391: the roads on the ground (out of a tunnel, on no
    /// bridge) as far round as ``bridges``, each kept to its tile: what a
    /// bridge may cross over, and what may lie beside one.
    /// Decision 822: with whether each is a ramp (narrower, no pavements).
    var groundRoads: [(kind: RoadKind, points: [Point], isRamp: Bool)] = []

    /// A base map of the features given (a scene laid by hand): its
    /// bridges the roads' on bridges, each kept to its bounds, and the
    /// others its ground roads.
    init(areas: [Area] = [], roads: [Road] = [], waterways: [Waterway] = [], tunnelEnds: [TunnelEnd] = []) {
        self.areas = areas
        waterOutlines = areas.filter { $0.cover == .water }.map { WaterOutline(rings: $0.rings, tile: $0.bounds) }
        self.tunnelEnds = tunnelEnds
        self.roads = roads
        self.waterways = waterways
        for road in roads {
            for part in Self.parts(of: road.points, in: road.bounds) {
                if road.bridgeLevel > 0 {
                    bridges.append(Bridge(kind: road.kind, level: road.bridgeLevel, points: part, isRamp: road.isRamp))
                } else {
                    groundRoads.append((road.kind, part, road.isRamp))
                }
            }
        }
        // Decision 391 (後來, RIVER-BRIDGE-CLEARANCE).
        let water = areas.filter { $0.cover == .water && !$0.isLake }.map(\.rings)
        for index in bridges.indices { bridges[index].wet = Self.wetPoints(along: bridges[index].points, areas: water, waterways: waterways) }
    }

    /// Decision 391: how far round the scene's region its bridges and the
    /// roads they cross are read, metres: past the longest ramp down from
    /// a bridge's end (``Map3DRoadBridges``), and past a 9 m ramp's 180 m
    /// and the 330 m a crossing lifts a deck over, so a chunk built apart
    /// raises and ramps its roads as the whole scene does. (450 m while
    /// the first level stood 6 m and the longest ramp ran 360 m, before
    /// ELEVATED-ROAD-HEIGHT.)
    static let bridgeReach: Double = 510

    /// The runs of `points` inside `bounds`.
    static func parts(of points: [Point], in bounds: Bounds) -> [[Point]] {
        var runs: [[Point]] = []
        for index in 1..<max(points.count, 1) {
            guard let (a, b) = Map3DScene.Builder.clipSegment(points[index - 1], points[index], to: bounds) else { continue }
            if let last = runs.last?.last, abs(last.x - a.x) < 1e-6, abs(last.z - a.z) < 1e-6 {
                runs[runs.count - 1].append(b)
            } else {
                runs.append([a, b])
            }
        }
        return runs
    }

    /// The base map's features over `region` (world units) of the world laid
    /// on the Earth by `frame`, in the metres of a scene whose origin is
    /// the world point (`originX`, `originY`). Tiles that fail to read are
    /// left out.
    /// Decision 846's third later note: `names`, each road's name read
    /// too (``Road/name``).
    init(tiles: BaseMapTiles, frame: RealWorldFrame, region: WorldRegion, originX: Double, originY: Double, names: Bool = false) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let anchorLatitude = frame.anchor.latitudeDegrees
        let pointsPerMetre = RealWorldFrame.worldPoints / (2 * Double.pi * RealWorldFrame.earthRadius * cos(anchorLatitude * .pi / 180))
        let anchorX = RealWorldFrame.mercatorX(frame.anchor.longitudeDegrees), anchorY = RealWorldFrame.mercatorY(anchorLatitude)
        // A scene metre east of the scene's origin is a metre east of the
        // anchor, shifted by where the origin lies from the anchor.
        let shiftX = (frame.middleX - originX) / metre, shiftZ = (frame.middleY - originY) / metre
        let zoom = BaseMapTiles.zoom
        let tilePoints = RealWorldFrame.worldPoints / Double(1 << zoom)
        func tile(_ scene: Double, shift: Double, anchor: Double) -> Int {
            Int((((scene - shift) * pointsPerMetre + anchor) / tilePoints).rounded(.down))
        }
        let low = (x: (region.minX - originX) / metre, z: (region.minY - originY) / metre)
        let high = (x: (region.maxX - originX) / metre, z: (region.maxY - originY) / metre)
        let reach = Self.bridgeReach
        let columns = tile(low.x - reach, shift: shiftX, anchor: anchorX)...tile(high.x + reach, shift: shiftX, anchor: anchorX)
        let rows = tile(low.z - reach, shift: shiftZ, anchor: anchorY)...tile(high.z + reach, shift: shiftZ, anchor: anchorY)
        let drawn = (columns: tile(low.x, shift: shiftX, anchor: anchorX)...tile(high.x, shift: shiftX, anchor: anchorX),
                     rows: tile(low.z, shift: shiftZ, anchor: anchorY)...tile(high.z, shift: shiftZ, anchor: anchorY))
        for row in rows {
            for column in columns {
                // Decision 391: the tiles round the region only for their
                // bridges.
                let isDrawn = drawn.columns.contains(column) && drawn.rows.contains(row)
                // Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): their water
                // too, to find their bridges over it.
                let wanted: Set<String> = isDrawn ? ["water", "landcover", "park", "waterway", "transportation"] : ["water", "waterway", "transportation"]
                guard let bytes = try? tiles.tile(zoom: zoom, x: column, y: row),
                      let decoded = try? VectorTile(bytes, layers: names && isDrawn ? wanted.union(["transportation_name"]) : wanted)
                else { continue }
                let roadsBefore = roads.count, bridgesBefore = bridges.count
                var named: [(name: String, points: [Point])] = []
                var water: [[[Point]]] = [], channels: [Waterway] = []
                for layer in decoded.layers.values {
                    // A tile unit to a scene metre.
                    let scale = tilePoints / Double(layer.extent) / pointsPerMetre
                    let westX = (Double(column) * tilePoints - anchorX) / pointsPerMetre + shiftX
                    let northZ = (Double(row) * tilePoints - anchorY) / pointsPerMetre + shiftZ
                    let span = Double(layer.extent) * scale
                    func scene(_ point: VectorTile.Point) -> Point {
                        Point(x: westX + Double(point.x) * scale, z: northZ + Double(point.y) * scale)
                    }
                    let tileBounds = Bounds(minX: westX, minZ: northZ, maxX: westX + span, maxZ: northZ + span)
                    if layer.name == "transportation" {
                        addBridges(layer, tile: tileBounds, scene: scene)
                    }
                    // Decision 391 (後來, RIVER-BRIDGE-CLEARANCE): the
                    // tile's own water: its sea and rivers, not its lakes
                    // and ponds (a park's bridges lie low over them).
                    // Decision 2259: and all of it, for its shores.
                    if layer.name == "water" {
                        for feature in layer.features where feature.kind == .polygon && Self.cover(layer: "water", class: feature.string("class")) != nil {
                            let isLake = Self.isLake(layer: "water", class: feature.string("class"))
                            for polygon in feature.polygons {
                                let rings = polygon.map { $0.map(scene) }
                                if !isLake { water.append(rings) }
                                // As ``add(_:bounds:tile:scene:)`` leaves out.
                                if feature.string("class") == "lake", Self.isSpeck(rings, in: tileBounds) { continue }
                                waterOutlines.append(WaterOutline(rings: rings, tile: tileBounds))
                            }
                        }
                    } else if layer.name == "waterway" {
                        for feature in layer.features where feature.kind == .line && feature.string("brunnel") != "tunnel" {
                            guard let kind = Self.waterwayKind(feature.string("class")), kind != .stream else { continue }
                            for part in feature.parts where part.count >= 2 { channels.append(Waterway(kind: kind, points: part.map(scene), bounds: tileBounds)) }
                        }
                    }
                    guard isDrawn else { continue }
                    if layer.name == "transportation_name" {
                        for feature in layer.features where feature.kind == .line {
                            guard let name = feature.string("name"), !name.isEmpty else { continue }
                            for part in feature.parts where part.count >= 2 { named.append((name, part.map(scene))) }
                        }
                        continue
                    }
                    let bounds = Bounds(minX: max(westX, low.x), minZ: max(northZ, low.z), maxX: min(westX + span, high.x), maxZ: min(northZ + span, high.z))
                    guard bounds.minX < bounds.maxX, bounds.minZ < bounds.maxZ else { continue }
                    add(layer, bounds: bounds, tile: Bounds(minX: westX, minZ: northZ, maxX: westX + span, maxZ: northZ + span), scene: scene)
                    if layer.name == "transportation" {
                        addTunnelEnds(layer, tile: Bounds(minX: westX, minZ: northZ, maxX: westX + span, maxZ: northZ + span), bounds: bounds,
                                      scene: scene)
                    }
                }
                for index in bridgesBefore..<bridges.count {
                    bridges[index].wet = Self.wetPoints(along: bridges[index].points, areas: water, waterways: channels)
                }
                if !named.isEmpty {
                    for index in roadsBefore..<roads.count { roads[index].name = Self.name(of: roads[index].points, in: named) }
                }
            }
        }
    }

    /// Decision 846's third later note: the name of the road along
    /// `points`, from the tile's `named` lines (the base map keeps a
    /// road's name on its road's own points): the one with a stretch
    /// within half a metre of the middle of the road's longest stretch and
    /// running along it; `nil` where none is.
    static func name(of points: [Point], in named: [(name: String, points: [Point])]) -> String? {
        guard let (a, b) = zip(points, points.dropFirst()).max(by: { Map3DRoadMarkings.distance($0.0, $0.1) < Map3DRoadMarkings.distance($1.0, $1.1) })
        else { return nil }
        let length = Map3DRoadMarkings.distance(a, b)
        guard length > 1e-6 else { return nil }
        let middle = Point(x: (a.x + b.x) / 2, z: (a.z + b.z) / 2), way = Point(x: (b.x - a.x) / length, z: (b.z - a.z) / length)
        var best: (name: String, away: Double)?
        for line in named {
            for (c, d) in zip(line.points, line.points.dropFirst()) {
                let span = Map3DRoadMarkings.distance(c, d)
                guard span > 1e-6, abs(((d.x - c.x) * way.x + (d.z - c.z) * way.z) / span) > 0.95 else { continue }
                let away = Map3DRoadMarkings.distance(middle, toSegment: c, d)
                if away <= 0.5, best.map({ away < $0.away || away == $0.away && line.name < $0.name }) ?? true { best = (line.name, away) }
            }
        }
        return best?.name
    }

    /// Decision 391: a road feature's bridge level: the tiles' `layer`
    /// (at least 1) on a bridge, 1 when it has none; 0 off a bridge.
    static func bridgeLevel(_ feature: VectorTile.Feature) -> Int {
        guard feature.string("brunnel") == "bridge" else { return 0 }
        if case .number(let layer) = feature.properties["layer"], layer.isFinite { return min(max(Int(layer.rounded()), 1), 5) }
        return 1
    }

    private mutating func addBridges(_ layer: VectorTile.Layer, tile: Bounds, scene: (VectorTile.Point) -> Point) {
        for feature in layer.features where feature.kind == .line {
            guard feature.string("brunnel") != "tunnel", let kind = Self.roadKind(feature.string("class")) else { continue }
            let level = Self.bridgeLevel(feature)
            var isRamp = false
            if case .number(let ramp) = feature.properties["ramp"] { isRamp = ramp != 0 }
            for part in feature.parts where part.count >= 2 {
                for run in Self.parts(of: part.map(scene), in: tile) {
                    if level > 0 {
                        bridges.append(Bridge(kind: kind, level: level, points: run, isRamp: isRamp))
                    } else {
                        groundRoads.append((kind, run, isRamp))
                    }
                }
            }
        }
    }

    private mutating func add(_ layer: VectorTile.Layer, bounds: Bounds, tile: Bounds, scene: (VectorTile.Point) -> Point) {
        for feature in layer.features {
            switch (layer.name, feature.kind) {
            case ("water", .polygon), ("landcover", .polygon), ("park", .polygon):
                guard let cover = Self.cover(layer: layer.name, class: feature.string("class")) else { continue }
                let lake = layer.name == "water" && feature.string("class") == "lake"
                for polygon in feature.polygons {
                    let rings = polygon.map { $0.map(scene) }
                    // No fountain, pool or pond too small to read as one.
                    if lake, Self.isSpeck(rings, in: tile) { continue }
                    areas.append(Area(cover: cover, rings: rings, bounds: bounds, isSea: feature.string("class") == "ocean",
                                      isLake: Self.isLake(layer: layer.name, class: feature.string("class")),
                                      isDock: layer.name == "water" && feature.string("class") == "dock",
                                      isReserve: Self.isReserve(layer: layer.name, class: feature.string("class"))))
                }
            case ("transportation", .line):
                guard feature.string("brunnel") != "tunnel", let kind = Self.roadKind(feature.string("class")) else { continue }
                let isRamp: Bool
                if case .number(let ramp) = feature.properties["ramp"] { isRamp = ramp != 0 } else { isRamp = false }
                let level = Self.bridgeLevel(feature)
                let oneway: Bool
                if case .number(let way) = feature.properties["oneway"] { oneway = way != 0 } else { oneway = false }
                for part in feature.parts where part.count >= 2 {
                    roads.append(Road(kind: kind, isRamp: isRamp, points: part.map(scene), bounds: bounds, bridgeLevel: level, oneway: oneway))
                }
            case ("waterway", .line):
                guard feature.string("brunnel") != "tunnel", let kind = Self.waterwayKind(feature.string("class")) else { continue }
                for part in feature.parts where part.count >= 2 {
                    waterways.append(Waterway(kind: kind, points: part.map(scene), bounds: bounds))
                }
            default:
                continue
            }
        }
    }

    /// Decision 611: the tunnels' open ends in `layer` (a tile's
    /// `transportation`) within `bounds`, half a metre or more inside
    /// `tile`: an end the tile's clipping made lies on its edge or past it.
    private mutating func addTunnelEnds(_ layer: VectorTile.Layer, tile: Bounds, bounds: Bounds, scene: (VectorTile.Point) -> Point) {
        var lines: [(kind: RoadKind, ramp: Bool, oneway: Bool, points: [Point])] = []
        for feature in layer.features where feature.kind == .line && feature.string("brunnel") == "tunnel" {
            guard let kind = Self.roadKind(feature.string("class")) else { continue }
            var ramp = false, oneway = false
            if case .number(let value) = feature.properties["ramp"] { ramp = value != 0 }
            if case .number(let value) = feature.properties["oneway"] { oneway = value != 0 }
            for part in feature.parts where part.count >= 2 { lines.append((kind, ramp, oneway, part.map(scene))) }
        }
        tunnelEnds += Self.openEnds(of: lines, tile: tile, bounds: bounds)
    }

    /// Decision 611: the ends of `lines` (a tile's tunnels) that open:
    /// inside `bounds`, half a metre or more inside `tile`, and no other
    /// line's end within a metre.
    static func openEnds(of lines: [(kind: RoadKind, ramp: Bool, oneway: Bool, points: [Point])], tile: Bounds, bounds: Bounds) -> [TunnelEnd] {
        let ends = lines.flatMap { [$0.points[0], $0.points[$0.points.count - 1]] }
        func near(_ a: Point, _ b: Point) -> Bool { abs(a.x - b.x) < 1 && abs(a.z - b.z) < 1 }
        var open: [TunnelEnd] = []
        for (number, line) in lines.enumerated() {
            for (side, points) in [line.points, line.points.reversed()].enumerated() {
                let end = points[0]
                let margin = 0.5
                guard end.x >= bounds.minX, end.x < bounds.maxX, end.z >= bounds.minZ, end.z < bounds.maxZ,
                      end.x > tile.minX + margin, end.x < tile.maxX - margin, end.z > tile.minZ + margin, end.z < tile.maxZ - margin
                else { continue }
                // Another line's end, or this line's other end, meeting it.
                let mine = 2 * number + side
                guard !ends.enumerated().contains(where: { $0.offset != mine && near($0.element, end) }) else { continue }
                var inward = [end], travelled = 0.0
                for point in points.dropFirst() where travelled < tunnelReach {
                    let last = inward[inward.count - 1]
                    travelled += ((point.x - last.x) * (point.x - last.x) + (point.z - last.z) * (point.z - last.z)).squareRoot()
                    inward.append(point)
                }
                open.append(TunnelEnd(kind: line.kind, isRamp: line.ramp, oneway: line.oneway, point: end, inward: inward))
            }
        }
        return open
    }

    /// The least area, square metres, of a lake (the tiles' `water` of
    /// class `lake`: OpenStreetMap's `natural=water` and reservoirs) the
    /// 3D map draws. The smaller ones are mostly fountains, ornamental
    /// pools and ponds on podium roofs and in courtyards: at the 3D map's
    /// scale they showed as loose blue triangles on the ground, on the
    /// stations' plazas and under buildings.
    static let smallestLake: Double = 500

    /// Whether `rings` (an outer ring and its holes, scene metres) is a
    /// lake under ``smallestLake`` that lies wholly inside `tile`, its own
    /// tile's square. A lake cut at a tile's edge reaches past it (into
    /// the tile's buffer) and is kept, so a big lake loses no piece at a
    /// tile's edge.
    static func isSpeck(_ rings: [[Point]], in tile: Bounds) -> Bool {
        guard let outer = rings.first, outer.count >= 3 else { return true }
        let margin = 0.5
        guard outer.allSatisfy({ $0.x > tile.minX + margin && $0.x < tile.maxX - margin && $0.z > tile.minZ + margin && $0.z < tile.maxZ - margin })
        else { return false }
        func area(_ ring: [Point]) -> Double {
            var sum = 0.0
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) { sum += a.x * b.z - b.x * a.z }
            return abs(sum) / 2
        }
        return area(outer) - rings.dropFirst().reduce(0) { $0 + area($1) } < smallestLake
    }

    /// RIVER-BRIDGE-CLEARANCE: whether a feature of the tiles' `layer`
    /// of `class` is a lake or a pond.
    static func isLake(layer: String, class name: String?) -> Bool {
        layer == "water" && (name == "lake" || name == "pond")
    }

    /// Decision 331's seventh later note: whether a feature of the
    /// tiles' `layer` of `class` is a nature reserve or a national park.
    static func isReserve(layer: String, class name: String?) -> Bool {
        layer == "park" && (name == "nature_reserve" || name == "national_park")
    }

    static func cover(layer: String, class name: String?) -> Cover? {
        switch layer {
        case "water": return name == "swimming_pool" ? nil : .water
        case "park": return .park
        default:
            switch name {
            case "wood": return .wood
            case "grass": return .grass
            case "wetland": return .wetland
            case "sand": return .sand
            case "farmland": return .farmland
            default: return nil
            }
        }
    }

    static func roadKind(_ name: String?) -> RoadKind? {
        switch name {
        case "motorway": .motorway
        case "trunk": .trunk
        case "primary": .primary
        case "secondary": .secondary
        case "tertiary": .tertiary
        case "minor": .minor
        case "service": .service
        default: nil
        }
    }

    static func waterwayKind(_ name: String?) -> WaterwayKind? {
        switch name {
        case "river": .river
        case "canal": .canal
        case "stream": .stream
        default: nil
        }
    }
}

extension Map3DBaseMap.RoadKind {
    /// The road's width in metres, kerb to kerb: the location modeler's
    /// far roads (`WID` in `RKFAR`), a link road at most 7 m (its near
    /// roads' `motorway_link`).
    func width(ramp: Bool) -> Float {
        let width: Float
        switch self {
        case .motorway: width = 13
        case .trunk: width = 11
        case .primary: width = 9
        case .secondary: width = 8
        case .tertiary: width = 7
        case .minor: width = 5
        case .service: width = 3.5
        }
        return ramp ? min(width, 7) : width
    }
}

extension Map3DBaseMap.WaterwayKind {
    /// The water's width in metres: the location modeler's near zone
    /// (`WATERWAY`).
    var width: Float {
        switch self {
        case .river: 14
        case .canal: 9
        case .stream: 2.5
        }
    }
}
