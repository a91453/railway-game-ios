import Foundation
import Map3DMeshData

/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): Keihan's 8000 series, the
/// Keihan Main Line's limited express in eight fixed cars with the
/// double-deck car fourth and the Premium Car sixth, the owner's old
/// cars rebuilt to the real car's size and repainted from photographs by
/// the local studio (the private assets repository's
/// `game-art-previews/docs/art/jp-train-keihan-8000-2026-12/revision-4`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 18.90 m and the others 18.70 m over
/// their couplers (150.00 m the eight), 2.78 m wide, on the 1,435 mm
/// gauge, two lozenge pantographs on car 1 and car 7. The post-2008
/// livery: red above, yellow below, a khaki-gold waist stripe, the
/// Premium Car red all over with thin gold lines and its gold door; a
/// black mask with a silver-framed headlamp band. No company mark, dove
/// emblem, lettering or number is drawn.
public enum Map3DKeihan8000 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 8, the Mc2 8050 (turned round at the back).
        case cab = "keihan-8000-cab"
        /// Car 1, the Mc1 8000, its two pantographs.
        case cabPantograph = "keihan-8000-cab-panto"
        /// Cars 2, 3 and 5.
        case middle = "keihan-8000-mid"
        /// Car 7, the M1 8150, its two pantographs.
        case middlePantograph = "keihan-8000-mid-panto"
        /// Car 4, the double-deck TD 8800.
        case doubleDeck = "keihan-8000-dd"
        /// Car 6, the Premium Car T 8550.
        case premium = "keihan-8000-prem"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "keihan8000"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: nagasakiRed, player,
    /// slatGold, kyushuGold, gold, roofSlate, mtrRoofSilver, steel, dark,
    /// tileWhite, glass, headlamp, taillamp. The studio matched each to an
    /// existing colour from its photographs (revision 3's and 4's README):
    /// the Nagasaki tram's red for the body, the player's yellow, the
    /// Premium Car's slat gold, the Kyushu N700's gold for the waist
    /// stripe, gold, the roof slate, the MTR's roof silver, steel, dark,
    /// white tile for the insulators, the trains' glass and the game's two
    /// lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.nagasakiRed, Map3DPalette.player, Map3DPalette.slatGold, Map3DPalette.kyushuGold,
        Map3DPalette.gold, Map3DPalette.roofSlate, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DPalette.dark, Map3DPalette.tileWhite, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 10

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (912 to 3,266) and lengths (18.70 and
    /// 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "keihan8000",
        sets: [Map3DTrainSet.keihan8000(), .keihan8000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Keihan 8000 series", "京阪 8000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 900...3_300, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1291: the 8000 series (``Map3DKeihan8000``), always its
    /// eight cars whatever the train's count: car 1 with its
    /// pantographs leading, cars 2 and 3, the double-deck car fourth (``Cars/centre``), car 5, the Premium Car sixth
    /// (``Cars/fourth``), car 7 with its pantographs, and car 8 turned
    /// round at the back (decision 541's ``cycleFromFront``). The front's
    /// white lamps and the back's red ones lit (``litEnd(_:leading:)``).
    static func keihan8000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKeihan8000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.middle, .middle, .centre, .middle, .fourth, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKeihan8000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKeihan8000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKeihan8000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cabPantograph), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph), centre: model(.doubleDeck), fourth: model(.premium))
        }
    }
}

extension Map3DKeihan8000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKeihan8000Mesh.encoded }
}
