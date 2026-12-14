import Foundation
import Map3DMeshData

/// Decision 1455 (KITA-OSAKA-9000-INTEGRATE): the Kita-Osaka Kyuko's 9000
/// series "POLESTAR II", ten fixed cars (4M6T) that run through onto the
/// Osaka Metro Midosuji Line, made new by the local studio from
/// photographs (revision 2) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 18.90 m over the cab cars' couplers and 18.70 m
/// over the middle cars' (18.20 m and 18.00 m bodies), 2.80 m wide (2.88 m
/// over the collector shoes), on the 1,435 mm gauge, four doors a side;
/// two low, wide air conditioners on each roof (3.88 m). Third-rail
/// current, so no pantograph. Maroon above, ivory below, a thin red band
/// at the waist. No commemorative plate, company mark, destination,
/// lettering or number is drawn.
public enum Map3DKitaOsaka9000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 10 (10 turned round).
        case cab = "kita-osaka-9000-cab"
        /// Cars 2 to 9.
        case middle = "kita-osaka-9000-mid"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kitaOsaka9000"

    /// How many cars its trains have: the Midosuji Line's ten.
    public static let cars = 10

    /// How far from a lamp end a window is the cab's
    /// (``Map3DTrainLights/cabReach(for:)``): its first passenger door's
    /// glass begins 2.31 to 2.33 m from the coupler, inside the default
    /// 2.80 m, so 2.10 m lights that door as the others while the cab's
    /// glass (its own dark material) stays dark.
    public static let cabReach: Float = 2.1

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: maroon, cream, red, roof,
    /// silver, steel, cab_glass, mask, glass, charcoal, headlamp,
    /// taillamp. The studio matched each to an existing colour from its
    /// photographs (revision 2's README): Hankyu's maroon, the terrazzo's
    /// ivory, the trains' red for the waist band (not the tail lamps'
    /// red, so the band never lights as a lamp), the MTR trains' roof and
    /// front silver, steel, dark for the cab's glass and the mask (not
    /// lit), the trains' glass, the MTR's charcoal and the game's two
    /// lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hankyuMaroon, Map3DPalette.terrazzo, Map3DPalette.trainRed, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.steel, Map3DPalette.dark, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DPalette.mtrCharcoal, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night (the cab's glass, index 6, stays
    /// dark).
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (ten cars)
    /// and its cars' triangles (1,436 to 3,960) and length (18.70 and
    /// 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "kitaOsaka9000",
        sets: [Map3DTrainSet.kitaOsaka9000(), .kitaOsaka9000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kita-Osaka Kyuko 9000 series", "北大阪急行 9000 形", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_400...4_000, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1455: the 9000 series (``Map3DKitaOsaka9000``), always
    /// ten cars whatever the train's count: the cab car, eight middle cars
    /// and the cab car turned round at the back, 187.40 m; no pantograph
    /// (third rail). The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``). Its four doors a side stand evenly about
    /// each car's middle, so the turned car 10's doors fall where car 1's
    /// do.
    static func kitaOsaka9000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKitaOsaka9000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true,
                             fixedCars: Map3DKitaOsaka9000.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKitaOsaka9000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKitaOsaka9000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DKitaOsaka9000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKitaOsaka9000Mesh.encoded }
}
