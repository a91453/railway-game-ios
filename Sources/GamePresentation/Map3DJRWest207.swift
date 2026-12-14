import Foundation
import Map3DMeshData

/// Decision 1442 (JRWEST-207-321-INTEGRATE): JR West's 207 series as
/// refurbished (its Plan A renewal), a four-car set coupled to a
/// three-car set on the JR Takarazuka, Gakkentoshi and Tozai Lines, built
/// from the real car's measurements and photographs by the local studio
/// (the private assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-207-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20.00 m over their couplers, 2.95 m wide, on the
/// 1,067 mm gauge, four pairs of doors a side; scissor pantographs on
/// cars 2, 4 and 7. Stainless steel with JR West's navy window band and
/// its orange, white and navy stripes below. No company mark, emblem,
/// destination, lettering or number is drawn.
public enum Map3DJRWest207 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 5, the cab cars with no pantograph.
        case cab = "jr-west-207-cab"
        /// Cars 4 and 7, the cab cars with their pantograph (turned round:
        /// car 4 nose to nose with car 5, car 7 at the back).
        case cabPantograph = "jr-west-207-cab-panto"
        /// Cars 3 and 6.
        case middle = "jr-west-207-mid"
        /// Car 2, its pantographs.
        case middlePantograph = "jr-west-207-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest207"

    /// How many cars its trains have: a four-car set and a three-car set
    /// coupled, seven.
    public static let cars = 7

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, navyBand,
    /// orangeBand, whiteStripe, roofSilver, steel, charcoal, dark,
    /// cab_glass, glass, headlamp, taillamp. The studio matched each to an
    /// existing colour from its photographs (revision 1's README, 材質):
    /// the MTR trains' front silver, the Shinkansen's navy, the EMU700's
    /// orange, white tile, the MTR's roof silver, steel, the MTR's
    /// charcoal, dark, the trains' glass for both glasses (only the
    /// saloon's lit) and the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.shinkansenBlue, Map3DPalette.emu700Orange, Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night. The cab's glass (index 8: the
    /// windscreen, the gangway door's and crew doors' windows, the panes'
    /// dividers and their reveals) stays dark.
    static let glassIndex = 9

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (seven cars)
    /// and its cars' triangles (1,316 to 4,352) and length (20.00 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest207",
        sets: [Map3DTrainSet.jrWest207(), .jrWest207(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 207 series refurbished", "JR 西日本 207 系體質改善車", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_250...4_400, length: 19.95...20.05)
}

extension Map3DTrainSet {
    /// Decision 1442: the 207 series (``Map3DJRWest207``), always a
    /// four-car set and a three-car set coupled, whatever the train's
    /// count (decision 541's ``cycleFromFront``): car 1 leading, the
    /// pantograph car 2, car 3, car 4 (the four-car set's pantograph cab
    /// car turned round, ``Cars/centre``) nose to nose with car 5 (the
    /// three-car set's cab car, ``Cars/fourth``), car 6, and car 7 with
    /// its pantograph turned round at the back. Only the train's ends
    /// light their lamps (``litEnd(_:leading:)``): the white ones of car
    /// 1, the red ones of car 7; the lamps of cars 4 and 5, where the
    /// sets couple, stay dark.
    static func jrWest207(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest207.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .centre, .fourth, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRWest207.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest207.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest207.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph), centre: model(.cabPantograph).turned,
                        fourth: model(.cab))
        }
    }
}

extension Map3DJRWest207 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest207Mesh.encoded }
}
