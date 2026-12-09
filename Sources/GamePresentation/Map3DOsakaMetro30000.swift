import Foundation
import Map3DMeshData

/// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): Osaka Metro's
/// 30000 series as the Midosuji Line runs it (its 31 series, sets 31601
/// to 31622), ten cars on the third rail, made new by the local studio
/// from photographs (the owner's old catalogue has no such car; the
/// private assets repository's
/// `game-art-previews/docs/art/jp-train-osaka-metro-30000-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab car 18.90 m to its coupler, the middle
/// cars 18.70 m, 2.88 m wide, on the 1,435 mm gauge; four pairs of doors a
/// side and a shoe on each bogie for the third rail, no pantograph.
/// Unpainted stainless with the Midosuji Line's red bands and fine white
/// and pink lines, a black mask. No company mark, destination, lettering
/// or number is drawn.
public enum Map3DOsakaMetro30000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 10 (10 turned round).
        case cab = "osaka-metro-30000-cab"
        /// Cars 2 to 9.
        case middle = "osaka-metro-30000-mid"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro30000"

    /// How many cars its trains have: the Midosuji Line's ten.
    public static let cars = 10

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, roofSilver,
    /// red, white, pink, mask, charcoal, steel, dark, glass, headlamp,
    /// taillamp. The studio matched each to an existing colour from its
    /// photographs (revision 1's README): the MTR trains' stainless and
    /// roof silver, the Airport Express's red, white tile, the temple
    /// columns' rose for the pink line, the EMU3000's black for the mask,
    /// the MTR's charcoal, steel, dark, the trains' glass and the game's
    /// two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrRed, Map3DPalette.tileWhite,
        Map3DPalette.taipeiTempleColumnRose, Map3DPalette.emu3000Black, Map3DPalette.mtrCharcoal, Map3DPalette.steel,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 9

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (ten cars)
    /// and its cars' triangles (1,388 to 3,676) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro30000",
        sets: [Map3DTrainSet.osakaMetro30000(), .osakaMetro30000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 30000 series", "大阪地鐵 30000 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_300...3_700, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1274: the 30000 series (``Map3DOsakaMetro30000``), always
    /// the Midosuji Line's ten cars whatever the train's count: the cab
    /// car, eight middle cars and the cab car turned round at the back.
    /// The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``).
    static func osakaMetro30000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro30000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro30000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro30000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DOsakaMetro30000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro30000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro30000Mesh.encoded }
}
