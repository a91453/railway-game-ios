import GameCore

/// Decision 1859 (UI-D2): one finger drawing on the 3D map, for the modes
/// whose tool is a drag: zoning and laying roads. The bar's Move and Draw
/// say which one finger does, Move at first, as one finger moves the 3D map
/// everywhere else.
public enum Map3DDrawPhase: Hashable, Sendable {
    case moved
    case ended
    case cancelled
}

/// One drag, from the finger down to its lifting: where it began, which a
/// drag keeps to its end (``GameSession/dragRoad(from:to:)`` takes another
/// start for another road), and where it last was on the ground, which it
/// keeps while the finger is over the sky. A second finger ends it, and
/// what the first does then draws nothing until it is lifted.
public struct Map3DDrawStroke: Sendable {
    /// What a move of the finger makes: draw from here to there.
    public typealias Span = (from: PlanPoint, to: PlanPoint)

    private var start: PlanPoint?
    private var last: PlanPoint?

    public init() {}

    /// Whether a finger is drawing.
    public var isDrawing: Bool { start != nil }

    /// The finger went down at `point`, or beside the map (`nil`), where
    /// nothing is drawn.
    public mutating func begin(at point: PlanPoint?) {
        start = point
        last = point
    }

    /// The finger is at `point`, or over the sky.
    public mutating func move(to point: PlanPoint?) -> Span? {
        guard let start else { return nil }
        last = point ?? last
        return last.map { (start, $0) }
    }

    /// The finger lifted at `point`.
    public mutating func end(at point: PlanPoint?) -> Span? {
        let span = move(to: point)
        self = Map3DDrawStroke()
        return span
    }

    /// Something else took the drag: what was drawn and is to be let go of,
    /// `nil` with nothing drawn.
    public mutating func cancel() -> Span? {
        end(at: nil)
    }
}

extension GameSession {
    /// Whether the tool chosen draws with a drag: zoning and roads.
    public var map3DOffersDrawing: Bool {
        guard tutorial == nil else { return false }
        return switch map3DQuickBuildTool {
        case .zoning: true
        case .bus: busMode == .roads && world.roads != nil
        default: false
        }
    }

    /// Whether one finger draws on the 3D map now rather than moving it.
    public var map3DFingerDraws: Bool { map3DOffersDrawing && map3DDraws }

    /// The finger drawing with the tool chosen, as the 2D map's does.
    public func drawOnMap3D(from start: PlanPoint, to end: PlanPoint, _ phase: Map3DDrawPhase) {
        switch map3DQuickBuildTool {
        case .zoning:
            switch phase {
            case .moved: dragZone(from: start, to: end)
            case .ended: endZoneDrag(from: start, to: end)
            case .cancelled: cancelZoneDrag()
            }
        case .bus:
            switch phase {
            case .moved: dragRoad(from: start, to: end)
            case .ended: endRoadDrag(from: start, to: end)
            case .cancelled: cancelRoadDrag()
            }
        default:
            break
        }
    }
}
