import Foundation
import Map3DMeshData

/// Decision 1843: Kumamoto City Tram's classic high-floor 1200 / 1350 type
/// double-ended single-car streetcar on the 1,435 mm standard gauge under
/// DC 600 V overhead wire (12.000 m long, 2.306 m wide, 3.805 m over the
/// roof air-conditioner housing and 4.450 m over the raised Z-type
/// pantograph).
///
/// The 1200 and 1350 types share a classic ivory-and-green livery, curved
/// three-pane front and rear windshields, a single central round headlamp
/// flanked by amber marker and red tail lamps, and point-symmetric front
/// and centre passenger doors. No company mark, lettering, destination text,
/// or fleet number is drawn.
public enum Map3DKumamotoTram1200 {
    public static let key = "kumamotoTram1200"
    public static let name = "kumamoto-1200"
    /// Single double-ended streetcar.
    public static let cars = 1
    /// Length over bumpers, metres.
    public static let length: Float = 12.000
    /// Body width, metres.
    public static let width: Float = 2.306
    /// Height to top of raised pantograph, metres.
    public static let height: Float = 4.450

    /// The compact streetcar cab ends immediately ahead of the front door
    /// (saloon/door glass begins 0.723 m from each end), so the default
    /// 2.800 m reach would extinguish the front door and forward side windows.
    public static let cabReach: Float = 0.65

    /// In mesh order: ivory, kumamoto_green, roof, steel, maskBlack,
    /// charcoal, dark, rail, cab_glass, glass, headlamp, marker_amber,
    /// taillamp — every slot mapped to an existing palette colour (zero
    /// custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.awningCream, Map3DPalette.kagoshimaGreen, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DPalette.rail,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.temu1000Orange,
        Map3DPalette.lantern,
    ]

    /// Three-pane curved front and rear windshields share
    /// ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 8

    /// Only saloon side windows and passenger-door panes light at night
    /// (42 panes on near and far meshes).
    static let glassIndex = 9

    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoTram1200Mesh.encoded }

    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let modelName = name + (far ? "-far" : "")
        guard let text = encoded[modelName], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: modelName, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kumamotoTram1200",
        sets: [Map3DTrainSet.kumamotoTram1200(), .kumamotoTram1200(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kumamoto City Tram 1200 / 1350 type", "熊本市電 1200／1350 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_700...3_700, length: 11.90...12.10)
}

extension Map3DTrainSet {
    /// Decision 1843: Kumamoto City Tram 1200 / 1350 type
    /// (``Map3DKumamotoTram1200``), one double-ended single car with lamp
    /// lenses lit at its leading end (`head`) and both ends (`single`).
    static func kumamotoTram1200(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKumamotoTram1200.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1,
                             far: far ? nil : key + "Far") {
            let car = litLenses(Map3DKumamotoTram1200.model(far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true)
                    .model(named: Map3DKumamotoTram1200.name + (far ? "-far" : "")), front: true)
            return Cars(head: car, middle: nil, tail: nil, single: litLenses(car, front: false))
        }
    }
}
