import Foundation
import Map3DMeshData

/// Decision 1294 (KANSAI-4-FLAGSHIP-TRAINS-INTEGRATE): JR West's 281
/// series, the Kansai Airport limited express "Haruka"'s six-car basic
/// sets (cars 1 to 6, the 271 series' three coupled behind them), the
/// owner's old cars rebuilt to the real car's size and repainted from
/// photographs by the local studio (the private assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-281-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 20.74 m and the others 20.00 m over
/// their couplers, 2.915 m wide, on the 1,067 mm gauge, a WPS27D
/// pantograph on cars 2 and 5. White with blue shoulders, blue squares
/// along the windows and the blue dome over the cab; car 1 the Green car
/// with its larger windows. No company mark, emblem, destination,
/// lettering or number is drawn.
public enum Map3DJRWest281 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1, the KuRo 280 Green car.
        case cabGreen = "jr-west-281-cab-green"
        /// Car 6, the KuHa 281 (turned round at the back), its luggage door.
        case cab = "jr-west-281-cab"
        /// Cars 3 and 4, the SaHa 281.
        case middle = "jr-west-281-mid"
        /// Cars 2 and 5, the MoHa 281, its pantograph.
        case middlePantograph = "jr-west-281-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabGreen }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest281"

    /// How many cars its trains have: the six-car basic set.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyWhite, door, blue,
    /// roofSlate, roofSilver, steel, dark, glass, headlamp, taillamp. The
    /// studio matched each to an existing colour from its photographs (its
    /// README): white tile for the body and the doors, the canopies' blue,
    /// the roof slate, the MTR's roof silver, steel, dark, the trains'
    /// glass and the game's two lamps: no new colour (the 271's own).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.tileWhite, Map3DPalette.canopy, Map3DPalette.roofSlate,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 7

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,100 to 3,494) and lengths (20.00 and
    /// 20.74 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest281",
        sets: [Map3DTrainSet.jrWest281(), .jrWest281(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 281 series Haruka", "JR 西日本 281 系 HARUKA", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_050...3_550, length: 19.95...20.8)
}

extension Map3DTrainSet {
    /// Decision 1294: the 281 series (``Map3DJRWest281``), always its six
    /// cars whatever the train's count: the Green car 1 leading, car 2
    /// with its pantograph, cars 3 and 4, car 5 with its pantograph and
    /// car 6 turned round at the back (decision 541's ``cycleFromFront``).
    /// The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``). Not yet on a line: the Kansai Airport
    /// Line is not on sale.
    static func jrWest281(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest281.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRWest281.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest281.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest281.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cabGreen), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DJRWest281 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest281Mesh.encoded }
}
