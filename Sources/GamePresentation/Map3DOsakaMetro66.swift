import Foundation
import Map3DMeshData

/// Decision 1440 (KANSAI-WAVE3-OSAKA-METRO-400-66): Osaka Metro's 66
/// series as refurbished (the earlier sets, 01 to 12), the Sakaisuji
/// Line's eight cars under the overhead wire, made new by the local studio
/// from photographs (the owner's old catalogue has no such car; the
/// private assets repository's
/// `game-art-previews/docs/art/jp-train-osaka-metro-66-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 18.90 m over their couplers, 2.84 m wide at the
/// cab (2.82 m the middle cars), on the 1,435 mm gauge; three doors a
/// side, three air conditioners on each roof; two lower-frame cross-arm
/// pantographs up on each of cars 2 and 7. Stainless with the line's
/// bright orange eaves and end stripes, a tea-brown waist band and a fine
/// white line. No company mark, destination, lettering or number is drawn.
public enum Map3DOsakaMetro66 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round).
        case cab = "osaka-metro-66-cab"
        /// Cars 3 to 6.
        case middle = "osaka-metro-66-mid"
        /// Cars 2 and 7, two pantographs each.
        case middlePantograph = "osaka-metro-66-mid-panto"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro66"

    /// How many cars its trains have: the Sakaisuji Line's eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, steel, dark,
    /// black, charcoal, orange, tea, white, glass, cab_glass, headlamp,
    /// taillamp. The studio matched each to an existing colour from its
    /// photographs (revision 2's README): the MTR trains' front and roof
    /// silver, steel, dark, the Airport MRT's mask black, the MTR's
    /// charcoal, the E500's orange, the heritage brick for the tea band,
    /// white tile, the trains' glass, the Airport MRT's hardware grey for
    /// the cab's glass (not lit) and the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark,
        Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.e500Orange, Map3DPalette.heritageBrick,
        Map3DPalette.tileWhite, Map3DTrainStyle.glass, Map3DPalette.tymetroHardware, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night (the cab's glass, index 10, stays
    /// dark).
    static let glassIndex = 9

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,432 to 4,478) and length (18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro66",
        sets: [Map3DTrainSet.osakaMetro66(), .osakaMetro66(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 66 series", "大阪地鐵 66 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_350...4_550, length: 18.85...18.95)
}

extension Map3DTrainSet {
    /// Decision 1440: the 66 series (``Map3DOsakaMetro66``), always the
    /// Sakaisuji Line's eight cars whatever the train's count: the cab car,
    /// the pantograph cars second and seventh, four middle cars between
    /// and the cab car turned round at the back. The front's white lamps
    /// and the back's red ones lit (``litEnd(_:leading:)``).
    static func osakaMetro66(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro66.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 6], ownLengths: true,
                             fixedCars: Map3DOsakaMetro66.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro66.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DOsakaMetro66.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DOsakaMetro66 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro66Mesh.encoded }
}
