import Foundation
import Map3DMeshData

/// Decision 1465 (HANKYU-8000-INTEGRATE): Hankyu's 8000 series, the Kobe
/// Main Line's classic framed-front eight fixed cars (`1 cab (Mc1 8000,
/// two diamond pantographs) – 5 middle – 1 middle-pantograph (M1 8500, two
/// diamond pantographs) – 1 cab-nopanto (Mc2 8100 turned round)`,
/// 152.000 m over couplers, 2.750 m wide, 1,435 mm gauge, 48 doors),
/// built from photographs by the local studio (`jp-train-hankyu-8000-2026-12`
/// revision 2, two independent review rounds) and written into
/// ``Map3DHankyu8000Mesh`` by `tools/train-models/glb_to_swift.py`.
///
/// Hankyu maroon with the retro front ivory sash band and roof shoulder
/// trim, silver window frames, flush CU-24 air conditioners (4.026 m) and
/// dual diamond pantographs raised to 4.770 m on cars 1 and 7. No company
/// mark, destination or fleet number is drawn.
public enum Map3DHankyu8000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1: cab car with two diamond pantographs.
        case cab = "hankyu-8000-cab"
        /// Cars 2 to 6: intermediate cars without pantographs.
        case middle = "hankyu-8000-mid"
        /// Car 7: intermediate car with two diamond pantographs.
        case middlePantograph = "hankyu-8000-mid-panto"
        /// Car 8: cab car without pantographs (turned round at the tail).
        case cabNoPantograph = "hankyu-8000-cab-nopanto"

        public var isCab: Bool { self == .cab || self == .cabNoPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hankyu8000"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// Decision 1465: the cab exclusion reach for night windows, metres:
    /// the crew door's rear window edge sits at x = 7.844 m (1.656 m from
    /// the +9.500 m coupler) while the first narrow saloon pane begins at
    /// x = 7.369 m (2.131 m from the coupler), so 1.90 m keeps all saloon
    /// windows (near 12 / far 4 extra faces per cab car vs 2.80 m) lit
    /// while leaving the windscreen and crew doors dark.
    public static let cabReach: Float = 1.9

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyMaroon, ivoryBand,
    /// roofSilver, windowFrameSilver, steel, charcoal, dark, cab_glass,
    /// glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hankyuMaroon, Map3DPalette.awningCream, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver,
        Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of `glass`: its faces, and only they, light at
    /// night; `cab_glass` (index 7) stays dark.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight fixed
    /// cars) and its cars' triangles (1,196 to 4,576) and length (19.00 m).
    static let registration = Map3DTrainRegistration(
        id: "hankyu8000",
        sets: [Map3DTrainSet.hankyu8000(), .hankyu8000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hankyu 8000 series", "阪急 8000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_190...4_600, length: 18.95...19.05)
}

extension Map3DTrainSet {
    /// Decision 1465: the Hankyu 8000 series (``Map3DHankyu8000``), always
    /// the Kobe Main Line's fixed eight cars: car 1 pantograph cab, cars
    /// 2–6 middle cars, car 7 pantograph middle car, and car 8 cab car
    /// without pantographs turned round at the tail. White headlamps only
    /// at car 1's front, red tail lamps only at car 8's back.
    static func hankyu8000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHankyu8000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .middle, .middle, .middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHankyu8000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHankyu8000.Unit) -> Map3DModelPack.Model {
                Map3DHankyu8000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true),
                        middle: model(.middle),
                        tail: litEnd(model(.cabNoPantograph).turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DHankyu8000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyu8000Mesh.encoded }
}
