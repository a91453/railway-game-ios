import Foundation
import GameCore

// The real place under the network overview of a real-world map (ARCHITECTURE
// decision 1999): its coast, water, main roads and towns, faint, read from
// the base map the app already carries (``BaseMapTiles``, decision 151) and
// drawn in the overview's own canvas. A tile lies in the world by one scale
// and one shift, both maps being Web Mercator (``RealWorldFrame``), so it is
// drawn with the projection the lines are drawn with and cannot slip from
// them. Reading and unpacking are for a background task; what is read is kept
// (``NetworkOverviewBackdropTiles``), so a drag or a pinch reads nothing.

/// A real-world map's geography, tile by tile.
public struct NetworkOverviewBackdrop: Sendable {
    /// A tile of the base map: its column from the west and row from the
    /// north among the 2^`zoom` across the Earth.
    public struct TileID: Hashable, Sendable {
        public let zoom: Int
        public let x: Int
        public let y: Int

        public init(zoom: Int, x: Int, y: Int) {
            self.zoom = zoom
            self.x = x
            self.y = y
        }

        /// The tile it is a quarter of, `nil` for the whole Earth.
        public var parent: TileID? {
            zoom > 0 ? TileID(zoom: zoom - 1, x: x >> 1, y: y >> 1) : nil
        }

        var children: [TileID] {
            [(0, 0), (1, 0), (0, 1), (1, 1)].map { TileID(zoom: zoom + 1, x: 2 * x + $0.0, y: 2 * y + $0.1) }
        }
    }

    /// The longest side a tile is drawn at, in points; the next level's are
    /// taken from there. Longer, and a coast shows its corners; shorter, and
    /// there is more to draw than there is to see.
    static let longestTileSide = 640.0
    /// How much of the view's own size is read past each of its edges, so a
    /// slow drag finds the ground there.
    static let margin = 0.25

    let archives: [PMTilesArchive]
    let frame: RealWorldFrame
    public let region: WorldRegion
    /// Decision 2238: the map's fixed anchor, read for the corner credit
    /// without observing `session.map3DWorld` on every simulation tick.
    public var anchor: GeoAnchor { frame.anchor }
    let population: PopulationGrid?
    /// How wide the Earth's square of tiles is in this world, and where its
    /// north-west corner lies, in world units.
    private let earth: Double
    private let west: Double
    private let north: Double
    private let zooms: ClosedRange<Int>
    /// Decision 2186: whether the places' own names are Japanese.
    private let isJapan: Bool
    /// Whether the map has a motorway: round Rovaniemi the largest road is
    /// less.
    private var hasMotorways = true

    /// `nil` for a map with no real place under it, and for one whose base
    /// map the app does not have: the overview then keeps its plain ground.
    public init?(baseMap: BaseMapTiles?, world: GameWorld, population: PopulationGrid?) {
        guard let baseMap, let frame = RealWorldFrame(world: world) else { return nil }
        self.init(baseMap: baseMap, frame: frame, region: WorldRegion(bounds: world.bounds), population: population)
    }

    init?(baseMap: BaseMapTiles, frame: RealWorldFrame, region: WorldRegion, population: PopulationGrid?) {
        // Only the map's own files: far out, Taiwan's tiles reach over Japan
        // and hold nothing there but sea.
        if RoadsOffer.isTaiwanBaseMap(at: frame.anchor) {
            archives = [baseMap.archive]
        } else {
            let northWest = frame.coordinate(worldX: region.minX, worldY: region.minY)
            let southEast = frame.coordinate(worldX: region.maxX, worldY: region.maxY)
            archives = baseMap.cities.filter {
                $0.intersects(southLatitude: southEast.latitude, northLatitude: northWest.latitude,
                              westLongitude: northWest.longitude, eastLongitude: southEast.longitude)
            }
        }
        guard let lowest = archives.map(\.minimumZoom).min(), let highest = archives.map(\.maximumZoom).max() else { return nil }
        zooms = lowest...highest
        self.frame = frame
        self.region = region
        self.population = population
        isJapan = OpenStreetMapBase.isJapan(at: frame.anchor)
        // As ``RealWorldFrame/coordinate(worldX:worldY:)``, the other way.
        let latitude = frame.anchor.latitudeDegrees
        let metre = Double(WorldCoordinate.unitsPerMetre)
        earth = 2 * Double.pi * RealWorldFrame.earthRadius * cos(latitude * .pi / 180) * metre
        west = frame.middleX - RealWorldFrame.mercatorX(frame.anchor.longitudeDegrees) / RealWorldFrame.worldPoints * earth
        north = frame.middleY - RealWorldFrame.mercatorY(latitude) / RealWorldFrame.worldPoints * earth
        hasMotorways = wholeMap.contains { read($0).roads[.motorway] != nil }
    }

    /// Off the main actor: looking up whose map it is takes a moment.
    @concurrent public static func open(baseMap: BaseMapTiles?, world: GameWorld, population: PopulationGrid?) async -> NetworkOverviewBackdrop? {
        NetworkOverviewBackdrop(baseMap: baseMap, world: world, population: population)
    }

    // MARK: - Which tiles

    /// Where `tile` lies in the world.
    public func area(of tile: TileID) -> WorldRegion {
        let side = earth / Double(1 << tile.zoom)
        return WorldRegion(minX: west + Double(tile.x) * side, minY: north + Double(tile.y) * side,
                           maxX: west + Double(tile.x + 1) * side, maxY: north + Double(tile.y + 1) * side)
    }

    /// The level to draw at a scale: its tiles between half of
    /// ``longestTileSide`` and all of it.
    public func zoom(pointsPerUnit: Double) -> Int {
        let level = log2(earth * pointsPerUnit / Self.longestTileSide)
        guard level.isFinite else { return zooms.lowerBound }
        return min(max(Int(level.rounded(.up)), zooms.lowerBound), zooms.upperBound)
    }

    /// The tiles to draw in `projection`, and a little past its edges.
    public func tiles(for projection: NetworkOverviewProjection) -> [TileID] {
        let view = projection.visibleRegion
        let more = (x: view.width * Self.margin, y: view.height * Self.margin)
        return tiles(over: WorldRegion(minX: view.minX - more.x, minY: view.minY - more.y, maxX: view.maxX + more.x, maxY: view.maxY + more.y),
                     zoom: zoom(pointsPerUnit: projection.pointsPerUnit))
    }

    /// The few tiles the whole map lies on, read first and kept: what stands
    /// in for a tile not read yet.
    public var wholeMap: [TileID] { tiles(over: region, zoom: wholeMapZoom) }

    private var wholeMapZoom: Int {
        let level = log2(earth / max(region.width, region.height, 1))
        return min(max(Int(level.rounded(.down)), zooms.lowerBound), zooms.upperBound)
    }

    private func tiles(over area: WorldRegion, zoom: Int) -> [TileID] {
        let shown = WorldRegion(minX: max(area.minX, region.minX), minY: max(area.minY, region.minY),
                                maxX: min(area.maxX, region.maxX), maxY: min(area.maxY, region.maxY))
        guard shown.minX < shown.maxX, shown.minY < shown.maxY else { return [] }
        let count = 1 << zoom, side = earth / Double(count)
        func index(_ value: Double) -> Int { min(max(Int((value / side).rounded(.down)), 0), count - 1) }
        let columns = index(shown.minX - west)...index(shown.maxX - west), rows = index(shown.minY - north)...index(shown.maxY - north)
        return rows.flatMap { y in columns.map { TileID(zoom: zoom, x: $0, y: y) } }
    }

    // MARK: - A tile

    /// A road by how much of the map it carries.
    public enum Road: Int, CaseIterable, Sendable {
        case local, main, motorway

        /// Of the tiles' `class`, on a tile of `zoom` of a map with
        /// motorways or without; `nil` for one too small to help there.
        init?(class name: String, zoom: Int, hasMotorways: Bool) {
            switch name {
            case "motorway": self = .motorway
            case "trunk" where zoom >= 10 || !hasMotorways: self = .motorway
            case "primary" where zoom >= 11, "secondary" where zoom >= 12: self = .main
            case "tertiary" where zoom >= 13, "minor" where zoom >= 14: self = .local
            default: return nil
            }
        }
    }

    /// A point of a tile, in ``Tile/side``ths of its side from its
    /// north-west corner.
    public struct Point: Hashable, Sendable {
        public let x: Float
        public let y: Float
    }

    /// What is drawn of a tile.
    public struct Tile: Sendable {
        /// The tile's side in the units of its points.
        public static let side = 4_096.0

        public let id: TileID
        /// The outlines of the sea, lakes and wide rivers, their islands'
        /// the other way round: filled by the winding rule.
        public fileprivate(set) var water: [[Point]] = []
        /// Their edge, without where the tile cuts them.
        public fileprivate(set) var coast: [[Point]] = []
        public fileprivate(set) var rivers: [[Point]] = []
        public fileprivate(set) var roads: [Road: [[Point]]] = [:]
        public fileprivate(set) var places: [NetworkOverviewPlace] = []

        /// How many points it is drawn with: what it costs to keep and draw.
        public var pointCount: Int {
            (water + coast + rivers + roads.values.joined()).reduce(0) { $0 + $1.count }
        }
    }

    private static let layers: Set<String> = ["water", "waterway", "transportation", "place"]
    /// How many levels down a missing tile is looked for in parts: a city's
    /// first download has none of the levels far out.
    private static let deepest = 2

    /// A square of a tile, in the units of its points.
    struct Square: Equatable {
        let corner: Point
        let side: Float

        func holds(_ point: Point) -> Bool {
            point.x >= corner.x && point.y >= corner.y && point.x < corner.x + side && point.y < corner.y + side
        }

        func grown(by margin: Float) -> Square {
            Square(corner: Point(x: corner.x - margin, y: corner.y - margin), side: side + 2 * margin)
        }
    }

    /// `id` read, unpacked and sorted out; with nothing in it where the base
    /// map has nothing. Takes milliseconds: not for the main thread.
    ///
    /// Decision 2175: each tile is in one part of the map alone, and a player
    /// has the parts downloaded so far. What a part not here would have shown
    /// is taken from the smaller tiles there are, and where there are none,
    /// from the nearest larger one, up to the whole map's: farther out the
    /// tiles are all sea, the land not cut out of it.
    public func read(_ id: TileID) -> Tile {
        var tile = Tile(id: id)
        let missing = add(id, below: 0, shift: (0, 0), to: &tile)
        guard !missing.isEmpty else { return tile }
        var above = id.parent, up = 1
        while let larger = above, larger.zoom >= wholeMapZoom {
            if let read = layers(of: larger) {
                let side = Float(Tile.side) * Float(1 << up)
                let corner = Point(x: -Float(id.x - larger.x << up) * Float(Tile.side), y: -Float(id.y - larger.y << up) * Float(Tile.side))
                for square in missing { put(read, at: Square(corner: corner, side: side), only: square, into: &tile) }
                break
            }
            above = larger.parent
            up += 1
        }
        return tile
    }

    /// As ``read(_:)``, off the main actor.
    @concurrent public func tile(_ id: TileID) async -> Tile { read(id) }

    /// What the first part with `id` whole has of it; `nil` where none has,
    /// or only a damaged one.
    private func layers(of id: TileID) -> VectorTile? {
        archives.lazy.compactMap { archive in
            (try? archive.tile(zoom: id.zoom, x: id.x, y: id.y)).flatMap { try? VectorTile($0, layers: Self.layers) }
        }.first
    }

    /// Puts what `id`, `below` levels under `tile` and `shift` of its own
    /// sides into it, holds into `tile`; gives the squares it found nothing
    /// for.
    private func add(_ id: TileID, below: Int, shift: (x: Int, y: Int), to tile: inout Tile) -> [Square] {
        let side = Float(Tile.side) / Float(1 << below)
        let square = Square(corner: Point(x: Float(shift.x) * side, y: Float(shift.y) * side), side: side)
        if let read = layers(of: id) {
            put(read, at: square, only: nil, into: &tile)
            return []
        }
        guard below < Self.deepest, id.zoom < zooms.upperBound else { return [square] }
        var missing: [Square] = []
        for child in id.children {
            missing += add(child, below: below + 1, shift: (2 * shift.x + child.x - 2 * id.x, 2 * shift.y + child.y - 2 * id.y), to: &tile)
        }
        // Nothing of it at all is one square, not four.
        return missing.count == 4 && missing.allSatisfy { $0.side == side / 2 } ? [square] : missing
    }

    /// Puts what `read`, a tile that lies at `square` of `tile`, holds into
    /// it: all, or `only` what is in one square of it.
    private func put(_ read: VectorTile, at square: Square, only part: Square?, into tile: inout Tile) {
        func points(_ part: [VectorTile.Point], extent: Int) -> [Point] {
            let scale = Double(square.side) / Double(max(extent, 1))
            return part.map { Point(x: Float(Double($0.x) * scale + Double(square.corner.x)), y: Float(Double($0.y) * scale + Double(square.corner.y))) }
        }
        // A little over its edges, so no seam shows.
        let window = part?.grown(by: 8)
        func cut(_ lines: [[Point]]) -> [[Point]] {
            guard let window else { return lines }
            return lines.flatMap { Self.cut($0, to: window) }
        }
        if let layer = read.layers["water"] {
            for feature in layer.features where feature.kind == .polygon {
                guard feature.string("class") != "swimming_pool", feature.string("brunnel") != "tunnel" else { continue }
                for ring in feature.parts {
                    var ring = points(ring, extent: layer.extent)
                    guard Self.reach(of: ring) >= (tile.id.zoom < 12 ? 24 : 8) else { continue }
                    if ring.first != ring.last { ring.append(ring[0]) }
                    ring = Self.simplified(ring, by: tile.id.zoom < 12 ? 6 : 2)
                    if let window { ring = Self.cutRing(ring, to: window) }
                    guard !ring.isEmpty else { continue }
                    tile.water.append(ring)
                    tile.coast += Self.edges(of: ring, within: part ?? square)
                }
            }
        }
        if let layer = read.layers["waterway"] {
            // By name, so a river is followed past those that join it.
            var lines: [String: [[Point]]] = [:]
            for feature in layer.features where feature.kind == .line {
                guard feature.string("class") == "river", feature.string("brunnel") != "tunnel" else { continue }
                lines[feature.string("name") ?? "", default: []] += feature.parts.lazy.map { points($0, extent: layer.extent) }
            }
            // The tiles call every stream a river: far out only the long
            // ones, or as much of one as there is before it leaves the tile.
            let least: Float = tile.id.zoom < 12 ? 512 : tile.id.zoom < 14 ? 256 : 0
            let inside = 0...Float(Tile.side)
            tile.rivers += cut(lines.values.flatMap(Self.joined).filter { river in
                let leaves = river.contains { !inside.contains($0.x) || !inside.contains($0.y) }
                return Self.reach(of: river) >= (leaves ? least / 4 : least)
            })
        }
        if let layer = read.layers["transportation"] {
            var lines: [Road: [[Point]]] = [:]
            for feature in layer.features where feature.kind == .line {
                guard let road = feature.string("class").flatMap({ Road(class: $0, zoom: tile.id.zoom, hasMotorways: hasMotorways) }) else { continue }
                // The loops of an interchange are knots until close up.
                if tile.id.zoom < 13, feature.number("ramp") == 1 { continue }
                lines[road, default: []] += feature.parts.lazy.map { points($0, extent: layer.extent) }
            }
            for (road, lines) in lines { tile.roads[road, default: []] += cut(Self.joined(lines)) }
        }
        if let layer = read.layers["place"] {
            let area = area(of: tile.id)
            for feature in layer.features {
                // Its own tile's only, not those in the overlap.
                guard let at = feature.parts.first?.first, (0..<Int32(layer.extent)).contains(at.x), (0..<Int32(layer.extent)).contains(at.y),
                      let point = points([at], extent: layer.extent).first, part?.holds(point) ?? true,
                      let place = NetworkOverviewPlace(
                          feature: feature,
                          at: MiniMap.WorldPoint(x: area.minX + Double(point.x) / Tile.side * area.width,
                                                 y: area.minY + Double(point.y) / Tile.side * area.height),
                          isJapan: isJapan,
                          people: people(near:)
                      )
                else { continue }
                tile.places.append(place)
            }
        }
    }

    /// How far `line` goes, east to west or north to south.
    private static func reach(of line: [Point]) -> Float {
        guard var low = line.first else { return 0 }
        var high = low
        for point in line {
            low = Point(x: min(low.x, point.x), y: min(low.y, point.y))
            high = Point(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return max(high.x - low.x, high.y - low.y)
    }

    /// The parts of a closed `ring` in the square its tile is of: outside
    /// it are the lines along which the tile was cut, and what the next
    /// tile draws itself.
    static func edges(of ring: [Point], within square: Square) -> [[Point]] {
        let (low, high) = (square.corner, Point(x: square.corner.x + square.side, y: square.corner.y + square.side))
        var edges: [[Point]] = [], edge: [Point] = []
        for (a, b) in zip(ring, ring.dropFirst()) {
            let isOutside = max(a.x, b.x) < low.x || min(a.x, b.x) > high.x || max(a.y, b.y) < low.y || min(a.y, b.y) > high.y
            if !isOutside {
                if edge.isEmpty { edge.append(a) }
                edge.append(b)
            } else if !edge.isEmpty {
                edges.append(edge)
                edge = []
            }
        }
        if !edge.isEmpty { edges.append(edge) }
        return edges
    }

    /// The parts of `line` in `square`.
    static func cut(_ line: [Point], to square: Square) -> [[Point]] {
        let (low, high) = (square.corner, Point(x: square.corner.x + square.side, y: square.corner.y + square.side))
        var parts: [[Point]] = [], part: [Point] = []
        for (a, b) in zip(line, line.dropFirst()) {
            // Liang and Barsky's: how far along it the line comes in and
            // goes out.
            var first: Float = 0, last: Float = 1
            let dx = b.x - a.x, dy = b.y - a.y
            for (step, room) in [(-dx, a.x - low.x), (dx, high.x - a.x), (-dy, a.y - low.y), (dy, high.y - a.y)] {
                if step == 0 {
                    if room < 0 { last = -1 }
                } else if step < 0 {
                    first = max(first, room / step)
                } else {
                    last = min(last, room / step)
                }
            }
            if first <= last {
                if part.isEmpty { part.append(first == 0 ? a : Point(x: a.x + first * dx, y: a.y + first * dy)) }
                part.append(last == 1 ? b : Point(x: a.x + last * dx, y: a.y + last * dy))
            }
            if first > last || last < 1 {
                if part.count > 1 { parts.append(part) }
                part = []
            }
        }
        if part.count > 1 { parts.append(part) }
        return parts
    }

    /// A closed `ring` cut to `square`, closed along its edges (Sutherland
    /// and Hodgman's); empty when none of it is there.
    static func cutRing(_ ring: [Point], to square: Square) -> [Point] {
        let (low, high) = (square.corner, Point(x: square.corner.x + square.side, y: square.corner.y + square.side))
        /// How far inside one side of the square a point is.
        let sides: [(Point) -> Float] = [{ $0.x - low.x }, { high.x - $0.x }, { $0.y - low.y }, { high.y - $0.y }]
        var ring = ring
        for inside in sides {
            var cut: [Point] = []
            for (a, b) in zip(ring, ring.dropFirst()) {
                let from = inside(a), to = inside(b)
                if from >= 0 { cut.append(a) }
                if (from >= 0) != (to >= 0) {
                    let share = from / (from - to)
                    cut.append(Point(x: a.x + share * (b.x - a.x), y: a.y + share * (b.y - a.y)))
                }
            }
            guard cut.count > 2 else { return [] }
            ring = cut + [cut[0]]
        }
        return ring
    }

    /// `lines` with those that meet end to end made one, the points a
    /// straight line passes within a quarter of a point of left out: the
    /// tiles cut a road at every bridge and change of name.
    static func joined(_ lines: [[Point]]) -> [[Point]] {
        var ends: [Point: [Int]] = [:]
        for (index, line) in lines.enumerated() where line.count >= 2 {
            ends[line[0], default: []].append(index)
            ends[line[line.count - 1], default: []].append(index)
        }
        var used = [Bool](repeating: false, count: lines.count)
        /// The one unused line that goes on from `point`, from there on;
        /// `nil` at a junction.
        func next(from point: Point) -> [Point]? {
            guard let meeting = ends[point], meeting.count == 2, let index = meeting.first(where: { !used[$0] }) else { return nil }
            used[index] = true
            return lines[index][0] == point ? lines[index] : lines[index].reversed()
        }
        var joined: [[Point]] = []
        for (index, line) in lines.enumerated() where line.count >= 2 && !used[index] {
            used[index] = true
            var whole = line
            while let more = next(from: whole[whole.count - 1]) { whole += more.dropFirst() }
            var before: [[Point]] = []
            var start = whole[0]
            while let more = next(from: start) {
                start = more[more.count - 1]
                before.append(more.reversed().dropLast())
            }
            joined.append(simplified(before.reversed().flatMap { $0 } + whole))
        }
        return joined
    }

    /// Douglas and Peucker's, `width` units of ``Tile/side`` wide: two are
    /// a third of a point at most, up to the last level, and six under one.
    static func simplified(_ line: [Point], by width: Float = 2) -> [Point] {
        guard line.count > 2 else { return line }
        var keeps = [Bool](repeating: false, count: line.count)
        keeps[0] = true
        keeps[line.count - 1] = true
        var stack = [(0, line.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last - first > 1 else { continue }
            let a = line[first], b = line[last]
            let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
            var worst = width * width, at: Int?
            for index in (first + 1)..<last {
                let p = line[index]
                let t = length > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1) : 0
                let ex = p.x - a.x - t * dx, ey = p.y - a.y - t * dy, off = ex * ex + ey * ey
                if off > worst { (worst, at) = (off, index) }
            }
            guard let at else { continue }
            keeps[at] = true
            stack.append((first, at))
            stack.append((at, last))
        }
        return zip(line, keeps).compactMap { $1 ? $0 : nil }
    }

    /// How many live in the few kilometres round a place: what makes Osaka
    /// larger than the cities round it, all of one `class` in the tiles.
    private func people(near point: MiniMap.WorldPoint) -> Int {
        guard let population else { return 0 }
        let reach = 3_000 * Double(WorldCoordinate.unitsPerMetre)
        let first = frame.coordinate(worldX: point.x - reach, worldY: point.y - reach)
        let last = frame.coordinate(worldX: point.x + reach, worldY: point.y + reach)
        return population.cells(north: first.latitude, south: last.latitude, west: first.longitude, east: last.longitude)
            .reduce(0) { $0 + $1.count }
    }
}

// MARK: - The tiles kept

/// The tiles read so far, as the app draws them (`Drawing`): the few of the
/// whole map always, and of the others those last looked at, as many as
/// ``mostPoints`` points allow.
public struct NetworkOverviewBackdropTiles<Drawing: Sendable>: Sendable {
    /// Some 5 MB of outlines.
    public static var mostPoints: Int { 200_000 }

    /// A tile to draw: whole, or in place of those `within` it not read
    /// yet.
    public struct Piece: Sendable {
        public let id: NetworkOverviewBackdrop.TileID
        public let drawing: Drawing
        public fileprivate(set) var within: [NetworkOverviewBackdrop.TileID] = []
    }

    private struct Kept: Sendable {
        let drawing: Drawing
        let points: Int
        /// When it was last shown.
        var used: Int
    }

    private var kept: [NetworkOverviewBackdrop.TileID: Kept] = [:]
    private var clock = 0
    private let wholeMap: Set<NetworkOverviewBackdrop.TileID>

    public init(wholeMap: [NetworkOverviewBackdrop.TileID] = []) {
        self.wholeMap = Set(wholeMap)
    }

    public var pointCount: Int { kept.values.reduce(0) { $0 + $1.points } }

    public func has(_ id: NetworkOverviewBackdrop.TileID) -> Bool { kept[id] != nil }

    /// Keeps `drawing` of `points` points, and lets go of the tiles longest
    /// unseen that are now too many; never of those `shown`.
    public mutating func keep(_ drawing: Drawing, points: Int, as id: NetworkOverviewBackdrop.TileID, shown: [NetworkOverviewBackdrop.TileID]) {
        clock += 1
        kept[id] = Kept(drawing: drawing, points: points, used: clock)
        for id in shown { kept[id]?.used = clock }
        var total = pointCount
        guard total > Self.mostPoints else { return }
        let shown = Set(shown).union(wholeMap)
        for (old, tile) in kept.sorted(by: { $0.value.used < $1.value.used }) where total > Self.mostPoints && !shown.contains(old) {
            kept[old] = nil
            total -= tile.points
        }
    }

    /// What to draw for `tiles`: each, or until it is read the part of the
    /// nearest larger one that lies under it; a larger one once for all.
    public func pieces(for tiles: [NetworkOverviewBackdrop.TileID]) -> [Piece] {
        var pieces: [Piece] = []
        var larger: [NetworkOverviewBackdrop.TileID: Int] = [:]
        for id in tiles {
            if let tile = kept[id] {
                pieces.append(Piece(id: id, drawing: tile.drawing))
                continue
            }
            var above = id.parent
            while let tile = above, kept[tile] == nil { above = tile.parent }
            guard let above, let tile = kept[above] else { continue }
            let index = larger[above] ?? pieces.count
            if index == pieces.count { pieces.append(Piece(id: above, drawing: tile.drawing)) }
            larger[above] = index
            pieces[index].within.append(id)
        }
        return pieces
    }
}

// MARK: - The places' names

/// A town or an island of the base map.
public struct NetworkOverviewPlace: Hashable, Sendable {
    /// From the one named first; `seat`: a large city its region is run from.
    public enum Kind: Int, Comparable, Sendable {
        case seat, city, county, town, island, suburb, village

        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }

        /// How many points a kilometre takes before it is named.
        var closest: Double {
            switch self {
            case .seat, .city, .county: 0
            case .town, .island: 3
            case .suburb: 14
            case .village: 40
            }
        }
    }

    /// Taiwan's special municipalities, and Japan's prefectural capitals and
    /// Kitakyushu, on the maps there are, in the order they are named: the
    /// tiles tell them from no other city, and a crowded suburb has as many
    /// people round it.
    static let seats = [
        "臺北市", "高雄市", "臺中市", "臺南市", "桃園市", "新北市",
        "大阪市", "京都市", "神戸市", "奈良市", "大津市", "和歌山市",
        "福岡市", "北九州市", "佐賀市", "長崎市", "熊本市", "大分市", "宮崎市", "鹿児島市", "山口市",
    ]

    public let kind: Kind
    public let point: MiniMap.WorldPoint
    /// What it comes before others of its kind by: how many live round it,
    /// a seat by its place in ``seats``.
    let weight: Int
    private let names: [DisplayLanguage: String]

    public func name(in language: DisplayLanguage) -> String { names[language] ?? "" }

    init(kind: Kind, point: MiniMap.WorldPoint, weight: Int, names: [DisplayLanguage: String]) {
        self.kind = kind
        self.point = point
        self.weight = weight
        self.names = names
    }

    /// `nil` for a place of no use to find one's way by, or with no name.
    init?(feature: VectorTile.Feature, at point: MiniMap.WorldPoint, isJapan: Bool, people: (MiniMap.WorldPoint) -> Int) {
        guard let local = feature.string("name") else { return nil }
        let kind: Kind
        switch feature.string("class") {
        case "city": kind = Self.seats.contains(local) ? .seat : .city
        case "county": kind = .county
        case "town": kind = .town
        case "island": kind = .island
        case "suburb", "quarter": kind = .suburb
        case "village": kind = .village
        default: return nil
        }
        // A Japanese county (郡) is a name on paper; a rock with a number
        // is a rock. 京 and 三 are numbers too, by Unicode.
        guard !local.hasSuffix("郡"), !local.contains(where: { ("0"..."9").contains($0) }) else { return nil }
        var names: [DisplayLanguage: String] = [:]
        for language in DisplayLanguage.allCases {
            // The 2D map's own choice of name.
            let keys = OpenStreetMapBase.labelText(in: language, isJapan: isJapan).compactMap { ($0 as? [Any])?.last as? String }
            names[language] = keys.lazy.compactMap(feature.string).first
        }
        self.init(kind: kind, point: point, weight: Self.seats.firstIndex(of: local).map { -$0 } ?? people(point), names: names)
    }
}

/// Which places are named on the overview's map: the larger first, with
/// room round each and clear of the stations' names.
public enum NetworkOverviewPlaceNames {
    public struct Label: Equatable, Sendable {
        public let name: String
        public let kind: NetworkOverviewPlace.Kind
        /// The middle of the name.
        public let point: ScreenPoint

        /// In points.
        public var fontSize: Double { NetworkOverviewPlaceNames.fontSize(of: kind) }
    }

    public static let most = 18
    /// Free points round a name.
    static let room = 12.0

    static func fontSize(of kind: NetworkOverviewPlace.Kind) -> Double {
        kind <= .county ? 13 : 11
    }

    /// `places` in the order they are named, each once: for sorting out
    /// when they are read, not in every frame.
    public static func ranked(_ places: some Sequence<NetworkOverviewPlace>) -> [NetworkOverviewPlace] {
        Set(places).sorted {
            ($0.kind.rawValue, -$0.weight, $0.point.x, $0.point.y) < ($1.kind.rawValue, -$1.weight, $1.point.x, $1.point.y)
        }
    }

    /// The names for `ranked` among `stations`, whose own `names` are given
    /// already. `isQuiet`: under a layer only the cities'.
    public static func labels(
        of ranked: [NetworkOverviewPlace], names: [NetworkOverviewNames.Label], stations: [MiniMap.StationMark],
        projection: NetworkOverviewProjection, isQuiet: Bool, in language: DisplayLanguage
    ) -> [Label] {
        let pointsPerKilometre = projection.pointsPerUnit * 1_000 * Double(WorldCoordinate.unitsPerMetre)
        // A name at the edge, half in view, is there before it is reached,
        // so none jumps in while the map is dragged.
        let view = WorldRegion(minX: -60, minY: -20, maxX: projection.size.width + 60, maxY: projection.size.height + 20)
        func isInView(_ at: ScreenPoint) -> Bool { view.minX...view.maxX ~= at.x && view.minY...view.maxY ~= at.y }
        let dots = Array(stations.lazy.filter { !$0.isDepot }.map { projection.screenPoint(of: $0.point) }.filter(isInView))
        var taken = names.map { label in
            WorldRegion(minX: label.point.x - 10, minY: label.point.y - 9,
                        maxX: label.point.x + NetworkOverviewNames.width(of: label.name) + 4, maxY: label.point.y + 9)
        }
        var labels: [Label] = []
        for place in ranked where labels.count < most {
            guard place.kind.closest <= pointsPerKilometre, !isQuiet || place.kind <= .county else { continue }
            let middle = projection.screenPoint(of: place.point)
            guard isInView(middle) else { continue }
            let name = place.name(in: language)
            guard !name.isEmpty else { continue }
            let size = fontSize(of: place.kind)
            let half = (x: NetworkOverviewNames.width(of: name) * size / NetworkOverviewNames.fontSize / 2, y: size * 0.7)
            // On the place, or beside it where fewer stations are in the way.
            var best: (at: ScreenPoint, box: WorldRegion, covered: Int)?
            for (dx, dy) in [(0, 0), (0, -1), (0, 1), (1, 0), (-1, 0)] as [(Double, Double)] {
                let at = ScreenPoint(x: middle.x + dx * (half.x + 6), y: middle.y + dy * (half.y + 6))
                let box = WorldRegion(minX: at.x - half.x, minY: at.y - half.y, maxX: at.x + half.x, maxY: at.y + half.y)
                guard !taken.contains(where: { $0.intersects(box) }) else { continue }
                let covered = dots.count { box.minX - 3...box.maxX + 3 ~= $0.x && box.minY - 3...box.maxY + 3 ~= $0.y }
                if covered < best?.covered ?? .max { best = (at, box, covered) }
                if covered == 0 { break }
            }
            guard let best else { continue }
            taken.append(WorldRegion(minX: best.box.minX - room, minY: best.box.minY - room, maxX: best.box.maxX + room, maxY: best.box.maxY + room))
            labels.append(Label(name: name, kind: place.kind, point: best.at))
        }
        return labels
    }
}

// MARK: - The colours

/// The backdrop's colours and widths: close to the ground, so the lines, the
/// stations and a layer stay what is seen first.
public struct NetworkOverviewBackdropStyle: Equatable, Sendable {
    public let land: Int
    public let water: Int
    /// The edge of the water, on the land's side.
    public let coast: Int
    public let coastWidth: Double
    /// The names, read over land and water alike.
    public let name: Int
    /// Decision 2238: crisp geography reference colours drawn gently over an
    /// area heatmap (population / coverage) so rivers, coastlines and major
    /// arterial roads remain legible instead of disappearing under dark blue
    /// grid blocks.
    public let overlayWater: Int
    public let overlayCoast: Int
    public let overlayRiver: Int
    public let overlayRiverCasing: Int
    public let overlayMotorway: Int
    public let overlayMainRoad: Int
    public let overlayRoadCasing: Int
    private let roads: [NetworkOverviewBackdrop.Road: Int]

    /// `isQuiet`: under a layer or the land for sale, nearer still to the
    /// ground. `isStrong`: a coast told by its line and not by the sea's
    /// colour alone (Differentiate Without Colour, Increase Contrast).
    public init(isDark: Bool, isQuiet: Bool = false, isStrong: Bool = false) {
        let land = isDark ? 0x262C57 : 0xF3F2EE
        func faint(_ rgb: Int, by share: Double) -> Int { isQuiet ? Self.mixed(rgb, land, share: share) : rgb }
        self.land = land
        water = faint(isDark ? 0x171B3E : 0xCBD9EC, by: 0.35)
        coast = isStrong ? (isDark ? 0x7F8CC8 : 0x6E85AE) : faint(isDark ? 0x47528F : 0x9DB2D3, by: 0.35)
        coastWidth = isStrong ? 1.5 : 0.75
        name = isDark ? 0xAEB5DB : 0x525B7E
        overlayWater = isDark ? 0x162447 : 0xB8D8F5
        overlayCoast = isDark ? 0x7AB8F5 : 0x2463A0
        overlayRiver = isDark ? 0x6CC4FF : 0x3D94DF
        overlayRiverCasing = isDark ? 0x161D3E : 0xF7F6F2
        overlayMotorway = isDark ? 0xD6B37C : 0xB58643
        overlayMainRoad = isDark ? 0xA6B0D6 : 0x75726A
        overlayRoadCasing = isDark ? 0x1C2248 : 0xFFFFFF
        roads = [
            .motorway: faint(isDark ? 0x4C558C : 0xC9C5BB, by: 0.5),
            .main: faint(isDark ? 0x3D4579 : 0xD9D6CD, by: 0.5),
            .local: faint(isDark ? 0x333A6A : 0xE4E2DB, by: 0.5),
        ]
    }

    public func color(of road: NetworkOverviewBackdrop.Road) -> Int { roads[road] ?? land }

    /// How wide a road or a river is drawn on tiles of `zoom`, in points.
    public static func width(of road: NetworkOverviewBackdrop.Road, zoom: Int) -> Double {
        let close = Double(min(max(zoom, 7), 14) - 7) / 7
        return switch road {
        case .motorway: 0.8 + 2.2 * close
        case .main: 0.5 + 2 * close
        case .local: 0.4 + 1.1 * close
        }
    }

    public static func riverWidth(zoom: Int) -> Double {
        0.6 + 2.4 * Double(min(max(zoom, 8), 14) - 8) / 6
    }

    /// `a`, `share` of the way to `b`.
    static func mixed(_ a: Int, _ b: Int, share: Double) -> Int {
        [16, 8, 0].reduce(0) { mixed, shift in
            let from = Double(a >> shift & 0xFF), to = Double(b >> shift & 0xFF)
            return mixed | Int((from + (to - from) * share).rounded()) << shift
        }
    }
}
