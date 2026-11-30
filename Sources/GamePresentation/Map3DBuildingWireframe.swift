import Foundation

// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): 3D wireframe highlight geometry
// generator for selected buildings, landmarks, stations and track-laying
// demolition previews. Pure presentation: produces line-list Map3DVertex pairs
// drawn by Map3DMetalView's flat alpha-blended shader without touching GameCore.

/// Generates 3D wireframe highlight geometry (bottom perimeter, top perimeter
/// and vertical corner edges) from a building's 2D footprint and height.
public enum Map3DBuildingWireframe {
    /// Visual style of a building wireframe highlight.
    public enum Style: Hashable, Sendable {
        /// Crisp sky-cyan highlight for inspecting a tapped building, landmark or station.
        case selection
        /// High-visibility warning coral-red highlight for buildings cleared by a track draft.
        case demolitionPreview

        /// Visible (depth-tested) RGBA colour packed as `Map3DVertex.color`.
        public var visibleColor: UInt32 {
            switch self {
            case .selection: Self.rgba(0x4FD1FF, alpha: 238)
            case .demolitionPreview: Self.rgba(0xFF4D3D, alpha: 245)
            }
        }

        /// Occluded (see-through ghost) RGBA colour packed as `Map3DVertex.color`.
        public var occludedColor: UInt32 {
            switch self {
            case .selection: Self.rgba(0x4FD1FF, alpha: 72)
            case .demolitionPreview: Self.rgba(0xFF6B57, alpha: 118)
            }
        }

        private static func rgba(_ hex: UInt32, alpha: UInt32) -> UInt32 {
            (Map3DColor.rgb(hex) & 0x00FF_FFFF) | (min(alpha, 255) << 24)
        }
    }

    /// Which part of a building's 3D box a wireframe segment belongs to.
    public enum EdgeKind: Hashable, Sendable {
        case bottom
        case top
        case vertical
    }

    /// One 3D line segment of a building wireframe, in scene metres.
    public struct Segment: Hashable, Sendable {
        public let start: Map3DPoint
        public let end: Map3DPoint
        public let kind: EdgeKind

        public init(start: Map3DPoint, end: Map3DPoint, kind: EdgeKind) {
            self.start = start
            self.end = end
            self.kind = kind
        }
    }

    /// Ready-to-draw line-list wireframe data for one or more highlighted buildings.
    public struct Mesh: Equatable, Sendable {
        /// Logical 3D segments (useful for inspection and unit tests).
        public let segments: [Segment]
        /// Line-list vertices (`2 * segments.count`) for depth-tested visible edges.
        public let visibleVertices: [Map3DVertex]
        /// Line-list vertices (`2 * segments.count`) for subtle see-through occluded edges.
        public let occludedVertices: [Map3DVertex]
        /// Highlight style used to colour the mesh.
        public let style: Style

        public init(
            segments: [Segment],
            visibleVertices: [Map3DVertex],
            occludedVertices: [Map3DVertex],
            style: Style
        ) {
            self.segments = segments
            self.visibleVertices = visibleVertices
            self.occludedVertices = occludedVertices
            self.style = style
        }

        public static func empty(style: Style = .selection) -> Mesh {
            Mesh(segments: [], visibleVertices: [], occludedVertices: [], style: style)
        }

        public var isEmpty: Bool { segments.isEmpty }
        public var segmentCount: Int { segments.count }

        /// Combines multiple wireframe meshes into a single draw buffer.
        public static func merging(_ meshes: [Mesh], style: Style) -> Mesh {
            var allSegments: [Segment] = []
            var allVisible: [Map3DVertex] = []
            var allOccluded: [Map3DVertex] = []
            for mesh in meshes where !mesh.isEmpty {
                allSegments.append(contentsOf: mesh.segments)
                allVisible.append(contentsOf: mesh.visibleVertices)
                allOccluded.append(contentsOf: mesh.occludedVertices)
            }
            return Mesh(
                segments: allSegments,
                visibleVertices: allVisible,
                occludedVertices: allOccluded,
                style: style
            )
        }
    }

    /// Default outward offset (metres) applied to the footprint so lines sit
    /// just outside solid building facades and avoid depth z-fighting.
    public static let defaultInflation: Float = 0.18
    /// Default vertical lift (metres) above ground for the bottom ring.
    public static let defaultBottomLift: Float = 0.08
    /// Default vertical lift (metres) above roof for the top ring.
    public static let defaultTopLift: Float = 0.12

    /// Builds a rectangular 2D footprint in scene metres centred at `(centerX, centerZ)`.
    public static func rectangleFootprint(
        centerX: Float,
        centerZ: Float,
        width: Float,
        depth: Float
    ) -> [Map3DPoint] {
        guard width.isFinite, depth.isFinite, centerX.isFinite, centerZ.isFinite,
              width > 0, depth > 0 else { return [] }
        let halfW = width / 2
        let halfD = depth / 2
        return [
            Map3DPoint(centerX - halfW, 0, centerZ - halfD),
            Map3DPoint(centerX + halfW, 0, centerZ - halfD),
            Map3DPoint(centerX + halfW, 0, centerZ + halfD),
            Map3DPoint(centerX - halfW, 0, centerZ + halfD),
        ]
    }

    /// Generates a 3D wireframe mesh (bottom ring, top ring and vertical edges)
    /// for a polygon `footprint` standing on `ground` with height `height` (metres).
    public static func build(
        footprint: [Map3DPoint],
        ground: Float,
        height: Float,
        style: Style = .selection,
        inflation: Float = defaultInflation,
        bottomLift: Float = defaultBottomLift,
        topLift: Float = defaultTopLift
    ) -> Mesh {
        guard ground.isFinite, height.isFinite, height > 0 else {
            return .empty(style: style)
        }
        let cleaned = sanitizeRing(footprint)
        guard cleaned.count >= 3 else {
            return .empty(style: style)
        }
        let ring = inflation > 0 ? inflateRing(cleaned, by: inflation) : cleaned
        let bottomY = ground + max(0, bottomLift)
        let topY = ground + height + max(0, topLift)

        let count = ring.count
        var segments: [Segment] = []
        segments.reserveCapacity(count * 3)

        // Bottom perimeter ring.
        for i in 0..<count {
            let next = (i + 1) % count
            let a = Map3DPoint(ring[i].x, bottomY, ring[i].z)
            let b = Map3DPoint(ring[next].x, bottomY, ring[next].z)
            segments.append(Segment(start: a, end: b, kind: .bottom))
        }
        // Top perimeter ring.
        for i in 0..<count {
            let next = (i + 1) % count
            let a = Map3DPoint(ring[i].x, topY, ring[i].z)
            let b = Map3DPoint(ring[next].x, topY, ring[next].z)
            segments.append(Segment(start: a, end: b, kind: .top))
        }
        // Vertical corner edges.
        for i in 0..<count {
            let a = Map3DPoint(ring[i].x, bottomY, ring[i].z)
            let b = Map3DPoint(ring[i].x, topY, ring[i].z)
            segments.append(Segment(start: a, end: b, kind: .vertical))
        }

        let visibleColor = style.visibleColor
        let occludedColor = style.occludedColor
        let up = Map3DPoint(0, 1, 0)
        var visibleVertices: [Map3DVertex] = []
        var occludedVertices: [Map3DVertex] = []
        visibleVertices.reserveCapacity(segments.count * 2)
        occludedVertices.reserveCapacity(segments.count * 2)

        for segment in segments {
            visibleVertices.append(Map3DVertex(segment.start, normal: up, color: visibleColor))
            visibleVertices.append(Map3DVertex(segment.end, normal: up, color: visibleColor))
            occludedVertices.append(Map3DVertex(segment.start, normal: up, color: occludedColor))
            occludedVertices.append(Map3DVertex(segment.end, normal: up, color: occludedColor))
        }

        return Mesh(
            segments: segments,
            visibleVertices: visibleVertices,
            occludedVertices: occludedVertices,
            style: style
        )
    }

    /// Removes non-finite points, consecutive duplicates and a closing point
    /// that repeats the first vertex.
    static func sanitizeRing(_ points: [Map3DPoint]) -> [Map3DPoint] {
        let epsilonSquared: Float = 1e-4
        var result: [Map3DPoint] = []
        result.reserveCapacity(points.count)
        for p in points {
            guard p.x.isFinite, p.z.isFinite else { continue }
            if let last = result.last {
                let dx = p.x - last.x
                let dz = p.z - last.z
                if dx * dx + dz * dz <= epsilonSquared { continue }
            }
            result.append(Map3DPoint(p.x, 0, p.z))
        }
        while result.count > 1, let first = result.first, let last = result.last {
            let dx = first.x - last.x
            let dz = first.z - last.z
            if dx * dx + dz * dz <= epsilonSquared {
                result.removeLast()
            } else {
                break
            }
        }
        return result
    }

    /// Pushes each vertex outward from the polygon's centroid by `amount` metres.
    private static func inflateRing(_ ring: [Map3DPoint], by amount: Float) -> [Map3DPoint] {
        guard !ring.isEmpty else { return ring }
        let inv = 1 / Float(ring.count)
        let cx = ring.reduce(Float(0)) { $0 + $1.x } * inv
        let cz = ring.reduce(Float(0)) { $0 + $1.z } * inv
        return ring.map { p in
            let dx = p.x - cx
            let dz = p.z - cz
            let len = hypot(dx, dz)
            guard len > 1e-4 else { return p }
            let scale = amount / len
            return Map3DPoint(p.x + dx * scale, 0, p.z + dz * scale)
        }
    }
}
