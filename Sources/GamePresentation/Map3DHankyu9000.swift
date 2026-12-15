import Foundation
import Map3DMeshData

/// Decision 1466 (HANKYU-9000-INTEGRATE): Hankyu's 9000 series, the
/// Takarazuka Main Line's continuous ivory side-fairing eight fixed cars
/// (`1 cab (Mc1 9000, two PT7105-B-M pantographs) – 5 middle – 1
/// middle-pantograph (M1 9500, two PT7105-B-M pantographs) – 1
/// cab-nopanto (Mc2 9100 turned round)`, 152.000 m over couplers, 2.750 m
/// wide, 1,435 mm gauge, 48 doors), built from photographs by the local
/// studio (`jp-train-hankyu-9000-2026-12` revision 2, two independent
/// review rounds) and written into ``Map3DHankyu9000Mesh`` by
/// `tools/train-models/glb_to_swift.py`.
///
/// Hankyu maroon with continuous ivory roof side fairings, arched front
/// brow, steel gangway frame and roof grilles, two PT7105-B-M single-arm
/// pantographs raised to 4.770 m on cars 1 and 7, and V-shaped end
/// gangways. No company mark, destination or fleet number is drawn.
public enum Map3DHankyu9000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1: cab car with two single-arm pantographs.
        case cab = "hankyu-9000-cab"
        /// Cars 2 to 6: intermediate cars without pantographs.
        case middle = "hankyu-9000-mid"
        /// Car 7: intermediate car with two single-arm pantographs.
        case middlePantograph = "hankyu-9000-mid-panto"
        /// Car 8: cab car without pantographs (turned round at the tail).
        case cabNoPantograph = "hankyu-9000-cab-nopanto"

        public var isCab: Bool { self == .cab || self == .cabNoPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hankyu9000"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// Decision 1466: the cab exclusion reach for night windows, metres:
    /// the crew door's rear window edge sits 1.603 m near / 1.625 m far
    /// from the +9.500 m coupler while the first narrow saloon pane begins
    /// at x = 7.305 m (2.195 m from the coupler), so 1.95 m keeps all
    /// saloon windows lit while leaving the windscreen and crew doors dark.
    public static let cabReach: Float = 1.95

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyMaroon, ivoryRoof,
    /// roofSilver, frameSilver, steel, charcoal, dark, cab_glass, glass,
    /// headlamp, taillamp.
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
    /// cars) and its cars' triangles (1,216 to 4,590) and length (19.00 m).
    static let registration = Map3DTrainRegistration(
        id: "hankyu9000",
        sets: [Map3DTrainSet.hankyu9000(), .hankyu9000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hankyu 9000 series", "阪急 9000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_210...4_650, length: 18.95...19.05)
}

extension Map3DTrainSet {
    /// Decision 1466: the Hankyu 9000 series (``Map3DHankyu9000``), always
    /// the fixed eight cars: car 1 pantograph cab, cars 2–6 middle cars,
    /// car 7 pantograph middle car, and car 8 cab car without pantographs
    /// turned round at the tail. White headlamps only at car 1's front, red
    /// tail lamps only at car 8's back.
    static func hankyu9000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHankyu9000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .middle, .middle, .middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHankyu9000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHankyu9000.Unit) -> Map3DModelPack.Model {
                Map3DHankyu9000.model(unit, far: far)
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

extension Map3DHankyu9000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyu9000Mesh.encoded }
}
