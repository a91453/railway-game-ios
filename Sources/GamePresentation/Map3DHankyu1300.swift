import Foundation
import Map3DMeshData

/// Decision 1468 (HANKYU-1300-INTEGRATE): Hankyu's 1300 series, the
/// Kyoto Main Line and Osaka Metro Sakaisuji Line through-running eight
/// fixed cars (`1 Tc1300 (cab) – 2 M1800 (mid-panto, dual < >
/// single-arm pantographs) – 3 M'1900 (mid) – 4 T1350 (mid) – 5 T1450
/// (mid) – 6 M1850 (mid-panto) – 7 M'1950 (mid) – 8 Tc1400 (cab turned
/// round)`, 151.200 m over couplers, 2.825 m wide over thresholds,
/// 1,435 mm gauge, 48 doors), built over the author's original shell by
/// the local studio (`jp-train-hankyu-1300-2026-12` revision 1, two
/// independent review rounds) and written into ``Map3DHankyu1300Mesh``
/// by `tools/train-models/glb_to_swift.py`.
///
/// Hankyu maroon with ivory roof brow band, roof silver shrouds
/// (`3.970 m`), silver window frames, dual outward-splayed PT7105-B-M
/// single-arm pantographs raised to `4.770 m` on cars 2 and 6, and
/// three 1.300 m double doors a side. No company mark, destination or
/// fleet number is drawn.
public enum Map3DHankyu1300 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round at the tail).
        case cab = "hankyu-1300-cab"
        /// Cars 3, 4, 5 and 7: intermediate cars without pantographs.
        case middle = "hankyu-1300-mid"
        /// Cars 2 and 6: intermediate cars with dual single-arm pantographs.
        case middlePantograph = "hankyu-1300-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hankyu1300"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// Decision 1468: the cab exclusion reach for night windows, metres:
    /// the crew door's rear glass edge sits 1.192 m from the +9.450 m
    /// coupler while the first narrow saloon pane begins 1.580 m from the
    /// coupler, so 1.386 m lights the narrow saloon window behind the cab
    /// on both end cars while keeping `cab_glass` dark.
    public static let cabReach: Float = 1.386

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyMaroon, ivoryRoof,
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
    /// cars) and its cars' triangles (1,404 to 4,821) and length (18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "hankyu1300",
        sets: [Map3DTrainSet.hankyu1300(), .hankyu1300(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hankyu 1300 series", "阪急 1300 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_400...4_900, length: 18.85...18.95)
}

extension Map3DTrainSet {
    /// Decision 1468: the Hankyu 1300 series (``Map3DHankyu1300``), always
    /// fixed eight cars: car 1 cab (`Tc1300`), car 2 double-pantograph
    /// (`M1800`), cars 3–5 middle (`M'1900`, `T1350`, `T1450`), car 6
    /// double-pantograph (`M1850`), car 7 middle (`M'1950`), and car 8 cab
    /// turned round (`Tc1400`). Headlamps only at car 1's front, tail
    /// lamps only at car 8's back.
    static func hankyu1300(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHankyu1300.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .middle, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHankyu1300.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHankyu1300.Unit) -> Map3DModelPack.Model {
                Map3DHankyu1300.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true),
                        middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DHankyu1300 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyu1300Mesh.encoded }
}
