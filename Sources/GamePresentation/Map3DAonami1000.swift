import Foundation
import Map3DMeshData

/// Decision 1553 & 1610: The Aonami Line's four-car 1000 series, 20 m per car
/// over couplers on 1,067 mm gauge. Revision 3 upgrades the bogies to match
/// the real underframe without gaps.
public enum Map3DAonami1000 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "aonami-1000-cab"
        case middlePantograph = "aonami-1000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "aonami1000"
    public static let cars = 4

    /// The crew door ends 1.335 m from the coupler. The first passenger
    /// door starts at 2.000 m and its nearest pane at 2.120 m.
    public static let cabReach: Float = 1.70

    /// Both units use the same GLB material order, including unused slots.
    /// Cab glass (10) shares the colour of the saloon glass (11) but stays dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.emu800Navy, Map3DPalette.danhaiWave, Map3DPalette.tymetroSteel,
        Map3DPalette.crates[4], Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 11

    static var encoded: [String: String] { Map3DMeshData.Map3DAonami1000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "aonami1000",
        sets: [Map3DTrainSet.aonami1000(), .aonami1000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Aonami 1000 series", "あおなみ線 1000 形", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_440...4_000, length: 19.95...20.05)
}

extension Map3DTrainSet {
    /// Tc2 1600 – M2 1300 – M1 1200 – Tc1 1100. Both PT7134s sit
    /// towards +x. Only the rear cab turns round.
    static func aonami1000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DAonami1000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph], cycleFromFront: true,
                             ownLengths: true, fixedCars: Map3DAonami1000.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DAonami1000.Unit) -> Map3DModelPack.Model {
                Map3DAonami1000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), panto = model(.middlePantograph)
            return Cars(head: litEnd(cab, leading: true), middle: panto, tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: panto)
        }
    }
}
