import Foundation

// Decision 2368: where a train's lit destination signs sit, measured on each
// car's own model: across the top of its windscreen, lying back as far as the
// glass does, and on the side by a door. No sign hangs on a plane all trains
// share (decision 2352 took that one away), and no model changes: the signs
// are laid over them (``Map3DTrainBoardDrawing``).
//
// Decision 2387: a side sign goes into the dark panel a car's model already
// has for it, or else over the windows or between a door and a window, and
// never over a passenger window; streamlined and long-nosed trains have no
// sign in front.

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
    /// From a door's frame to the near end of a side sign over the windows
    /// (the first place looked at), and from the top of the windows down to
    /// the middle of one between a door and a window.
    static let fromDoor: Float = 0.30
    static let underTop: Float = 0.15

    /// Decision 2387: a dark panel on a car's side that a sign is set into:
    /// at most this light (0 black, 1 white), and this much darker than the
    /// wall round it; this wide, this high and at least this many times as
    /// wide as high; its middle no further than ``boxReach`` from a
    /// passenger door.
    static let boxDarkest: Float = 0.25
    static let boxContrast: Float = 0.20
    static let boxWidths: ClosedRange<Float> = 0.30...1.40
    static let boxHeights: ClosedRange<Float> = 0.08...0.32
    static let boxAspect: Float = 1.8
    static let boxReach: Float = 3.0
    /// How high above the windows' top a side sign's own dark panel may begin
    /// (roof air-conditioning vents sit higher and further in).
    static let boxOver: Float = 0.45
    /// How far inboard of the passenger windows a side wall face may lie.
    static let wallDepth: Float = 0.25
    /// How far past the car's own half-width or roof a side sign's corners may
    /// stand (inside the 2 cm gauge margin).
    static let maxProtrude: Float = 0.019
    /// A sign in it is this much narrower and lower than it.
    static let boxInset: (width: Float, height: Float) = (0.04, 0.025)
    /// A side sign's sizes.
    static let sideWidths: ClosedRange<Float> = 0.36...1.20
    static let sideHeights: ClosedRange<Float> = 0.12...0.24
    /// The sizes a sign over the windows is tried at, largest first.
    static let overSizes: [(width: Float, height: Float)] = [(0.90, 0.18), (0.75, 0.18), (0.90, 0.15), (0.75, 0.15), (0.60, 0.15), (0.55, 0.12)]
    /// From the windows' top to the foot of a sign over them.
    static let overWindows: Float = 0.04
    /// How far along from a door a sign over the windows is looked for, in
    /// steps of ``doorStep``.
    static let doorReach: Float = 2.5
    static let doorStep: Float = 0.25
    /// Between a sign beside the windows and a door or a window, and the
    /// widths it may have.
    static let clearance: Float = 0.03
    static let pillarWidths: ClosedRange<Float> = 0.45...0.90
    /// No side sign is nearer a passenger window than this, looked at
    /// straight on.
    static let fromWindow: Float = 0.005
    /// A side sign lies back no more than 20° (the cosine) and never leans
    /// downward more than 1° (the sine).
    static let upright: Float = 0.94
    static let downTilt: Float = -0.017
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
    /// Decision 2387: the streamlined and long-nosed trains have their signs
    /// by the doors alone (``noFront``), as a locomotive and the end door of
    /// a hauled train's last coach have none; the trains whose real signs
    /// show every colour are ``fullColour``, the rest amber.
    public static let rules: [String: Map3DTrainBoardRule] = {
        var rules: [String: Map3DTrainBoardRule] = [:]
        for key in noFront + hauled { rules[key] = Map3DTrainBoardRule(front: .off) }
        // The control car at the other end has its own.
        for key in ["finlandIntercity", "finlandIntercitySr3"] { rules[key] = Map3DTrainBoardRule(overrides: ["head": []]) }
        for key in fullColour { rules[key, default: Map3DTrainBoardRule()].colour = .fullColour }
        return rules
    }()
    static let hauled = ["E200CK", "E500CK", "R100CK", "R200CK", "BLUE", "MINGRI", "STAR", "SUMMER", "STEAM", "ALISHAN", "alishanEvi", "pushPull", "pushPullE1000",
                         "finlandNight", "finlandNightSr3"]
    /// Decision 2387: no sign in front. The high-speed trains, whose nose
    /// has none; Taiwan's streamlined expresses and the EMU100, whose real
    /// signs are on their sides (a strip across the windscreen or the black
    /// mask of a nose is not theirs); Kansai's, Kyushu's and Chubu's
    /// streamlined and sightseeing expresses; and the Disneyland Resort
    /// line's trains.
    static let noFront = ["highSpeed", "n700s", "n700a", "n700st", "series700", "shinkansen500", "kyushuN700", "kyushu800", "n700sKamome",
                          "emu3000", "taroko", "puyuma", "EMU100",
                          "jrWest271", "jrWest281", "nankai50000", "nankai12000", "kintetsu80000", "kyushu885", "kyushu883", "kyushu787", "kyushu783",
                          "meitetsu2000", "kyushuAsoboy", "kyushuYufuinNoMori", "kyushuTamatebako", "kyushuKawasemiYamasemi",
                          "mtrDisneylandLine"]
    /// Decision 2387: the trains whose real signs are full-colour LEDs.
    static let fullColour = ["emu3000", "emu900", "highSpeed", "jrWest225", "jrWest323", "jrWest271", "shinkansen500", "n700a", "n700s", "kyushuN700",
                             "n700sKamome", "kyushu305", "fukuokaAirportLine", "kyotoSubway20", "hankyu1000", "keihan13000", "keihan3000", "hanshin5700",
                             "kintetsu80000", "kitaOsaka9000", "nankai50000"]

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
        /// How light its colour is, 0 black to 1 white.
        let light: Float
        let least: Map3DPoint, most: Map3DPoint

        init(a: Map3DPoint, b: Map3DPoint, c: Map3DPoint, weight: Map3DPoint, isWindow: Bool, isGlass: Bool, isLamp: Bool, light: Float) {
            self.a = a
            self.b = b
            self.c = c
            self.weight = weight
            self.isWindow = isWindow
            self.isGlass = isGlass
            self.isLamp = isLamp
            self.light = light
            least = Map3DPoint(min(a.x, b.x, c.x), min(a.y, b.y, c.y), min(a.z, b.z, c.z))
            most = Map3DPoint(max(a.x, b.x, c.x), max(a.y, b.y, c.y), max(a.z, b.z, c.z))
        }
    }

    /// How light `colour` (``Map3DColor/rgb(_:)-(UInt32)``) is, 0 to 1.
    static func light(_ colour: UInt32) -> Float {
        (0.299 * Float(colour & 0xFF) + 0.587 * Float(colour >> 8 & 0xFF) + 0.114 * Float(colour >> 16 & 0xFF)) / 255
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
                        isGlass: glass.contains(vertices[first].color), isLamp: Map3DTrainLights.isLamp(vertices[first], ownLamps: ownLamps),
                        light: light(vertices[first].color))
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
    /// one than `margin`, looked at straight on (decision 2375; decision
    /// 2387 for the windows).
    private static func covers(_ lamps: [Face], middle: Map3DPoint, right: Map3DPoint, up: Map3DPoint, width: Float, height: Float,
                               margin: Float = fromLamp) -> Bool {
        let across = width / 2 + margin, rise = height / 2 + margin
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

    /// Decision 2387: the sign on `model`'s side, by a passenger door near
    /// the car's middle: in the dark panel the model has for it where it has
    /// one (``Wall/inBox()``); else on the wall over the windows
    /// (``Wall/overWindows()``); else between a door and the nearest window
    /// (``Wall/besideWindows()``). Never over a passenger window or a door:
    /// `nil` for a car whose doors are not known, with no window on that side
    /// or with no clear place.
    static func side(of model: Map3DModelPack.Model, _ place: Map3DTrainBoardAnchor.Place, doors: [Map3DCarDoor]) -> Map3DTrainBoardAnchor? {
        let out: Float = place == .left ? 1 : -1
        let here = doors.filter { $0.side == 0 || $0.side == out }.map(\.x)
        let own = doors.filter { !$0.crew && ($0.side == 0 || $0.side == out) }.map(\.x)
        guard !own.isEmpty, model.minimum.x < model.maximum.x else { return nil }
        let all = faces(of: model, turned: false)
        let onSide = all.filter { $0.weight.y * out > 0.5 * $0.weight.length && ($0.a.y + $0.b.y + $0.c.y) / 3 * out > 0 }
        let panes = onSide.filter { face in face.isWindow && !here.contains { $0.contains((face.a.x + face.b.x + face.c.x) / 3) } }
        guard let sideY = panes.map({ ($0.a.y + $0.b.y + $0.c.y) / 3 * out }).max() else { return nil }
        let wall = onSide.filter { ($0.a.y + $0.b.y + $0.c.y) / 3 * out >= sideY - wallDepth }
        let side = Wall(place: place, out: out, all: all, wall: wall, panes: panes, doors: here, own: own, length: model.minimum.x...model.maximum.x)
        return side.inBox() ?? side.overWindows() ?? side.besideWindows()
    }

    /// The passenger windows of `model`'s side `place` that are not a door's
    /// (decision 2387): what no side sign may lie over. Each by its corners.
    static func passengerWindows(of model: Map3DModelPack.Model, _ place: Map3DTrainBoardAnchor.Place, doors: [Map3DCarDoor]) -> [[Map3DPoint]] {
        let out: Float = place == .left ? 1 : -1
        let here = doors.filter { $0.side == 0 || $0.side == out }.map(\.x)
        return faces(of: model, turned: false).filter { face in
            face.isWindow && face.weight.y * out > 0.5 * face.weight.length && (face.a.y + face.b.y + face.c.y) / 3 * out > 0
                && !here.contains { $0.contains((face.a.x + face.b.x + face.c.x) / 3) }
        }.map { [$0.a, $0.b, $0.c] }
    }

    /// One side of a car, as its sign is looked for (decision 2387).
    private struct Wall {
        typealias Anchors = Map3DTrainBoardAnchors
        let place: Map3DTrainBoardAnchor.Place
        /// 1 for the left side, -1 the right.
        let out: Float
        /// The car's triangles, those that face out of this side, and its
        /// passenger windows there.
        let all: [Face], wall: [Face], panes: [Face]
        /// Its doors on this side, and the passengers' of them.
        let doors: [ClosedRange<Float>], own: [ClosedRange<Float>]
        let length: ClosedRange<Float>
        /// The windows' reach along the car, those that meet run together,
        /// each with its top.
        let windows: [(x: ClosedRange<Float>, top: Float)]
        /// The passenger doors, the nearest the car's middle first.
        let byMiddle: [ClosedRange<Float>]
        /// The wall a sign beside or over the windows lies on: nearly upright,
        /// and not a window or of a window's colour.
        let flat: [Face]
        /// How far out and up the car's own vertices reach on this side.
        let mostOut: Float, mostZ: Float

        init(place: Map3DTrainBoardAnchor.Place, out: Float, all: [Face], wall: [Face], panes: [Face], doors: [ClosedRange<Float>], own: [ClosedRange<Float>],
             length: ClosedRange<Float>) {
            self.place = place
            self.out = out
            self.all = all
            self.wall = wall
            self.panes = panes
            self.doors = doors
            self.own = own
            self.length = length
            var windows: [(x: ClosedRange<Float>, top: Float)] = []
            for pane in panes.sorted(by: { ($0.least.x, $0.most.x) < ($1.least.x, $1.most.x) }) {
                if let last = windows.last, pane.least.x <= last.x.upperBound + 0.01 {
                    windows[windows.count - 1] = (last.x.lowerBound...max(last.x.upperBound, pane.most.x), max(last.top, pane.most.z))
                } else {
                    windows.append((pane.least.x...pane.most.x, pane.most.z))
                }
            }
            self.windows = windows
            let middle = (length.lowerBound + length.upperBound) / 2
            byMiddle = own.sorted { (abs(($0.lowerBound + $0.upperBound) / 2 - middle), $0.lowerBound) < (abs(($1.lowerBound + $1.upperBound) / 2 - middle), $1.lowerBound) }
            flat = wall.filter { !$0.isWindow && !$0.isGlass && $0.weight.y * out > 0.9 * $0.weight.length }
            mostOut = all.map { out > 0 ? $0.most.y : -$0.least.y }.max() ?? 0
            mostZ = all.map(\.most.z).max() ?? 0
        }

        /// How far `reach` is from the nearest passenger door, 0 over one.
        func fromDoor(_ reach: ClosedRange<Float>) -> Float {
            own.map { max(0, $0.lowerBound - reach.upperBound, reach.lowerBound - $0.upperBound) }.min() ?? .infinity
        }

        /// The top of the windows by `reach`: the highest of those within
        /// half a metre of it, or else the nearest's.
        func top(by reach: ClosedRange<Float>) -> Float? {
            func gap(_ window: (x: ClosedRange<Float>, top: Float)) -> Float {
                max(0, window.x.lowerBound - reach.upperBound, reach.lowerBound - window.x.upperBound)
            }
            if let top = windows.filter({ gap($0) <= 0.5 }).map(\.top).max() { return top }
            return windows.min { gap($0) < gap($1) }?.top
        }

        /// Which way along from `door` to look first: to the side of it with
        /// more room.
        func ways(from door: ClosedRange<Float>) -> [Float] {
            let after = own.filter { $0.lowerBound > door.upperBound }.map(\.lowerBound).min() ?? length.upperBound
            let before = own.filter { $0.upperBound < door.lowerBound }.map(\.upperBound).max() ?? length.lowerBound
            return after - door.upperBound >= door.lowerBound - before ? [1, -1] : [-1, 1]
        }

        /// The lightness of the wall's paint at `x`, `z`: of the outermost of
        /// it there that is not glass.
        func light(at x: Float, _ z: Float) -> Float? {
            var best: (out: Float, light: Float)?
            for face in wall where !face.isWindow && !face.isGlass && face.least.x <= x && x <= face.most.x && face.least.z <= z && z <= face.most.z {
                let a = face.a, b = face.b, c = face.c
                let turn = (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
                guard abs(turn) > 1e-9 else { continue }
                let u = ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / turn
                let v = ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / turn
                guard u >= -1e-4, v >= -1e-4, u + v <= 1 + 1e-4 else { continue }
                let y = (a.y + (b.y - a.y) * u + (c.y - a.y) * v) * out
                if best.map({ y > $0.out }) ?? true { best = (y, face.light) }
            }
            return best?.light
        }

        /// A sign `width` by `height` about `x`, `z`, lying on the mean plane
        /// of `faces` there: on the car, clear of every door and passenger
        /// window, on a wall flat enough behind it. `nil` where it is not.
        func placed(x: Float, z: Float, width: Float, height: Float, on faces: [Face]) -> Map3DTrainBoardAnchor? {
            let reach = x - width / 2...x + width / 2, inside = Anchors.clearance - 1e-3
            guard reach.lowerBound >= length.lowerBound, reach.upperBound <= length.upperBound,
                  !doors.contains(where: { $0.lowerBound - inside < reach.upperBound && reach.lowerBound < $0.upperBound + inside }),
                  let plane = Anchors.plane(of: faces, from: z - height / 2, to: z + height / 2),
                  let normal = Map3DPoint(0, plane.normal.y, plane.normal.z).normalized,
                  normal.y * out >= Anchors.upright, normal.z >= Anchors.downTilt else { return nil }
            let right = Map3DPoint(-out, 0, 0), up = normal.cross(right)
            let middle = Map3DPoint(x, plane.middle.y - (z - plane.middle.z) * normal.z / normal.y, z)
            let near = all.filter { $0.most.x >= reach.lowerBound - 0.5 && $0.least.x <= reach.upperBound + 0.5 }
            guard let skin = Anchors.skin(of: near, middle: middle, right: right, up: up, normal: normal, width: width, height: height),
                  skin.most <= Anchors.deepest, skin.most - skin.usual <= Anchors.uneven,
                  !Anchors.covers(panes, middle: middle, right: right, up: up, width: width, height: height, margin: Anchors.fromWindow) else { return nil }
            let sign = Map3DTrainBoardAnchor(place: place, centre: middle + normal * (skin.most + Anchors.standOff), right: right, up: up, normal: normal,
                                             width: width, height: height, depth: max(0, skin.most) + Anchors.standOff)
            guard sign.corners.allSatisfy({ $0.y * out <= mostOut + Anchors.maxProtrude && $0.z <= mostZ + Anchors.maxProtrude && $0.z > 1.2 }) else { return nil }
            return sign
        }

        /// In the dark panel the car's model has on this side for its sign:
        /// a small, wide, dark rectangle facing out, at the windows' top or
        /// over them, clear of every window and door, within
        /// ``Map3DTrainBoardAnchors/boxReach`` of a passenger door; the one
        /// nearest the car's middle first.
        func inBox() -> Map3DTrainBoardAnchor? {
            let dark = wall.filter { !$0.isWindow && !$0.isGlass && !$0.isLamp && $0.light <= Anchors.boxDarkest && $0.weight.y * out > 0.7 * $0.weight.length }
                .sorted { ($0.least.x, $0.least.z, $0.most.x, $0.most.z) < ($1.least.x, $1.least.z, $1.most.x, $1.most.z) }
            guard !dark.isEmpty else { return nil }
            // Those that touch, run together.
            var parent = Array(dark.indices)
            func root(_ index: Int) -> Int {
                var index = index
                while parent[index] != index { index = parent[index] }
                return index
            }
            for i in dark.indices {
                var j = i + 1
                while j < dark.count, dark[j].least.x <= dark[i].most.x + 0.01 {
                    if dark[j].least.z <= dark[i].most.z + 0.01, dark[i].least.z <= dark[j].most.z + 0.01,
                       abs(dark[i].least.y + dark[i].most.y - dark[j].least.y - dark[j].most.y) < 0.1 {
                        let p = root(i), q = root(j)
                        if p != q { parent[max(p, q)] = min(p, q) }
                    }
                    j += 1
                }
            }
            var groups: [[Face]] = [], group: [Int: Int] = [:]
            for index in dark.indices {
                let top = root(index)
                if let known = group[top] { groups[known].append(dark[index]) } else {
                    group[top] = groups.count
                    groups.append([dark[index]])
                }
            }
            var boxes: [(x: Float, z: Float, width: Float, height: Float, faces: [Face])] = []
            for faces in groups {
                let left = faces.map(\.least.x).min()!, right = faces.map(\.most.x).max()!
                let low = faces.map(\.least.z).min()!, high = faces.map(\.most.z).max()!
                let width = right - left, height = high - low, x = (left + right) / 2, z = (low + high) / 2
                guard Anchors.boxWidths.contains(width), Anchors.boxHeights.contains(height), width >= Anchors.boxAspect * height,
                      faces.reduce(0, { $0 + abs($1.weight.y) / 2 }) >= 0.7 * width * height,
                      let top = top(by: left...right), low >= top - 0.05, low <= top + Anchors.boxOver, fromDoor(x...x) <= Anchors.boxReach,
                      !doors.contains(where: { $0.overlaps(left...right) }),
                      !panes.contains(where: { $0.least.x < right && $0.most.x > left && $0.least.z < high && $0.most.z > low }) else { continue }
                // Darker than the wall round it.
                let ring: [(Float, Float)] = [(left - 0.08, z), (right + 0.08, z), (x, low - 0.08), (x, high + 0.08), (left + width / 4, high + 0.08),
                                              (right - width / 4, high + 0.08), (left + width / 4, low - 0.08), (right - width / 4, low - 0.08)]
                let round = ring.compactMap { light(at: $0.0, $0.1) }.sorted()
                let own = faces.reduce(0) { $0 + $1.light } / Float(faces.count)
                guard round.count >= 3, round[round.count / 2] - own >= Anchors.boxContrast else { continue }
                boxes.append((x, z, width, height, faces))
            }
            let middle = (length.lowerBound + length.upperBound) / 2
            for box in boxes.sorted(by: { (abs($0.x - middle), fromDoor($0.x...$0.x), $0.x) < (abs($1.x - middle), fromDoor($1.x...$1.x), $1.x) }) {
                let width = min(max(box.width - Anchors.boxInset.width, Anchors.sideWidths.lowerBound), Anchors.sideWidths.upperBound)
                let height = min(max(box.height - Anchors.boxInset.height, Anchors.sideHeights.lowerBound), Anchors.sideHeights.upperBound)
                if let sign = placed(x: box.x, z: box.z, width: width, height: height, on: box.faces) { return sign }
            }
            return nil
        }

        /// On the wall over the windows, ``Map3DTrainBoardAnchors/overWindows``
        /// over their top: by one of the two passenger doors nearest the car's
        /// middle, from ``Map3DTrainBoardAnchors/fromDoor`` along, the
        /// largest size that fits first.
        func overWindows() -> Map3DTrainBoardAnchor? {
            for (width, height) in Anchors.overSizes {
                for door in byMiddle.prefix(2) {
                    for way in ways(from: door) {
                        for step in 0...Int((Anchors.doorReach / Anchors.doorStep).rounded()) {
                            let gap = Anchors.fromDoor + Anchors.doorStep * Float(step)
                            let x = way > 0 ? door.upperBound + gap + width / 2 : door.lowerBound - gap - width / 2
                            let reach = x - width / 2...x + width / 2
                            guard let top = top(by: reach) else { return nil }
                            let on = flat.filter { $0.most.x >= reach.lowerBound && $0.least.x <= reach.upperBound }
                            if let sign = placed(x: x, z: top + Anchors.overWindows + height / 2, width: width, height: height, on: on) { return sign }
                        }
                    }
                }
            }
            return nil
        }

        /// Between a passenger door and the nearest window along, at the
        /// windows' height, ``Map3DTrainBoardAnchors/clearance`` off each.
        func besideWindows() -> Map3DTrainBoardAnchor? {
            for door in byMiddle.prefix(2) {
                for way in ways(from: door) {
                    let from: Float, to: Float
                    if way > 0 {
                        let ends = windows.filter { $0.x.upperBound > door.upperBound }.map { max($0.x.lowerBound, door.upperBound) }
                            + doors.map(\.lowerBound).filter { $0 > door.upperBound } + [length.upperBound]
                        from = door.upperBound + Anchors.clearance
                        to = ends.min()! - Anchors.clearance
                    } else {
                        let ends = windows.filter { $0.x.lowerBound < door.lowerBound }.map { min($0.x.upperBound, door.lowerBound) }
                            + doors.map(\.upperBound).filter { $0 < door.lowerBound } + [length.lowerBound]
                        from = ends.max()! + Anchors.clearance
                        to = door.lowerBound - Anchors.clearance
                    }
                    let width = min(Anchors.pillarWidths.upperBound, to - from)
                    guard width >= Anchors.pillarWidths.lowerBound, let top = top(by: from...to) else { continue }
                    let x = way > 0 ? from + width / 2 : to - width / 2, reach = x - width / 2...x + width / 2
                    let on = flat.filter { $0.most.x >= reach.lowerBound && $0.least.x <= reach.upperBound }
                    if let sign = placed(x: x, z: top - Anchors.underTop, width: width, height: Anchors.sideHeight, on: on) { return sign }
                }
            }
            return nil
        }
    }
}
