import Foundation
import Map3DMeshData

/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): JR West's 271 series, the
/// Kansai Airport limited express "Haruka"'s three-car sets (cars 7 to
/// 9, coupled to the 281 series' six), the owner's old cars rebuilt to
/// the real car's size and repainted from photographs by the local studio
/// (the private assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-271-2026-12/revision-5`,
/// its `tools/build.py`; reviewed three rounds) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 20.85 m and the middle car 20.00 m
/// (61.70 m the three), 2.92 m wide, on the 1,067 mm gauge, a WPS28E
/// pantograph on car 9. White with the blue dome over the cab, blue
/// shoulders and a blue band at the skirt. No company mark, emblem,
/// destination, lettering or number is drawn.
public enum Map3DJRWest271 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 9, the KuMoHa 271, its pantograph (towards Kansai Airport).
        case cab = "jr-west-271-cab"
        /// Car 8, the MoHa 270 (turned round).
        case middle = "jr-west-271-mid"
        /// Car 7, the KuMoHa 270 with the accessible toilet (turned round
        /// at the back, towards Kyoto).
        case cabToilet = "jr-west-271-cab-wc"

        public var isCab: Bool { self != .middle }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest271"

    /// How many cars its trains have: the three-car set.
    public static let cars = 3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyWhite, door, blue,
    /// roofSlate, roofSilver, steel, dark, glass, headlamp, taillamp. The
    /// studio matched each to an existing colour from its photographs (its
    /// README): white tile for the body and the doors, the canopies' blue,
    /// the roof slate, the MTR's roof silver, steel, dark, the trains'
    /// glass and the game's two lamps: no new colour.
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

    /// Decision 782: its set, near and far, its showcase row (three cars)
    /// and its cars' triangles (1,296 to 5,456) and lengths (20.00 and
    /// 20.85 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest271",
        sets: [Map3DTrainSet.jrWest271(), .jrWest271(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 271 series Haruka", "JR 西日本 271 系 HARUKA", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_250...5_500, length: 19.95...20.9)
}

extension Map3DTrainSet {
    /// Decision 1291: the 271 series (``Map3DJRWest271``), always its three
    /// cars whatever the train's count: car 9 with its pantograph leading,
    /// car 8 and car 7 turned round at the back. The front's white lamps
    /// and the back's red ones lit (``litEnd(_:leading:)``). Not yet on a
    /// line: the Kansai Airport Line is not on sale.
    static func jrWest271(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest271.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DJRWest271.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest271.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest271.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle).turned,
                        tail: litEnd(model(.cabToilet).turned, leading: false), single: nil)
        }
    }
}

extension Map3DJRWest271 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest271Mesh.encoded }
}
