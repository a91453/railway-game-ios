import Foundation
import Map3DMeshData

/// Decision 1442 (JRWEST-207-321-INTEGRATE): JR West's 321 series, the
/// seven-car D sets of the JR Takarazuka, Gakkentoshi and Tozai Lines,
/// the owner's old cars rebuilt to the real car's size and repainted from
/// photographs by the local studio (the private assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-321-2026-12/revision-3`,
/// its `tools/build.py`; reviewed three rounds) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20.00 m over their couplers, 2.95 m wide, on the
/// 1,067 mm gauge, four pairs of doors a side; single-arm pantographs on
/// cars 2, 5 and 7. Stainless steel with JR West's navy window band and
/// its navy, white and orange stripes below. No company mark, emblem,
/// destination, lettering or number is drawn.
public enum Map3DJRWest321 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1, the cab car with no pantograph.
        case cab = "jr-west-321-cab"
        /// Car 7, the cab car with its pantograph (turned round at the back).
        case cabPantograph = "jr-west-321-cab-panto"
        /// Cars 3, 4 and 6.
        case middle = "jr-west-321-mid"
        /// Cars 2 and 5, their pantograph at the −x end.
        case middlePantograph = "jr-west-321-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest321"

    /// How many cars its trains have: a D set's fixed seven.
    public static let cars = 7

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, door,
    /// roofSilver, navyBand, whiteStripe, orangeBand, steel, charcoal,
    /// dark, cab_glass, glass, headlamp, fog, taillamp. The studio matched
    /// each to an existing colour from its photographs (revision 3's
    /// README, 實照與色票): the MTR trains' front silver for the body and
    /// the doors and their roof silver, the Shinkansen's navy, white tile,
    /// the TEMU1000's orange (the reviewer's pick), steel, the MTR's
    /// charcoal under the floor, dark, the trains' glass for both glasses
    /// (only the saloon's lit), the game's white lamp, the Kagoshima
    /// tram's yellow for the fog lamps and the lantern red: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.shinkansenBlue,
        Map3DPalette.tileWhite, Map3DPalette.temu1000Orange, Map3DPalette.steel, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.kagoshimaYellow, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night. The cab's glass (index 9: the
    /// windscreen, the crew doors' windows, the panes' dividers and the
    /// destination blind) stays dark.
    static let glassIndex = 10

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (seven cars)
    /// and its cars' triangles (1,200 to 4,969) and length (20.00 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest321",
        sets: [Map3DTrainSet.jrWest321(), .jrWest321(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 321 series", "JR 西日本 321 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_150...5_000, length: 19.95...20.05)
}

extension Map3DTrainSet {
    /// Decision 1442: the 321 series (``Map3DJRWest321``), always a D
    /// set's seven cars whatever the train's count: car 1 leading, the
    /// pantograph cars second and fifth, the middle cars 3, 4 and 6, and
    /// car 7 with its pantograph turned round at the back (decision 541's
    /// ``cycleFromFront``). The front's white lamps and the back's red
    /// ones lit (``litEnd(_:leading:)``).
    static func jrWest321(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest321.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRWest321.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest321.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest321.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DJRWest321 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest321Mesh.encoded }
}
