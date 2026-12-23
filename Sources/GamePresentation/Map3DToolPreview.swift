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

    public var ribbons: [Ribbon]
    public var beacons: [Beacon]

    public init(ribbons: [Ribbon] = [], beacons: [Beacon] = []) {
        self.ribbons = ribbons
        self.beacons = beacons
    }

    public var isEmpty: Bool { ribbons.isEmpty && beacons.isEmpty }

    /// How wide a cable car's rope is drawn, in metres: far wider than the
    /// rope, to be seen from where a kilometre of it fits the screen.
    static let ropeWidth: Float = 3
}

extension GameSession {
    /// What the tool chosen would build, or `nil` with nothing drawn. The
    /// track, station, city, remove and train tools draw their own
    /// (``Map3DBuildPreview``).
    public var map3DToolPreview: Map3DToolPreview? {
        guard tutorial == nil else { return nil }
        let preview = switch tool {
        case .network: networkToolPreview
        case .select, .train, .building, .bus: Map3DToolPreview()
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
        meshes += preview.beacons.map { trackBeacon(at: $0.point, space: space, ground: ground, isValid: $0.tone == .valid) }
        return .merging(meshes)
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
