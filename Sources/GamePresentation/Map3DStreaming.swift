import GameCore

/// Decision 358: the 3D map's scene as a window of chunks that slides with
/// the camera. The scene is built once round where the map opened
/// (``Map3DScene/reach`` each way); as a followed train or a drag takes
/// the camera off it, the chunks ahead of the camera's motion are built in
/// the background a few at a time (``Map3DScene/chunks(_:of:...)``, each
/// built as the whole scene builds it) and those left far behind are let
/// go, so a train followed from Kaohsiung to Taipei keeps its ground,
/// track and city round it.
///
/// After the reference's `OpenWorld/reference_snapshot/play/src/engine/
/// world-stream.js` (chunks within a radius of the player's, acted on
/// only when that set changes) and `Railway/taiwan-rail-reference-clean/
/// source/rail-3d` (loads cancelled by generation); building toward where
/// the camera is going first is Cesium's idea (its flight destinations'
/// tiles loaded ahead), not its code.
public struct Map3DStreaming: Sendable {
    /// A chunk's place, by column and row of ``Map3DScene/chunkSize`` from
    /// the scene's origin (``Map3DScene/Chunk/column``, ``Map3DScene/Chunk/row``).
    public struct Key: Hashable, Comparable, Sendable {
        public let column: Int
        public let row: Int

        public init(column: Int, row: Int) {
            self.column = column
            self.row = row
        }

        public static func < (a: Key, b: Key) -> Bool { (a.row, a.column) < (b.row, b.column) }
    }

    /// What to do next: the chunks to build, the most wanted first, and
    /// those to let go.
    public struct Plan: Equatable, Sendable {
        public var build: [Key]
        public var drop: [Key]
    }

    /// How far round the camera's target chunks are kept whatever its
    /// motion, in metres: the far view's reach (``Map3DCamera/detailDistance``
    /// and more), so a turn or a stop never shows the edge.
    public static let around: Float = 3_000
    /// How far ahead of the target's motion chunks are built, in metres:
    /// as far as the scene reaches from its middle (``Map3DScene/reach``),
    /// past what a followed train's camera sees (its far plane, 6 times
    /// its distance and 4 km).
    public static let ahead: Float = Float(Map3DScene.reach)
    /// How wide the strip ahead is, each side of the line of motion, in
    /// metres.
    public static let aheadWidth: Float = 1_500
    /// How much further than they are kept chunks are let go, in metres,
    /// so a chunk on the edge is not built and dropped by turns.
    public static let slack: Float = 1_024
    /// Slower than this, in metres a second, the target counts as still:
    /// a drag's last flick, not a journey.
    public static let still: Float = 2
    /// The most chunks a build takes at once: a block of five by five,
    /// which builds in less time a chunk than three by three (4–10 ms
    /// against 6–16, decision 358's numbers) and in a quarter second.
    public static let blockSide = 5

    /// How much further each way than the chunks it keeps a block is
    /// built, in metres, so what stands across a chunk's edge is laid
    /// as the whole scene lays it.
    public static let apron: Double = 256

    /// Whether the 3D map of `world` builds ahead as its camera moves:
    /// only a real-world map's. A made-up map lays its seeded streets
    /// (decision 263) across the whole scene at once, so a block built
    /// on its own lays its trees and lamps otherwise (decision 358's next
    /// step); its usual map is 16 km a side, most of which the first
    /// scene holds.
    public static func streams(_ world: GameWorld) -> Bool { world.geoAnchor != nil }

    /// Decision 578: how far round a stop ahead the followed train's chunks
    /// are built before it gets there, in metres: the platform view's
    /// sight over the platform (a block of five by five chunks).
    public static let stationRadius: Float = 1_024
    /// Decision 578: how far round a stop the chunks must stand for the
    /// camera to go to its platform, in metres: the neighbours it sees
    /// first from the platform, one chunk's side.
    public static let stationReady: Float = 512

    /// The scene's origin, world units.
    public let originX: Double
    public let originY: Double
    /// The map's extent from above, world units: no chunk past it is built.
    public let map: WorldRegion

    public init(originX: Double, originY: Double, map: WorldRegion) {
        self.originX = originX
        self.originY = originY
        self.map = map
    }

    public init(scene: Map3DScene, map: WorldRegion) {
        self.init(originX: scene.originX, originY: scene.originY, map: map)
    }

    // MARK: - Space

    private static var metre: Double { Double(WorldCoordinate.unitsPerMetre) }

    /// The chunk scene point `point` is in.
    public func key(of point: Map3DPoint) -> Key {
        let side = Map3DScene.chunkSize
        return Key(column: Int((point.x / side).rounded(.down)), row: Int((point.z / side).rounded(.down)))
    }

    /// `key`'s square, world units.
    public func region(of key: Key) -> WorldRegion {
        let side = Double(Map3DScene.chunkSize) * Self.metre
        let minX = originX + Double(key.column) * side, minY = originY + Double(key.row) * side
        return WorldRegion(minX: minX, minY: minY, maxX: minX + side, maxY: minY + side)
    }

    /// The smallest region holding `keys`' squares, world units; `nil`
    /// for none.
    public func region(of keys: some Sequence<Key>) -> WorldRegion? {
        keys.reduce(nil as WorldRegion?) { box, key in
            let square = region(of: key)
            guard let box else { return square }
            return WorldRegion(minX: min(box.minX, square.minX), minY: min(box.minY, square.minY),
                               maxX: max(box.maxX, square.maxX), maxY: max(box.maxY, square.maxY))
        }
    }

    /// The chunks whose squares `region` holds whole: what a scene of
    /// `region` built in full. A chunk on its edge is only partly built
    /// and is built again when wanted.
    public func keys(within region: WorldRegion) -> Set<Key> {
        let side = Double(Map3DScene.chunkSize) * Self.metre
        let first = Key(column: Int(((region.minX - originX) / side).rounded(.up)), row: Int(((region.minY - originY) / side).rounded(.up)))
        let last = Key(column: Int(((region.maxX - originX) / side).rounded(.down)) - 1, row: Int(((region.maxY - originY) / side).rounded(.down)) - 1)
        guard first.column <= last.column, first.row <= last.row else { return [] }
        var keys = Set<Key>()
        for row in first.row...last.row {
            for column in first.column...last.column { keys.insert(Key(column: column, row: row)) }
        }
        return keys
    }

    /// Decision 368: how far scene point `point` is from `key`'s square,
    /// seen from above, in metres (0 in it).
    public static func distance(of key: Key, to point: Map3DPoint) -> Float {
        let side = Map3DScene.chunkSize
        let low = SIMD2(Float(key.column) * side, Float(key.row) * side), at = SIMD2(point.x, point.z)
        return simd_length(simd_clamp(at, low, low + side) - at)
    }

    /// Decision 578: the chunks on the map within `radius` metres of scene
    /// point `point`, seen from above, the nearest first.
    public func area(round point: Map3DPoint, radius: Float) -> [Key] {
        let centre = key(of: point)
        let span = Int((radius / Map3DScene.chunkSize).rounded(.up)) + 1
        var keys: [(key: Key, distance: Float)] = []
        for row in (centre.row - span)...(centre.row + span) {
            for column in (centre.column - span)...(centre.column + span) {
                let key = Key(column: column, row: row)
                let distance = Self.distance(of: key, to: point)
                if distance <= radius, isOnMap(key) { keys.append((key, distance)) }
            }
        }
        return keys.sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }.map(\.key)
    }

    /// Whether any of `key`'s square is on the map.
    func isOnMap(_ key: Key) -> Bool {
        let square = region(of: key)
        return square.maxX > map.minX && square.minX < map.maxX && square.maxY > map.minY && square.minY < map.maxY
    }

    // MARK: - What the camera sees (decision 714)

    /// Decision 714 (MAP3D-FAR): how far from its target `camera`'s view
    /// is built and kept, in metres, seen from above: a little past its
    /// distance, which holds the corners of a phone held sideways looking
    /// straight down (1.07 times). Leaning, the view runs on to the
    /// horizon; no further than this is built for it.
    public static func sight(of camera: Map3DCamera) -> Float { camera.distance * 1.1 }

    /// Decision 714: how far above and below the camera's target the
    /// ground of a chunk not built yet is taken to lie, in metres.
    static let relief: Float = 600

    /// Decision 714: the chunks on the map whose ground `camera` sees
    /// within ``sight(of:)`` of its target, the nearest first; with
    /// `slack`, those it would see were their squares that much wider
    /// each way (metres). None while the view sees no further than the
    /// window keeps round its target anyway (``around``).
    public func seen(by camera: Map3DCamera, slack: Float = 0) -> [Key] {
        let reach = Self.sight(of: camera)
        guard reach > Self.around else { return [] }
        let target = camera.target, matrix = camera.viewProjection, side = Map3DScene.chunkSize
        let low = key(of: Map3DPoint(target.x - reach - slack, 0, target.z - reach - slack))
        let high = key(of: Map3DPoint(target.x + reach + slack, 0, target.z + reach + slack))
        var keys: [(key: Key, distance: Float)] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                let key = Key(column: column, row: row)
                let distance = Self.distance(of: key, to: target)
                guard distance <= reach + slack, isOnMap(key) else { continue }
                let x = Float(column) * side, z = Float(row) * side
                if Map3DCamera.sees(minimum: Map3DPoint(x - slack, target.y - Self.relief, z - slack),
                                    maximum: Map3DPoint(x + side + slack, target.y + Self.relief, z + side + slack), through: matrix) {
                    keys.append((key, distance))
                }
            }
        }
        return keys.sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }.map(\.key)
    }

    /// MEM3D (decision 749 續): whether `camera` sees any of `key`'s
    /// ground, however far from its target (``seen(by:slack:)`` stops at
    /// ``sight(of:)``): a leaning view's corners run past it, onto the
    /// scene's own chunks, which are let go last.
    public func isSeen(_ key: Key, by camera: Map3DCamera, slack: Float = 0) -> Bool {
        let side = Map3DScene.chunkSize, target = camera.target
        let x = Float(key.column) * side, z = Float(key.row) * side
        return Map3DCamera.sees(minimum: Map3DPoint(x - slack, target.y - Self.relief, z - slack),
                                maximum: Map3DPoint(x + side + slack, target.y + Self.relief, z + side + slack),
                                through: camera.viewProjection)
    }

    /// Decision 714: the map from above in the scene's metres (x east, z
    /// south of its origin): where the camera's target may be
    /// (``Map3DCamera/held(over:)``).
    public var ground: (x: ClosedRange<Float>, z: ClosedRange<Float>) {
        (Float((map.minX - originX) / Self.metre)...Float((map.maxX - originX) / Self.metre),
         Float((map.minY - originY) / Self.metre)...Float((map.maxY - originY) / Self.metre))
    }

    // MARK: - Planning

    /// How soon chunk `key` is wanted with the camera's target at `target`
    /// moving at `velocity` (metres a second, scene x and z), as a
    /// distance in metres; `nil` when it is not wanted. Within
    /// ``around`` of the target, its distance; in the strip ahead of the
    /// motion (``ahead`` long, ``aheadWidth`` each side), its distance
    /// along the motion, so the chunks the target reaches first come
    /// first. Distances are to the nearest point of the chunk's square.
    func wantedIn(_ key: Key, target: Map3DPoint, velocity: SIMD2<Float>, slack: Float = 0) -> Float? {
        let side = Map3DScene.chunkSize
        let low = SIMD2(Float(key.column) * side, Float(key.row) * side), high = low + side
        let at = SIMD2(target.x, target.z)
        let nearest = simd_clamp(at, low, high)
        let distance = simd_length(nearest - at)
        var best: Float? = distance <= Self.around + slack ? distance : nil
        let speed = simd_length(velocity)
        guard speed >= Self.still else { return best }
        let forward = velocity / speed
        // The square's nearest point to the line ahead, sampled along it.
        let step = side / 2
        var along: Float = 0
        while along <= Self.ahead + slack {
            let point = at + forward * along
            let gap = simd_length(simd_clamp(point, low, high) - point)
            if gap <= Self.aheadWidth + slack {
                best = min(best ?? .infinity, max(along, distance))
                break
            }
            along += step
        }
        return best
    }

    /// The chunks wanted round `target` moving at `velocity`, on the map,
    /// the soonest first (then from north-west).
    public func wanted(target: Map3DPoint, velocity: SIMD2<Float>) -> [Key] {
        wantedWithin(slack: 0, target: target, velocity: velocity).sorted { ($0.soon, $0.key) < ($1.soon, $1.key) }.map(\.key)
    }

    func wantedWithin(slack: Float, target: Map3DPoint, velocity: SIMD2<Float>) -> [(key: Key, soon: Float)] {
        let reach = max(Self.around, Self.ahead + Self.aheadWidth) + slack
        let low = key(of: Map3DPoint(target.x - reach, 0, target.z - reach))
        let high = key(of: Map3DPoint(target.x + reach, 0, target.z + reach))
        var wanted: [(key: Key, soon: Float)] = []
        for row in low.row...high.row {
            for column in low.column...high.column {
                let key = Key(column: column, row: row)
                guard isOnMap(key), let soon = wantedIn(key, target: target, velocity: velocity, slack: slack) else { continue }
                wanted.append((key, soon))
            }
        }
        return wanted
    }

    /// What to do with the target at `target` moving at `velocity`: the
    /// wanted chunks neither `built` nor `building`, the soonest first;
    /// and those `built` no longer wanted even ``slack`` further out.
    public func plan(target: Map3DPoint, velocity: SIMD2<Float>, built: Set<Key>, building: Set<Key> = [],
                     keeping stops: [Map3DPoint] = []) -> Plan {
        let build = wanted(target: target, velocity: velocity).filter { !built.contains($0) && !building.contains($0) }
        var kept = Set(wantedWithin(slack: Self.slack, target: target, velocity: velocity).map(\.key))
        // Decision 578: the chunks round the stops ahead are kept too.
        for stop in stops { kept.formUnion(area(round: stop, radius: Self.stationRadius + Self.slack)) }
        return Plan(build: build, drop: built.subtracting(kept).sorted())
    }

    /// The next block to build from `plan`'s wanted chunks: the first,
    /// and those wanted with it in the ``blockSide`` square round it,
    /// sorted.
    public static func block(of wanted: [Key]) -> [Key] {
        block(of: wanted, side: blockSide)
    }

    private static func block(of wanted: [Key], side: Int) -> [Key] {
        guard let first = wanted.first else { return [] }
        let reach = side / 2
        return wanted.filter { abs($0.column - first.column) <= reach && abs($0.row - first.row) <= reach }.sorted()
    }

    /// HSRPACE (decision 861): the next block to build from `wanted`'s
    /// first, filled from `fill` (chunks wanted a little later, not built):
    /// of the ``blockSide`` squares holding the first, the one holding the
    /// most of `fill` (then the most of `wanted`, then the one round the
    /// first), and of it, every chunk of `wanted` or `fill`, sorted.
    ///
    /// A block costs about what the square round its chunks costs (the
    /// scene of their bounding square is built and the rest thrown away),
    /// most of it a fixed part (decision 358's numbers: 50–60 ms of a 5 × 5
    /// block's 0.1–0.25 s). Moving at speed, and worse on a slant, the
    /// chunks newly wanted at the strip's far end are a thin line, so a
    /// block of only those held a handful of chunks for the price of a
    /// whole square: at ten times real time the window fell behind a High
    /// Speed Rail train and the ground under it was missing.
    public static func block(of wanted: [Key], filling fill: Set<Key>, side: Int = blockSide) -> [Key] {
        block(of: wanted, filling: fill, columns: side, rows: side)
    }

    /// Rectangular block selector (`columns × rows`) holding `wanted`'s first
    /// chunk and maximizing `fill` then `wanted`. Used for heading-adaptive
    /// high-speed corridors (`4×2` / `3×2` along cardinal runs, `3×3` on slants).
    public static func block(of wanted: [Key], filling fill: Set<Key>, columns: Int, rows: Int) -> [Key] {
        guard let first = wanted.first else { return [] }
        let spanX = max(1, columns), spanY = max(1, rows)
        let soon = Set(wanted)
        let every = soon.union(fill)
        var best: (column: Int, row: Int, filled: Int, soon: Int, off: Int)?
        for row in (first.row - spanY + 1)...first.row {
            for column in (first.column - spanX + 1)...first.column {
                var filled = 0, wantedIn = 0
                for key in every where key.column >= column && key.column < column + spanX && key.row >= row && key.row < row + spanY {
                    filled += 1
                    if soon.contains(key) { wantedIn += 1 }
                }
                let off = abs(column + spanX / 2 - first.column) + abs(row + spanY / 2 - first.row)
                if let current = best, (current.filled, current.soon, -current.off) >= (filled, wantedIn, -off) { continue }
                best = (column, row, filled, wantedIn, off)
            }
        }
        guard let best else { return [first] }
        return every.filter { $0.column >= best.column && $0.column < best.column + spanX && $0.row >= best.row && $0.row < best.row + spanY }.sorted()
    }

    /// Heading-adaptive urgent block shape:
    /// - Nearly E/W (`|vx| >= 2|vz|`): `4×2` (8 chunks, 2.05 km ahead) for urgent
    ///   full catch-up, or `3×2` (6 chunks, lowest latency) for fast rescue.
    /// - Nearly N/S (`|vz| >= 2|vx|`): `2×4` or `2×3`.
    /// - Diagonal (~27°–63°): `3×3` (2.17 km diagonal reach with symmetric margins).
    public static func urgentBlockShape(for velocity: SIMD2<Float>, rescue: Bool) -> (columns: Int, rows: Int) {
        let ax = abs(velocity.x), az = abs(velocity.y)
        if ax >= 2 * az && ax > 0 {
            return rescue ? (3, 2) : (4, 2)
        }
        if az >= 2 * ax && az > 0 {
            return rescue ? (2, 3) : (2, 4)
        }
        return (urgentBlockSide, urgentBlockSide)
    }

    /// HSRPACE (decision 861): how far down the way ahead the city is built
    /// in full (``way(target:velocity:)``), in metres: the whole strip
    /// ahead and its slack. Shorter (1–4 km tried in
    /// `Map3DStreamingPaceTests`), the chunks past it were built
    /// simplified and again in full as the target neared them, and the
    /// window was busy 94% of the time instead of 52–63%.
    public static let inFullAhead: Float = ahead + slack

    /// HSRPACE (decision 861): the far end of the way `target` moving at
    /// `velocity` is on, ``inFullAhead`` ahead; `nil` while it stands
    /// still. The city is built in full within ``Map3DScene/detailRadius``
    /// of the way from the target to it, so the chunks the target is
    /// about to pass are built in full the first time rather than
    /// simplified and built again as it nears them.
    public static func way(target: Map3DPoint, velocity: SIMD2<Float>) -> Map3DPoint? {
        let speed = simd_length(velocity)
        guard speed >= still else { return nil }
        let end = SIMD2(target.x, target.z) + velocity / speed * inFullAhead
        return Map3DPoint(end.x, target.y, end.y)
    }

    /// HSRPACE (decision 861): how far `key`'s square is from the way from
    /// `start` to `end` (from `start` alone without it), seen from above,
    /// in metres (0 where the way crosses it).
    public static func distance(of key: Key, toWayFrom start: Map3DPoint, to end: Map3DPoint?) -> Float {
        guard let end else { return distance(of: key, to: start) }
        let side = Map3DScene.chunkSize
        let low = SIMD2(Float(key.column) * side, Float(key.row) * side), high = low + side
        let a = SIMD2(start.x, start.z), b = SIMD2(end.x, end.z), d = b - a
        // Whether the way crosses the square (Liang–Barsky).
        var t0: Float = 0, t1: Float = 1, crosses = true
        for (p, q) in [(-d.x, a.x - low.x), (d.x, high.x - a.x), (-d.y, a.y - low.y), (d.y, high.y - a.y)] {
            if p == 0 {
                if q < 0 { crosses = false }
            } else if p < 0 {
                t0 = max(t0, q / p)
            } else {
                t1 = min(t1, q / p)
            }
        }
        if crosses, t0 <= t1 { return 0 }
        func toSquare(_ point: SIMD2<Float>) -> Float { simd_length(simd_clamp(point, low, high) - point) }
        func toWay(_ point: SIMD2<Float>) -> Float {
            let length = (d * d).sum()
            let t = length > 0 ? min(max(((point - a) * d).sum() / length, 0), 1) : 0
            return simd_length(a + d * t - point)
        }
        return min(toSquare(a), toSquare(b), toWay(low), toWay(high), toWay(SIMD2(low.x, high.y)), toWay(SIMD2(high.x, low.y)))
    }

    /// HSRPACE (decision 861): whether `key` is within
    /// ``Map3DScene/detailRadius`` of the way `target` moving at `velocity`
    /// is on (``way(target:velocity:)``): built in full however far ahead.
    /// Never while the target stands still.
    public static func isOnTheWay(_ key: Key, target: Map3DPoint, velocity: SIMD2<Float>) -> Bool {
        guard let end = way(target: target, velocity: velocity) else { return false }
        return distance(of: key, toWayFrom: target, to: end) <= Map3DScene.detailRadius
    }

    // MARK: - The window

    /// Faster than this, in metres a second, nothing is built or let go:
    /// a block takes about 0.1–0.2 s to build (decision 358's numbers),
    /// and a target this fast passes chunks quicker than they are built.
    /// A High Speed Rail train at ten times real time is 833 m/s.
    public static let fastest: Float = 1_000
    /// How often the window plans while nothing has just been built, in
    /// seconds.
    public static let interval: Double = 0.25
    /// HSRPACE (decision 861): the most blocks built at once: a second
    /// only while the target is within ``hurry`` of what it holds.
    public static let builders = 2
    /// Dense-city concurrency cap: never exceed 2 concurrent full builders on
    /// mobile (2 P-cores on Apple Silicon) so background streaming never
    /// starves the 60 fps main thread or triggers thermal throttling.
    public static let emergencyBuilders = 2
    /// HSRPACE (decision 861) + dense-city tune: how near the target the
    /// soonest missing chunk must be to launch a second builder (5.4 s ahead
    /// at 300 km/h × 10×, giving dense urban blocks extra headroom).
    public static let hurry: Float = 4_500
    /// Distance (metres ahead) below which urgent missing chunks switch from a
    /// monolithic 5×5 block to a compact ``urgentBlockSide`` (3×3) block and
    /// unlock the 3rd builder slot to slash latency in dense cities.
    public static let emergencyDistance: Float = 2_500
    /// Compact block side used for urgent catch-up blocks (9 chunks vs 25,
    /// ~2.25× lower area & latency to first pixel in dense urban corridors).
    public static let urgentBlockSide = 3
    /// Zero-void safety net: when a missing chunk is this close ahead while
    /// moving fast (>= ``urgentSpeed``), build that compact 3×3 block as a
    /// skeleton-only rescue (terrain + viaduct + tunnel + track + skyline in
    /// ~30–80 ms, skipping heavy baseMap/footprints) so the player never
    /// flies into blank fog; upgraded in full once the background builder catches up.
    public static let emergencyCoarseDistance: Float = 2_000
    /// Speed (metres a second, scene x/z) above which chunk streaming runs at
    /// elevated CPU priority (Apple Silicon P-cores) so 300 km/h × 10× runs
    /// never fall behind on E-cores.
    public static let urgentSpeed: Float = 150
    /// When memory runs short while moving, chunks more than this far behind
    /// the camera (metres) are shed before anything in the forward corridor.
    public static let rearKeepOnMemoryShed: Float = 1_024

    /// Decision 1408: whether `key` lies behind `target` on a way running
    /// `forward` (a unit vector, scene x and z): its middle more than
    /// ``rearKeepOnMemoryShed`` back along the way, and its square that far
    /// from the target. What a followed train has passed and will not see
    /// again unless it turns round.
    static func isBehind(_ key: Key, target: Map3DPoint, forward: SIMD2<Float>) -> Bool {
        guard distance(of: key, to: target) > rearKeepOnMemoryShed else { return false }
        let side = Map3DScene.chunkSize
        let centre = SIMD2((Float(key.column) + 0.5) * side, (Float(key.row) + 0.5) * side)
        return ((centre - SIMD2(target.x, target.z)) * forward).sum() < -rearKeepOnMemoryShed
    }

    /// Decision 1359: process headroom includes scene construction, models
    /// and the rest of the app, which the resident chunk budget cannot see.
    public enum MemoryPressure: Sendable {
        case normal, warning, critical

        /// Decision 1408: a level is left only with this part of its
        /// threshold more headroom than the threshold (a quarter: 625 MiB
        /// to leave critical, 1,250 MiB to leave warning).
        public static let recoveryDivisor: UInt64 = 4

        /// The headroom below which a level is entered with no limit known
        /// (the Simulator), and the most any limit raises it to.
        public static let defaultWarning: UInt64 = 1_000 << 20
        public static let defaultCritical: UInt64 = 500 << 20
        /// Decision 1690: the least a limit lowers them to.
        public static let leastWarning: UInt64 = 400 << 20
        public static let leastCritical: UInt64 = 250 << 20

        /// Decision 1690: the headroom of a warning and of a critical
        /// level for an app the system lets use `limit` bytes (read anew
        /// each time: iPadOS may change it): 22 % and 12 % of it, within
        /// 400–1,000 MiB and 250–500 MiB. A 4 GB iPhone (some 2 GiB) had
        /// its warning with half of all it may use still free, and built
        /// small blocks for most of a session; one of 8 GB or more keeps
        /// the fixed 1,000 and 500 MiB. No limit known: those.
        public static func thresholds(limit: UInt64?) -> (warning: UInt64, critical: UInt64) {
            guard let limit, limit > 0 else { return (defaultWarning, defaultCritical) }
            let warning = min(defaultWarning, max(limit / 100 * 22, leastWarning))
            let critical = min(defaultCritical, max(limit / 100 * 12, leastCritical))
            return (warning, critical)
        }

        /// Zero means unknown. Keep a warning in force for the watch's
        /// ten-second cooldown, including after a view is reopened.
        ///
        /// Decision 1408: `was` is the level before. A level is left only
        /// with a part more headroom (``recoveryDivisor``) than it was entered at, so
        /// headroom hovering at a threshold (what a block being built and
        /// the chunks let go for it move by hundreds of MiB) does not start
        /// full-size blocks and a second builder each time it reads a
        /// megabyte over. Entering a level is as before.
        public init(available: UInt64, at seconds: Double = 0, lastWarning: Double? = nil, was: MemoryPressure = .normal,
                    limit: UInt64? = nil) {
            let (warning, critical) = Self.thresholds(limit: limit)
            let leaveCritical = critical + critical / Self.recoveryDivisor
            let leaveWarning = warning + warning / Self.recoveryDivisor
            if available > 0 && available < (was == .critical ? leaveCritical : critical) {
                self = .critical
            } else if (available > 0 && available < (was == .normal ? warning : leaveWarning))
                        || (lastWarning.map { seconds - $0 < 10 } ?? false) {
                self = .warning
            } else {
                self = .normal
            }
        }
    }

    /// The chunks a 3D map has and is building, and what to do next as
    /// its camera moves: the scene first built (``init(scene:map:kept:)``),
    /// then a block at a time ahead of the camera (``step(target:at:)``),
    /// placed when it is built unless the scene was built anew since
    /// (``finished(_:generation:)``).
    public struct Window: Sendable {
        public let grid: Map3DStreaming
        /// The scene's own whole chunks: never let go, so the view it
        /// opened on (the whole scene, from far out) stays.
        public private(set) var scene: Set<Key>
        /// Decision 711: the scene's chunks let go when memory ran short
        /// (``shed(farFrom:radius:)``): built again, and the scene's
        /// again, when the camera sees that far.
        public private(set) var gone: Set<Key> = []
        /// The chunks built whole, in the scene or since.
        public private(set) var built: Set<Key>
        /// Of them, those kept from before the scene was built anew,
        /// built again when nothing else is wanted.
        public private(set) var stale: Set<Key>
        /// Decision 368: of them, those built without the city in full
        /// (``Map3DScene/Chunk/coarse``), built again in full when the
        /// target comes within ``Map3DScene/detailRadius``.
        public private(set) var coarse: Set<Key>
        /// Decision 1408: the chunks let go behind a moving target while
        /// memory or the buffers' budget ran short
        /// (``shed(farFrom:radius:seeing:ahead:critical:)``): not planned
        /// again while they still lie behind it out of the camera's sight
        /// (``Map3DStreaming/isBehind(_:target:forward:)``), so what was
        /// let go for headroom is not built straight back into it. One the
        /// camera turns to, the target comes back to, or a turn puts ahead
        /// is wanted again as before.
        public private(set) var leftBehind: Set<Key> = []
        /// HSRPACE (decision 861): the blocks being built (at most
        /// ``Map3DStreaming/builders``, or ``Map3DStreaming/emergencyBuilders``
        /// during dense-city emergency catch-up), each with its detail scope.
        private var inFlight: [(keys: [Key], around: Map3DPoint, ahead: Map3DPoint?, coarseOnly: Bool)] = []
        /// The chunks being built, for the scene ``generation``.
        public var building: [Key] { inFlight.flatMap(\.keys) }
        /// Whether chunk streaming is actively keeping up with a fast-moving
        /// camera (e.g. HSR at 3×–10×) or running a catch-up second block,
        /// warranting P-core `.userInitiated` priority instead of `.utility`.
        public var isUrgent: Bool {
            simd_length(motion.velocity) >= Map3DStreaming.urgentSpeed || inFlight.count > 1
        }
        /// Whether the newest scheduled block is a zero-void emergency
        /// coarse-first block (terrain, track, viaduct & far city boxes first).
        public private(set) var buildingCoarseOnly = false
        /// Decision 368: the scene point the newest block is built in full round
        /// (``Map3DScene/chunks(_:of:world:snapshot:skyline:baseMap:cityTiles:footprints:heights:lineBands:railways:temples:noBuild:trackCover:detail:)``'s
        /// `detail`): the target when it was asked for.
        public private(set) var buildingAround = Map3DPoint(0, 0, 0)
        /// HSRPACE (decision 861): with it, the block is built in full
        /// round the way from ``buildingAround`` to here
        /// (``Map3DStreaming/way(target:velocity:)``), not round a point.
        public private(set) var buildingAhead: Map3DPoint?
        public let generation: Int
        public private(set) var motion = Motion()
        private var planned: Double?
        private var lastPressure = MemoryPressure.normal

        /// The window of `scene` on a map of `map` (world units), the
        /// `generation`th scene built for the view; with `kept`, the chunks
        /// the view keeps from the scene before it (where the new one has
        /// none whole), built again in time; with `freshKept` (decision 1183),
        /// untouched streamed chunks from an incremental edit that stay built
        /// without being marked stale (preserving `keptCoarse` if simplified).
        public init(scene: Map3DScene, map: WorldRegion, generation: Int = 0, kept: Set<Key> = [],
                    freshKept: Set<Key> = [], keptCoarse: Set<Key> = []) {
            self.init(grid: Map3DStreaming(scene: scene, map: map), region: scene.region, generation: generation, kept: kept,
                      coarse: Set(scene.chunks.filter(\.coarse).map { Key(column: $0.column, row: $0.row) }),
                      freshKept: freshKept, keptCoarse: keptCoarse)
        }

        /// The same for a scene of `region` round `grid`'s origin, whose
        /// chunks at `coarse` are built without the city in full.
        public init(grid: Map3DStreaming, region: WorldRegion, generation: Int = 0, kept: Set<Key> = [], coarse: Set<Key> = [],
                    freshKept: Set<Key> = [], keptCoarse: Set<Key> = []) {
            self.grid = grid
            let whole = grid.keys(within: region)
            scene = whole
            let fresh = freshKept.subtracting(whole)
            stale = kept.subtracting(whole).subtracting(fresh)
            built = whole.union(stale).union(fresh)
            self.coarse = coarse.intersection(whole).union(keptCoarse.intersection(fresh))
            self.generation = generation
        }

        /// The camera's target is at `target` at time `seconds`: what to
        /// let go now (built since the scene), and the block to start
        /// building, if none is being built and one is wanted. Plans every ``interval`` (at once after
        /// a block is built); nothing while the target runs faster than
        /// ``fastest``.
        ///
        /// Decision 578: `stops` are the scene points the followed train
        /// runs to (the stop ahead's platform): once nothing the target's
        /// own plan wants is missing, the chunks round them
        /// (``Map3DStreaming/stationRadius``) are built, in full, and kept
        /// while they are `stops`; the target's order is not changed.
        ///
        /// Decision 583 (CABLEFOLLOW): with `ahead` (scene x and z), the
        /// way the followed vehicle runs, the strip ahead lies that way,
        /// not the way the target moved: a cabin's rope ahead is built
        /// while the window view looks out at the side, while it crawls
        /// through a station and while the game stands still.
        ///
        /// Decision 711: `sight` is how far from the target the camera
        /// sees, in metres (its distance): the scene's chunks let go
        /// (``gone``) within it are built again, after everything else.
        ///
        /// Decision 714 (MAP3D-FAR): with `camera`, the chunks it sees
        /// (``Map3DStreaming/seen(by:slack:)``) are built too, the nearest
        /// first, once nothing the target's own plan wants is missing, and
        /// kept while it sees them (a little past, ``Map3DStreaming/slack``):
        /// pulled out, the view sees several times further than
        /// ``Map3DStreaming/around``, and showed the scene it opened on as
        /// a strip of ground in the middle of nothing. Without `room` (the
        /// scene's buffers are over what the device holds, decision 711)
        /// none of them is built, and those standing are kept.
        ///
        /// Decision 1408: nothing of ``leftBehind`` is planned, filled into
        /// a block or built back as the scene's own while it stays behind
        /// the target out of `camera`'s sight; a player's edit there
        /// (`priority`) is still built.
        public mutating func step(target: Map3DPoint, at seconds: Double, stops: [Map3DPoint] = [],
                                  ahead: SIMD2<Float>? = nil, sight: Float = 0,
                                  seeing camera: Map3DCamera? = nil, room: Bool = true,
                                  priority: Set<Key> = [], memory: MemoryPressure = .normal) -> (drop: [Key], build: [Key]) {
            motion.update(target: target, at: seconds)
            if memory == lastPressure, let planned, seconds - planned < Map3DStreaming.interval { return ([], []) }
            planned = seconds
            lastPressure = memory
            // Shed before admitting work, even on a camera jump or with
            // builders already running. A warning also limits rescue blocks.
            let limited = memory != .normal
            var drop: [Key] = []
            if limited {
                drop = shed(farFrom: target, radius: 0, seeing: camera, ahead: ahead, critical: memory == .critical)
                // Even the usual coarse rescue reads footprints and runs the
                // far city pass. Wait for headroom before attempting either.
                guard memory != .critical, inFlight.isEmpty else { return (drop, []) }
            }
            let room = room && !limited
            let side = limited ? Map3DStreaming.urgentBlockSide : Map3DStreaming.blockSide
            // Avoid prefetching a distant station just shed for headroom.
            let stops = limited ? [] : stops
            let velocity = Self.velocity(motion: motion.velocity, ahead: ahead)
            guard (velocity.x * velocity.x + velocity.y * velocity.y).squareRoot() <= Map3DStreaming.fastest else { return (drop, []) }
            var plan = grid.plan(target: target, velocity: velocity, built: built, building: Set(building), keeping: stops)
            // Decision 1408: what was let go behind the target stays gone
            // while it is still behind and out of sight.
            keepLeftBehind(target: target, velocity: velocity, seeing: camera)
            // And while memory or the buffers' budget is short and the
            // target really moves, nothing behind it out of sight is worth
            // building: a chunk at the disc's side the builders had not
            // reached before the train passed it, or a simplified one
            // waiting to be built in full.
            let pace = simd_length(velocity)
            let passed: SIMD2<Float>? = !room && simd_length(motion.velocity) >= Map3DStreaming.still && pace >= Map3DStreaming.still
                ? velocity / pace : nil
            let lattice = grid
            func isPassed(_ key: Key) -> Bool {
                guard let passed, Map3DStreaming.isBehind(key, target: target, forward: passed) else { return false }
                return !(camera.map { lattice.isSeen(key, by: $0, slack: Map3DStreaming.slack) } ?? false)
            }
            if passed != nil {
                let missed = plan.build.filter { !leftBehind.contains($0) && isPassed($0) }
                leftBehind.formUnion(missed)
            }
            if !leftBehind.isEmpty { plan.build.removeAll(where: leftBehind.contains) }
            // Decision 714: what the camera sees is kept.
            let inSight = camera.map { Set(grid.seen(by: $0, slack: Map3DStreaming.slack)) } ?? []
            drop += plan.drop.filter { !scene.contains($0) && !inSight.contains($0) }
            built.subtract(drop)
            stale.subtract(drop)
            coarse.subtract(drop)
            let speed = simd_length(velocity)
            let underway = Set(building)
            let coarseUnderway = Set(inFlight.filter(\.coarseOnly).flatMap(\.keys))
            // HSRPACE (decision 861): moving, every block is built in full
            // round the way ahead, as far as ``Map3DStreaming/inFullAhead``,
            // as well as round the target.
            let way = Map3DStreaming.way(target: target, velocity: velocity)
            var around = target, wayEnd = way
            var coarseOnly = false

            // Zero-void rescue: at high speed (>= urgentSpeed), if any chunk
            // within `emergencyCoarseDistance` (1.5 km, < 1.8 s at 10× HSR) is
            // still not `built` — even if stuck inside a slow 4–5 s dense-city
            // full block — fire 1 dedicated fast 3×3 coarse-first rescue block
            // so the cab never flies into blank fog. Inspect `plan.build` plus
            // in-flight non-coarse keys directly to avoid a second full grid scan
            // on the main thread.
            if speed >= Map3DStreaming.urgentSpeed, inFlight.filter(\.coarseOnly).isEmpty {
                var imminentWithSoon: [(key: Key, soon: Float)] = []
                var seen = Set<Key>()
                let candidates = plan.build + inFlight.filter { !$0.coarseOnly }.flatMap(\.keys)
                for key in candidates where seen.insert(key).inserted {
                    guard !built.contains(key), !coarseUnderway.contains(key), !isPassed(key) else { continue }
                    guard let soon = grid.wantedIn(key, target: target, velocity: velocity),
                          soon <= Map3DStreaming.emergencyCoarseDistance else { continue }
                    imminentWithSoon.append((key, soon))
                }
                if !imminentWithSoon.isEmpty {
                    let imminent = imminentWithSoon.sorted { ($0.soon, $0.key) < ($1.soon, $1.key) }.map(\.key)
                    let shape = Map3DStreaming.urgentBlockShape(for: velocity, rescue: true)
                    let rescue = Map3DStreaming.block(of: imminent, filling: [], columns: shape.columns, rows: shape.rows)
                    inFlight.append((rescue, around, wayEnd, true))
                    buildingAround = around
                    buildingAhead = wayEnd
                    buildingCoarseOnly = true
                    return (drop, rescue)
                }
            }
            // HSRPACE (decision 861) + dense-city zero-void: allow a 2nd block
            // within `hurry` and a 3rd emergency block within `emergencyDistance`.
            let fullInFlight = inFlight.filter { !$0.coarseOnly }.count
            guard fullInFlight < Map3DStreaming.emergencyBuilders else { return (drop, []) }
            func nearest(_ keys: some Sequence<Key>) -> [Key] {
                keys.map { (key: $0, distance: Map3DStreaming.distance(of: $0, to: target)) }.sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }.map(\.key)
            }
            // Decision 1232: player-edited streamed chunks outside `scene.region`
            // rebuild immediately in a tight block (without filling unrelated
            // distant chunks or waiting behind coarse upgrades / memory `room`
            // caps), so tracks, stations, and buildings laid in streamed cities
            // appear right away.
            if !priority.isEmpty {
                let wantedEdits = nearest(priority.subtracting(built).subtracting(underway).filter { key in
                    guard grid.isOnMap(key) else { return false }
                    if Map3DStreaming.distance(of: key, to: target) <= Map3DStreaming.around + Map3DStreaming.slack { return true }
                    return camera.map { grid.isSeen(key, by: $0, slack: Map3DStreaming.slack) } ?? false
                })
                if !wantedEdits.isEmpty {
                    let editBlock = Map3DStreaming.block(of: wantedEdits, side: side)
                    inFlight.append((editBlock, around, wayEnd, false))
                    buildingAround = around
                    buildingAhead = wayEnd
                    buildingCoarseOnly = false
                    return (drop, editBlock)
                }
            }
            let catchingUp = fullInFlight > 0
            let needsEmergencySlot = fullInFlight >= Map3DStreaming.builders
            // HSRPACE: the coarse chunks to build in full: near the target
            // (decision 368) and on the way ahead, the soonest reached first.
            let upgrade = coarse.subtracting(underway).compactMap { key -> (key: Key, soon: Float)? in
                guard !isPassed(key) else { return nil }
                let distance = Map3DStreaming.distance(of: key, to: target)
                if distance <= Map3DScene.detailRadius { return (key, distance) }
                guard Map3DStreaming.isOnTheWay(key, target: target, velocity: velocity) else { return nil }
                return (key, grid.wantedIn(key, target: target, velocity: velocity) ?? distance)
            }.sorted { ($0.soon, $0.key) < ($1.soon, $1.key) }
            // HSRPACE: the block filled with the chunks wanted a little
            // later (as far as the plan keeps them), while the scene's
            // buffers are within the device's budget; or, reached sooner
            // than the first missing chunk, the coarse ones.
            let missingSoonest = plan.build.first.flatMap { grid.wantedIn($0, target: target, velocity: velocity) } ?? .infinity
            let isEmergencyMissing = speed >= Map3DStreaming.still && missingSoonest <= Map3DStreaming.emergencyDistance
            let urgentShape = isEmergencyMissing
                ? Map3DStreaming.urgentBlockShape(for: velocity, rescue: false)
                : (columns: Map3DStreaming.blockSide, rows: Map3DStreaming.blockSide)
            let fill: Set<Key> = (room && !isEmergencyMissing)
                ? Set(grid.wantedWithin(slack: Map3DStreaming.slack, target: target, velocity: velocity).map(\.key))
                    .subtracting(built).subtracting(underway).subtracting(leftBehind).filter { !isPassed($0) }
                : []
            var block = Map3DStreaming.block(of: plan.build, filling: fill, columns: min(side, urgentShape.columns), rows: min(side, urgentShape.rows))
            var soonest = missingSoonest
            if isEmergencyMissing && speed >= Map3DStreaming.urgentSpeed && missingSoonest <= Map3DStreaming.emergencyCoarseDistance {
                // Zero-void safety net: missing ground is < 1.5 km ahead at
                // high speed — deliver terrain + viaduct + track + far city in
                // ~0.25 s instead of letting the cab fly into 4–5 s of blank fog.
                coarseOnly = true
            } else if let first = upgrade.first, first.soon < soonest {
                block = Map3DStreaming.block(of: upgrade.map(\.key), side: side)
                soonest = first.soon
            }
            // HSRPACE: while a block is built, a second one only when the
            // target is about to reach what it holds (``Map3DStreaming/hurry``);
            // a 3rd emergency block only when missing ground is within
            // ``Map3DStreaming/emergencyDistance``.
            if catchingUp {
                let threshold = needsEmergencySlot ? Map3DStreaming.emergencyDistance : Map3DStreaming.hurry
                guard speed >= Map3DStreaming.still, soonest <= threshold, !block.isEmpty else { return (drop, []) }
                if needsEmergencySlot && plan.build.isEmpty { return (drop, []) }
                inFlight.append((block, around, wayEnd, coarseOnly))
                buildingAround = around
                buildingAhead = wayEnd
                buildingCoarseOnly = coarseOnly
                return (drop, block)
            }
            let stopKeys = stops.flatMap { stop in grid.area(round: stop, radius: Map3DStreaming.stationRadius).map { (key: $0, stop: stop) } }
            if block.isEmpty {
                // Decision 578: the chunks round the stops ahead, missing or
                // simplified, the nearest to a stop first.
                let missing = stopKeys.filter { !building.contains($0.key) && (!built.contains($0.key) || coarse.contains($0.key)) }
                block = Map3DStreaming.block(of: missing.map(\.key))
                if let first = block.first, let stop = missing.first(where: { $0.key == first })?.stop {
                    around = stop
                    wayEnd = nil
                }
            }
            if block.isEmpty, room, let camera {
                // Decision 714: what the camera sees and is not there.
                block = Map3DStreaming.block(of: grid.seen(by: camera).filter { !built.contains($0) })
            }
            if block.isEmpty {
                // Decision 368: nothing missing: the coarse chunks near the
                // target in full, the nearest first; HSRPACE: and those on
                // the way ahead.
                block = Map3DStreaming.block(of: upgrade.map(\.key), side: side)
            }
            if block.isEmpty {
                // The kept chunks again, the soonest first.
                block = Map3DStreaming.block(of: grid.wanted(target: target, velocity: velocity).filter { stale.contains($0) && !isPassed($0) }, side: side)
            }
            // Defer distant simplification and refilling the outer scene.
            if block.isEmpty, limited { return (drop, []) }
            if block.isEmpty {
                // Decision 368: the chunks in full left far behind (the
                // scene's are never let go, the others only beyond the
                // plan's reach) simplified again, so the city in full stays
                // round the target only.
                // HSRPACE (decision 861): moving, only the scene's own
                // (those built since are let go behind the target soon
                // after: built again simplified, they kept a High Speed
                // Rail train's ground waiting), and not those on the way.
                let moving = simd_length(velocity) >= Map3DStreaming.still
                let far = built.subtracting(coarse).subtracting(stale).subtracting(stopKeys.map(\.key))
                    .filter { Map3DStreaming.distance(of: $0, to: target) > Map3DScene.detailRadius + Map3DStreaming.slack
                        && (!moving || scene.contains($0)) && !Map3DStreaming.isOnTheWay($0, target: target, velocity: velocity)
                        && !isPassed($0) }
                block = Map3DStreaming.block(of: nearest(far))
            }
            if block.isEmpty, !gone.isEmpty {
                // Decision 711: the scene's chunks let go, where the camera
                // now sees.
                // MEM3D (decision 749 續): with `camera`, only those it
                // sees (or round the target), so what ``shed(farFrom:radius:seeing:)``
                // let go off the screen is not built again at once.
                block = Map3DStreaming.block(of: nearest(gone.filter { key in
                    let distance = Map3DStreaming.distance(of: key, to: target)
                    guard !built.contains(key), !leftBehind.contains(key), !isPassed(key), distance <= sight else { return false }
                    guard let camera else { return true }
                    return distance <= Map3DStreaming.around || grid.isSeen(key, by: camera, slack: Map3DStreaming.slack)
                }))
            }
            if !block.isEmpty {
                inFlight.append((block, around, wayEnd, coarseOnly))
                buildingAround = around
                buildingAhead = wayEnd
                buildingCoarseOnly = coarseOnly
            }
            return (drop, block)
        }

        /// Decision 711 (MAP3D-CAP): memory runs short, or the scene's
        /// buffers are over their budget: every chunk built farther than
        /// `radius` metres from `target` (no nearer than
        /// ``Map3DStreaming/around``, which the plan keeps) is let go, the
        /// scene's own too, the farthest first. They are built again only
        /// if the camera's target comes near them.
        ///
        /// MEM3D (decision 749 續): with `camera` (the scene's buffers over
        /// their budget, not memory short), the chunks it does not see
        /// are let go instead, however near (but no nearer than
        /// ``Map3DStreaming/around``, nor in the strip ahead the plan
        /// keeps), and those it sees are kept however far: pulled out
        /// over the heaviest save, the 600 MB budget let go of the scene's
        /// chunks at the screen's edge and left them empty.
        ///
        /// Decision 1408: with `camera`, behind a target that really moves,
        /// those further back than ``Map3DStreaming/rearKeepOnMemoryShed``
        /// that it does not see go too; and whatever is let go behind the
        /// target, with or without `camera`, is kept out of the plan while
        /// it stays there (``leftBehind``). The farthest is still first.
        public mutating func shed(farFrom target: Map3DPoint, radius: Float, seeing camera: Map3DCamera? = nil,
                                  ahead: SIMD2<Float>? = nil, critical: Bool = false) -> [Key] {
            let reach = max(radius, Map3DStreaming.around)
            let velocity = Self.velocity(motion: motion.velocity, ahead: ahead)
            let speed = simd_length(velocity)
            var candidates = built.subtracting(building).map { (key: $0, distance: Map3DStreaming.distance(of: $0, to: target)) }
            if critical, let camera {
                // Keep the ground under the train and what is actually on
                // screen. The usual forward and edge margins can wait.
                candidates = candidates.filter { $0.distance > Map3DStreaming.rearKeepOnMemoryShed
                    && !grid.isSeen($0.key, by: camera) }
            } else if let camera {
                let kept = Set(grid.wantedWithin(slack: Map3DStreaming.slack, target: target, velocity: velocity).map(\.key))
                // Decision 1408: while the target really moves (not only
                // heads somewhere, decision 583), what it has left behind
                // out of the camera's sight goes too, though it is within
                // ``Map3DStreaming/around``: a followed train kept a disc
                // of some 190 chunks round it, half of them behind it and
                // off the screen, which no budget or warning could let go.
                let passing = simd_length(motion.velocity) >= Map3DStreaming.still && speed >= Map3DStreaming.still
                let forward: SIMD2<Float>? = passing ? velocity / speed : nil
                candidates = candidates.filter { entry in
                    let behind = forward.map { Map3DStreaming.isBehind(entry.key, target: target, forward: $0) } ?? false
                    guard behind || (entry.distance > Map3DStreaming.around && !kept.contains(entry.key)) else { return false }
                    return !grid.isSeen(entry.key, by: camera, slack: Map3DStreaming.slack)
                }
            } else if speed >= Map3DStreaming.still {
                // Moving fast (e.g. HSR at 10×): shed chunks left behind beyond
                // `rearKeepOnMemoryShed` and off to the sides, while preserving
                // the pre-built forward corridor so memory relief never wipes
                // out the runway directly ahead of the train.
                let forward = velocity / speed
                let side = Map3DScene.chunkSize
                let at = SIMD2(target.x, target.z)
                let keptAhead = Set(grid.wantedWithin(slack: 0, target: target, velocity: velocity).map(\.key))
                candidates = candidates.filter { entry in
                    if entry.distance <= Map3DStreaming.rearKeepOnMemoryShed { return false }
                    let centre = SIMD2((Float(entry.key.column) + 0.5) * side, (Float(entry.key.row) + 0.5) * side)
                    let along = ((centre - at) * forward).sum()
                    if along < -Map3DStreaming.rearKeepOnMemoryShed { return true }
                    if keptAhead.contains(entry.key) { return false }
                    return entry.distance > reach
                }
            } else {
                candidates = candidates.filter { $0.distance > reach }
            }
            let far = candidates.sorted { ($0.distance, $0.key) > ($1.distance, $1.key) }.map(\.key)
            letGo(far)
            // Decision 1408: those of them behind the target are not
            // planned again while they stay there.
            if speed >= Map3DStreaming.still {
                let forward = velocity / speed
                leftBehind.formUnion(far.filter { Map3DStreaming.isBehind($0, target: target, forward: forward) })
            }
            keepLeftBehind(target: target, velocity: velocity, seeing: camera)
            return far
        }

        /// Decision 1408: ``leftBehind`` kept to the chunks still behind
        /// `target` heading along `velocity` (``Map3DStreaming/Window/velocity(motion:ahead:)``),
        /// out of `camera`'s sight, not built again since, and near enough
        /// for the plan to want (``Map3DStreaming/around`` and its slack):
        /// the rest are the plan's again, and the set stays the size of
        /// the half disc behind the target however long the run. None once
        /// the target has no heading (it stands still with nothing followed).
        private mutating func keepLeftBehind(target: Map3DPoint, velocity: SIMD2<Float>, seeing camera: Map3DCamera?) {
            guard !leftBehind.isEmpty else { return }
            let speed = simd_length(velocity)
            guard speed >= Map3DStreaming.still else {
                leftBehind = []
                return
            }
            let forward = velocity / speed
            leftBehind = leftBehind.filter { key in
                guard !built.contains(key), Map3DStreaming.isBehind(key, target: target, forward: forward),
                      Map3DStreaming.distance(of: key, to: target) <= Map3DStreaming.around + Map3DStreaming.slack else { return false }
                return !(camera.map { grid.isSeen(key, by: $0, slack: Map3DStreaming.slack) } ?? false)
            }
        }

        /// Decision 711: `keys` are no longer held (let go by
        /// ``shed(farFrom:radius:)`` of the window before this one, of a
        /// scene built again only in part): not built, nor the scene's
        /// until built again (``gone``).
        public mutating func letGo(_ keys: some Sequence<Key>) {
            let left = Set(keys).subtracting(building)
            gone.formUnion(left.intersection(scene))
            built.subtract(left)
            stale.subtract(left)
            coarse.subtract(left)
            scene.subtract(left)
        }

        /// Decision 583: the velocity the plan reads: `ahead`'s way, as fast
        /// as the target moves but at least twice ``Map3DStreaming/still``
        /// so the strip ahead is there; the target's own motion without it.
        public static func velocity(motion: SIMD2<Float>, ahead: SIMD2<Float>?) -> SIMD2<Float> {
            guard let ahead, simd_length(ahead) > 0 else { return motion }
            let way = ahead / simd_length(ahead)
            return way * max(simd_length(motion), 2 * Map3DStreaming.still)
        }

        /// Decision 578: whether the chunks round scene point `point` (the
        /// platform's eye) are all built, as far as
        /// ``Map3DStreaming/stationReady``.
        public func isBuilt(round point: Map3DPoint) -> Bool {
            grid.area(round: point, radius: Map3DStreaming.stationReady).allSatisfy(built.contains)
        }

        /// Decision 606 (續): the same, with none of those chunks built
        /// without the city in full (``coarse``): a followed real train's
        /// surroundings as the camera shows them.
        public func isBuiltInFull(round point: Map3DPoint) -> Bool {
            grid.area(round: point, radius: Map3DStreaming.stationReady).allSatisfy { built.contains($0) && !coarse.contains($0) }
        }

        /// A queued build lost its memory budget before it started. Leave
        /// missing, stale and coarse keys eligible for the next plan.
        public mutating func abandon(_ keys: [Key], generation: Int, coarseOnly: Bool) {
            guard generation == self.generation else { return }
            inFlight.removeAll { $0.keys == keys && $0.coarseOnly == coarseOnly }
        }

        /// The block `keys` built for the `generation`th scene is done:
        /// whether to place it. A block for a scene since built anew is not
        /// placed.
        public mutating func finished(_ keys: [Key], generation: Int, coarseOnly: Bool? = nil) -> Bool {
            guard generation == self.generation,
                  let index = inFlight.firstIndex(where: { $0.keys == keys && (coarseOnly == nil || $0.coarseOnly == coarseOnly) })
                  ?? inFlight.firstIndex(where: { $0.keys == keys }) else { return false }
            let done = inFlight.remove(at: index)
            // Never let a coarse-first rescue block overwrite chunks that a
            // concurrent full-detail block already finished and placed.
            if done.coarseOnly && keys.allSatisfy({ built.contains($0) && !coarse.contains($0) }) {
                planned = nil
                return false
            }
            let wasBuilt = built
            built.formUnion(keys)
            stale.subtract(keys)
            leftBehind.subtract(keys)
            // Decision 711: the scene's chunks let go are the scene's again.
            scene.formUnion(gone.intersection(keys))
            gone.subtract(keys)
            for key in keys {
                if done.coarseOnly {
                    if !wasBuilt.contains(key) || coarse.contains(key) { coarse.insert(key) }
                } else if Map3DStreaming.distance(of: key, toWayFrom: done.around, to: done.ahead) > Map3DScene.detailRadius {
                    coarse.insert(key)
                } else {
                    coarse.remove(key)
                }
            }
            planned = nil
            return true
        }
    }

    // MARK: - Handing a block over

    /// Decision 1408: each of `built` made ready by `make` and let go of
    /// before the next is made, in the order they stand; `built` is left
    /// empty. A block's chunks as they are built hold every vertex once
    /// more than the buffers made from them: made ready all together, the
    /// whole block stood twice over until the last buffer was made, and on
    /// until the main thread took it. Taken out one at a time, the most
    /// held is the larger of the two and one chunk. The caller hands over
    /// the only reference to `built`; while something else holds it, the
    /// chunks stay until that lets go.
    public static func handOver<Built, Ready>(_ built: inout [Built], to make: (Built) -> Ready?) -> [Ready] {
        var ready: [Ready] = []
        ready.reserveCapacity(built.count)
        // Taken from the end, so turned round first.
        built.reverse()
        while let next = built.popLast() {
            if let made = make(next) { ready.append(made) }
        }
        built = []
        return ready
    }

    // MARK: - Motion

    /// The camera target's motion, from where it was frame by frame:
    /// smoothed over about ``smoothing`` seconds, so a train's steady run
    /// gives its heading and a single frame's jump does not.
    public struct Motion: Sendable {
        public static let smoothing: Double = 0.5
        /// A jump further than this in one step (metres) is the camera
        /// sent somewhere, not moving: the motion starts again from there.
        public static let jump: Float = 2_000
        public private(set) var velocity = SIMD2<Float>(0, 0)
        private var last: (point: SIMD2<Float>, seconds: Double)?

        public init() {}

        public mutating func update(target: Map3DPoint, at seconds: Double) {
            let point = SIMD2(target.x, target.z)
            defer { last = (point, seconds) }
            guard let last else { return }
            let elapsed = seconds - last.seconds
            guard elapsed > 0 else { return }
            let moved = point - last.point
            if simd_length(moved) > Self.jump {
                velocity = .zero
                return
            }
            let now = moved / Float(elapsed)
            let weight = Float(min(1, elapsed / Self.smoothing))
            velocity += (now - velocity) * weight
        }
    }
}

private func simd_clamp(_ value: SIMD2<Float>, _ low: SIMD2<Float>, _ high: SIMD2<Float>) -> SIMD2<Float> {
    SIMD2(min(max(value.x, low.x), high.x), min(max(value.y, low.y), high.y))
}

private func simd_length(_ value: SIMD2<Float>) -> Float {
    (value.x * value.x + value.y * value.y).squareRoot()
}
