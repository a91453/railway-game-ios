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
    @ObservationIgnored private var cachedLayer: (version: Int, tiles: [NetworkOverviewBackdrop.TileID], layer: NetworkOverviewBackdropLayer)?

    var isShown: Bool { source != nil }
    /// Decision 2238: fixed anchor for the corner attribution strip, read
    /// without observing `session.map3DWorld` on every simulation tick.
    var anchor: GeoAnchor? { source?.anchor }

    /// Finds the base map under `session`'s world: none on a map with no
    /// real place.
    func open(_ session: GameSession) async {
        let found = await NetworkOverviewBackdrop.open(baseMap: session.baseMap, world: session.map3DWorld, population: session.population)
        guard !Task.isCancelled else { return }
        tiles = NetworkOverviewBackdropTiles(wholeMap: found?.wholeMap ?? [])
        ranked = nil
        cachedLayer = nil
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
            cachedLayer = nil
            version += 1
            if Task.isCancelled { return }
        }
    }

    func layer(of wanted: [NetworkOverviewBackdrop.TileID]) -> NetworkOverviewBackdropLayer? {
        guard let source else { return nil }
        if let cached = cachedLayer, cached.version == version, cached.tiles == wanted {
            return cached.layer
        }
        let pieces = tiles.pieces(for: wanted)
        if ranked?.version != version || ranked?.tiles != wanted {
            ranked = (version, wanted, NetworkOverviewPlaceNames.ranked(pieces.lazy.flatMap(\.drawing.places)))
        }
        let built = NetworkOverviewBackdropLayer(source: source, pieces: pieces, places: ranked?.places ?? [], version: version)
        cachedLayer = (version, wanted, built)
        return built
    }
}

/// Draws the backdrop in the overview's own canvas, by its projection.
enum NetworkOverviewBackdropArt {
    private struct TransformedTile {
        let context: GraphicsContext
        let scale: Double
        let zoom: Int
        let drawing: NetworkOverviewBackdropDrawing
    }

    private static func preparedTiles(
        _ layer: NetworkOverviewBackdropLayer, projection: NetworkOverviewProjection, in context: GraphicsContext
    ) -> [TransformedTile] {
        let view = projection.visibleRegion
        var ground = context
        ground.clip(to: Path(rect(of: projection.region, in: projection)))
        // Each tile's paths are drawn as they are, moved and scaled by its
        // context.
        return layer.pieces.compactMap { piece -> TransformedTile? in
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
            return TransformedTile(context: tile, scale: scale, zoom: piece.id.zoom, drawing: piece.drawing)
        }
    }

    private static func stroke(_ path: Path, color: Color, width: Double, in tile: TransformedTile) {
        guard !path.isEmpty else { return }
        tile.context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width / tile.scale, lineCap: .round, lineJoin: .round))
    }

    static func draw(
        _ layer: NetworkOverviewBackdropLayer, style: NetworkOverviewBackdropStyle, projection: NetworkOverviewProjection, in context: GraphicsContext
    ) {
        let tiles = preparedTiles(layer, projection: projection, in: context)
        // Every tile's coast, then every tile's water over it: the half of
        // the line over water goes, and with it the line where a river
        // meets the sea.
        for tile in tiles { stroke(tile.drawing.coast, color: Palette.rgb(style.coast), width: 2 * style.coastWidth, in: tile) }
        for tile in tiles {
            stroke(tile.drawing.rivers, color: Palette.rgb(style.water), width: NetworkOverviewBackdropStyle.riverWidth(zoom: tile.zoom), in: tile)
            tile.context.fill(tile.drawing.water, with: .color(Palette.rgb(style.water)))
        }
        for road in NetworkOverviewBackdrop.Road.allCases {
            for tile in tiles {
                guard let path = tile.drawing.roads.first(where: { $0.road == road })?.path else { continue }
                stroke(path, color: Palette.rgb(style.color(of: road)), width: NetworkOverviewBackdropStyle.width(of: road, zoom: tile.zoom), in: tile)
            }
        }
    }

    /// Decision 2238: draws crisp translucent waterways (bays, lakes, rivers,
    /// coastlines) and major arterial roads (`main`, `motorway`) OVER an area
    /// heatmap so players can read population density in geographic context.
    static func drawOverHeatmap(
        _ layer: NetworkOverviewBackdropLayer, style: NetworkOverviewBackdropStyle, projection: NetworkOverviewProjection, in context: GraphicsContext
    ) {
        let tiles = preparedTiles(layer, projection: projection, in: context)
        // Soft water tint keeps bays, lakes and wide rivers readable through
        // population blocks near shore.
        for tile in tiles {
            tile.context.fill(tile.drawing.water, with: .color(Palette.rgb(style.overlayWater).opacity(0.38)))
        }
        // Subtle light casing under coastlines and rivers so they never vanish
        // against deep-navy high-density cells.
        for tile in tiles {
            let coastWidth = max(1.0, style.coastWidth * 1.35)
            stroke(tile.drawing.coast, color: Palette.rgb(style.overlayRiverCasing).opacity(0.55), width: coastWidth + 1.2, in: tile)
            let riverWidth = NetworkOverviewBackdropStyle.riverWidth(zoom: tile.zoom)
            stroke(tile.drawing.rivers, color: Palette.rgb(style.overlayRiverCasing).opacity(0.55), width: riverWidth + 1.2, in: tile)
        }
        for tile in tiles {
            let coastWidth = max(1.0, style.coastWidth * 1.35)
            stroke(tile.drawing.coast, color: Palette.rgb(style.overlayCoast).opacity(0.88), width: coastWidth, in: tile)
            let riverWidth = NetworkOverviewBackdropStyle.riverWidth(zoom: tile.zoom)
            stroke(tile.drawing.rivers, color: Palette.rgb(style.overlayRiver).opacity(0.92), width: riverWidth, in: tile)
        }
        // Major roads only (skip local street noise over heatmaps).
        let arterial: [(road: NetworkOverviewBackdrop.Road, rgb: Int, alpha: Double)] = [
            (.main, style.overlayMainRoad, 0.78),
            (.motorway, style.overlayMotorway, 0.88),
        ]
        for entry in arterial {
            for tile in tiles {
                guard let path = tile.drawing.roads.first(where: { $0.road == entry.road })?.path else { continue }
                let width = NetworkOverviewBackdropStyle.width(of: entry.road, zoom: tile.zoom)
                stroke(path, color: Palette.rgb(style.overlayRoadCasing).opacity(0.45), width: width + 1.1, in: tile)
                stroke(path, color: Palette.rgb(entry.rgb).opacity(entry.alpha), width: width, in: tile)
            }
        }
    }

    static func drawNames(
        _ labels: [NetworkOverviewPlaceNames.Label], style: NetworkOverviewBackdropStyle, withPlate: Bool = false, in context: GraphicsContext
    ) {
        let unlimited = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        for label in labels {
            let text = Text(verbatim: label.name)
                .font(.system(size: label.fontSize, weight: .semibold))
                .foregroundStyle(Palette.rgb(style.name))
            let at = CGPoint(x: label.point.x, y: label.point.y)
            if withPlate {
                let resolved = context.resolve(text)
                let size = resolved.measure(in: unlimited)
                let plate = CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height)
                context.fill(Path(roundedRect: plate.insetBy(dx: -3, dy: -1), cornerRadius: 3),
                             with: .color(Palette.rgb(style.land).opacity(0.84)))
                context.draw(resolved, at: at)
            } else {
                context.draw(text, at: at)
            }
        }
    }

    private static func rect(of region: WorldRegion, in projection: NetworkOverviewProjection) -> CGRect {
        let first = projection.screenPoint(worldX: region.minX, worldY: region.minY), last = projection.screenPoint(worldX: region.maxX, worldY: region.maxY)
        return CGRect(x: first.x, y: first.y, width: last.x - first.x, height: last.y - first.y)
    }
}
