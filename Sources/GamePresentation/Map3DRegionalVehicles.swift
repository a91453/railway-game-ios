// Decision 2336: the street vehicles the regions had none of: a lorry
// (大型貨車) in each place's own body on one cab and chassis, Japan's taxi
// with its lit roof lamp and green commercial plates, and Finland's with
// its yellow TAKSI light. Built here from closed prisms, a few hundred
// triangles each and far fewer from afar, and drawn from the prototype
// buffers of decision 1666 (``Map3DStreetVehiclesWaveB1/prototypes``), so
// ``Map3DModelPack/standard`` and its locks are as they were. The taxis'
// body is the saloon every region's streets have (``Map3DTaiwanCars``).

import Foundation

/// Decision 2336: the lorries' and the taxis' shapes, in the pack's space
/// (+x the front, +y the left, +z up, the wheels on z = 0), metres.
enum Map3DRegionalVehicles {
    typealias Kind = Map3DStreetVehiclesWaveB1.Kind

    /// How big `kind` is over all, metres; `nil` for one not made here.
    static func size(_ kind: Kind) -> (length: Float, width: Float, height: Float)? {
        switch kind {
        case .japanTaxi: (4.64, 1.78, 1.58)
        case .finlandTaxi: (4.63, 1.78, 1.63)
        default: Lorry(kind).map { ($0.length, $0.width, $0.height) }
        }
    }

    /// `kind` near or from afar; `nil` for one not made here.
    static func model(_ kind: Kind, far: Bool) -> Map3DModelPack.Model? {
        var mesh = Solid()
        switch kind {
        case .japanTaxi:
            mesh.vertices = far ? Map3DStreetVehiclesWaveB1.model(.sedanFar, far: true).vertices : Map3DTaiwanCars.model(.car).vertices
            addJapanSigns(to: &mesh, far: far)
        case .finlandTaxi:
            mesh.vertices = far ? Map3DStreetVehiclesWaveB1.model(.sedanFar, far: true).vertices : Map3DTaiwanCars.model(.car).vertices
            addTaksiLight(to: &mesh, letters: !far)
        default:
            guard let lorry = Lorry(kind) else { return nil }
            if far { lorry.addFar(to: &mesh) } else { lorry.addNear(to: &mesh) }
        }
        return mesh.model(named: kind.meshKey(far: far))
    }

    // MARK: Taxis

    /// The saloon's roof, its front bumper and its boot lid, metres.
    private static let roof: Float = 1.424, bumper: Float = 2.315, boot: Float = 2.224

    /// The green of a Japanese commercial vehicle's plate (緑ナンバー).
    static let commercialPlate = Map3DPalette.hallRoofs[1]
    /// The yellow of Finland's taxi light.
    static let taksiYellow = Map3DPalette.platformEdge
    static let taksiLetters = Map3DPalette.dark

    /// Japan's taxi: the lit lamp across its roof (行灯) and, near, a green
    /// plate at each end with its number in white.
    static func addJapanSigns(to mesh: inout Solid, far: Bool) {
        mesh.addSide([(-0.17, roof - 0.03), (0.15, roof - 0.03), (0.09, 1.58), (-0.11, 1.58)], halfWidth: 0.27,
                     colour: Map3DHongKongVehicles.roofSign, glows: true)
        guard !far else { return }
        for (end, low) in [(bumper, Float(0.175)), (-boot, Float(0.565))] {
            let out: Float = end > 0 ? 1 : -1
            mesh.addBox(x: end - 0.02 * out, end + 0.01 * out, y: -0.165, 0.165, z: low, low + 0.165, colour: commercialPlate)
            mesh.addBox(x: end - 0.01 * out, end + 0.0125 * out, y: -0.125, 0.125, z: low + 0.045, low + 0.105, colour: Map3DPalette.tileWhite)
        }
    }

    /// Finland's: the yellow light on its roof, lit, with (`letters`) TAKSI
    /// on its front and its back.
    static func addTaksiLight(to mesh: inout Solid, letters: Bool) {
        let front: Float = 0.09, low = roof - 0.03
        mesh.addBox(x: -front, front, y: -0.34, 0.34, z: low, 1.63, colour: taksiYellow, glows: true)
        guard letters else { return }
        for out: Float in [1, -1] {
            for (number, letter) in taksi.enumerated() {
                // Read left to right by who looks at that end: from its
                // left (+y) at the back, from its right at the front.
                let from = (Float(number) - 2) * 0.125 - 0.045
                for stroke in letter {
                    let outline = stroke.map { Map3DPoint(front * out - 0.01 * out, (from + $0.0 * 0.09) * out, 1.455 + $0.1 * 0.13) }
                    mesh.addPrism(outline, by: Map3DPoint(0.015 * out, 0, 0), colour: taksiLetters)
                }
            }
        }
    }

    /// T, A, K, S and I as strokes, each a convex outline in a box 1 wide
    /// and 1 high. No two strokes of a letter share an edge.
    private static let taksi: [[[(Float, Float)]]] = {
        func bar(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> [(Float, Float)] { [(x0, z0), (x1, z0), (x1, z1), (x0, z1)] }
        return [
            [bar(0, 1, 0.8, 1), bar(0.39, 0.61, 0, 0.85)],
            [[(0, 0), (0.24, 0), (0.6, 1), (0.36, 1)], [(0.76, 0), (1, 0), (0.62, 0.99), (0.38, 0.99)], bar(0.22, 0.78, 0.25, 0.42)],
            [bar(0, 0.22, 0, 1), [(0.15, 0.42), (0.36, 0.42), (1, 0.99), (0.72, 0.99)], [(0.3, 0.55), (0.72, 0.01), (1, 0.01), (0.46, 0.7)]],
            [bar(0, 1, 0.8, 1), bar(0.01, 0.23, 0.45, 0.85), bar(0.02, 0.98, 0.4, 0.6), bar(0.77, 0.99, 0.15, 0.55), bar(0, 1, 0, 0.2)],
            [bar(0.39, 0.61, 0, 1)],
        ]
    }()

    // MARK: Lorries

    /// One place's lorry: the same cab and chassis, its own size, axles and
    /// body.
    struct Lorry {
        enum Body {
            /// Japan's aluminium van body, in the instance's white or silver.
            case van
            /// Taiwan's dropside bed, its load under a tarpaulin.
            case tarpaulin
            /// Hong Kong's box with a tail lift.
            case tailLift
            /// Finland's long box behind a wind deflector, a bar of driving
            /// lamps over the cab.
            case long
        }

        let length: Float, width: Float, height: Float
        /// Where its axles are, from the front, and how high its cab is.
        let axles: [Float]
        let cabHeight: Float
        let body: Body

        init?(_ kind: Kind) {
            switch kind {
            case .heavyTruckTaiwan: self.init(length: 9.0, width: 2.5, height: 3.3, axles: [1.45, 6.7], cabHeight: 2.85, body: .tarpaulin)
            case .heavyTruckJapan: self.init(length: 8.2, width: 2.35, height: 3.35, axles: [1.35, 6.0], cabHeight: 2.6, body: .van)
            case .heavyTruckHongKong: self.init(length: 10.0, width: 2.5, height: 3.75, axles: [1.45, 6.8, 8.1], cabHeight: 2.95, body: .tailLift)
            case .heavyTruckFinland: self.init(length: 12.0, width: 2.55, height: 4.1, axles: [1.45, 7.6, 8.9, 10.2], cabHeight: 3.1, body: .long)
            default: return nil
            }
        }

        private init(length: Float, width: Float, height: Float, axles: [Float], cabHeight: Float, body: Body) {
            (self.length, self.width, self.height) = (length, width, height)
            (self.axles, self.cabHeight, self.body) = (axles, cabHeight, body)
        }

        private var front: Float { length / 2 }
        /// The cab's back, and the front of the body behind it.
        private var cabBack: Float { front - 2.05 }
        private var bodyFront: Float { cabBack - 0.14 }
        /// The cab's paint: the instance's, but Japan's white (its body
        /// takes the instance's).
        private var cabPaint: UInt32 { body == .van ? Map3DPalette.tileWhite : Solid.paint }
        /// How high the cab's windscreen starts.
        private static let sill: Float = 1.62
        private static let wheel: Float = 0.5

        /// The cab seen from its side, `spare` in from its front.
        private var cab: [(Float, Float)] {
            [(cabBack, 0.6), (front - 0.08, 0.6), (front - 0.08, Self.sill - 0.05), (front - 0.26, cabHeight - 0.08), (front - 0.38, cabHeight), (cabBack, cabHeight)]
        }

        /// The windscreen, standing out of the cab's sloping front.
        private var windscreen: [(Float, Float)] {
            let low = (front - 0.08, Self.sill - 0.05), high = (front - 0.26, cabHeight - 0.08)
            func on(_ t: Float, _ out: Float) -> (Float, Float) { (low.0 + (high.0 - low.0) * t + out, low.1 + (high.1 - low.1) * t) }
            return [on(0.08, -0.06), on(0.08, 0.02), on(0.9, 0.02), on(0.9, -0.06)]
        }

        func addNear(to mesh: inout Solid) {
            let half = width / 2, back = -front
            mesh.addBox(x: back + 0.2, front - 0.5, y: -0.45, 0.45, z: 0.62, 0.97, colour: Map3DPalette.slateRoofTile)
            for (number, axle) in axles.enumerated() {
                // Single wheels in front, twin ones behind.
                for side: Float in [-1, 1] {
                    let outer = half - 0.03, inner = outer - (number == 0 ? 0.3 : 0.52)
                    mesh.addWheel(x: front - axle, radius: Self.wheel, from: inner * side, to: outer * side, sides: 8)
                }
            }
            // The cab: its shell, glass, grille, bumper and lamps.
            mesh.addSide(cab, halfWidth: half - 0.06, colour: cabPaint)
            mesh.addSide(windscreen, halfWidth: half - 0.2, colour: Map3DPalette.paneSky)
            mesh.addBox(x: front - 1.35, front - 0.5, y: -half + 0.04, half - 0.04, z: Self.sill, cabHeight - 0.35, colour: Map3DPalette.paneSky)
            mesh.addBox(x: front - 0.3, front - 0.055, y: -0.7, 0.7, z: 0.9, 1.35, colour: Map3DPalette.slateRoofTile)
            mesh.addBox(x: front - 0.4, front - 0.02, y: -half + 0.01, half - 0.01, z: 0.36, 0.76, colour: Map3DPalette.steel)
            for side: Float in [-1, 1] {
                mesh.addBox(x: front - 0.1, front, y: side * (half - 0.48), side * (half - 0.14), z: 0.48, 0.65, colour: Map3DPalette.tunnelLamp, glows: true)
                mesh.addBox(x: back, back + 0.08, y: side * (half - 0.42), side * (half - 0.12), z: 0.78, 0.94, colour: Map3DPalette.taipeiTempleColumnDeep, glows: true)
            }
            mesh.addBox(x: back + 0.03, back + 0.24, y: -half + 0.1, half - 0.1, z: 0.5, 0.66, colour: Map3DPalette.steel)
            addBody(to: &mesh, near: true)
        }

        func addFar(to mesh: inout Solid) {
            let half = width / 2, back = -front
            for axle in axles { mesh.addWheel(x: front - axle, radius: Self.wheel, from: -half + 0.03, to: half - 0.03, sides: 6) }
            mesh.addSide([(cabBack, 0.4), (front - 0.08, 0.4), (front - 0.3, cabHeight), (cabBack, cabHeight)], halfWidth: half - 0.06, colour: cabPaint)
            mesh.addBox(x: front - 1.35, front - 0.14, y: -half + 0.04, half - 0.04, z: Self.sill, cabHeight - 0.35, colour: Map3DPalette.paneSky)
            mesh.addBox(x: front - 0.2, front, y: -half + 0.14, half - 0.14, z: 0.48, 0.65, colour: Map3DPalette.tunnelLamp, glows: true)
            mesh.addBox(x: back, back + 0.2, y: -half + 0.12, half - 0.12, z: 0.78, 0.94, colour: Map3DPalette.taipeiTempleColumnDeep, glows: true)
            addBody(to: &mesh, near: false)
        }

        private func addBody(to mesh: inout Solid, near: Bool) {
            let half = width / 2, back = -front, floor: Float = 1.0
            let steel = Map3DPalette.steel, white = Map3DPalette.tileWhite
            switch body {
            case .van:
                mesh.addBox(x: back + 0.05, bodyFront, y: -half + 0.02, half - 0.02, z: floor, height - (near ? 0.03 : 0), colour: Solid.paint)
                mesh.addBox(x: back + 0.03, bodyFront + 0.02, y: -half, half, z: floor - 0.09, floor + 0.08, colour: steel)
                guard near else { return }
                // The frames round its doors and its front.
                mesh.addBox(x: back + 0.02, back + 0.12, y: -half + 0.005, half - 0.005, z: floor - 0.05, height, colour: steel)
                mesh.addBox(x: bodyFront - 0.09, bodyFront + 0.01, y: -half + 0.005, half - 0.005, z: floor - 0.05, height, colour: steel)
            case .tarpaulin:
                // The bed's sides, then the sheet over its load.
                mesh.addBox(x: back + 0.04, bodyFront, y: -half, half, z: floor - 0.08, 1.72, colour: steel)
                let outline: [(Float, Float)] = [(-half + 0.05, 1.6), (half - 0.05, 1.6), (half - 0.05, height - 0.4), (half - 0.5, height), (-half + 0.5, height), (-half + 0.05, height - 0.4)]
                mesh.addPrism(outline.map { Map3DPoint(back + 0.09, $0.0, $0.1) }, by: Map3DPoint(bodyFront - back - 0.16, 0, 0), colour: Map3DPalette.patinaGreen)
                guard near else { return }
                // Three posts down each side, one box across, and the
                // guard behind the cab.
                for post in 1...3 {
                    let x = back + (bodyFront - back) * Float(post) / 4
                    mesh.addBox(x: x - 0.05, x + 0.05, y: -half + 0.02, half - 0.02, z: 1.5, height - 0.46, colour: Map3DPalette.slateRoofTile)
                }
                mesh.addBox(x: bodyFront - 0.05, bodyFront + 0.03, y: -half + 0.06, half - 0.06, z: 1.5, height - 0.42, colour: steel)
            case .tailLift:
                mesh.addBox(x: back + 0.16, bodyFront, y: -half + 0.02, half - 0.02, z: floor, height, colour: white)
                mesh.addBox(x: back + 0.14, bodyFront + 0.02, y: -half, half, z: floor - 0.09, floor + 0.22, colour: Map3DPalette.canopy)
                // The lift's plate, folded up against the doors.
                mesh.addBox(x: back + 0.04, back + 0.12, y: -half + 0.15, half - 0.15, z: floor - 0.12, 2.55, colour: steel)
            case .long:
                mesh.addBox(x: back + 0.05, bodyFront, y: -half + 0.02, half - 0.02, z: floor, height, colour: white)
                mesh.addBox(x: back + 0.03, bodyFront + 0.02, y: -half, half, z: floor - 0.09, floor + 0.12, colour: Map3DPalette.slateRoofTile)
                mesh.addSide([(cabBack + 0.05, cabHeight - 0.05), (front - 0.55, cabHeight - 0.05), (cabBack + 0.05, height - 0.12)], halfWidth: half - 0.2, colour: cabPaint)
                guard near else { return }
                // A stripe of the haulier's colour along the box, and the
                // driving lamps on the cab's roof.
                mesh.addBox(x: back + 0.4, bodyFront - 0.3, y: -half + 0.008, half - 0.008, z: 2.1, 2.55, colour: Solid.paint)
                mesh.addBox(x: front - 0.5, front - 0.4, y: -0.75, 0.75, z: cabHeight - 0.04, cabHeight + 0.15, colour: Map3DPalette.tunnelLamp, glows: true)
            }
        }
    }

    // MARK: Solids

    /// Closed convex prisms, each face turned outward, so the renderer may
    /// leave out those turned away.
    struct Solid {
        /// Where the instance's own colour shows (alpha 0).
        static let paint = Map3DPalette.tileWhite & 0x00FF_FFFF

        var vertices: [Map3DVertex] = []

        /// The prism from the flat convex `outline` to the same moved `by`.
        mutating func addPrism(_ outline: [Map3DPoint], by: Map3DPoint, colour: UInt32, glows: Bool = false) {
            guard outline.count >= 3 else { return }
            let facing = (outline[1] - outline[0]).cross(outline[2] - outline[0]).dot(by)
            // Its near end looks back, away from the way it runs.
            let near = facing > 0 ? Array(outline.reversed()) : outline
            let far = near.map { $0 + by }
            func add(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint) {
                guard let normal = (b - a).cross(c - a).normalized else { return }
                for corner in [a, b, c] { vertices.append(Map3DVertex(corner, normal: normal, color: colour, layer: glows ? Map3DVertex.glowing : Map3DVertex.plain)) }
            }
            for index in 1..<(near.count - 1) {
                add(near[0], near[index], near[index + 1])
                add(far[0], far[index + 1], far[index])
            }
            for index in near.indices {
                let next = (index + 1) % near.count
                add(near[index], far[index], far[next])
                add(near[index], far[next], near[next])
            }
        }

        /// The prism across the vehicle of an outline seen from its side
        /// (along it, up), `halfWidth` each way.
        mutating func addSide(_ outline: [(Float, Float)], halfWidth: Float, colour: UInt32, glows: Bool = false) {
            addPrism(outline.map { Map3DPoint($0.0, -halfWidth, $0.1) }, by: Map3DPoint(0, 2 * halfWidth, 0), colour: colour, glows: glows)
        }

        mutating func addBox(x x0: Float, _ x1: Float, y y0: Float, _ y1: Float, z z0: Float, _ z1: Float, colour: UInt32, glows: Bool = false) {
            addPrism([Map3DPoint(x0, y0, z0), Map3DPoint(x1, y0, z0), Map3DPoint(x1, y0, z1), Map3DPoint(x0, y0, z1)], by: Map3DPoint(0, y1 - y0, 0),
                     colour: colour, glows: glows)
        }

        /// A wheel standing on the ground, one flat of its `sides` down.
        mutating func addWheel(x: Float, radius: Float, from y0: Float, to y1: Float, sides: Int) {
            let turn = 2 * Float.pi / Float(sides), hub = radius * cosf(turn / 2)
            let outline = (0..<sides).map { side -> Map3DPoint in
                let angle = -Float.pi / 2 + turn * (Float(side) + 0.5)
                return Map3DPoint(x + radius * cosf(angle), y0, hub + radius * sinf(angle))
            }
            addPrism(outline, by: Map3DPoint(0, y1 - y0, 0), colour: Map3DPalette.mtrCharcoal)
        }

        func model(named name: String) -> Map3DModelPack.Model {
            var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
            for v in vertices {
                low = Map3DPoint(min(low.x, v.x), min(low.y, v.y), min(low.z, v.z))
                high = Map3DPoint(max(high.x, v.x), max(high.y, v.y), max(high.z, v.z))
            }
            return Map3DModelPack.Model(name: name, vertices: vertices, minimum: low, maximum: high)
        }
    }
}
