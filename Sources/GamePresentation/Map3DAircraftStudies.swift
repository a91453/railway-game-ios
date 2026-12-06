import Foundation

/// On-demand geometry for studies. Native x forward, y left, z up; metres.
/// These models are not registered in the game scene or used for operations.
///
/// Decision 698 rebuilt their look: a lofted fuselage with a nose and an
/// upswept tail, aerofoil wings and tails, nacelles with propellers or
/// intakes, and round wheels. Length, wingspan and height are the makers'
/// published figures; the rest is read off photographs.
public enum Map3DAircraftStudies {
    public enum Kind: String, CaseIterable, Sendable {
        case commuter19, regional70, regionalJet100, narrowJet, wideJet, longHaulWide
    }
    public struct Dimensions: Sendable {
        public let length: Float
        public let wingspan: Float
        public let height: Float
    }
    public struct Joint: Sendable {
        public let part: String
        public let pivot: Map3DPoint
        public let axis: Map3DPoint
        public let lower: Float
        public let upper: Float
    }
    public struct Metadata: Sendable {
        public let dimensions: Dimensions
        public let door: Map3DPoint
        public let joints: [Joint]
        public let glowParts: [String]
    }

    /// The shape of one type. Stations run from the nose (`s`, metres
    /// behind it); `top` and `bottom` are in half-heights from the fuselage
    /// centre line.
    struct Shape {
        var halfWidth: Float, halfHeight: Float, centre: Float, exponent: Float
        var hull: [(s: Float, k: Float, top: Float, bottom: Float)]
        var cockpit: Int
        /// The band behind the windscreen carries the side windows.
        var sideWindows = false
        var cabin: (from: Float, to: Float, pitch: Float, width: Float, low: Float, high: Float)
        var door: (s: Float, width: Float)
        var wing: [(y: Float, s: Float, chord: Float, z: Float, t: Float)]
        var winglet: [(y: Float, s: Float, chord: Float, z: Float, t: Float, lean: Float)] = []
        var fin: [(z: Float, s: Float, chord: Float, t: Float)]
        var tail: [(y: Float, s: Float, chord: Float, z: Float, t: Float)]
        var engine: (y: Float, z: Float, r: Float, from: Float, to: Float, cone: Float, propeller: Float, blades: Int)
        var noseGear: (s: Float, r: Float, offset: Float)
        var mainGear: (s: Float, y: Float, r: Float, offset: Float, bogie: Float)
        var sponson: (from: Float, to: Float, y: Float, z: Float, halfWidth: Float, halfHeight: Float)?
        var paintedTipBands = 0

        func sideY(_ z: Float) -> Float {
            halfWidth * powf(1 - powf(min(1, abs(z / halfHeight)), exponent), 1 / exponent)
        }
    }

    /// Review L19, P3-3: each type's shape, made once (the lamps and the
    /// camera's seat read it every frame).
    private static let shapes: [Kind: Shape] = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, made($0)) })

    static func shape(_ kind: Kind) -> Shape { shapes[kind] ?? made(kind) }

    private static func made(_ kind: Kind) -> Shape {
        switch kind {
        case .commuter19:
            Shape(halfWidth: 0.80, halfHeight: 0.95, centre: 1.57, exponent: 3.6,
                  hull: [(0, 0.07, -0.38, -0.56), (0.5, 0.34, -0.12, -0.80), (1.4, 0.62, 0.18, -0.95), (2.35, 0.86, 0.50, -1),
                         (3.25, 1, 1, -1), (9.6, 1, 1, -1), (12.2, 0.72, 1, -0.30), (15.2, 0.34, 0.96, 0.30), (16.56, 0.10, 0.90, 0.62)],
                  cockpit: 3, cabin: (3.9, 9.3, 0.80, 0.40, 0.10, 0.58), door: (9.9, 0.72),
                  wing: [(0, 5.75, 2.05, 2.67, 0.30), (5.0, 5.75, 2.05, 2.71, 0.28), (7.6, 6.45, 1.25, 2.73, 0.18), (8.485, 7.25, 0.42, 2.74, 0.07)],
                  fin: [(2.36, 12.1, 3.7, 0.20), (2.9, 13.0, 2.9, 0.18), (4.86, 14.55, 1.75, 0.12)],
                  tail: [(0.2, 14.3, 1.50, 2.16, 0.14), (3.25, 14.6, 1.15, 2.22, 0.10)],
                  engine: (2.45, 2.34, 0.34, 4.35, 7.9, 0, 1.25, 5),
                  noseGear: (1.75, 0.24, 0), mainGear: (8.0, 1.65, 0.34, 0, 0),
                  sponson: (6.6, 9.1, 1.10, 0.92, 0.50, 0.34), paintedTipBands: 2)
        case .regional70:
            Shape(halfWidth: 1.435, halfHeight: 1.435, centre: 2.15, exponent: 2,
                  hull: [(0, 0.07, -0.30, -0.46), (0.45, 0.40, 0.02, -0.72), (1.3, 0.70, 0.42, -0.90), (1.75, 0.78, 0.58, -0.93), (2.5, 0.90, 0.82, -0.98), (3.1, 0.95, 0.92, -0.99),
                         (3.9, 1, 1, -1), (15.8, 1, 1, -1), (19.5, 0.80, 1, -0.35), (23.5, 0.45, 0.98, 0.25), (26.2, 0.14, 0.95, 0.72)],
                  cockpit: 3, sideWindows: true, cabin: (4.9, 18.4, 0.78, 0.30, 0.16, 0.50), door: (19.6, 0.70),
                  wing: [(0, 10.9, 2.62, 3.68, 0.47), (4.7, 10.9, 2.62, 3.74, 0.45), (13.525, 11.35, 1.55, 3.88, 0.24)],
                  fin: [(3.44, 17.2, 8.6, 0.30), (4.4, 20.6, 5.4, 0.30), (7.65, 24.5, 2.5, 0.20)],
                  tail: [(0, 24.9, 2.27, 7.48, 0.20), (3.65, 25.6, 1.40, 7.50, 0.14)],
                  engine: (4.05, 3.18, 0.50, 8.75, 15.2, 0, 1.965, 6),
                  noseGear: (2.6, 0.23, 0.16), mainGear: (13.4, 2.05, 0.42, 0.20, 0),
                  sponson: (11.0, 15.8, 1.50, 1.20, 0.70, 0.52))
        case .regionalJet100:
            Shape(halfWidth: 1.68, halfHeight: 1.56, centre: 3.68, exponent: 2,
                  hull: [(0, 0.06, -0.15, -0.35), (0.6, 0.40, 0.18, -0.62), (1.5, 0.66, 0.48, -0.84), (2.4, 0.82, 0.72, -0.94),
                         (4.2, 1, 1, -1), (25.0, 1, 1, -1), (30.0, 0.70, 0.98, -0.20), (34.5, 0.25, 0.92, 0.45), (36.0, 0.07, 0.86, 0.70)],
                  cockpit: 3, sideWindows: true, cabin: (6.08, 27.03, 2.02, 0.50, 0.31, 0.52), door: (4.6, 0.85),
                  wing: [(1.68, 12.8, 5.4, 2.60, 0.65), (4.60, 14.0, 4.4, 2.75, 0.50), (8.0, 15.8, 3.0, 3.10, 0.30), (14.28, 18.02, 1.2, 3.64, 0.14)],
                  fin: [(5.15, 27.5, 5.4, 0.36), (10.66, 33.4, 2.0, 0.14)],
                  tail: [(0.3, 30.2, 3.4, 4.10, 0.28), (5.2, 33.2, 1.2, 4.55, 0.12)],
                  engine: (4.60, 1.70, 0.95, 11.4, 15.2, 16.2, 0, 0),
                  noseGear: (3.65, 0.36, 0.20), mainGear: (17.62, 3.08, 0.50, 0.35, 0))
        case .narrowJet:
            Shape(halfWidth: 1.975, halfHeight: 2.07, centre: 3.72, exponent: 2,
                  hull: [(0, 0.06, -0.12, -0.30), (0.6, 0.40, 0.18, -0.62), (1.5, 0.64, 0.46, -0.82), (2.25, 0.78, 0.66, -0.90), (2.9, 0.86, 0.82, -0.955), (3.6, 0.93, 0.92, -0.98),
                         (5.4, 1, 1, -1), (29.5, 1, 1, -1), (34, 0.86, 1, -0.55), (39, 0.52, 0.98, 0.05), (43.3, 0.20, 0.92, 0.52), (44.51, 0.07, 0.86, 0.70)],
                  cockpit: 3, sideWindows: true, cabin: (6.6, 36.4, 0.56, 0.30, 0.30, 0.72), door: (5.6, 0.90),
                  wing: [(1.2, 14.9, 7.0, 2.44, 0.85), (1.95, 15.3, 6.6, 2.46, 0.80), (6.3, 17.6, 4.2, 2.80, 0.50), (16.6, 23.0, 1.65, 3.75, 0.18)],
                  winglet: [(17.25, 23.45, 1.45, 3.98, 0.16, 0.5), (17.70, 23.95, 1.15, 4.60, 0.12, 1), (17.84, 24.85, 0.55, 6.15, 0.10, 1)],
                  fin: [(5.58, 34.0, 6.6, 0.45), (11.76, 41.0, 2.3, 0.16)],
                  tail: [(0.3, 37.4, 4.4, 4.45, 0.36), (6.22, 41.3, 1.5, 5.0, 0.14)],
                  engine: (5.75, 1.74, 1.22, 11.6, 16.4, 17.7, 0, 0),
                  noseGear: (5.6, 0.37, 0.25), mainGear: (22.4, 3.8, 0.58, 0.42, 0))
        case .wideJet:
            Shape(halfWidth: 2.98, halfHeight: 3.045, centre: 5.10, exponent: 2,
                  hull: [(0, 0.06, -0.15, -0.32), (0.8, 0.42, 0.20, -0.66), (2.0, 0.66, 0.50, -0.84), (3.1, 0.80, 0.70, -0.91), (3.95, 0.88, 0.84, -0.965), (4.9, 0.94, 0.93, -0.985),
                         (7.2, 1, 1, -1), (43.5, 1, 1, -1), (51, 0.86, 1, -0.50), (59, 0.50, 0.98, 0.08), (65, 0.20, 0.93, 0.55), (66.8, 0.07, 0.88, 0.72)],
                  cockpit: 3, sideWindows: true, cabin: (8.8, 54.5, 0.60, 0.32, 0.28, 0.66), door: (8.0, 1.05),
                  wing: [(1.5, 23.0, 13.0, 3.25, 1.5), (2.95, 24.0, 12.0, 3.30, 1.3), (10.2, 29.3, 6.6, 3.95, 0.75), (28.5, 42.2, 2.6, 6.10, 0.26),
                         (30.6, 44.6, 1.7, 6.75, 0.18), (31.8, 46.6, 0.9, 7.35, 0.12), (32.375, 48.3, 0.35, 7.90, 0.06)],
                  fin: [(8.0, 50.5, 9.6, 0.70), (17.05, 61.0, 3.4, 0.24)],
                  tail: [(0.5, 56.0, 6.6, 6.30, 0.50), (9.35, 62.2, 2.2, 7.10, 0.20)],
                  engine: (10.5, 2.70, 1.95, 23.4, 29.9, 31.6, 0, 0),
                  noseGear: (6.6, 0.50, 0.33), mainGear: (35.4, 5.3, 0.68, 0.60, 0.95), paintedTipBands: 3)
        case .longHaulWide:
            Shape(halfWidth: 3.32, halfHeight: 3.355, centre: 6.855, exponent: 2,
                  hull: [(0, 0.06, -0.15, -0.32), (0.9, 0.42, 0.20, -0.66), (2.2, 0.66, 0.50, -0.84), (3.4, 0.80, 0.70, -0.91),
                         (7.6, 1, 1, -1), (54.8, 1, 1, -1), (61.0, 0.78, 0.98, -0.25), (71.5, 0.22, 0.93, 0.52), (73.90, 0.07, 0.88, 0.72)],
                  cockpit: 3, sideWindows: true, cabin: (9.33, 54.08, 0.50, 0.25, 0.19, 0.31), door: (7.60, 1.20),
                  wing: [(1.8, 25.5, 14.5, 4.20, 1.6), (3.4, 26.5, 13.5, 4.30, 1.4), (11.5, 32.5, 7.5, 5.20, 0.85), (32.32, 46.07, 1.0, 9.89, 0.12)],
                  fin: [(9.6, 56.5, 11.2, 0.80), (19.52, 68.5, 3.8, 0.26)],
                  tail: [(0.6, 62.0, 7.2, 7.40, 0.55), (10.6, 69.0, 2.4, 8.30, 0.22)],
                  engine: (10.20, 3.22, 2.10, 26.0, 33.0, 34.8, 0, 0),
                  noseGear: (6.60, 0.56, 0.36), mainGear: (38.38, 7.02, 0.72, 0.65, 1.15), paintedTipBands: 3)
        }
    }

    static func isJet(_ kind: Kind) -> Bool { kind != .commuter19 && kind != .regional70 }
    /// The livery colours: blue, green, red, navy. No operator's marks.
    static let paints: [UInt32] = [Map3DStudyColor.blue, Map3DStudyColor.green, Map3DStudyColor.red, Map3DStudyColor.navy]
    static func defaultPalette(_ kind: Kind) -> Int {
        switch kind {
        case .commuter19: 2
        case .regional70: 0
        case .regionalJet100: 3
        case .narrowJet: 1
        case .wideJet: 3
        case .longHaulWide: 0
        }
    }

    public static func metadata(_ kind: Kind) -> Metadata {
        let d = dimensions(kind), s = shape(kind), sill = s.centre - s.halfHeight * 0.42
        func x(_ behind: Float) -> Float { d.length / 2 - behind }
        let props: [Joint] = isJet(kind) ? [] : [-1, 1].map { side in
            Joint(part: "propeller-\(side)", pivot: Map3DPoint(x(s.engine.from - 0.22), Float(side) * s.engine.y, s.engine.z),
                  axis: Map3DPoint(1, 0, 0), lower: 0, upper: 2 * .pi)
        }
        return Metadata(dimensions: d, door: Map3DPoint(x(s.door.s + s.door.width / 2), s.sideY(0), sill),
            joints: props + [Joint(part: "landing-gear", pivot: Map3DPoint(x(s.mainGear.s), 0, s.centre - s.halfHeight * 0.55),
                                   axis: Map3DPoint(0, 1, 0), lower: 0, upper: kind == .commuter19 ? 0 : 1.2),
                             Joint(part: "door", pivot: Map3DPoint(x(s.door.s), s.sideY(0), sill), axis: Map3DPoint(0, 0, 1), lower: 0, upper: 1.57)],
            glowParts: ["left-red", "right-green", "tail-white", "anti-collision-red", "strobe-white", "cabin-windows"])
    }
    public static func dimensions(_ kind: Kind) -> Dimensions {
        switch kind {
        case .commuter19: Dimensions(length: 16.56, wingspan: 16.97, height: 4.86)
        case .regional70: Dimensions(length: 27.17, wingspan: 27.05, height: 7.65)
        case .regionalJet100: Dimensions(length: 36.00, wingspan: 30.01, height: 10.66)
        case .narrowJet: Dimensions(length: 44.51, wingspan: 35.80, height: 11.76)
        case .wideJet: Dimensions(length: 66.80, wingspan: 64.75, height: 17.05)
        case .longHaulWide: Dimensions(length: 73.90, wingspan: 65.43, height: 19.52)
        }
    }

    /// `palette` picks the livery colour (0 blue, 1 green, 2 red, 3 navy);
    /// `nil` is the type's own. Decodes the local studio's approved aircraft
    /// meshes (``Map3DAircraftStudio``), keeping the livery slot on `paint` so
    /// ``Map3DAircraft/drawn`` clears it for the seven dynamic liveries.
    public static func model(_ kind: Kind, far: Bool = false, palette: Int? = nil) -> Map3DModelPack.Model {
        let paint = paints[max(0, min(paints.count - 1, palette ?? defaultPalette(kind)))]
        let name = "aircraft-\(kind.rawValue)-\(far ? "far" : "near")"
        guard let studio = Map3DAircraftStudio.model(kind, far: far, paint: paint, named: name) else {
            preconditionFailure("missing encoded studio aircraft mesh for \(name)")
        }
        return studio
    }
}
