import Foundation
import Map3DMeshData

/// Decision 1450 (HANKYU-1000-INTEGRATE): Hankyu's 1000 series, the Kobe
/// and Takarazuka Lines' eight fixed cars, the owner's old cars rebuilt to
/// the real car's size and repainted from photographs by the local studio
/// (the studio's revision 1, reviewed twice by another AI family) and
/// written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 19.00 m each over their couplers, 2.77 m wide,
/// on the 1,435 mm gauge, three pairs of doors a side; two single-arm
/// pantographs on cars 2 and 6, raised to 4.77 m. Hankyu maroon under an
/// ivory roof edge, silver window frames and skirt. No company mark, logo,
/// lettering or number is drawn.
public enum Map3DHankyu1000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round).
        case cab = "hankyu-1000-cab"
        /// Cars 3, 4, 5 and 7.
        case middle = "hankyu-1000-mid"
        /// Cars 2 and 6, two pantographs each, their elbows towards −x.
        case middlePantograph = "hankyu-1000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hankyu1000"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyMaroon, ivoryRoof,
    /// roofSilver, windowFrameSilver, steel, charcoal, dark, cab_glass,
    /// glass, headlamp, taillamp. The studio matched each to an existing
    /// colour from its photographs (revision 1's README, 材質與實照自查):
    /// Hankyu maroon (``Map3DPalette/hankyuMaroon``), the shop awnings'
    /// cream for the ivory, the MTR trains' roof and front silver, steel,
    /// the MTR's charcoal, dark, the trains' glass for both glasses (only
    /// the saloon's lit), the game's white lamp and the lantern red: no new
    /// colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hankyuMaroon, Map3DPalette.awningCream, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver,
        Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night. The cab's glass (index 7: the
    /// windscreen and the crew doors' windows) stays dark.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,244 to 4,597) and length (19.00 m).
    static let registration = Map3DTrainRegistration(
        id: "hankyu1000",
        sets: [Map3DTrainSet.hankyu1000(), .hankyu1000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hankyu 1000 series", "阪急 1000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_200...4_650, length: 18.95...19.05)
}

extension Map3DTrainSet {
    /// Decision 1450: the 1000 series (``Map3DHankyu1000``), always its
    /// eight cars whatever the train's count: car 1 leading, the
    /// pantograph cars second and sixth, the middle cars 3, 4, 5 and 7, and
    /// the cab car turned round at the back (decision 541's
    /// ``cycleFromFront``). The front's white lamps and the back's red
    /// ones lit (``litEnd(_:leading:)``). Its three doors a side stand
    /// evenly about each car's middle, so the turned car 8's doors fall
    /// where car 1's do.
    static func hankyu1000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHankyu1000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .middle, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHankyu1000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHankyu1000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DHankyu1000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DHankyu1000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyu1000Mesh.encoded }
}
