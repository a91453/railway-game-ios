import Foundation
import GameCore

/// Decision 1859 (UI-D2): what the tool chosen would build, for the 3D map
/// to draw over its ground before it is confirmed, as the 2D map draws its
/// drafts: ribbons for what runs along a way, beacons for where it starts,
/// stops and ends. Read from the session's own drafts
/// (``GameSession/map3DToolPreview``) and kept nowhere else.
///
/// Values, not vertices: the 3D map compares it with the last one drawn and
/// makes its mesh (``Map3DBuildPreview/toolPreview(_:space:ground:)``) only
/// when it changed.
public struct Map3DToolPreview: Hashable, Sendable {
    /// Whether what is drawn could be built.
    public enum Tone: Hashable, Sendable {
        case valid
        case invalid
    }

    /// What height a ribbon runs at.
    public enum Course: Hashable, Sendable {
        /// At its points' own heights: track.
        case track
        /// Along the ground.
        case ground
        /// Straight between its points, held above the ground there: a
        /// cable car's rope.
        case rope
    }

    public struct Ribbon: Hashable, Sendable {
        public let points: [WorldCoordinate]
        public let course: Course
        /// In metres.
        public let width: Float
        public let tone: Tone

        public init(points: [WorldCoordinate], course: Course, width: Float, tone: Tone) {
            self.points = points
            self.course = course
            self.width = width
            self.tone = tone
        }

        /// Seen from above, at no height of its own.
        init(_ points: [PlanPoint], course: Course, width: Float, tone: Tone) {
            self.init(points: points.map { WorldCoordinate(x: $0.x, y: $0.y) }, course: course, width: width, tone: tone)
        }
    }

    public struct Beacon: Hashable, Sendable {
        public let point: WorldCoordinate
        public let tone: Tone

        public init(point: WorldCoordinate, tone: Tone) {
            self.point = point
            self.tone = tone
        }

        init(_ point: PlanPoint, tone: Tone) {
            self.init(point: WorldCoordinate(x: point.x, y: point.y), tone: tone)
        }
    }

    /// Ground coloured in: cells of ``GameCore/Land/cellLength``.
    public struct Area: Hashable, Sendable {
        public let rect: PlanRect
        /// 0xRRGGBB, the 2D map's own colour for it.
        public let color: UInt32
        /// 0 to 255.
        public let opacity: UInt32
        /// Whether its edge is drawn, and all of it through what stands on
        /// it: what the player draws now, not what is there already.
        public let isDraft: Bool

        public init(rect: PlanRect, color: UInt32, opacity: UInt32, isDraft: Bool) {
            self.rect = rect
            self.color = color
            self.opacity = opacity
            self.isDraft = isDraft
        }
    }

    public var ribbons: [Ribbon]
    public var beacons: [Beacon]
    public var areas: [Area]

    public init(ribbons: [Ribbon] = [], beacons: [Beacon] = [], areas: [Area] = []) {
        self.ribbons = ribbons
        self.beacons = beacons
        self.areas = areas
    }

    public var isEmpty: Bool { ribbons.isEmpty && beacons.isEmpty && areas.isEmpty }

    /// How wide a cable car's rope is drawn, in metres: far wider than the
    /// rope, to be seen from where a kilometre of it fits the screen.
    static let ropeWidth: Float = 3
    /// A road's way and a boat's, in metres.
    static let roadWidth: Float = 9
    static let ferryWidth: Float = 8
}

extension GameSession {
    /// What the tool chosen would build, sell, take down or buy, or `nil`
    /// with nothing drawn. The track, station, city and train tools draw
    /// their own (``Map3DBuildPreview``).
    public var map3DToolPreview: Map3DToolPreview? {
        guard tutorial == nil else { return nil }
        if isChoosingMapTile { return chosenLandPreview }
        if map3DRemoval != nil { return removalPreview }
        let preview = switch tool {
        case .network: networkToolPreview
        case .bus: transitToolPreview
        case .building: buildingToolPreview
        case .select, .train: Map3DToolPreview()
        }
        return preview.isEmpty ? nil : preview
    }

    private var networkToolPreview: Map3DToolPreview {
        var preview = Map3DToolPreview()
        switch networkMode {
        case .build, .platform, .remove:
            break
        case .passingLoop:
            guard let picked = networkEdgePoint else { break }
            let loop = networkLoopPreview
            let tone: Map3DToolPreview.Tone = loop?.problem == nil && loop != nil ? .valid : .invalid
            guard let loop, let first = loop.points.first, let last = loop.points.last, loop.points.count >= 2 else {
                // No loop fits: where the finger picked the track.
                if let at = world.trackGeometry(of: picked.edge)?.location(at: picked.distance).position {
                    preview.beacons = [.init(point: at, tone: tone)]
                }
                break
            }
            preview.ribbons = [.init(points: loop.points, course: .track, width: Map3DBuildPreview.singleTrackWidth, tone: tone)]
            preview.beacons = [.init(point: first, tone: tone), .init(point: last, tone: tone)]
        case .depot:
            guard let end = networkDepotEnd else { break }
            let yard = networkDepotPreview
            let tone: Map3DToolPreview.Tone = yard?.problem == nil && yard != nil ? .valid : .invalid
            preview.ribbons = (yard?.tracks ?? []).filter { $0.count >= 2 }
                .map { .init(points: $0, course: .track, width: Map3DBuildPreview.singleTrackWidth, tone: tone) }
            if let at = world.network.node(end)?.position { preview.beacons = [.init(point: at, tone: tone)] }
        case .cableway:
            guard let overlay = cablewayMapOverlay, let rope = overlay.draft else { break }
            // One stop is a start, not a mistake.
            let tone: Map3DToolPreview.Tone = overlay.draftIsBuildable || rope.points.count < 2 ? .valid : .invalid
            if rope.points.count >= 2 {
                preview.ribbons = [.init(rope.points, course: .rope, width: Map3DToolPreview.ropeWidth, tone: tone)]
            }
            preview.beacons = rope.points.map { .init($0, tone: tone) }
        }
        return preview
    }
}

// MARK: - Buses and ferries

extension GameSession {
    private var transitToolPreview: Map3DToolPreview {
        var preview = Map3DToolPreview()
        switch busMode {
        case .routes:
            guard busDraft.isBegun else { break }
            // A route not whole yet is a start, not a mistake.
            let tone: Map3DToolPreview.Tone = busPreview?.problem == nil ? .valid : .invalid
            if busDraftPath.count >= 2 {
                preview.ribbons.append(.init(busDraftPath, course: .ground, width: Map3DToolPreview.roadWidth, tone: tone))
            }
            if let broken = busPreview?.brokenLeg, broken.count >= 2 {
                preview.ribbons.append(.init(broken, course: .ground, width: Map3DToolPreview.roadWidth, tone: .invalid))
            }
            if let station = busDraft.station.flatMap({ world.station(id: $0) }) {
                preview.beacons.append(.init(station.location, tone: tone))
            }
            preview.beacons += busDraft.pins.map { .init($0, tone: tone) }
        case .ferries:
            let piers = ferryDraft.map(\.middle)
            let tone: Map3DToolPreview.Tone = ferryPreview?.problem == nil ? .valid : .invalid
            if piers.count >= 2 {
                preview.ribbons = [.init(piers, course: .ground, width: Map3DToolPreview.ferryWidth, tone: tone)]
            }
            preview.beacons = piers.map { .init($0, tone: tone) }
        case .roads:
            guard !roadDraft.isEmpty || roadRemoval != nil, let roads = roadMapOverlay else { break }
            func ribbons(_ lines: [[PlanPoint]], _ tone: Map3DToolPreview.Tone) -> [Map3DToolPreview.Ribbon] {
                lines.filter { $0.count >= 2 }.map { .init($0, course: .ground, width: Map3DToolPreview.roadWidth, tone: tone) }
            }
            let cells = (roadRemoval?.cells ?? roadDraft.cells)
            let tone: Map3DToolPreview.Tone = roadRemoval == nil && (roads.isBuildable || cells.count < 2) ? .valid : .invalid
            preview.ribbons = ribbons(roadRemoval == nil ? roads.draft : roads.removal, tone)
            if let refused = roads.refused {
                preview.areas = [.init(rect: CellRectangle(rows: refused.row...refused.row, columns: refused.column...refused.column).planRect,
                                       color: Map3DToolPreview.refusedColor, opacity: 150, isDraft: true)]
            }
            preview.beacons = [cells.first, cells.count > 1 && roadRemoval == nil ? cells.last : nil].compactMap(\.self).map { .init($0.middle, tone: tone) }
        }
        return preview
    }

    /// The cells a zoning drag would zone, in the zone's colour, those no
    /// station reaches in the 2D map's grey (decision 522).
    private var buildingToolPreview: Map3DToolPreview {
        if buildingMode == .sell, let sale = salePreview {
            return Map3DToolPreview(areas: [
                .init(rect: PlanRect(sale.building), color: Map3DToolPreview.saleColor, opacity: 150, isDraft: true),
            ])
        }
        guard buildingMode == .zone, let overlay = buildingOverlay, let drag = overlay.zoneDrag else { return Map3DToolPreview() }
        var preview = Map3DToolPreview()
        let color = overlay.zoneDragColor
        preview.areas = [.init(rect: drag, color: color.map(Map3DToolPreview.hex) ?? Map3DToolPreview.clearedColor,
                               opacity: color == nil ? 60 : 170, isDraft: true)]
        preview.areas += overlay.zoneDragOutOfReach.map {
            .init(rect: $0, color: Map3DToolPreview.hex(CityMap.tooFarColor), opacity: 200, isDraft: false)
        }
        return preview
    }
}

// MARK: - Taking down and buying land

extension GameSession {
    /// The track along its whole length, or the ground the building stands
    /// on, in red.
    private var removalPreview: Map3DToolPreview? {
        switch map3DRemoval {
        case .track(let id):
            guard let length = world.network.edge(id)?.length, let geometry = world.trackGeometry(of: id) else { return nil }
            let pieces = min(max(length / (20 * WorldCoordinate.unitsPerMetre), 1), 400)
            return Map3DToolPreview(ribbons: [.init(
                points: (0...pieces).map { geometry.location(at: length * $0 / pieces).position },
                course: .track, width: Map3DBuildPreview.singleTrackWidth, tone: .invalid
            )])
        case .building(let id):
            guard let building = world.placedBuilding(id: id) else { return nil }
            return Map3DToolPreview(areas: [
                .init(rect: PlanRect(building), color: Map3DToolPreview.refusedColor, opacity: 150, isDraft: true),
            ])
        case nil:
            return nil
        }
    }

    /// The tile chosen to buy, edged: green, or red while it cannot be
    /// bought.
    private var chosenLandPreview: Map3DToolPreview? {
        guard let rect = mapExpansionOverlay?.chosen else { return nil }
        let corners = [PlanPoint(x: rect.minX, y: rect.minY), PlanPoint(x: rect.maxX, y: rect.minY),
                       PlanPoint(x: rect.maxX, y: rect.maxY), PlanPoint(x: rect.minX, y: rect.maxY)]
        let tone: Map3DToolPreview.Tone = canBuyChosenMapTile ? .valid : .invalid
        return Map3DToolPreview(ribbons: [
            .init(corners + [corners[0]], course: .ground, width: Map3DToolPreview.landEdgeWidth, tone: tone),
        ])
    }

    /// Whether ``buyChosenMapTile()`` would buy the tile chosen.
    public var canBuyChosenMapTile: Bool {
        chosenMapTileQuote.map { $0.isUnlocked && world.economy.canAfford($0.price) } ?? false
    }

    /// The edges of the company's land that other land lies past, cut to
    /// `area`: each from corner to corner, not where two tiles owned meet.
    func ownLandEdges(in area: PlanRect) -> [(PlanPoint, PlanPoint)] {
        guard let owned = world.mapExpansion?.owned else { return [] }
        let tiles = Set(owned)
        var edges: [(PlanPoint, PlanPoint)] = []
        func across(_ minX: Int64, _ maxX: Int64, _ y: Int64) {
            let from = max(minX, area.minX), to = min(maxX, area.maxX)
            if from < to, (area.minY...area.maxY).contains(y) { edges.append((PlanPoint(x: from, y: y), PlanPoint(x: to, y: y))) }
        }
        func down(_ x: Int64, _ minY: Int64, _ maxY: Int64) {
            let from = max(minY, area.minY), to = min(maxY, area.maxY)
            if from < to, (area.minX...area.maxX).contains(x) { edges.append((PlanPoint(x: x, y: from), PlanPoint(x: x, y: to))) }
        }
        for tile in owned {
            let rect = world.mapArea(of: tile)
            if !tiles.contains(MapTile(row: tile.row - 1, column: tile.column)) { across(rect.minX, rect.maxX, rect.minY) }
            if !tiles.contains(MapTile(row: tile.row + 1, column: tile.column)) { across(rect.minX, rect.maxX, rect.maxY) }
            if !tiles.contains(MapTile(row: tile.row, column: tile.column - 1)) { down(rect.minX, rect.minY, rect.maxY) }
            if !tiles.contains(MapTile(row: tile.row, column: tile.column + 1)) { down(rect.maxX, rect.minY, rect.maxY) }
        }
        return edges
    }
}

// MARK: - What is there already

/// Decision 1859: what the 3D map marks on the ground round where the
/// camera looks while a tool is out, for the player to see where to tap:
/// the shore a pier can stand on, the cells zoned, the player's own roads,
/// the edge of the land owned.
/// It is large and seldom changes, so it is named by where and when, and
/// its cells are only listed
/// (``GameSession/map3DToolBackdrop(_:)``) when that changes.
public struct Map3DToolBackdrop: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case shore
        case zones
        case ownRoads
        case land
    }

    public let kind: Kind
    /// The square of ``squareLength`` it is marked round.
    public let square: CellPosition
    /// Changes with the world.
    let revision: Int
    let count: Int

    /// How far apart the places are it is marked round, and how far from
    /// the middle of one it reaches, in cells: about 1 and 2.5 km.
    static let squareLength = 16
    static let reach = 40
    /// How far the edge of the land owned is marked, in cells: about 8 km,
    /// a single line where the others are ground coloured in.
    static let landReach = 128

    /// The square of the plan `point` lies in.
    public static func square(at point: PlanPoint) -> CellPosition {
        let cell = CellPosition(containing: point)
        func floored(_ value: Int) -> Int { Int((Double(value) / Double(squareLength)).rounded(.down)) }
        return CellPosition(row: floored(cell.row), column: floored(cell.column))
    }

    /// The point in the middle of `square`.
    public static func middle(of square: CellPosition) -> PlanPoint {
        func middle(_ value: Int) -> Int64 { (Int64(value) * Int64(squareLength) + Int64(squareLength) / 2) * Land.cellLength }
        return PlanPoint(x: middle(square.column), y: middle(square.row))
    }

    /// The square `camera` looks at in `scene`.
    public static func square(at camera: Map3DCamera, in scene: Map3DScene) -> CellPosition {
        let looked = scene.worldPosition(of: camera.target)
        return square(at: PlanPoint(x: Int64(looked.x), y: Int64(looked.y)))
    }

    var rows: Range<Int> { Self.range(square.row) }
    var columns: Range<Int> { Self.range(square.column) }

    private static func range(_ square: Int) -> Range<Int> {
        let middle = square * squareLength + squareLength / 2
        return (middle - reach)..<(middle + reach)
    }
}

extension GameSession {
    /// What the tool chosen marks round `square`, or `nil` for one that
    /// marks nothing.
    public func map3DToolBackdropKey(round square: CellPosition) -> Map3DToolBackdrop? {
        guard tutorial == nil else { return nil }
        if tool == .bus, busMode == .ferries {
            return Map3DToolBackdrop(kind: .shore, square: square, revision: commandRevision, count: ferryShore.count)
        }
        if isChoosingMapTile, let owned = world.mapExpansion?.owned {
            return Map3DToolBackdrop(kind: .land, square: square, revision: commandRevision, count: owned.count)
        }
        if tool == .bus, busMode == .roads, let roads = world.roads {
            return Map3DToolBackdrop(kind: .ownRoads, square: square, revision: commandRevision, count: roads.built.count)
        }
        if tool == .building, buildingMode == .zone {
            return Map3DToolBackdrop(kind: .zones, square: square, revision: commandRevision, count: world.zones.cells.count)
        }
        return nil
    }

    /// The cells it marks.
    public func map3DToolBackdrop(_ backdrop: Map3DToolBackdrop) -> Map3DToolPreview {
        var preview = Map3DToolPreview()
        switch backdrop.kind {
        case .shore:
            preview.areas = ferryShore.compactMap { run in
                guard backdrop.rows.contains(run.row) else { return nil }
                let columns = run.columns.clamped(to: backdrop.columns)
                guard !columns.isEmpty else { return nil }
                return Map3DToolPreview.Area(
                    rect: CellRectangle(rows: run.row...run.row, columns: columns.lowerBound...(columns.upperBound - 1)).planRect,
                    color: Map3DToolPreview.shoreColor, opacity: 120, isDraft: false
                )
            }
        case .zones:
            let cells = world.zones.cells.filter { backdrop.rows.contains($0.row) && backdrop.columns.contains($0.column) }
                .sorted { ($0.row, $0.column) < ($1.row, $1.column) }
            // A run of one zone along a row is one area.
            var runs: [(zone: Zone, row: Int, columns: ClosedRange<Int>)] = []
            for cell in cells {
                if let run = runs.last, run.zone == cell.zone, run.row == cell.row, run.columns.upperBound + 1 == cell.column {
                    runs[runs.count - 1].columns = run.columns.lowerBound...cell.column
                } else {
                    runs.append((cell.zone, cell.row, cell.column...cell.column))
                }
            }
            preview.areas = runs.map { run in
                Map3DToolPreview.Area(rect: CellRectangle(rows: run.row...run.row, columns: run.columns).planRect,
                                      color: Map3DToolPreview.hex(CityMap.zoneColor(run.zone)), opacity: 110, isDraft: false)
            }
        case .land:
            let length = Land.cellLength, reach = Int64(Map3DToolBackdrop.landReach) * length
            let x = Int64(backdrop.columns.lowerBound + Map3DToolBackdrop.reach) * length, y = Int64(backdrop.rows.lowerBound + Map3DToolBackdrop.reach) * length
            preview.ribbons = ownLandEdges(in: PlanRect(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)).map {
                .init([$0.0, $0.1], course: .ground, width: Map3DToolPreview.landEdgeWidth, tone: .valid)
            }
        case .ownRoads:
            let near = (world.roads?.built ?? []).filter { backdrop.rows.contains($0.row) && backdrop.columns.contains($0.column) }
            preview.areas = near.sorted { ($0.row, $0.column) < ($1.row, $1.column) }.map { cell in
                Map3DToolPreview.Area(rect: CellRectangle(rows: cell.row...cell.row, columns: cell.column...cell.column).planRect,
                                      color: Map3DToolPreview.shoreColor, opacity: 80, isDraft: false)
            }
        }
        return preview
    }
}

extension Map3DToolPreview {
    /// The pale blue the 2D map marks the shore in.
    static let shoreColor: UInt32 = 0x99D6FF
    /// The red of what cannot be built, and the grey of zones cleared.
    static let refusedColor: UInt32 = 0xFF4D3D
    static let clearedColor: UInt32 = 0xD0D0D0
    /// The amber of a building to sell: it goes, but is not lost.
    static let saleColor: UInt32 = 0xFFC247
    /// How wide the edge of land is drawn, in metres: seen from kilometres
    /// away.
    static let landEdgeWidth: Float = 24

    static func hex(_ color: PopTravel.RGB) -> UInt32 {
        UInt32(color.red) << 16 | UInt32(color.green) << 8 | UInt32(color.blue)
    }
}

extension Map3DBuildPreview {
    /// How far apart a ribbon along the ground reads it, in metres: under
    /// half of the 64 m between the ground's own heights.
    static let groundStep: Float = 24
    /// The most pieces one way is cut into; a longer one is cut coarser.
    static let groundPieces: Float = 800
    /// How far over the ground a ribbon along it lies, in metres.
    static let groundLift: Float = 0.9
    /// How high a rope is held at its stops, and the least it clears the
    /// ground between them, in metres.
    static let ropeHeight: Float = 14
    static let ropeClearance: Float = 6

    /// The mesh of a tool's preview (decision 1859).
    public static func toolPreview(_ preview: Map3DToolPreview, space: Map3DPick.Space, ground: Map3DPick.Ground) -> Mesh {
        var meshes = preview.ribbons.map { ribbon -> Mesh in
            let isValid = ribbon.tone == .valid
            switch ribbon.course {
            case .track:
                return trackRibbon(coordinates: ribbon.points, width: ribbon.width, isValid: isValid, space: space, ground: ground, drawsPiers: true)
            case .ground, .rope:
                return Self.ribbon(points: course(of: ribbon, space: space, ground: ground), width: ribbon.width, isValid: isValid,
                                   ground: ground, drawsPiers: ribbon.course == .rope, drawsSleepers: false)
            }
        }
        meshes += preview.areas.map { area($0, space: space, ground: ground) }
        meshes += preview.beacons.map { trackBeacon(at: $0.point, space: space, ground: ground, isValid: $0.tone == .valid) }
        return .merging(meshes)
    }

    /// The most squares an area is laid over the ground in, each way.
    static let areaSquares = 80

    /// An area laid over the ground, a square to each 64 m cell.
    static func area(_ area: Map3DToolPreview.Area, space: Map3DPick.Space, ground: Map3DPick.Ground) -> Mesh {
        let rect = area.rect
        guard rect.maxX > rect.minX, rect.maxY > rect.minY else { return .empty }
        func squares(_ length: Int64) -> Int { min(max(Int(length / Land.cellLength), 1), areaSquares) }
        let columns = squares(rect.maxX - rect.minX), rows = squares(rect.maxY - rect.minY)
        let from = space.point(WorldCoordinate(x: rect.minX, y: rect.minY)), to = space.point(WorldCoordinate(x: rect.maxX, y: rect.maxY))
        let corners = (0...rows).flatMap { row in
            (0...columns).map { column -> Map3DPoint in
                let x = from.x + (to.x - from.x) * Float(column) / Float(columns), z = from.z + (to.z - from.z) * Float(row) / Float(rows)
                return Map3DPoint(x, ground(x, z) + groundLift, z)
            }
        }
        func corner(_ row: Int, _ column: Int) -> Map3DPoint { corners[row * (columns + 1) + column] }
        let fill = rgba(area.color, alpha: area.opacity), hidden = rgba(area.color, alpha: area.opacity / 3)
        var visible: [Map3DVertex] = [], occluded: [Map3DVertex] = []
        visible.reserveCapacity(rows * columns * 6)
        for row in 0..<rows {
            for column in 0..<columns {
                let a = corner(row, column), b = corner(row, column + 1), c = corner(row + 1, column + 1), d = corner(row + 1, column)
                appendQuad(a, b, c, d, color: fill, into: &visible)
                if area.isDraft { appendQuad(a, b, c, d, color: hidden, into: &occluded) }
            }
        }
        var edge: [Map3DVertex] = [], hiddenEdge: [Map3DVertex] = []
        if area.isDraft {
            let line = rgba(area.color, alpha: 250), hiddenLine = rgba(area.color, alpha: 110)
            func side(_ a: Map3DPoint, _ b: Map3DPoint) {
                appendLine(a, b, color: line, into: &edge)
                appendLine(a, b, color: hiddenLine, into: &hiddenEdge)
            }
            for column in 0..<columns {
                side(corner(0, column), corner(0, column + 1))
                side(corner(rows, column), corner(rows, column + 1))
            }
            for row in 0..<rows {
                side(corner(row, 0), corner(row + 1, 0))
                side(corner(row, columns), corner(row + 1, columns))
            }
        }
        return Mesh(visibleTriangles: visible, occludedTriangles: occluded, visibleLines: edge, occludedLines: hiddenEdge)
    }

    /// The scene points a ribbon along the ground, or a rope over it, is
    /// drawn through.
    private static func course(of ribbon: Map3DToolPreview.Ribbon, space: Map3DPick.Space, ground: Map3DPick.Ground) -> [Map3DPoint] {
        let corners = ribbon.points.map { point -> Map3DPoint in
            var at = space.point(WorldCoordinate(x: point.x, y: point.y))
            at.y = ground(at.x, at.z)
            return at
        }
        let spans = zip(corners, corners.dropFirst()).map { a, b in hypotf(b.x - a.x, b.z - a.z) }
        let step = max(groundStep, spans.reduce(0, +) / groundPieces)
        let isRope = ribbon.course == .rope
        func placed(_ a: Map3DPoint, _ b: Map3DPoint, _ share: Float) -> Map3DPoint {
            let x = a.x + (b.x - a.x) * share, z = a.z + (b.z - a.z) * share
            let floor = ground(x, z)
            guard isRope else { return Map3DPoint(x, floor + groundLift, z) }
            return Map3DPoint(x, max(a.y + (b.y - a.y) * share + ropeHeight, floor + ropeClearance), z)
        }
        var points: [Map3DPoint] = []
        for (index, span) in spans.enumerated() where span > 0.01 {
            let a = corners[index], b = corners[index + 1], pieces = max(1, Int((span / step).rounded(.up)))
            if points.isEmpty { points.append(placed(a, b, 0)) }
            for piece in 1...pieces { points.append(placed(a, b, Float(piece) / Float(pieces))) }
        }
        return points
    }
}
