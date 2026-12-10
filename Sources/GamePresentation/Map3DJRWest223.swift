import Foundation
import Map3DMeshData

/// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): JR West's 223
/// series 2000 subseries, the Special Rapid Service's stainless cars of
/// the JR Kyoto and Kobe Lines, the owner's old cars rebuilt to the real
/// car's size and repainted from photographs by the local studio (the
/// private assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-223-2000-2026-12/revision-3`,
/// its `tools/build.py`; reviewed three rounds) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): its fourth round
/// (`revision-4`), the cab front's upper face painted again from the
/// photographs: the black mask inside silver A-pillars and a thin silver
/// brow, the gangway door's two steel posts up to the brow, where the
/// third round's whole upper face was one flat black shape; everything
/// else as the third round.
///
/// The real cars' size: 20 m each with half the gap to the next (the cab
/// car's body from 10.00 m behind its middle to its coupler 10.10 m ahead),
/// 2.95 m wide, on the 1,067 mm gauge, the WPS27D pantograph raised over
/// the motor cars. Unpainted stainless with JR West's brown window band
/// and its thin brown, white, blue and beige stripes; a black mask with
/// white headlamps and red tail lamps. No company mark, destination,
/// lettering or number is drawn.
public enum Map3DJRWest223 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// The KuHa 222, the cab car with no pantograph.
        case cab = "jr-west-223-2000-cab"
        /// The KuMoHa 223, the cab car with a pantograph (at the back of
        /// a W set).
        case cabPantograph = "jr-west-223-2000-cab-panto"
        /// The SaHa 223.
        case middle = "jr-west-223-2000-mid"
        /// The MoHa 223, its pantograph and the inverter boxes under it.
        case middlePantograph = "jr-west-223-2000-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest223"

    /// How many cars its trains have: a W set's eight, the Special Rapid
    /// Service's longest one unit.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, roofSilver,
    /// brownBand, brownLine, whiteStripe, blueStripe, beigeStripe, dark,
    /// steel, glass, headlamp, taillamp. The studio matched each to an
    /// existing colour from its photographs (revision 1's README, 顏色):
    /// the MTR trains' stainless and roof silver, the ballast's insulator
    /// brown for the window band and the studio stations' timber for the
    /// thin line, white tile, the canopies' blue and the third rail
    /// cover's beige for the stripes, dark, steel, the trains' glass and
    /// the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.trackInsulator, Map3DPalette.timberSiding,
        Map3DPalette.tileWhite, Map3DPalette.canopy, Map3DPalette.thirdRailCover, Map3DPalette.dark,
        Map3DPalette.steel, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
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

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,152 to 3,986, decision 1291's fourth
    /// round) and lengths (20.00 m, the cab cars 20.10 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest223",
        sets: [Map3DTrainSet.jrWest223(), .jrWest223(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 223 series 2000", "JR 西日本 223 系 2000 番台", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_100...4_000, length: 19.9...20.15)
}

extension Map3DTrainSet {
    /// Decision 1274: the 223 series 2000 (``Map3DJRWest223``), always a W
    /// set's eight cars whatever the train's count: the KuHa 222 leading,
    /// the MoHa 223 second and fifth, the SaHa 223 between, and the KuMoHa
    /// 223 turned round at the back. The front's white lamps and the
    /// back's red ones lit (``litEnd(_:leading:)``).
    static func jrWest223(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest223.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 4], ownLengths: true,
                             fixedCars: Map3DJRWest223.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest223.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest223.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DJRWest223 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest223Mesh.encoded }
}
