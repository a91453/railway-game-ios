import Foundation
import Map3DMeshData

/// Decision 1843: Nagasaki Electric Tramway's classic high-floor
/// 200 / 211 / 300 type double-ended single-car streetcar on the 1,435 mm
/// standard gauge under DC 600 V overhead wire (11.000 m long, 2.260 m wide,
/// 3.600 m over the roof air-conditioner housing and 4.350 m over the raised
/// Z-type pantograph).
///
/// Built in the 1950s and still running across Nagasaki's street lines, the
/// 200/211/300 family wears cream upper walls over a deep traditional green
/// lower body, three-pane front and rear windshields, a central round
/// headlamp with a single left-offset red tail lamp on each end, and end
/// single-leaf boarding doors at both ends of each flank. No company mark,
/// lettering, destination text, or fleet number is drawn.
public enum Map3DNagasakiTram300 {
    public static let key = "nagasakiTram300"
    public static let name = "nagasaki-300"
    /// Single double-ended streetcar.
    public static let cars = 1
    /// Length over bumpers, metres.
    public static let length: Float = 11.000
    /// Body width, metres.
    public static let width: Float = 2.260
    /// Height to top of raised pantograph, metres.
    public static let height: Float = 4.350

    /// The short streetcar driving cab ends just before the end passenger
    /// doors (door and saloon glass begins 0.805 m from each end), so the
    /// default 2.800 m reach would darken the end door and forward saloon
    /// windows.
    public static let cabReach: Float = 0.75

    /// In mesh order: cream, nagasaki_green, roof, ac_housing, steel,
    /// maskBlack, charcoal, dark, rail, cab_glass, glass, headlamp, taillamp
    /// — every slot mapped to an existing palette colour (zero custom
    /// colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.hallWalls[4], Map3DPalette.bracketGreen, Map3DPalette.mtrRoofSilver, Map3DPalette.ballast,
        Map3DPalette.steel, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp,
        Map3DPalette.lantern,
    ]

    /// Three-pane front and rear windshields share ``Map3DTrainStyle/glass``
    /// but stay dark at night.
    static let cabGlassIndex = 9

    /// Only saloon side windows and passenger-door panes light at night
    /// (42 panes on near and far meshes).
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiTram300Mesh.encoded }

    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let modelName = name + (far ? "-far" : "")
        guard let text = encoded[modelName], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: modelName, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "nagasakiTram300",
        sets: [Map3DTrainSet.nagasakiTram300(), .nagasakiTram300(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nagasaki Tram 200 / 211 / 300 type", "長崎電氣軌道 200／211／300 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_700...3_700, length: 10.90...11.10)
}

extension Map3DTrainSet {
    /// Decision 1843: Nagasaki Electric Tramway 200 / 211 / 300 type
    /// (``Map3DNagasakiTram300``), one double-ended single car with lamp
    /// lenses lit at its leading end (`head`) and both ends (`single`).
    static func nagasakiTram300(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNagasakiTram300.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1,
                             far: far ? nil : key + "Far") {
            let car = litLenses(Map3DNagasakiTram300.model(far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true)
                    .model(named: Map3DNagasakiTram300.name + (far ? "-far" : "")), front: true)
            return Cars(head: car, middle: nil, tail: nil, single: litLenses(car, front: false))
        }
    }
}
