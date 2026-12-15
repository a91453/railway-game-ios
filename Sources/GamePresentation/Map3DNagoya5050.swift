import Foundation
import Map3DMeshData

/// Decision 1587: the Higashiyama Line's third-rail 5050, six cars
/// over 93.48 m with the cab at each end facing out.
public enum Map3DNagoya5050 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "nagoya-5050-cab"
        case middle = "nagoya-5050-mid"
    }

    public static let key = "nagoya5050"
    public static let cars = 6

    /// Measured from the coupler, the crew window ends at 1.270 m and
    /// the nearest passenger glass begins at 2.310 m.
    public static let cabReach: Float = 1.80

    /// In mesh order, cab_glass (10) and glass (11) share a colour.
    /// Only the latter supplies night windows.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.warningYellow, Map3DPalette.crates[4],
        Map3DPalette.tymetroSteel, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 11
    static var encoded: [String: String] { Map3DNagoya5050Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "nagoya5050",
        sets: [Map3DTrainSet.nagoya5050(), .nagoya5050(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nagoya Municipal 5050", "名古屋市營 5050 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_150...4_600, length: 15.50...15.65)
}

extension Map3DTrainSet {
    static func nagoya5050(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNagoya5050.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [], ownLengths: true,
                             fixedCars: Map3DNagoya5050.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DNagoya5050.Unit) -> Map3DModelPack.Model {
                Map3DNagoya5050.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil)
        }
    }
}
