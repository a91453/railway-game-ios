import Foundation

/// Decision 2246: the bogies and the underfloor equipment of the trains
/// made in code (``Map3DTrainShell``, ``MetroStudyGeometry``, the C341, the
/// four-car metro, the urban and commuter EMUs, the seven-car metro and the
/// E200), one recipe for all of them. Each had its own before: near-black
/// wheels of eight to sixteen sides standing outside a pale bar, and little
/// or nothing under the floor between one bogie and the next.
///
/// Seen from the side the wheels stand on the rails of their gauge, behind
/// a dark side frame that drops between them: axle boxes over the axles'
/// ends, a coil spring on each side of a box, an air spring in the frame's
/// drop carrying the floor. Between the bogies the equipment hangs from
/// the floor in cases of uneven length, depth and width, with a pair of air
/// reservoirs, under one dark sill.
///
/// Every part is a closed solid sunk a centimetre or more into the one that
/// carries it, no two faces of two parts in one plane. The circles are read
/// from exact tables, not sines, so a model is the same to the bit on every
/// platform.
struct Map3DTrainRunningGear: Sendable {
    enum Detail: Sendable {
        case near
        /// From 500 m out, or behind a skirt that hides it: the wheels, and
        /// the frame between them as one block.
        case plain
    }

    /// The paints, all of them the palette's own.
    /// The wheels: iron grey, a step lighter than the frames in front of
    /// them, since the shade baked under the floor (``Map3DTrainOcclusion``)
    /// darkens them most. Nothing else of the running gear wears it.
    static let wheel = Map3DPalette.rail
    /// The side frames, the axle boxes and every other equipment case.
    static let frame = Map3DPalette.mtrCharcoal
    /// The axles, the bolster, the air springs, the sill and the rest of
    /// the cases.
    static let deep = Map3DPalette.dark
    /// The coil springs.
    static let spring = Map3DPalette.steel

    /// The two gauges, metres.
    static let narrowGauge: Float = 1.067, standardGauge: Float = 1.435

    /// How many sides a wheel has, near and far.
    static let wheelSides = 12
    /// A wheel's tread, across.
    static let wheelWidth: Float = 0.135

    /// Between the rails' inner faces, roughly (``narrowGauge``,
    /// ``standardGauge``).
    var gauge: Float
    /// The axles' places along the car from the bogie's middle, back to front.
    var axles: [Float]
    var radius: Float
    /// The height of the floor's underside, which the bogie carries.
    var seat: Float
    var detail = Detail.near

    /// Half the bogie's width over its side frames.
    var frameHalf: Float { gauge < 1.2 ? 0.92 : 1.10 }
    /// The wheel's inner and outer faces, from the middle of the track.
    var wheelInner: Float { gauge / 2 - 0.015 }
    var wheelOuter: Float { wheelInner + Self.wheelWidth }
    /// The side frame's top: a little under the wheels' tops, or just into a
    /// floor lower than that.
    var frameTop: Float { min(radius + 0.32, seat + 0.012) }
    /// The bottom of the frame's drop between the wheels.
    var frameBottom: Float { radius * 0.78 }
    /// How far from its middle the side frame reaches, along the car: past
    /// the outer spring.
    var frameReach: Float { (axles.last ?? 0) + 0.4 * radius / 0.43 }
}

extension StationKitBuilder {
    /// A bogie of `gear` with its middle at `x`, its wheels on the rail.
    mutating func trainBogie(at x: Float, _ gear: Map3DTrainRunningGear) {
        let r = gear.radius, size = r / 0.43
        let frame = Map3DTrainRunningGear.frame, deep = Map3DTrainRunningGear.deep
        let reach = gear.frameReach, half = gear.frameHalf, top = gear.frameTop, seat = gear.seat
        for axle in gear.axles {
            trainTube(from: Map3DPoint(x + axle, r, -gear.wheelInner - 0.02), to: Map3DPoint(x + axle, r, gear.wheelInner + 0.02),
                      radius: 0.08 * size, sides: 8, colour: deep)
            for side: Float in [-1, 1] {
                trainTube(from: Map3DPoint(x + axle, r, side * gear.wheelInner), to: Map3DPoint(x + axle, r, side * gear.wheelOuter),
                          radius: r, sides: Map3DTrainRunningGear.wheelSides, colour: Map3DTrainRunningGear.wheel)
            }
        }
        if gear.detail == .plain {
            let bottom = r * 0.9
            box(x, bottom, 0, 2 * (reach + 0.06), 2 * half, seat + 0.01 - bottom, frame)
            return
        }
        let beam = min(0.16, top * 0.22), beamBottom = top - beam
        for side: Float in [-1, 1] {
            // The side frame: the beam over the axle boxes, and between each
            // two wheels its drop, narrower at its foot.
            box(x, beamBottom, side * (half - 0.09), 2 * reach, 0.18, beam, frame)
            for axle in gear.axles {
                // The axle box from the wheel's face out past the frame, the
                // springs' seats a plate through its foot.
                let from = gear.wheelOuter - 0.02, to = half + 0.02, foot = r - 0.13 * size
                let lid = min(max(r + 0.17 * size, beamBottom + 0.03), seat + 0.035)
                box(x + axle, foot, side * (from + to) / 2, 0.36 * size, to - from, lid - foot, frame)
                // Under a floor too low for them the springs are not seen.
                guard beamBottom - foot > 0.08 else { continue }
                box(x + axle, foot + 0.02, side * (half - 0.09), 0.78 * size, 0.14, 0.05, deep)
                for along: Float in [-0.28, 0.28] {
                    let at = Map3DPoint(x + axle + along * size, foot + 0.05, side * (half - 0.09))
                    trainTube(from: at, to: Map3DPoint(at.x, beamBottom + 0.02, at.z), radius: 0.075 * size, sides: 6,
                              colour: Map3DTrainRunningGear.spring)
                }
            }
        }
        for (back, front) in zip(gear.axles, gear.axles.dropFirst()) {
            let middle = x + (back + front) / 2, gap = (front - back) / 2
            let wide = min(0.62, gap - 0.42 * size), narrow = wide * 0.62, foot = gear.frameBottom
            for side: Float in [-1, 1] {
                let outer = side * (half + 0.012), inner = side * (half - 0.17), lintel = beamBottom + 0.02
                let faces = [outer, inner].map { z in
                    [Map3DPoint(middle - narrow, foot, z), Map3DPoint(middle + narrow, foot, z),
                     Map3DPoint(middle + wide, lintel, z), Map3DPoint(middle - wide, lintel, z)]
                }
                let centre = Map3DPoint(middle, (foot + lintel) / 2, (outer + inner) / 2)
                for ring in faces { face(ring, inside: centre, color: frame) }
                for i in 0..<4 {
                    let j = (i + 1) % 4
                    face([faces[0][i], faces[0][j], faces[1][j], faces[1][i]], inside: centre, color: Map3DColor.shaded(frame, 0.8))
                }
                // The air spring, in the drop and up into the floor.
                let z = side * (half - 0.05)
                trainTube(from: Map3DPoint(middle, min(foot + 0.09 * size, seat - 0.16), z), to: Map3DPoint(middle, seat + 0.02, z),
                          radius: min(0.17 * size, narrow * 0.8), sides: 8, colour: deep)
            }
            // The bolster and the motors, between the wheels: nothing is
            // seen through the bogie.
            box(middle, foot + 0.03, 0, 2 * min(0.58, gap - r - 0.04), 2 * (half - 0.12), seat + 0.03 - foot - 0.03, deep)
        }
    }

    /// The equipment hung from the floor's underside `seat` between `from`
    /// and `to` along the car, down to `bottom` and `halfWidth` out to each
    /// side; `into` how far it is sunk into the floor (a rounded body's
    /// underside rises to its sides).
    mutating func trainUnderfloor(from: Float, to: Float, halfWidth: Float, bottom: Float, seat: Float, into: Float = 0.02,
                                  detail: Map3DTrainRunningGear.Detail = .near) {
        let span = to - from, middle = (from + to) / 2, tall = seat - bottom
        guard span > 0.8, tall > 0.08 else { return }
        let frame = Map3DTrainRunningGear.frame, deep = Map3DTrainRunningGear.deep
        // The sill the cases hang from: under a car's whole belly, so no
        // light shows between one case and the next.
        let sill = min(0.24, tall * 0.5)
        box(middle, seat - sill, 0, span, 2 * (halfWidth - 0.14), sill + into + 0.01, deep)
        if detail == .plain {
            box(middle, bottom + 0.04, 0, span - 0.5, 2 * (halfWidth - 0.06), seat + into - bottom - 0.04, frame)
            return
        }
        // The inverter, the reservoirs, the batteries, the compressor…:
        // no two next to each other as long, as low or as wide.
        let shares: [Float] = [0.20, 0.28, 0.18, 0.24], gap: Float = 0.14
        let count = max(1, Int((span / 2.3).rounded()))
        let whole = (0..<count).reduce(Float(0)) { $0 + shares[$1 % 4] }
        let room = span - gap * Float(count + 1)
        var at = from + gap
        for index in 0..<count {
            let length = room * shares[index % 4] / whole, x = at + length / 2
            at += length + gap
            let odd = index % 2 == 1, out = halfWidth - (odd ? 0.11 : 0.06)
            if index % 4 == 2, tall > 0.3, length > 0.9 {
                // Two air reservoirs lying along the car, under their cradle.
                let radius = min(0.17, tall * 0.42), cradle = min(bottom + 1.5 * radius, seat - sill - 0.03)
                box(x, cradle, 0, length * 0.7, 2 * (out - 0.05), seat + into - cradle, deep)
                for side: Float in [-1, 1] {
                    trainTube(from: Map3DPoint(x - length / 2, bottom + radius, side * (out - radius)),
                              to: Map3DPoint(x + length / 2, bottom + radius, side * (out - radius)), radius: radius, sides: 8, colour: frame)
                }
            } else {
                let foot = bottom + (odd ? min(0.06, tall * 0.2) : 0)
                box(x, foot, 0, length, 2 * out, seat + into + (odd ? 0.004 : 0) - foot, odd ? deep : frame)
            }
        }
    }

    /// A closed tube along one of the axes, its circle's points read from a
    /// table: 6, 8 or 12 sides, a point of it straight down.
    private mutating func trainTube(from a: Map3DPoint, to b: Map3DPoint, radius: Float, sides: Int, colour: UInt32) {
        let h: Float = 0.5, q: Float = 0.866_025_4, d: Float = 0.707_106_77
        let circle: [(Float, Float)] = switch sides {
        case 6: [(0, -1), (q, -h), (q, h), (0, 1), (-q, h), (-q, -h)]
        case 8: [(0, -1), (d, -d), (1, 0), (d, d), (0, 1), (-d, d), (-1, 0), (-d, -d)]
        default: [(0, -1), (h, -q), (q, -h), (1, 0), (q, h), (h, q), (0, 1), (-h, q), (-q, h), (-1, 0), (-q, -h), (-h, -q)]
        }
        let along = b - a
        func ring(_ p: Map3DPoint) -> [Map3DPoint] {
            circle.map { u, v in
                if along.y != 0 { return p + Map3DPoint(u * radius, 0, v * radius) }
                return p + (along.x != 0 ? Map3DPoint(0, v * radius, u * radius) : Map3DPoint(u * radius, v * radius, 0))
            }
        }
        let ends = [ring(a), ring(b)], inside = (a + b) * 0.5
        for end in ends { face(end, inside: inside, color: colour) }
        // The side a step darker than the ends, as a box's are, so a wheel's
        // rim reads apart from its face.
        for i in circle.indices {
            let j = (i + 1) % circle.count
            face([ends[0][i], ends[0][j], ends[1][j], ends[1][i]], inside: inside, color: Map3DColor.shaded(colour, 0.8))
        }
    }
}
