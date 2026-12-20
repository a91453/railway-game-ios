import Foundation
import Map3DMeshData

/// Decision 1691: JR East's E235 series 0 subseries, the Yamanote Line's
/// fixed eleven-car set on 1,067 mm gauge, 220.000 m over couplers, with a
/// single-arm pantograph on cars 3, 6 and 9.
public enum Map3DJREastE235 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "jreast-e235-0-cab"
        case middle = "jreast-e235-0-mid"
        case middlePantograph = "jreast-e235-0-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "jreastE235"
    public static let cars = 11

    /// From the +10.000 m coupler, the crew door's window ends at 2.200 m
    /// and the first passenger door's glass begins at 3.320 m.
    public static let cabReach: Float = 2.30

    /// In mesh order: yamanoteGreen, emu900Green, bodySilver, doorSilver,
    /// roofSilver, insulatorWhite, steel, charcoal, dark, cabMask,
    /// cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.nagasakiSpring, Map3DPalette.emu900Green, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.crates[4], Map3DPalette.steel, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 10 shares its colour
    /// but belongs to the windscreen, destination displays and crew windows.
    static let glassIndex = 11

    static var encoded: [String: String] { Map3DMeshData.Map3DJREastE235Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jreastE235",
        sets: [Map3DTrainSet.jreastE235(), .jreastE235(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR East E235 series", "JR 東日本 E235 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_410...4_700, length: 19.99...20.01)
}

extension Map3DTrainSet {
    /// Cars 3, 6 and 9 each carry one single-arm pantograph; only car 11,
    /// the second cab, turns to face the rear.
    static func jreastE235(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJREastE235.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJREastE235.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJREastE235.Unit) -> Map3DModelPack.Model {
                Map3DJREastE235.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
