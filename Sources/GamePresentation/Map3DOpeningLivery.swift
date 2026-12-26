import Foundation
import GameCore

/// Decision 2173: the opening livery (「祝・開業」), a car's own shape in the
/// opening event's navy with a gold line along its waist, under the side
/// windows, and on a cab's front the event's round headmark. Its roof,
/// glass, lamps, dark window bands and running gear stay its own.
///
/// Made as the Christmas livery is (decision 806): from the model's own
/// triangles, the first time a car of it is drawn so, by what the pack
/// already knows of it (``Map3DChristmasLivery/Wear``). No model and no
/// vertex of the pack changes, so their hashes do not.
public enum Map3DOpeningLivery {
    // Colours the palette already had: no new colour.
    static let navy = Map3DPalette.chuKuangNavy
    static let gold = Map3DWinterDecor.Material.starGold.colour
    static let cream = Map3DPalette.fireworkCream
    static let red = Map3DWinterDecor.Material.ornamentRed.colour

    /// Below this share of a car's height is its running gear, never painted.
    static let lowest: Float = 0.18
    static let lowestPale: Float = 0.05
    static let pale: Float = 0.6
    /// More saturated than this is the car's own strong colour.
    static let strong: Float = 0.32
    /// Darker than this and nearly grey is a window band, a frame or a
    /// skirt: left as it is.
    static let dark: Float = 0.2
    static let greyish: Float = 34
    /// A roof that takes this long to rise to its full height from a car's
    /// end, metres, is a long nose's even where no windscreen is found (the
    /// N700A's is part of its body).
    static let longSlope: Float = 6
    /// The waist line's height and how far under the side windows it lies,
    /// metres; how far it stands out of the wall; its corners' pitch; the
    /// shortest piece of it drawn.
    static let belt: Float = 0.3
    static let beltUnder: Float = 0.08
    static let beltLift: Float = 0.03
    static let pitch: Float = 0.5
    static let leastBelt: Float = 2
    /// The headmark's radius, and on a long nose.
    static let mark: Float = 0.45
    static let noseMark: Float = 0.38
    static let leastMark: Float = 0.32
    /// The least under a tram's windscreen.
    static let tramMark: Float = 0.25
    static let markSteps = 20

    /// `vertices` (a model's in the pack, three to a triangle) in the
    /// livery: its shell navy, then the waist line's and the headmarks'
    /// own triangles. A car that keeps its paint (``keepsPaint(_:)``) has
    /// only those.
    public static func dressed(
        _ vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint, wear: Map3DChristmasLivery.Wear, keepsPaint: Bool = false
    ) -> [Map3DVertex] {
        guard !keepsPaint else { return vertices + marks(of: vertices, minimum: minimum, maximum: maximum, wear: wear) }
        var out = vertices
        let body = darkBody(of: vertices, minimum: minimum, maximum: maximum, top: wear.top)
        let noses = noses(of: vertices, minimum: minimum, maximum: maximum, wear: wear)
        for first in stride(from: 0, to: out.count - 2, by: 3)
        where isShell(vertices, first, minimum: minimum, maximum: maximum, top: wear.top, darkBody: body, noses: noses) {
            // A band of the line's colour becomes the shell too: it has no
            // shade of its own (decision 439).
            let own = vertices[first].color
            let shade = own >> 24 == 0xFF ? 0.84 + 0.16 * Map3DChristmasLivery.luminance(own) : 1
            for at in first..<first + 3 {
                out[at].color = Map3DColor.shaded(navy, shade)
                // Decision 450: painted, it is no longer stainless.
                if out[at].layer == Map3DVertex.trainSteel {
                    out[at].layer = Map3DVertex.plain
                    out[at].u = 0
                }
            }
        }
        return out + marks(of: vertices, minimum: minimum, maximum: maximum, wear: wear)
    }

    /// Whether the model called `name` keeps its own paint, with the waist
    /// line and the headmark alone: a black steam engine and its tender,
    /// whose boiler, rods and wheels would come out half painted.
    public static func keepsPaint(_ name: String) -> Bool {
        ["SUMMER", "SUMMERFar"].contains { set in ["head", "tender"].contains { name == "set-\(set)-\($0)" } }
    }

    /// The parts of a car ahead of `front` and behind `back` slope down to
    /// a long nose: what looks up there is the shell, not the roof.
    struct Noses { var front = Float.infinity, back = -Float.infinity }

    static func noses(of vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint, wear: Map3DChristmasLivery.Wear) -> Noses {
        var noses = Noses()
        guard wear.front || wear.back else { return noses }
        let dresser = Dresser(vertices, minimum: minimum, maximum: maximum, top: wear.top, nose: wear.nose)
        func isLong(_ nose: Float, over slope: Float) -> Bool {
            if dresser.longNose(nose) != nil { return true }
            // Not a flat front whose roof steps up farther back, over its
            // air conditioners.
            guard slope > longSlope, dresser.windscreen(nose: nose, span: mark) == nil else { return false }
            let x = nose > 0 ? maximum.x - longSlope / 2 : minimum.x + longSlope / 2
            return dresser.surface(axis: 2, sign: 1, x, 0).map { $0 < wear.top - 0.4 } ?? false
        }
        let front = dresser.fullHeight(1), back = dresser.fullHeight(-1)
        if wear.front, isLong(1, over: maximum.x - front) { noses.front = front }
        if wear.back, isLong(-1, over: back - minimum.x) { noses.back = back }
        return noses
    }

    /// Whether the triangle at `first` is the car's painted shell: a side,
    /// the front or a nose, neither glass nor a lamp nor a dark frame.
    static func isShell(
        _ vertices: [Map3DVertex], _ first: Int, minimum: Map3DPoint, maximum: Map3DPoint, top: Float, darkBody: DarkBody? = nil, noses: Noses = Noses()
    ) -> Bool {
        let a = vertices[first], normal = Map3DTrainNormals.faceNormal(vertices, first)
        guard a.layer == Map3DVertex.plain || a.layer == Map3DVertex.trainSteel,
              darkBody?.isGlassColoured == true || !Map3DTrainLights.isGlass(a.color), !Map3DTrainLights.lensColours.contains(a.color) else { return false }
        // The middle of its box, not its own: the two halves of a square
        // panel are then both painted or neither.
        let middle = boxMiddle(a.position, vertices[first + 1].position, vertices[first + 2].position)
        let tall = maximum.z - minimum.z, up = (middle.z - minimum.z) / tall
        let fromEnd = min(middle.x - minimum.x, maximum.x - middle.x), onNose = middle.x > noses.front || middle.x < noses.back
        let own = Map3DChristmasLivery.channels(a.color), light = Map3DChristmasLivery.luminance(a.color)
        let isBand = a.color >> 24 != 0xFF, isSide = abs(normal.y) >= Map3DChristmasLivery.sideward
        let isStrong = !isBand && Map3DGlow.saturation(a.color) > strong
        // What looks down is the underside; on a nose some faces are wound
        // the other way.
        guard normal.z > -0.5 || (onNose && up > 0.35) else { return false }
        // A front's low yellow and black warning board stays.
        if isStrong, !isSide, up < 0.4, own[0] >= own[1], own[1] > own[2], own[1] > own[0] * 0.6 { return false }
        // The car's own strong colours (a red roof, a coloured hem or cab
        // hood) are painted wherever they are.
        let isBright = isStrong && light >= 0.08
        if isBright {
            guard middle.z <= top + Map3DChristmasLivery.roofOver else { return false }
        } else {
            // Lower lies the running gear, but for a pale skirt.
            guard up >= (light > pale ? lowestPale : lowest) else { return false }
            // What looks up near the top is the roof; lower, a nose or a
            // bonnet. What stands on the roof is not the shell, but at the
            // car's very ends the front's own upper edge.
            guard middle.z <= top + (onNose || (!isSide && fromEnd < 1) ? Map3DChristmasLivery.roofOver : 0.05) else { return false }
            if !onNose, normal.z >= Map3DChristmasLivery.upward, middle.z >= top - Map3DChristmasLivery.roofUnder { return false }
        }
        // The outside of a side wall, not the seats and poles behind the glass.
        if isSide, !onNose {
            let tapers = fromEnd < (maximum.x - minimum.x) * Map3DChristmasLivery.cabShare
            guard abs(middle.y) >= max(abs(minimum.y), abs(maximum.y)) * (tapers ? 0.4 : isBright ? 0.6 : 0.8) else { return false }
        }
        if isBand || light >= dark || (own.max() ?? 0) - (own.min() ?? 0) >= greyish { return true }
        return darkBody?.has(light) ?? false
    }

    private static func boxMiddle(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint) -> Map3DPoint {
        Map3DPoint(min(a.x, b.x, c.x) + max(a.x, b.x, c.x), min(a.y, b.y, c.y) + max(a.y, b.y, c.y), min(a.z, b.z, c.z) + max(a.z, b.z, c.z)) * 0.5
    }

    /// The body of a car painted charcoal or black (the 787's, the black
    /// half of the Ibusuki no Tamatebako's), which would else be taken for
    /// window frames.
    struct DarkBody {
        /// How light it is.
        let light: Float
        /// Whether its grey is one of the window glass's colours (the
        /// 787's): the car's panes are told by their layer instead.
        let isGlassColoured: Bool

        func has(_ light: Float) -> Bool { abs(light - self.light) < 0.05 }
    }

    /// The dark body of a car, or `nil`: a dark grey that takes up over a
    /// quarter of its walls, from top to bottom; a window band is high up
    /// alone and an underframe low down alone.
    static func darkBody(of vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint, top: Float) -> DarkBody? {
        let panes: Set<Float> = [Map3DVertex.trainGlass, Map3DVertex.trainGlassLit]
        let half = max(abs(minimum.y), abs(maximum.y)), bottom = minimum.z + (maximum.z - minimum.z) * lowest, waist = (bottom + top) / 2
        struct Face { let colour: UInt32, area: Float, isHigh: Bool, isGlassColoured: Bool, isPainted: Bool }
        var faces: [Face] = [], hasPanes = false
        for first in stride(from: 0, to: vertices.count - 2, by: 3) where abs(Map3DTrainNormals.faceNormal(vertices, first).y) >= Map3DChristmasLivery.sideward {
            let a = vertices[first], b = vertices[first + 1].position, c = vertices[first + 2].position
            let middle = (a.position + b + c) * (1 / 3)
            if panes.contains(a.layer) { hasPanes = true }
            guard a.layer == Map3DVertex.plain || a.layer == Map3DVertex.trainSteel, abs(middle.y) >= half * 0.8,
                  middle.z >= bottom, middle.z <= top + 0.05 else { continue }
            faces.append(Face(colour: a.color, area: (b - a.position).cross(c - a.position).length / 2, isHigh: middle.z > waist,
                              isGlassColoured: Map3DTrainLights.isGlass(a.color),
                              isPainted: isShell(vertices, first, minimum: minimum, maximum: maximum, top: top)))
        }
        func body(glassColoured: Bool, over share: Float) -> DarkBody? {
            let walls = faces.filter { glassColoured || !$0.isGlassColoured }, all = walls.reduce(0) { $0 + $1.area }
            var areas: [UInt32: Float] = [:]
            for face in walls where !face.isPainted { areas[face.colour, default: 0] += face.area }
            guard let most = areas.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }) else { return nil }
            let found = DarkBody(light: Map3DChristmasLivery.luminance(most.key), isGlassColoured: glassColoured)
            let like = walls.filter { !$0.isPainted && found.has(Map3DChristmasLivery.luminance($0.colour)) }
            let area = like.reduce(0) { $0 + $1.area }, high = like.reduce(0) { $0 + ($1.isHigh ? $1.area : 0) }
            return area > all * share && high > area * 0.08 && high < area * 0.8 ? found : nil
        }
        return (hasPanes ? body(glassColoured: true, over: 0.6) : nil) ?? body(glassColoured: false, over: 0.25)
    }

    /// The waist line's and the headmarks' triangles for a model's `vertices`.
    static func marks(of vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint, wear: Map3DChristmasLivery.Wear) -> [Map3DVertex] {
        var dresser = Dresser(vertices, minimum: minimum, maximum: maximum, top: wear.top, nose: wear.nose)
        dresser.addBelt(at: waist(of: vertices, minimum: minimum, maximum: maximum, top: wear.top), pitch: wear.far ? pitch * 4 : pitch)
        if !wear.far {
            for nose: Float in (wear.front ? [1] : []) + (wear.back ? [-1] : []) { dresser.addHeadmark(nose: nose) }
        }
        return dresser.out
    }

    /// The middle height of the waist line: under the side windows' lower
    /// edge (the height half their glass starts at or below); a car with
    /// no side windows, at half its walls.
    static func waist(of vertices: [Map3DVertex], minimum: Map3DPoint, maximum: Map3DPoint, top: Float) -> Float {
        let bottom = minimum.z + (maximum.z - minimum.z) * lowest
        var panes: [(low: Float, area: Float)] = []
        for first in stride(from: 0, to: vertices.count - 2, by: 3) where abs(vertices[first].ny) >= Map3DChristmasLivery.sideward {
            let a = vertices[first], b = vertices[first + 1], c = vertices[first + 2]
            guard [Map3DVertex.trainGlass, Map3DVertex.trainGlassLit].contains(a.layer) || Map3DTrainLights.isGlass(a.color) else { continue }
            let low = min(a.z, b.z, c.z)
            guard low > bottom + 0.3, low < top else { continue }
            panes.append((low, (b.position - a.position).cross(c.position - a.position).length / 2))
        }
        panes.sort { $0.low < $1.low }
        let half = panes.reduce(0) { $0 + $1.area } / 2
        var sum: Float = 0
        for pane in panes {
            sum += pane.area
            if sum >= half { return max(pane.low - beltUnder - belt / 2, bottom + belt) }
        }
        return (bottom + top) / 2
    }

    /// The headmark's 「祝」, its strokes from (x, y) to (x, y) in shares of
    /// its cream face's radius, x to the viewer's right and y up.
    static let strokes: [(Float, Float, Float, Float)] = [
        // 礻: the dot, the bar, the sweep, the stem and the short stroke.
        (-0.46, 0.66, -0.34, 0.5), (-0.68, 0.36, -0.14, 0.36), (-0.14, 0.36, -0.7, -0.16), (-0.4, 0.1, -0.4, -0.66), (-0.36, 0.02, -0.16, -0.16),
        // 口.
        (0.04, 0.6, 0.04, 0.04), (0.6, 0.6, 0.6, 0.04), (0.04, 0.55, 0.6, 0.55), (0.04, 0.09, 0.6, 0.09),
        // 儿.
        (0.2, 0.04, -0.06, -0.62), (0.44, 0.04, 0.44, -0.54), (0.44, -0.54, 0.72, -0.54), (0.7, -0.54, 0.7, -0.34),
    ]
    static let strokeWidth: Float = 0.12
}

extension Dresser {
    /// A gold line along both sides at the height `middle`, upright and just
    /// out of the wall; none where the wall draws in towards a nose.
    mutating func addBelt(at middle: Float, pitch: Float) {
        let half = Map3DOpeningLivery.belt / 2, from = low.x + 0.1, length = high.x - low.x - 0.2
        let count = max(2, Int((length / pitch).rounded(.up))), step = length / Float(count)
        for s: Float in [1, -1] {
            // The wall's farthest within the line's height at each corner;
            // the line stands out past it and both its neighbours, so no
            // pillar between two windows comes through.
            let walls = (0...count).map { at -> Float? in
                let x = from + step * Float(at)
                let found = [-half, 0, half].compactMap { side(x, middle + $0, s) }
                return found.max()
            }
            let line = walls.indices.map { at -> Float? in
                guard let own = walls[at] else { return nil }
                return max(own, at > 0 ? walls[at - 1] ?? own : own, at < count ? walls[at + 1] ?? own : own) + Map3DOpeningLivery.beltLift
            }
            var run: [Int] = []
            func corner(_ at: Int, _ y: Float, _ up: Float) -> Map3DPoint { Map3DPoint(from + step * Float(at), y * s, middle + up) }
            for at in 0...count + 1 {
                let y = at <= count ? line[at] : nil
                if let y, run.last.map({ abs((line[$0] ?? y) - y) < step * 0.12 }) ?? true {
                    run.append(at)
                    continue
                }
                if Float(run.count - 1) * step >= Map3DOpeningLivery.leastBelt {
                    for (a, b) in zip(run, run.dropFirst()) {
                        guard let ya = line[a], let yb = line[b] else { continue }
                        quad(corner(a, ya, -half), corner(b, yb, -half), corner(b, yb, half), corner(a, ya, half),
                             Map3DOpeningLivery.gold, outward: Map3DPoint(0, s, 0), plain: true)
                    }
                }
                run = y == nil ? [] : [at]
            }
        }
    }

    /// The round headmark on the front of the cab at `nose`, under its
    /// windscreen: a flat plate leaning as the front does there, just
    /// clear of it, a gold rim round a cream face with 「祝」 in red.
    mutating func addHeadmark(nose: Float) {
        let long = longNose(nose) != nil
        let screen = windscreen(nose: nose, span: Map3DOpeningLivery.mark)?.z ?? bottom + (top - bottom) * 0.6
        let glass = min(screen, lowGlass ?? screen) - 0.08
        func ahead(_ y: Float, _ z: Float) -> Float? { surface(axis: 0, sign: nose, y, z) }
        // No lower than the car's floor, no higher than the glass.
        let tall = top - low.z
        var floor = low.z + tall * (long ? 0.27 : 0.36)
        var radius = long ? Map3DOpeningLivery.noseMark : min(Map3DOpeningLivery.mark, half * 0.36)
        // A tram's windscreen reaches low: under it still, a smaller mark,
        // where no coupler stands out in front.
        let lowest = low.z + min(tall * 0.14, 0.5)
        var least = Map3DOpeningLivery.leastMark
        if !long, glass - floor < radius * 2, glass - lowest >= Map3DOpeningLivery.tramMark * 2 {
            let under = min(radius, (glass - lowest) / 2)
            if let top = ahead(0, glass), let front = ahead(0, glass - under), let foot = ahead(0, glass - under * 2), max(front, foot) - top < 0.35 {
                (floor, radius, least) = (glass - under * 2, under, Map3DOpeningLivery.tramMark)
            }
        }
        radius = min(radius, max((glass - floor) / 2, least))
        // Little room under a deep windscreen: over its lower edge.
        var height = max(glass - radius, floor + radius)
        if long {
            // Half way up the slope from the nose's tip to the glass.
            var tip = floor, foremost = -Float.infinity, z = floor
            while z <= glass {
                if let x = ahead(0, z), x >= foremost - 0.05 { (tip, foremost) = (z, max(x, foremost)) }
                z += 0.05
            }
            height = (tip + glass) / 2
        }
        guard let first = ahead(0, height) else { return }
        // How far the front goes back for each metre up, over the plate; on
        // a slope the plate is that much lower than wide.
        func slope(_ r: Float) -> Float {
            guard let over = ahead(0, height + r), let under = ahead(0, height - r) else { return 0 }
            return max(-0.2, min(4, (under - over) / (2 * r)))
        }
        var lean = slope(radius), cosine = 1 / (1 + lean * lean).squareRoot()
        lean = slope(radius * cosine)
        cosine = 1 / (1 + lean * lean).squareRoot()
        let middle = ahead(0, height) ?? first
        let normal = Map3DPoint(nose * cosine, 0, lean * cosine), up = Map3DPoint(-nose * lean * cosine, 0, cosine)
        let right = Map3DPoint(0, nose, 0)
        // Clear of the front everywhere behind it.
        var clear: Float = 0
        for step in 0..<12 {
            for share: Float in [0.5, 1] {
                let turn = Float(step) / 12 * 2 * .pi
                let p = up * (sin(turn) * radius * share) + right * (cos(turn) * radius * share)
                if let front = ahead(p.y, height + p.z) { clear = max(clear, (front - (middle + p.x * nose)) * cosine) }
            }
        }
        let centre = Map3DPoint(middle * nose, 0, height) + normal * (min(clear, 0.35) + 0.03)
        func at(_ x: Float, _ y: Float, _ lift: Float = 0) -> Map3DPoint { centre + right * x + up * y + normal * lift }
        let steps = Map3DOpeningLivery.markSteps, face = radius * 0.86, line = radius * 0.8
        for step in 0..<steps {
            let a = Float(step) / Float(steps) * 2 * .pi, b = Float(step + 1) / Float(steps) * 2 * .pi
            func rim(_ r: Float, _ t: Float) -> Map3DPoint { at(cos(t) * r, sin(t) * r) }
            quad(rim(face, a), rim(radius, a), rim(radius, b), rim(face, b), Map3DOpeningLivery.gold, outward: normal, plain: true)
            quad(rim(line, a), rim(face, a), rim(face, b), rim(line, b), Map3DOpeningLivery.navy, outward: normal, plain: true)
            tri(centre, rim(line, a), rim(line, b), Map3DOpeningLivery.cream, outward: normal, plain: true)
        }
        let width = Map3DOpeningLivery.strokeWidth * line / 2
        for (x0, y0, x1, y1) in Map3DOpeningLivery.strokes {
            let dx = (x1 - x0) * line, dy = (y1 - y0) * line, length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { continue }
            let ox = -dy / length * width, oy = dx / length * width
            let (ax, ay, bx, by) = (x0 * line, y0 * line, x1 * line, y1 * line)
            quad(at(ax + ox, ay + oy, 0.012), at(ax - ox, ay - oy, 0.012), at(bx - ox, by - oy, 0.012), at(bx + ox, by + oy, 0.012),
                 Map3DOpeningLivery.red, outward: normal, plain: true)
        }
    }
}
