import Foundation
import Map3DMeshData

/// Decision 1843: Kagoshima City Tram's classic high-floor 9500 type
/// double-ended single-car streetcar on the 1,435 mm standard gauge under
/// DC 600 V overhead wire (12.500 m long, 2.470 m wide, 3.750 m to the roof
/// air-conditioner housing and 4.450 m over the raised Z-type pantograph).
///
/// Rebuilt on classic bogies with modern air-conditioned bodies, the 9500
/// type wears Kagoshima's warm yellow upper body, deep green lower skirt
/// separated by a crisp white waist stripe, twin-pane windshields at both
/// ends, rectangular headlamp/taillamp clusters, and asymmetric front single
/// and centre bi-parting passenger doors on each side. No company mark,
/// lettering, destination text, or fleet number is drawn.
public enum Map3DKagoshimaTram9500 {
    public static let key = "kagoshimaTram9500"
    public static let name = "kagoshima-9500"
    /// Single double-ended streetcar.
    public static let cars = 1
    /// Length over bumpers, metres.
    public static let length: Float = 12.500
    /// Body width, metres.
    public static let width: Float = 2.470
    /// Height to top of raised pantograph, metres.
    public static let height: Float = 4.450

    /// The short streetcar driving desk sits ahead of the front entry door
    /// (first saloon/door glass starts 0.926 m from each end), so the default
    /// 2.800 m reach would extinguish the front passenger door and side
    /// windows.
    public static let cabReach: Float = 0.80

    /// In mesh order: kagoshima_yellow, kagoshima_green, white_stripe, roof,
    /// steel, maskBlack, charcoal, dark, rail, cab_glass, glass, headlamp,
    /// taillamp — every slot mapped to an existing palette colour (zero
    /// custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.signs[2], Map3DPalette.yufuinGreen, Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp,
        Map3DPalette.lantern,
    ]

    /// Front and rear windshields share ``Map3DTrainStyle/glass`` but stay
    /// dark at night.
    static let cabGlassIndex = 9

    /// Only saloon side windows and passenger-door panes light at night
    /// (44 panes on near and far meshes).
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaTram9500Mesh.encoded }

    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let modelName = name + (far ? "-far" : "")
        guard let text = encoded[modelName], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: modelName, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kagoshimaTram9500",
        sets: [Map3DTrainSet.kagoshimaTram9500(), .kagoshimaTram9500(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kagoshima City Tram 9500 type", "鹿兒島市電 9500 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_700...3_700, length: 12.40...12.60)
}

extension Map3DTrainSet {
    /// Decision 1843: Kagoshima City Tram 9500 type (``Map3DKagoshimaTram9500``),
    /// one double-ended single car with lamp lenses lit at its leading end
    /// (`head`) and both ends (`single`).
    static func kagoshimaTram9500(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKagoshimaTram9500.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1,
                             far: far ? nil : key + "Far") {
            let car = litLenses(Map3DKagoshimaTram9500.model(far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true)
                    .model(named: Map3DKagoshimaTram9500.name + (far ? "-far" : "")), front: true)
            return Cars(head: car, middle: nil, tail: nil, single: litLenses(car, front: false))
        }
    }
}
