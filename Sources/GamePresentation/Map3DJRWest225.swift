import Foundation
import Map3DMeshData

/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): JR West's 225 series 100
/// subseries, the newer stainless cars of the JR Kyoto and Kobe Lines'
/// Special Rapid Service, the owner's old cars rebuilt to the real car's
/// size and repainted from photographs by the local studio (the private
/// assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-225-100-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice after the owner sent the first
/// round back, decision 1282) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20 m each with half the gap to the next, 2.95 m
/// wide (2.99 m over the cab cars' side boards), on the 1,067 mm gauge,
/// WPS28E pantographs raised over the motor cars. Unpainted stainless
/// with a brown frame round each window group and the thin brown, white,
/// blue and beige stripes; a steel-grey mask round the windscreen inside
/// a silver brow and A-pillars, white headlamps and red tail lamps in
/// almond-shaped housings. No company mark, destination, lettering or
/// number is drawn.
public enum Map3DJRWest225 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// The KuMoHa 224, the cab car with no pantograph (car 1 of an I
        /// set).
        case cab = "jr-west-225-100-cab"
        /// The KuMoHa 225, the cab car with a pantograph (car 8, turned
        /// round).
        case cabPantograph = "jr-west-225-100-cab-panto"
        /// The MoHa 224 (cars 3, 4, 6 and 7).
        case middle = "jr-west-225-100-mid"
        /// The MoHa 225 with one pantograph (car 5).
        case middlePantograph = "jr-west-225-100-mid-panto"
        /// The MoHa 225 with two (car 2).
        case middleTwoPantographs = "jr-west-225-100-mid-panto2"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest225"

    /// How many cars its trains have: an I set's eight, the Special Rapid
    /// Service's longest one unit.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, roofSilver,
    /// brownBand, brownLine, whiteStripe, blueStripe, beigeStripe, dark,
    /// steel, glass, headlamp, taillamp; the 223 series 2000's twelve
    /// (``Map3DJRWest223/meshPalette``), the studio's own table: no new
    /// colour.
    static let meshPalette: [UInt32] = Map3DJRWest223.meshPalette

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
    /// and its cars' triangles (1,176 to 5,012) and length (20 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest225",
        sets: [Map3DTrainSet.jrWest225(), .jrWest225(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 225 series 100", "JR 西日本 225 系 100 番台", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_100...5_100, length: 19.95...20.05)
}

extension Map3DTrainSet {
    /// Decision 1291: the 225 series 100 (``Map3DJRWest225``), always an I
    /// set's eight cars whatever the train's count: the KuMoHa 224
    /// leading, the two-pantograph MoHa 225 second, the one-pantograph
    /// MoHa 225 fifth (``Cars/centre``), the MoHa 224 between, and the
    /// KuMoHa 225 turned round at the back. The front's white lamps and
    /// the back's red ones lit (``litEnd(_:leading:)``).
    static func jrWest225(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest225.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1], centreCars: [4], ownLengths: true,
                             fixedCars: Map3DJRWest225.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest225.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest225.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middleTwoPantographs), centre: model(.middlePantograph))
        }
    }
}

extension Map3DJRWest225 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest225Mesh.encoded }
}
