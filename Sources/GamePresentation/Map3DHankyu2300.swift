import Foundation
import Map3DMeshData

/// Decision 1274 (KANSAI-INITIAL-MODELS-AND-LANDMARKS): Hankyu's 2300
/// series of 2024, the Kyoto Main Line's limited express in eight fixed
/// cars with the reserved-seat PRiVACE car fourth, made new by the local
/// studio from photographs (the owner's old catalogue has no such car;
/// the private assets repository's
/// `game-art-previews/docs/art/jp-train-hankyu-2300-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 18.90 m each over their couplers, 2.83 m wide,
/// on the 1,435 mm gauge, two single-arm pantographs on each motor car.
/// Hankyu maroon under an ivory roof edge, silver window frames and
/// skirt; the PRiVACE car's gold waist band and its seven small windows a
/// side. No company mark, logo, lettering or number is drawn.
public enum Map3DHankyu2300 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round).
        case cab = "hankyu-2300-cab"
        /// Cars 3, 5 and 7.
        case middle = "hankyu-2300-mid"
        /// Cars 2 and 6, two pantographs each.
        case middlePantograph = "hankyu-2300-mid-panto"
        /// Car 4, the PRiVACE.
        case privace = "hankyu-2300-privace"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hankyu2300"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: maroon, ivory, roofSilver,
    /// silver, gold, steel, charcoal, dark, glass, headlamp, taillamp. The
    /// studio matched each to an existing colour from its photographs
    /// (revision 1's README): Hankyu maroon (``Map3DPalette/hankyuMaroon``),
    /// the shop awnings' cream for the ivory, the MTR trains' roof and
    /// front silver, gold, steel, the MTR's charcoal, dark, the trains'
    /// glass and the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hankyuMaroon, Map3DPalette.awningCream, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver,
        Map3DPalette.gold, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (940 to 3,818) and length.
    static let registration = Map3DTrainRegistration(
        id: "hankyu2300",
        sets: [Map3DTrainSet.hankyu2300(), .hankyu2300(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hankyu 2300 series", "阪急 2300 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 900...3_900, length: 18.85...18.95)
}

extension Map3DTrainSet {
    /// Decision 1274: the 2300 series (``Map3DHankyu2300``), always its
    /// eight cars whatever the train's count, from the Osaka-umeda end:
    /// the cab car, the pantograph cars second and sixth, the PRiVACE
    /// fourth (``Cars/centre``), the middle cars between, and the cab car
    /// turned round at the back. The front's white lamps and the back's
    /// red ones lit (``litEnd(_:leading:)``).
    static func hankyu2300(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHankyu2300.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 5], centreCars: [3], ownLengths: true,
                             fixedCars: Map3DHankyu2300.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHankyu2300.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DHankyu2300.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph), centre: model(.privace))
        }
    }
}

extension Map3DHankyu2300 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHankyu2300Mesh.encoded }
}
