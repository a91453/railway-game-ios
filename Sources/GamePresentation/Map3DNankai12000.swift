import Foundation
import Map3DMeshData

/// Decision 1817: Nankai Electric Railway's 12000 series limited express
/// ("Southern Premium"), a fixed four-car reserved-seat formation on the
/// 1,067 mm narrow gauge under DC 1,500 V overhead wire: car 1 (Wakayamashi
/// end, `nankai-12000-cab`, 6 wide + 1 narrow saloon window and a 3.7 m
/// windowless rear flank), cars 2 and 3 (`nankai-12000-mid`, car 3 turned
/// round 180°, 8 wide windows plus an opposite-end fixed emergency door
/// window), and car 4 (Namba end, `nankai-12000-cab4` turned round 180° to
/// couple with the 8300 series, 7 wide + 1 narrow saloon window and a 1.9 m
/// rear flank). Total length over couplers is 20.765 + 20.665 + 20.665 +
/// 20.765 = 82.860 m (matching the four-car 8300 series), 2.820 m wide,
/// 4.050 m over the twin streamlined CU-732A roof air-conditioner shrouds
/// and 4.650 m over the raised single-arm PT7144-B pantographs at the inner
/// ends of cars 1 and 4 (elbows facing the coupled end).
///
/// Every car wears unpainted stainless steel with the sweeping deep-blue
/// and orange "South Wave" livery, a single 0.95 m passenger door per side,
/// a curved black front mask framing twin round upper headlamps above the
/// silver gangway door, slanted trapezoidal amber/red lower marker-tail
/// clusters on the cheeks, and a full-width blue front skirt extending to
/// rail level ahead of the wheels. No company mark, shield emblem, route
/// diagram, lettering, destination text, or car number is drawn.
public enum Map3DNankai12000 {
    /// The three car types of the four-car formation; cab and cab4 face +x
    /// before car 3 (`middle`) and car 4 (`cab4`) turn round 180°.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1 (Wakayamashi end, KuHa 12001/12002): 20.765 m cab with rear pantograph, 6 wide + 1 narrow window.
        case cab = "nankai-12000-cab"
        /// Cars 2 and 3 (car 3 turned round 180°): 20.665 m intermediate car with 8 wide windows + fixed emergency door window.
        case middle = "nankai-12000-mid"
        /// Car 4 (Namba end, KuHa 12101/12102, turned round 180° to couple with 8300 series): 20.765 m cab with rear pantograph, 7 wide + 1 narrow window.
        case cab4 = "nankai-12000-cab4"

        public var isCab: Bool { self == .cab || self == .cab4 }
        public var hasPantograph: Bool { isCab }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 20.765 : 20.665 }
        /// Top height above rail, metres: roof air-conditioner shrouds or raised PT7144-B pantograph.
        public var height: Float { hasPantograph ? 4.650 : 4.050 }
    }

    public static let key = "nankai12000"
    /// Fixed four-car reserved-seat express formation (82.860 m over couplers).
    public static let cars = 4
    /// Unit sequence from car 1 (Wakayamashi end) to car 4 (Namba end); cars 3 and 4 turn round 180°.
    public static let formation: [Unit] = [.cab, .middle, .middle, .cab4]

    /// From the +10.3825 m coupler face, the crew door window rear edge ends
    /// at 1.2525 m (`x = 9.130 m`) and the first passenger saloon window
    /// begins at 1.7675 m (`x = 8.615 m`). The default 2.800 m reach would
    /// clip the front half of the first saloon window.
    public static let cabReach: Float = 1.50

    /// In mesh order: silver, nankai_blue, nankai_orange, roof, steel,
    /// maskBlack, charcoal, dark, rail, cab_glass, glass, headlamp,
    /// markerAmber, taillamp — every slot mapped to an existing palette colour
    /// matching the 8300 series (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.emu800Navy, Map3DPalette.temu1000Orange, Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp,
        Map3DPalette.amberHeadlightPool, Map3DPalette.lantern,
    ]

    /// Panoramic front windscreen, gangway door window, upper blank display
    /// boards and crew door glass share ``Map3DTrainStyle/glass`` but stay
    /// dark at night.
    static let cabGlassIndex = 9

    /// Only saloon side windows, passenger-door glass and the intermediate
    /// car's fixed emergency-door glass light at night (28 panes on car 1
    /// `cab`, 36 on each intermediate `mid`, 32 on car 4 `cab4`; 132 across
    /// the four-car set).
    static let glassIndex = 10

    /// Twin round upper headlamps (slot 11), outer trapezoidal amber marker
    /// lamps (slot 12) and inner trapezoidal red tail lamps (slot 13), marked
    /// as lamp lenses on both cab cars so forward and reversed runs light
    /// symmetrically at night.
    static let lampIndices: Set<Int> = [11, 12, 13]

    static var encoded: [String: String] { Map3DMeshData.Map3DNankai12000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette,
                                            glass: glassIndex, lamps: lampIndices)
    }

    static let registration = Map3DTrainRegistration(
        id: "nankai12000",
        sets: [Map3DTrainSet.nankai12000(), .nankai12000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nankai 12000 series", "南海 12000 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_250...4_250, length: 20.60...20.80)
}

extension Map3DTrainSet {
    /// Decision 1817: always the four-car 12000 series reserved-seat express
    /// formation whatever count a service carries — car 1 (`cab`) leading,
    /// car 2 (`mid`), car 3 (`mid` turned round 180° as ``Cars/middleBack``),
    /// and car 4 (`cab4` turned round 180° at the tail, coupler-aligned with
    /// the 8300 series).
    static func nankai12000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNankai12000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle], ownLengths: true, fixedCars: Map3DNankai12000.cars,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DNankai12000
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            let middle = car(.middle)
            return Cars(head: car(.cab), middle: middle, tail: car(.cab4).turned, single: nil,
                        middleBack: middle.turned)
        }
    }
}
