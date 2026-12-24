import GameCore
import GamePresentation
import SwiftUI

/// A tile of the network overview's backdrop (decision 1999), made into
/// paths once, off the main thread.
struct NetworkOverviewBackdropDrawing: Sendable {
    let water: Path
    let coast: Path
    let rivers: Path
    /// From the least road, under the others.
    let roads: [(road: NetworkOverviewBackdrop.Road, path: Path)]
    let places: [NetworkOverviewPlace]
    let pointCount: Int

    init(_ tile: NetworkOverviewBackdrop.Tile) {
        func path(_ parts: [[NetworkOverviewBackdrop.Point]], closed: Bool) -> Path {
            var path = Path()
            for part in parts {
                path.addLines(part.map { CGPoint(x: Double($0.x), y: Double($0.y)) })
                if closed { path.closeSubpath() }
            }
            return path
        }
        water = path(tile.water, closed: true)
        coast = path(tile.coast, closed: false)
        rivers = path(tile.rivers, closed: false)
        roads = NetworkOverviewBackdrop.Road.allCases.compactMap { road in tile.roads[road].map { (road, path($0, closed: false)) } }
        places = tile.places
        pointCount = tile.pointCount
    }

    @concurrent static func read(_ id: NetworkOverviewBackdrop.TileID, of source: NetworkOverviewBackdrop) async -> Self {
        Self(source.read(id))
    }
}

/// What the overview draws of its backdrop now.
struct NetworkOverviewBackdropLayer {
    let source: NetworkOverviewBackdrop
    let pieces: [NetworkOverviewBackdropTiles<NetworkOverviewBackdropDrawing>.Piece]
    /// The larger first (``NetworkOverviewPlaceNames/ranked(_:)``).
    let places: [NetworkOverviewPlace]
    /// Another number, other tiles read.
    let version: Int
}

/// Reads the backdrop's tiles as the overview is moved, in the background,
/// and keeps them while it is open.
@MainActor
@Observable
final class NetworkOverviewBackdropModel {
    private var source: NetworkOverviewBackdrop?
    private var version = 0
    @ObservationIgnored private var tiles = NetworkOverviewBackdropTiles<NetworkOverviewBackdropDrawing>()
    @ObservationIgnored private var ranked: (version: Int, tiles: [NetworkOverviewBackdrop.TileID], places: [NetworkOverviewPlace])?

    var isShown: Bool { source != nil }

    /// Finds the base map under `session`'s world: none on a map with no
    /// real place.
    func open(_ session: GameSession) async {
        let found = await NetworkOverviewBackdrop.open(baseMap: session.baseMap, world: session.map3DWorld, population: session.population)
        guard !Task.isCancelled else { return }
        tiles = NetworkOverviewBackdropTiles(wholeMap: found?.wholeMap ?? [])
        version += 1
        source = found
    }

    func wanted(in projection: NetworkOverviewProjection?) -> [NetworkOverviewBackdrop.TileID] {
        guard let source, let projection else { return [] }
        return source.tiles(for: projection)
    }

    /// Reads those of `wanted` not read yet, after the whole map's, which
    /// stand in for them.
    func load(_ wanted: [NetworkOverviewBackdrop.TileID]) async {
        guard let source, !wanted.isEmpty else { return }
        for id in source.wholeMap + wanted where !tiles.has(id) {
            let drawing = await NetworkOverviewBackdropDrawing.read(id, of: source)
            // Kept also when the map has moved on: it may come back.
            guard self.source?.region == source.region else { return }
            tiles.keep(drawing, points: drawing.pointCount, as: id, shown: wanted)
            version += 1
            if Task.isCancelled { return }
        }
    }

    func layer(of wanted: [NetworkOverviewBackdrop.TileID]) -> NetworkOverviewBackdropLayer? {
        guard let source else { return nil }
        let pieces = tiles.pieces(for: wanted)
        if ranked?.version != version || ranked?.tiles != wanted {
            ranked = (version, wanted, NetworkOverviewPlaceNames.ranked(pieces.lazy.flatMap(\.drawing.places)))
        }
        return NetworkOverviewBackdropLayer(source: source, pieces: pieces, places: ranked?.places ?? [], version: version)
    }
}

/// Draws the backdrop in the overview's own canvas, by its projection.
enum NetworkOverviewBackdropArt {
    static func draw(
        _ layer: NetworkOverviewBackdropLayer, style: NetworkOverviewBackdropStyle, projection: NetworkOverviewProjection, in context: GraphicsContext
    ) {
        let view = projection.visibleRegion
        var ground = context
        ground.clip(to: Path(rect(of: projection.region, in: projection)))
        // Each tile's paths are drawn as they are, moved and scaled by its
        // context.
        let tiles = layer.pieces.compactMap { piece -> (context: GraphicsContext, scale: Double, zoom: Int, drawing: NetworkOverviewBackdropDrawing)? in
            let parts = (piece.within.isEmpty ? [piece.id] : piece.within).map(layer.source.area).filter { $0.intersects(view) }
            guard !parts.isEmpty else { return nil }
            var tile = ground
            if !piece.within.isEmpty {
                // A little over their edges, so no seam shows.
                tile.clip(to: Path { path in path.addRects(parts.map { rect(of: $0, in: projection).insetBy(dx: -0.5, dy: -0.5) }) })
            }
            let area = rect(of: layer.source.area(of: piece.id), in: projection)
            let scale = area.width / NetworkOverviewBackdrop.Tile.side
            tile.translateBy(x: area.minX, y: area.minY)
            tile.scaleBy(x: scale, y: scale)
            return (tile, scale, piece.id.zoom, piece.drawing)
        }
        func stroke(_ path: Path, _ rgb: Int, _ width: Double, _ tile: (context: GraphicsContext, scale: Double, zoom: Int, drawing: NetworkOverviewBackdropDrawing)) {
            guard !path.isEmpty else { return }
            tile.context.stroke(path, with: .color(Palette.rgb(rgb)), style: StrokeStyle(lineWidth: width / tile.scale, lineCap: .round, lineJoin: .round))
        }
        // Every tile's coast, then every tile's water over it: the half of
        // the line over water goes, and with it the line where a river
        // meets the sea.
        for tile in tiles { stroke(tile.drawing.coast, style.coast, 2 * style.coastWidth, tile) }
        for tile in tiles {
            stroke(tile.drawing.rivers, style.water, NetworkOverviewBackdropStyle.riverWidth(zoom: tile.zoom), tile)
            tile.context.fill(tile.drawing.water, with: .color(Palette.rgb(style.water)))
        }
        for road in NetworkOverviewBackdrop.Road.allCases {
            for tile in tiles {
                guard let path = tile.drawing.roads.first(where: { $0.road == road })?.path else { continue }
                stroke(path, style.color(of: road), NetworkOverviewBackdropStyle.width(of: road, zoom: tile.zoom), tile)
            }
        }
    }

    static func drawNames(_ labels: [NetworkOverviewPlaceNames.Label], style: NetworkOverviewBackdropStyle, in context: GraphicsContext) {
        for label in labels {
            context.draw(Text(verbatim: label.name).font(.system(size: label.fontSize, weight: .semibold)).foregroundStyle(Palette.rgb(style.name)),
                         at: CGPoint(x: label.point.x, y: label.point.y))
        }
    }

    private static func rect(of region: WorldRegion, in projection: NetworkOverviewProjection) -> CGRect {
        let first = projection.screenPoint(worldX: region.minX, worldY: region.minY), last = projection.screenPoint(worldX: region.maxX, worldY: region.maxY)
        return CGRect(x: first.x, y: first.y, width: last.x - first.x, height: last.y - first.y)
    }
}
