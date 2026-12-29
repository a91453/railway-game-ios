import Foundation

// Decision 2368: where a train's lit destination signs sit, measured on each
// car's own model: across the top of its windscreen, lying back as far as the
// glass does, and at the top of a side window by a door. No sign hangs on a
// plane all trains share (decision 2352 took that one away), and no model
// changes: the signs are laid over them (``Map3DTrainBoardDrawing``).

/// A sign on a car, in the car's own metres: x its front, y its left, z up,
/// the rail at 0.
public struct Map3DTrainBoardAnchor: Hashable, Sendable {
    /// Which face of the car it is on.
    public enum Place: String, CaseIterable, Sendable { case front, back, left, right }

    public let place: Place
    /// The middle of its lit face.
    public let centre: Map3DPoint
    /// To the right of someone reading it, up along it, and out of it: each
    /// one metre long, `right` × `up` = `normal`.
    public let right: Map3DPoint
    public let up: Map3DPoint
    public let normal: Map3DPoint
    public let width: Float
    public let height: Float
    /// How far its face stands off the glass's mean plane, metres: a flat
    /// sign clears a curved windscreen by its bulge, so its ends stand off
    /// the glass by about this much and want a side of this depth.
    public let depth: Float

    /// Its four corners: top left, top right, bottom right, bottom left, as
    /// read.
    public var corners: [Map3DPoint] {
        let across = right * (width / 2), rise = up * (height / 2)
        return [centre - across + rise, centre + across + rise, centre + across - rise, centre - across - rise]
    }

    /// How far it lies back from upright, in degrees, on its car (not once
    /// ``placed(by:)`` in the scene, whose y is up).
    public var tilt: Float { atan2f(normal.z, (normal.x * normal.x + normal.y * normal.y).squareRoot()) * 180 / .pi }

    /// It on a car drawn with `transform` (``Map3DInstance/transform``), in
    /// the scene's metres; `nil` for a transform that is none.
    public func placed(by t: [Float]) -> Map3DTrainBoardAnchor? {
        guard t.count == 16 else { return nil }
        func turned(_ v: Map3DPoint) -> Map3DPoint {
            Map3DPoint(t[0] * v.x + t[4] * v.y + t[8] * v.z, t[1] * v.x + t[5] * v.y + t[9] * v.z, t[2] * v.x + t[6] * v.y + t[10] * v.z)
        }
        // A car drawn a little longer or shorter than its model takes its
        // signs with it.
        let across = turned(right), rise = turned(up)
        guard let right = across.normalized, let normal = across.cross(rise).normalized else { return nil }
        return Map3DTrainBoardAnchor(place: place, centre: turned(centre) + Map3DPoint(t[12], t[13], t[14]), right: right,
                                     up: normal.cross(right), normal: normal, width: width * across.length, height: height * rise.length, depth: depth)
    }
}

/// What signs a train has.
public struct Map3DTrainBoardRule: Equatable, Sendable {
    public enum Front: Sendable { case on, off }
    public enum Side: Sendable { case everyCar, cabCarsOnly, off }
    public enum Colour: Sendable { case amber, fullColour }

    public var front = Front.on
    public var side = Side.everyCar
    public var colour = Colour.amber
    /// Signs given by hand in place of the measured, by the car's unit
    /// (`head`, `car`; ``Map3DTrainSet/unit(of:)``), for a car whose measure
    /// is not right.
    public var overrides: [String: [Map3DTrainBoardAnchor]] = [:]

    public init(front: Front = .on, side: Side = .everyCar, colour: Colour = .amber, overrides: [String: [Map3DTrainBoardAnchor]] = [:]) {
        self.front = front
        self.side = side
        self.colour = colour
        self.overrides = overrides
    }
}

public enum Map3DTrainBoardAnchors {
    /// The strip of the windscreen a front sign is laid on, down from its
    /// top edge.
    static let strip: Float = 0.30
    static let frontWidth: Float = 1.40
    static let frontHeight: Float = 0.22
    /// Of the strip's width.
    static let frontShare: Float = 0.70
    static let sideWidth: Float = 0.90
    static let sideHeight: Float = 0.18
    /// From a door's frame to the near end of a side sign, and from the top
    /// of the windows down to its middle.
    static let fromDoor: Float = 0.30
    static let underTop: Float = 0.15
    /// How far a sign's face is off what is behind it.
    static let standOff: Float = 0.006
    /// How far behind the nose a windscreen may begin.
    static let cab: Float = 3.5

    /// A sign whose strip has something standing out of it (a head lamp, a
    /// post) by more than this over the rest is laid lower on the
    /// glass, up to ``lowest`` down, then made narrower.
    static let uneven: Float = 0.08
    static let lowest: Float = 0.65
    /// Nor does it cover a lamp: it keeps this far from each.
    static let fromLamp: Float = 0.03
    /// A front sign is not made narrower than this, or narrower than
    /// ``roomy`` while lower down there is more room.
    static let narrowest: Float = 0.60
    static let roomy: Float = 0.80
    /// Nor does it stand further than this off the glass: a windscreen that
    /// deep in the nose has none.
    static let deepest: Float = 0.25

    /// The trains whose signs are not the usual ones, by their set's key
    /// (``Map3DTrainSet/key``; the far set is the near one's).
    ///
    /// The High Speed Rail's 700T has its signs by the doors alone (the
    /// other long noses measure to none by themselves), and a locomotive and
    /// the end door of a hauled train's last coach have none. Which trains'
    /// signs show every colour is not told from a photograph yet, so all are
    /// amber.
    public static let rules: [String: Map3DTrainBoardRule] = {
        var rules: [String: Map3DTrainBoardRule] = ["highSpeed": Map3DTrainBoardRule(front: .off)]
        for key in hauled { rules[key] = Map3DTrainBoardRule(front: .off) }
        // The control car at the other end has its own.
        for key in ["finlandIntercity", "finlandIntercitySr3"] { rules[key] = Map3DTrainBoardRule(overrides: ["head": []]) }
        return rules
    }()
    static let hauled = ["E200CK", "E500CK", "R100CK", "R200CK", "BLUE", "MINGRI", "STAR", "SUMMER", "STEAM", "ALISHAN", "pushPull", "pushPullE1000",
                         "finlandNight", "finlandNightSr3"]

    public static func rule(ofSet key: String) -> Map3DTrainBoardRule {
        rules[key] ?? rules[key.hasSuffix("Far") ? String(key.dropLast(3)) : key] ?? Map3DTrainBoardRule()
    }

    /// The signs of every car of the set `key`, by its model's name in the
    /// pack; empty for a set that is none. The cars are made anew for it (the
    /// app lets go of the pack's vertices once drawn), so not on the main
    /// thread.
    public static func anchors(ofSet key: String) -> [String: [Map3DTrainBoardAnchor]] {
        guard let set = Map3DTrainSet.byKey[key] else { return [:] }
        let rule = rule(ofSet: key)
        return set.models().reduce(into: [:]) { signs, model in
            guard let unit = set.unit(of: model.name) else { return }
            signs[model.name] = anchors(of: Map3DTrainMaterial.marked(model), unit: unit, doors: Map3DTrainDoors.definitions[model.name] ?? [], rule: rule)
        }
    }

    /// The signs of the car `model`, its set's `unit`, as `rule` says.
    static func anchors(of model: Map3DModelPack.Model, unit: String, doors: [Map3DCarDoor], rule: Map3DTrainBoardRule) -> [Map3DTrainBoardAnchor] {
        if let own = rule.overrides[unit] { return own }
        var signs: [Map3DTrainBoardAnchor] = []
        let isHead = unit == "head" || unit == "single", isTail = unit == "tail" || unit == "single"
        if rule.front == .on {
            if isHead, let sign = end(of: model, .front) { signs.append(sign) }
            if isTail, let sign = end(of: model, .back) { signs.append(sign) }
        }
        if rule.side == .everyCar || (rule.side == .cabCarsOnly && (isHead || isTail)) {
            signs += [Map3DTrainBoardAnchor.Place.left, .right].compactMap { side(of: model, $0, doors: doors) }
        }
        return signs
    }

    // MARK: - Measuring

    /// A triangle of a car, by its corners.
    private struct Face {
        let a: Map3DPoint, b: Map3DPoint, c: Map3DPoint
        /// Twice its area long, the way it faces.
        let weight: Map3DPoint
        /// A window's, lit at night.
        let isWindow: Bool
        /// Or a pane of the same colour: a cab's glass that stays dark at
        /// night is not always marked as glass (``Map3DVertex/trainGlass``).
        let isGlass: Bool
        /// A head or tail lamp's (``Map3DTrainLights/isLamp(_:ownLamps:)``).
        let isLamp: Bool
    }

    /// Every triangle of `model` with an area, turned half round for
    /// `turned`: a tail's cab is then ahead too.
    private static func faces(of model: Map3DModelPack.Model, turned: Bool) -> [Face] {
        let vertices = model.vertices, way: Float = turned ? -1 : 1, ownLamps = Map3DTrainLights.marksOwnLamps(model.name)
        func isWindow(_ v: Map3DVertex) -> Bool { v.layer == Map3DVertex.trainGlass || v.layer == Map3DVertex.trainGlassLit }
        let glass = Set(vertices.lazy.filter(isWindow).map(\.color))
        func point(_ v: Map3DVertex) -> Map3DPoint { Map3DPoint(v.x * way, v.y * way, v.z) }
        return stride(from: 0, to: vertices.count - 2, by: 3).compactMap { first in
            let a = point(vertices[first]), b = point(vertices[first + 1]), c = point(vertices[first + 2])
            let across = (b - a).cross(c - a)
            guard across.length > 1e-7 else { return nil }
            // The recipes' own cars do not all wind their corners outward:
            // the way it faces is its normal's.
            let own = Map3DTrainNormals.faceNormal(vertices, first), facing = Map3DPoint(own.x * way, own.y * way, own.z)
            return Face(a: a, b: b, c: c, weight: across.dot(facing) < 0 ? -across : across, isWindow: isWindow(vertices[first]),
                        isGlass: glass.contains(vertices[first].color), isLamp: Map3DTrainLights.isLamp(vertices[first], ownLamps: ownLamps))
        }
    }

    /// The part of a polygon where `inside` is 0 or more.
    private static func clipped(_ corners: [Map3DPoint], _ inside: (Map3DPoint) -> Float) -> [Map3DPoint] {
        var kept: [Map3DPoint] = []
        for (index, a) in corners.enumerated() {
            let b = corners[(index + 1) % corners.count], here = inside(a), there = inside(b)
            if here >= 0 { kept.append(a) }
            if (here >= 0) != (there >= 0) { kept.append(a + (b - a) * (here / (here - there))) }
        }
        return kept
    }

    /// The mean plane of the glass of `faces` between two heights: its middle,
    /// the way it faces, both weighed by area, and the glass's reach across.
    private static func plane(of faces: [Face], from low: Float, to high: Float) -> (middle: Map3DPoint, normal: Map3DPoint, across: ClosedRange<Float>)? {
        var area: Float = 0, middle = Map3DPoint.zero, normal = Map3DPoint.zero, least = Float.infinity, most = -Float.infinity
        for face in faces {
            let part = clipped(clipped([face.a, face.b, face.c]) { $0.z - low }) { high - $0.z }
            guard part.count >= 3 else { continue }
            for index in 1..<part.count - 1 {
                let size = (part[index] - part[0]).cross(part[index + 1] - part[0]).length / 2
                area += size
                middle = middle + (part[0] + part[index] + part[index + 1]) * (size / 3)
                normal = normal + face.weight * (size / face.weight.length)
            }
            least = min(least, part.map(\.y).min()!)
            most = max(most, part.map(\.y).max()!)
        }
        guard area > 1e-4, let facing = normal.normalized else { return nil }
        return (middle * (1 / area), facing, least...most)
    }

    /// How far out of the plane through `middle` the car is behind a sign:
    /// `most` where it stands out furthest anywhere behind it (a wiper is
    /// thinner than any few places would find), `usual` the middle one of
    /// nine places along it by five up it. `nil` with little behind it.
    private static func skin(of faces: [Face], middle: Map3DPoint, right: Map3DPoint, up: Map3DPoint, normal: Map3DPoint,
                             width: Float, height: Float) -> (most: Float, usual: Float)? {
        // Each corner by the sign's own axes: along, up, out.
        let near = faces.compactMap { face -> [Map3DPoint]? in
            let own = [face.a, face.b, face.c].map { corner -> Map3DPoint in
                let from = corner - middle
                return Map3DPoint(from.dot(right), from.dot(up), from.dot(normal))
            }
            guard own.contains(where: { $0.x <= width / 2 }), own.contains(where: { $0.x >= -width / 2 }), own.contains(where: { $0.y <= height / 2 }),
                  own.contains(where: { $0.y >= -height / 2 }), own.contains(where: { $0.z > -0.5 }), own.contains(where: { $0.z < 1 }) else { return nil }
            return own
        }
        var found: [Float] = []
        for row in 0..<5 {
            for column in 0..<9 {
                let x = width * (Float(column) / 8 - 0.5), y = height * (Float(row) / 4 - 0.5)
                var out = -Float.infinity
                for corners in near {
                    let a = corners[0], b = corners[1], c = corners[2]
                    let turn = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
                    guard abs(turn) > 1e-9 else { continue }
                    let u = ((x - a.x) * (c.y - a.y) - (c.x - a.x) * (y - a.y)) / turn
                    let v = ((b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)) / turn
                    guard u >= -1e-4, v >= -1e-4, u + v <= 1 + 1e-4 else { continue }
                    out = max(out, a.z + (b.z - a.z) * u + (c.z - a.z) * v)
                }
                if out > -0.5 { found.append(out) }
            }
        }
        guard found.count >= 30 else { return nil }
        found.sort()
        var most = found[found.count - 1]
        for corners in near where corners.contains(where: { $0.z > most }) {
            let part = clipped(clipped(clipped(clipped(corners) { width / 2 - $0.x }) { $0.x + width / 2 }) { height / 2 - $0.y }) { $0.y + height / 2 }
            most = max(most, part.map(\.z).max() ?? most)
        }
        return (most, found[found.count / 2])
    }

    /// Whether a sign over `middle` would lie over one of `lamps`, or nearer
    /// one than ``fromLamp`` (decision 2375).
    private static func covers(_ lamps: [Face], middle: Map3DPoint, right: Map3DPoint, up: Map3DPoint, width: Float, height: Float) -> Bool {
        let across = width / 2 + fromLamp, rise = height / 2 + fromLamp
        return lamps.contains { lamp in
            let own = [lamp.a, lamp.b, lamp.c].map { Map3DPoint(($0 - middle).dot(right), ($0 - middle).dot(up), 0) }
            return clipped(clipped(clipped(clipped(own) { across - $0.x }) { $0.x + across }) { rise - $0.y }) { $0.y + rise }.count >= 3
        }
    }

    /// The sign over the windscreen at `model`'s front (or, for `.back`, its
    /// tail's): the glass within ``cab`` of the nose that faces ahead, the
    /// strip along its top, and lower where that is too narrow or not clear.
    /// `nil` where there is no such glass (a long nose's windscreen is
    /// further back) or no clear place on it.
    static func end(of model: Map3DModelPack.Model, _ place: Map3DTrainBoardAnchor.Place) -> Map3DTrainBoardAnchor? {
        let turned = place == .back, all = faces(of: model, turned: turned)
        let nose = turned ? -model.minimum.x : model.maximum.x
        let screen = all.filter { $0.isGlass && max($0.a.x, $0.b.x, $0.c.x) >= nose - cab && $0.weight.x > 0.25 * $0.weight.length }
        guard let top = screen.map({ max($0.a.z, $0.b.z, $0.c.z) }).max(), let low = screen.map({ min($0.a.z, $0.b.z, $0.c.z) }).min() else { return nil }
        var strips: [(middle: Map3DPoint, normal: Map3DPoint, width: Float)] = []
        for step in 0...Int((lowest / 0.05).rounded()) {
            let high = top - 0.05 * Float(step)
            guard step == 0 || high - strip >= low, let plane = plane(of: screen, from: high - strip, to: high),
                  let normal = Map3DPoint(plane.normal.x, 0, plane.normal.z).normalized else { continue }
            strips.append((Map3DPoint(plane.middle.x, 0, plane.middle.z), normal, min(frontWidth, frontShare * (plane.across.upperBound - plane.across.lowerBound))))
        }
        let ahead = all.filter { max($0.a.x, $0.b.x, $0.c.x) > nose - cab - 2.5 }, right = Map3DPoint(0, 1, 0)
        let lamps = ahead.filter { $0.isLamp && $0.weight.x > 0 }
        for share: Float in [1, 0.75, 0.5] {
            for strip in strips {
                let width = strip.width * share
                guard width >= (share == 1 ? roomy : narrowest) else { continue }
                let up = strip.normal.cross(right)
                guard let skin = skin(of: ahead, middle: strip.middle, right: right, up: up, normal: strip.normal, width: width, height: frontHeight),
                      skin.most - skin.usual <= uneven, skin.most <= deepest,
                      !covers(lamps, middle: strip.middle, right: right, up: up, width: width, height: frontHeight) else { continue }
                let centre = strip.middle + strip.normal * (skin.most + standOff), way: Float = turned ? -1 : 1
                // Nor before the nose, where decision 2352's plane was, but
                // for the little that lets it lie over a flat one.
                guard centre.x + abs(up.x) * frontHeight / 2 <= nose + 0.02 else { continue }
                func back(_ p: Map3DPoint) -> Map3DPoint { Map3DPoint(p.x * way, p.y * way, p.z) }
                return Map3DTrainBoardAnchor(place: place, centre: back(centre), right: back(right), up: back(up), normal: back(strip.normal),
                                             width: width, height: frontHeight, depth: max(0, skin.most) + standOff)
            }
        }
        return nil
    }

    /// The sign on `model`'s side, by the door nearest the car's middle, on
    /// the side of it with more room, at the top of the windows (a double
    /// decker's upper ones). `nil` for a car whose doors are not known, with
    /// no window on that side or no room by the door.
    static func side(of model: Map3DModelPack.Model, _ place: Map3DTrainBoardAnchor.Place, doors: [Map3DCarDoor]) -> Map3DTrainBoardAnchor? {
        let out: Float = place == .left ? 1 : -1
        let own = doors.filter { !$0.crew && ($0.side == 0 || $0.side == out) }.map(\.x).sorted { $0.lowerBound < $1.lowerBound }
        guard let nearest = own.indices.min(by: { abs(own[$0].lowerBound + own[$0].upperBound) < abs(own[$1].lowerBound + own[$1].upperBound) }) else { return nil }
        let door = own[nearest]
        let behind = nearest > 0 ? own[nearest - 1].upperBound : model.minimum.x
        let ahead = nearest + 1 < own.count ? own[nearest + 1].lowerBound : model.maximum.x
        let isAhead = ahead - door.upperBound >= door.lowerBound - behind
        guard max(ahead - door.upperBound, door.lowerBound - behind) >= fromDoor + sideWidth else { return nil }
        let x = isAhead ? door.upperBound + fromDoor + sideWidth / 2 : door.lowerBound - fromDoor - sideWidth / 2
        // The wall as if it were ahead: x to the reader's right.
        let all = faces(of: model, turned: false)
        /// How far along the car from the sign to `face`.
        func away(_ face: Face) -> Float {
            max(min(face.a.x, face.b.x, face.c.x) - x, x - max(face.a.x, face.b.x, face.c.x)) - sideWidth / 2
        }
        let panes = all.filter { face in
            face.isWindow && face.weight.y * out > 0.5 * face.weight.length
                && !doors.contains { ($0.side == 0 || $0.side == out) && $0.x.contains((face.a.x + face.b.x + face.c.x) / 3) }
        }
        // The nearest windows: a cab's side glass further along reaches
        // another height.
        let nearestAway = max(0, panes.map(away).min() ?? 0)
        let windows = panes.filter { away($0) <= nearestAway + 0.5 }
        guard let top = windows.map({ max($0.a.z, $0.b.z, $0.c.z) }).max(),
              let plane = plane(of: windows, from: top - underTop - sideHeight / 2, to: top - underTop + sideHeight / 2),
              let normal = Map3DPoint(0, plane.normal.y, plane.normal.z).normalized else { return nil }
        let right = Map3DPoint(-out, 0, 0), up = normal.cross(right)
        let z = top - underTop, middle = Map3DPoint(x, plane.middle.y - (z - plane.middle.z) * normal.z / normal.y, z)
        guard let skin = skin(of: all, middle: middle, right: right, up: up, normal: normal, width: sideWidth, height: sideHeight),
              skin.most <= deepest else { return nil }
        return Map3DTrainBoardAnchor(place: place, centre: middle + normal * (skin.most + standOff), right: right, up: up, normal: normal,
                                     width: sideWidth, height: sideHeight, depth: max(0, skin.most) + standOff)
    }
}
