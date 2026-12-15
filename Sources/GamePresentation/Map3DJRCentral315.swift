import Foundation
import Map3DMeshData

/// Decision 1550: JR Central's 315 series, the fixed eight-car 0 subseries.
/// Decision 1603: the studio's revision 3 meshes, converted by glb_to_swift.py,
/// replace revision 2's bogies with fish-belly side frames whose air-spring
/// seats and bolster bite 20 to 40 mm into the underframe on a slanted top.
public enum Map3DJRCentral315 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "jrcentral-315-cab"
        case middle = "jrcentral-315-mid"
        case middlePantograph = "jrcentral-315-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "jrcentral315"
    public static let cars = 8

    /// From the +10.050 m coupler, the crew window ends at 1.985 m
    /// and the first passenger door's glass begins at 2.690 m.
    public static let cabReach: Float = 2.30

    /// In mesh order: bodySilver, doorSilver, frontCream, whiteStripe,
    /// orangeBand, roofSilver, acGrey, steel, charcoal, dark, cab_glass,
    /// glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrPearl, Map3DPalette.crates[4],
        Map3DPalette.e500Orange, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 10 shares its colour
    /// but belongs to the windscreen and crew windows.
    static let glassIndex = 11

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jrcentral315",
        sets: [Map3DTrainSet.jrcentral315(), .jrcentral315(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Central 315 series", "JR 東海 315 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_420...4_600, length: 20.05...20.15)
}

extension Map3DTrainSet {
    /// Cars 2, 3, 6 and 7 each carry one single-arm pantograph.
    static func jrcentral315(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRCentral315.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .pantograph, .middle, .middle, .pantograph, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRCentral315.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRCentral315.Unit) -> Map3DModelPack.Model {
                Map3DJRCentral315.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true),
                        middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DJRCentral315 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRCentral315Mesh.encoded }
}
