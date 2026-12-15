import Foundation
import Map3DMeshData

/// Decision 1467 (KITA-OSAKA-8000-INTEGRATE): the Kita-Osaka Kyuko's
/// 8000 series "POLESTAR" (`1 cab (8000 Tc1) – 2..9 mid (8100..8800,
/// eight middle cars) – 10 cab (8900 Tc2 turned round)`, 187.400 m over
/// couplers, 2.880 m wide, 1,435 mm gauge, DC 750 V third rail with
/// collector shoes and no pantograph, 80 doors), built from photographs
/// by the local studio (`jp-train-kita-osaka-8000-2026-12` revision 3,
/// two independent review rounds) and written into
/// ``Map3DKitaOsaka8000Mesh`` by `tools/train-models/glb_to_swift.py`.
///
/// Warm ivory body with maroon waist stripe, red upper fascia/cantrail
/// around the front saloon door, dual inner white headlamps and outer red
/// tail lenses, four double doors a side, and flush rooftop air
/// conditioners. No fleet number, brand mark or destination text is drawn.
public enum Map3DKitaOsaka8000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 10 (10 turned round).
        case cab = "kita-osaka-8000-cab"
        /// Cars 2 to 9.
        case middle = "kita-osaka-8000-mid"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kitaOsaka8000"

    /// How many cars its trains have: the Namboku Line's fixed ten.
    public static let cars = 10

    /// Decision 1467: the cab exclusion reach for night windows, metres:
    /// the crew door's rear window edge sits 1.590 m from the +9.450 m
    /// coupler while the first passenger door's lit pane begins 2.355 m
    /// from the coupler (2.360 m far), so 2.10 m lights all saloon doors
    /// and windows while leaving `cab_glass` and the ivory crew door dark.
    public static let cabReach: Float = 2.1

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: maroon, bodyIvory, red,
    /// roof, silver, steel, cab_glass, dark, glass, charcoal, headlamp,
    /// taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hankyuMaroon, Map3DPalette.terrazzo, Map3DPalette.trainRed, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.steel, Map3DTrainStyle.glass, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DPalette.mtrCharcoal, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of `glass`: its faces, and only they, light at
    /// night; `cab_glass` (index 6) stays dark.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (ten fixed
    /// cars) and its cars' triangles (1,416 to 3,928) and lengths
    /// (18.70 m and 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "kitaOsaka8000",
        sets: [Map3DTrainSet.kitaOsaka8000(), .kitaOsaka8000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kita-Osaka Kyuko 8000 series", "北大阪急行 8000 形", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_400...4_000, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1467: the Kita-Osaka Kyuko 8000 series "POLESTAR"
    /// (``Map3DKitaOsaka8000``), always ten fixed cars: car 1, eight
    /// middle cars, and car 10 turned round at the back. Inner white
    /// headlamps only at car 1's front, outer red tail lamps only at car
    /// 10's back.
    static func kitaOsaka8000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKitaOsaka8000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DKitaOsaka8000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKitaOsaka8000.Unit) -> Map3DModelPack.Model {
                Map3DKitaOsaka8000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DKitaOsaka8000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKitaOsaka8000Mesh.encoded }
}
