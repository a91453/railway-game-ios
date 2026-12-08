import Foundation
import GameCore

// Decision 1239 (IPAD-2D-HANG-RENDERBOX-GUARD): what the flat map hands the
// system's renderer is bounded by the view, not by the map.
//
// A canvas of the flat map records what to draw and the system rasterizes
// it when the frame is committed, on the main thread, outside every part
// the frame readout times. A solid line is cut to the view before it is
// recorded (``MapScale/visiblePolylines(_:projection:margin:minimumSpacing:)``),
// so its cost follows what is seen. A dashed line was not: cut at the
// view's edge its dashes would start again there and crawl as the map
// moves, so tunnels, closed track, a waiting train's link and the network
// tool's previews were recorded whole, however far past the view they ran,
// and every dash of them was made each time the canvas was drawn. A
// station's 800 m ring is a dashed circle 6,400 points across at the
// closest zoom, drawn whole for every station whose ring touches the view;
// and three marks over the map were views as large as such a ring, whose
// layer is as large as the ring whatever the screen shows of it.
//
// Here: a dashed line is cut to the view and keeps its dashes where they
// were (each piece starts as far into the pattern as it is along the whole
// line); a ring too large to be seen whole is drawn as the arcs in view; a
// mark is drawn only where it can be seen, and no more of them than a
// screen holds. Nothing changes for a line or a ring that is in view whole.

/// What the flat map draws of lines, rings and marks that reach past the
/// view (decision 1239). Screen points throughout.
public enum MapRenderGuard {
    // MARK: - Dashed lines

    /// A stretch of a dashed line that is in view.
    public struct DashedRun: Equatable, Sendable {
        /// Its points, the first and last cut where the line leaves the
        /// window.
        public let points: [ScreenPoint]
        /// How far into the dash pattern it starts (a stroke's dash
        /// phase): how far along the whole line its first point is, within
        /// one pattern, so its dashes are where the whole line's would be.
        public let phase: Double

        public init(points: [ScreenPoint], phase: Double) {
            self.points = points
            self.phase = phase
        }
    }

    /// A dash pattern's whole length, a stroke's dashes and gaps in turn:
    /// their sum, twice over for an odd number of them (the pattern then
    /// comes round with its dashes and gaps exchanged).
    public static func dashPeriod(_ dash: [Double]) -> Double {
        let sum = dash.reduce(0, +)
        return dash.count.isMultiple(of: 2) ? sum : sum * 2
    }

    /// The stretches of the line through `points` that are inside `window`
    /// grown by `margin` (half the stroke's width and more, so a cut is
    /// never seen), each with the dash phase that keeps its dashes where
    /// drawing the whole line would put them. `period` is the dash
    /// pattern's whole length (0: not dashed, every phase 0).
    ///
    /// A line that is inside whole comes back as one run of its points at
    /// phase 0, as it was drawn before. A point that is not a number ends
    /// the run before it and starts none: nothing of it reaches the
    /// renderer.
    public static func dashedRuns(_ points: [ScreenPoint], in window: ScreenFrame, margin: Double, period: Double) -> [DashedRun] {
        guard points.count > 1 else { return [] }
        let grown = max(0, margin)
        let minX = window.x - grown, maxX = window.x + window.width + grown
        let minY = window.y - grown, maxY = window.y + window.height + grown
        guard minX <= maxX, minY <= maxY else { return [] }
        var runs: [DashedRun] = []
        var run: [ScreenPoint] = []
        var runPhase = 0.0
        var travelled = 0.0
        func finish() {
            if run.count > 1 { runs.append(DashedRun(points: run, phase: runPhase)) }
            run = []
        }
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = (dx * dx + dy * dy).squareRoot()
            guard length.isFinite, a.x.isFinite, a.y.isFinite else {
                finish()
                continue
            }
            // A repeated point adds no length and no dash.
            guard length > 0 else { continue }
            defer { travelled += length }
            // Liang–Barsky: the part of a → b inside the grown window.
            var t0 = 0.0, t1 = 1.0
            var inside = true
            for (p, q) in [(-dx, a.x - minX), (dx, maxX - a.x), (-dy, a.y - minY), (dy, maxY - a.y)] {
                if p == 0 {
                    if q < 0 { inside = false }
                } else {
                    let t = q / p
                    if p < 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
                }
            }
            // (A line that only touches the window's edge has nothing in it.)
            guard inside, t0 < t1 else {
                finish()
                continue
            }
            if run.isEmpty || t0 > 0 {
                finish()
                run = [t0 > 0 ? ScreenPoint(x: a.x + dx * t0, y: a.y + dy * t0) : a]
                let along = travelled + length * t0
                runPhase = period > 0 ? along.truncatingRemainder(dividingBy: period) : 0
            }
            run.append(t1 < 1 ? ScreenPoint(x: a.x + dx * t1, y: a.y + dy * t1) : b)
            if t1 < 1 { finish() }
        }
        finish()
        return runs
    }

    // MARK: - Rings

    /// Whether a ring `diameter` across is drawn whole, as a circle: it is
    /// no larger than the window's longer side, so it can be in view whole.
    /// A larger one is drawn as its arcs in view (``ringRuns(center:radius:in:margin:period:)``).
    public static func drawsRingWhole(diameter: Double, in window: ScreenFrame) -> Bool {
        diameter <= max(window.width, window.height)
    }

    /// How far a ring's drawn sides may stand from the true circle, in
    /// points: a twentieth of a point, which no screen shows.
    static let ringTolerance = 0.05

    /// How many straight sides stand in for a ring of `radius`: as many as
    /// keep them within ``ringTolerance`` of the circle, between 48 and 720.
    static func ringSides(radius: Double) -> Int {
        guard radius.isFinite, radius > ringTolerance else { return 48 }
        // The sagitta of a side that spans the angle 2a is r (1 − cos a).
        let half = (2 * ringTolerance / radius).squareRoot()
        return min(720, max(48, Int((Double.pi / half).rounded(.up))))
    }

    /// The ring of `radius` round `center` as a closed line of straight
    /// sides, from its rightmost point round by the bottom (y runs down the
    /// screen) and back.
    static func ringPoints(center: ScreenPoint, radius: Double) -> [ScreenPoint] {
        let sides = ringSides(radius: radius)
        var points: [ScreenPoint] = []
        points.reserveCapacity(sides + 1)
        for side in 0..<sides {
            let angle = 2 * Double.pi * Double(side) / Double(sides)
            points.append(ScreenPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
        }
        points.append(points[0])
        return points
    }

    /// The arcs in view of a ring too large to be drawn whole, as dashed
    /// runs (``dashedRuns(_:in:margin:period:)``); `nil` for a ring that is
    /// drawn whole (``drawsRingWhole(diameter:in:)``), which stays a circle.
    public static func ringRuns(center: ScreenPoint, radius: Double, in window: ScreenFrame, margin: Double, period: Double) -> [DashedRun]? {
        guard radius.isFinite, center.x.isFinite, center.y.isFinite else { return [] }
        guard !drawsRingWhole(diameter: radius * 2, in: window) else { return nil }
        return dashedRuns(ringPoints(center: center, radius: radius), in: window, margin: margin, period: period)
    }

    // MARK: - Marks

    /// The most marks of one kind animated over the map at once: more than
    /// a screen shows apart, and few enough to lay out in a frame.
    public static let markLimit = 64

    /// Which of the marks at `points` are drawn, as their indices in
    /// order: those within `reach` (the mark's own size) of `window`; and
    /// of more than `limit` of them, the nearest the window's middle.
    public static func shownMarks(_ points: [ScreenPoint], in window: ScreenFrame, reach: Double, limit: Int = markLimit) -> [Int] {
        let grown = max(0, reach)
        let minX = window.x - grown, maxX = window.x + window.width + grown
        let minY = window.y - grown, maxY = window.y + window.height + grown
        let inView = points.indices.filter { index in
            let point = points[index]
            return point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
        }
        guard inView.count > max(0, limit) else { return inView }
        let middle = ScreenPoint(x: window.x + window.width / 2, y: window.y + window.height / 2)
        func distance(_ index: Int) -> Double {
            let dx = points[index].x - middle.x, dy = points[index].y - middle.y
            return dx * dx + dy * dy
        }
        return inView.sorted { (distance($0), $0) < (distance($1), $1) }.prefix(max(0, limit)).sorted()
    }
}
