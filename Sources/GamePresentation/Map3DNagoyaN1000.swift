import Foundation
import Map3DMeshData

/// Decision 1551 & 1611: the Higashiyama Line's third-rail N1000, six cars
/// over 93.48 m with the cab at each end facing out; revision 3 replaces the
/// bogies and far-LOD wedges so they meet the underframe cleanly.
public enum Map3DNagoyaN1000 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "nagoya-n1000-cab"
        case middle = "nagoya-n1000-mid"
    }

    public static let key = "nagoyaN1000"
    public static let cars = 6

    /// Measured from the coupler, the crew window ends at 0.990 m and
    /// the first passenger door begins at 1.690 m, its glass at 1.860 m.
    public static let cabReach: Float = 1.80

    /// In mesh order, cab_glass (9) and glass (10) share a colour.
    /// Only the latter supplies night windows.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.warningYellow, Map3DPalette.crates[4], Map3DPalette.tymetroSteel,
        Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 10
    static var encoded: [String: String] { Map3DNagoyaN1000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "nagoyaN1000",
        sets: [Map3DTrainSet.nagoyaN1000(), .nagoyaN1000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nagoya Municipal N1000", "名古屋市營 N1000 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_350...4_500, length: 15.50...15.65)
}

extension Map3DTrainSet {
    static func nagoyaN1000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNagoyaN1000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [], ownLengths: true,
                             fixedCars: Map3DNagoyaN1000.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DNagoyaN1000.Unit) -> Map3DModelPack.Model {
                Map3DNagoyaN1000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil)
        }
    }
}
