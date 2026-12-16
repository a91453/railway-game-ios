import Foundation
import Map3DMeshData

/// Decision 1567 / 1634: JR Central's 313 series, a six-car set coupled to a pair.
/// The studio's revision 3 meshes were converted by glb_to_swift.py.
public enum Map3DJRCentral313 {
    /// Each cab faces +x before cars 6 and 8 are turned round.
    public enum Unit: String, CaseIterable, Sendable {
        case cabPantograph = "jr-central-313-cab-panto"
        case cab = "jr-central-313-cab"
        case middlePantograph = "jr-central-313-mid-panto"
        case middle = "jr-central-313-mid"

        public var isCab: Bool { self == .cabPantograph || self == .cab }
    }

    public static let key = "jrcentral313"
    public static let cars = 8

    /// Keep the first passenger door lit on all four cab cars.
    public static let cabReach: Float = 2.30

    /// In mesh order: cabWhite, bodySilver, doorSilver, orangeBand,
    /// roofSilver, steel, charcoal, dark, cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.crates[4], Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.e500Orange,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Slot 8 shares the colour but belongs to the unlit cab windows.
    static let glassIndex = 9

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jrcentral313",
        sets: [Map3DTrainSet.jrcentral313(), .jrcentral313(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Central 313 series", "JR 東海 313 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_240...4_500, length: 19.95...20.15)
}

extension Map3DTrainSet {
    /// Cars 1, 4 and 7 carry pantographs. The cabs of cars 6 and 7
    /// face each other at the coupling and keep their lamps off.
    static func jrcentral313(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRCentral313.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .pantograph, .middle, .centre, .fourth],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRCentral313.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRCentral313.Unit) -> Map3DModelPack.Model {
                Map3DJRCentral313.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cabPantograph), leading: true),
                        middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph),
                        centre: model(.cab).turned,
                        fourth: model(.cabPantograph))
        }
    }
}

extension Map3DJRCentral313 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRCentral313Mesh.encoded }
}
