import Foundation
import Map3DMeshData

/// Decision 1552: Nagoya Municipal Subway's Meijo Line 2000 series.
/// Six standard-gauge cars draw power from the third rail.
/// Decision 1647: updated to revision-3 anti-stilt bogie meshes (cab
/// 4,276/1,636, mid 3,428/1,244 triangles).
public enum Map3DNagoya2000 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "nagoya-2000-cab"
        case middle = "nagoya-2000-mid"
    }

    public static let key = "nagoya2000"
    public static let cars = 6

    /// The crew window ends 1.190 m from the coupler. The first passenger
    /// door starts at 2.290 m and its nearest pane at 2.440 m.
    public static let cabReach: Float = 2.40

    /// All four meshes use the same material indices, including the middle
    /// cars that omit the cab glass and lamps.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.tymetroPurple, Map3DPalette.crates[4], Map3DPalette.tymetroSteel,
        Map3DPalette.steel, Map3DPalette.platformEdge, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Cab glass shares its colour in slot 10.
    static let glassIndex = 11
    static var encoded: [String: String] { Map3DNagoya2000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "nagoya2000",
        sets: [Map3DTrainSet.nagoya2000(), .nagoya2000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nagoya Municipal 2000", "名古屋市營 2000 形", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_220...4_300, length: 15.50...15.65)
}

extension Map3DTrainSet {
    /// Cars 2–5 share one model. Car 6 faces back with its red lamps lit.
    static func nagoya2000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNagoya2000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [], ownLengths: true,
                             fixedCars: Map3DNagoya2000.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DNagoya2000.Unit) -> Map3DModelPack.Model {
                Map3DNagoya2000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil)
        }
    }
}
