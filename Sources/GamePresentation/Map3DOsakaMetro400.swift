import Foundation
import Map3DMeshData

/// Decision 1440 (KANSAI-WAVE3-OSAKA-METRO-400-66): Osaka Metro's 400
/// series as the Chuo Line runs it, six cars on the third rail, made new
/// by the local studio from photographs (the owner's old catalogue has no
/// such car; the private assets repository's
/// `game-art-previews/docs/art/jp-train-osaka-metro-400-2026-12/revision-3`,
/// its `tools/build.py`; reviewed, its roof rebuilt and reviewed again)
/// and written here by `tools/train-models/glb_to_swift.py` (``encoded``,
/// millimetres).
///
/// The real cars' size: the cab car 18.90 m to its coupler, the middle
/// cars 18.70 m, 2.80 m wide, on the 1,435 mm gauge; four doors a side and
/// a shoe on each bogie for the third rail, no pantograph. Silver with the
/// black octagonal mask and its fine green ring, the doors green and blue
/// (the cab car blue, green, green, green from −x; the middle cars blue,
/// green, green, blue). No company mark, destination, lettering or number
/// is drawn.
public enum Map3DOsakaMetro400 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "osaka-metro-400-cab"
        /// Cars 2 to 5.
        case middle = "osaka-metro-400-mid"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro400"

    /// How many cars its trains have: the Chuo Line's six.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, green, blue,
    /// mask, cab_glass, glass, steel, charcoal, headlamp, taillamp. The
    /// studio matched each to an existing colour from its photographs
    /// (revision 3's README): the MTR trains' front and roof silver, the
    /// Kagoshima tram's green, the EMU800's navy for the blue doors, the
    /// EMU3000's black for the mask, dark for the cab's glass (not lit),
    /// the trains' glass, steel, the MTR's charcoal and the game's two
    /// lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.kagoshimaGreen, Map3DPalette.emu800Navy,
        Map3DPalette.emu3000Black, Map3DPalette.dark, Map3DTrainStyle.glass, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night (the cab's glass, index 5, stays
    /// dark).
    static let glassIndex = 6

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,420 to 3,888) and lengths (18.70 m and
    /// 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro400",
        sets: [Map3DTrainSet.osakaMetro400(), .osakaMetro400(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 400 series", "大阪地鐵 400 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_350...3_950, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1440: the 400 series (``Map3DOsakaMetro400``), always the
    /// Chuo Line's six cars whatever the train's count: the cab car, four
    /// middle cars and the cab car turned round at the back. The front's
    /// white lamps and the back's red ones lit (``litEnd(_:leading:)``).
    static func osakaMetro400(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro400.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro400.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro400.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DOsakaMetro400.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro400 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro400Mesh.encoded }
}
