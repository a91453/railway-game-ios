import Foundation
import Map3DMeshData

/// Decision 1028 (continued), rebuilt by decision 1323: JR Kyushu's 787
/// series, the Relay Kamome's other train between Hakata and
/// Takeo-Onsen. Decision 2206: all four cars made again by the local
/// studio, near and far, in the same size, doors and formation: a smooth
/// nose measured from photographs, the stepped roof fairing, its three
/// groups of lamps in real cups, windows really set into the sides, and
/// the studio's standard narrow-gauge bogies and pantographs. Written here
/// by `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 21.60 m from coupler to coupling,
/// the middle cars 20.50 m, 2.944 m wide, 4.083 m up to the air
/// conditioners' hood and 4.850 m over a raised pantograph, on the
/// 1,067 mm gauge. Four cars: the first car (a wide window behind the cab
/// and four more, then a plain wall), the last car (fourteen windows and
/// a pantograph), the second car with a pantograph and the middle car.
/// The "Around the Kyushu" dark livery in the palette's colours: the
/// charcoal body, a darker skirt, the slate roof fairing, steel door
/// frames and pantographs, olive-grey insulators, the inner white and
/// outer red lamps in one housing on each side and the two amber fog
/// lamps in the middle of the nose. No company mark, lettering, emblem
/// or number is drawn.
public enum Map3DKyushu787 {
    /// The cars the game draws.
    public enum Unit: String, CaseIterable, Sendable {
        /// The first car (KuMoRo 787), its cab at +x.
        case cab = "kyushu-787-cab"
        /// The last car (KuMoHa 786), its cab at +x and a pantograph.
        case cabPantograph = "kyushu-787-cab-panto"
        /// The second car (MoHa 786), with a pantograph.
        case middlePantograph = "kyushu-787-middle-panto"
        /// The third to fifth cars.
        case middle = "kyushu-787-middle"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
        public var hasPantograph: Bool { self == .cabPantograph || self == .middlePantograph }
        /// Its length with half the gap to the next car, metres.
        public var pitch: Float { isCab ? 21.6 : 20.5 }
        /// Its height, metres: the air conditioners' hood, or the raised
        /// pantograph's head.
        public var height: Float { hasPantograph ? 4.85 : 4.083 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushu787"

    /// How many cars its trains have: the BM sets' six, as the 885's, so
    /// that the line's two fleets fit the same platforms.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, charcoal,
    /// roof_fairing, steel, glass, dark, headlamp, taillamp, amber,
    /// insulator, door, rail, cab_glass. The studio matched each to an
    /// existing colour: the Hong Kong trains' charcoal
    /// (``Map3DPalette/mtrCharcoal``) for the body and the doors, the
    /// Taoyuan trains' dark (``Map3DPalette/tymetroDark``) for the skirt,
    /// the castle's roof slate (``Map3DPalette/roofSlate``) for the roof
    /// fairing, steel, the trains' glass, dark, the lamps, the platform
    /// edge's yellow for the fog lamps and the ballast's olive grey for the
    /// insulators; decision 2206: the rails' steel for the bogies' springs,
    /// the pantographs' joints and the boxes under the floor, and the
    /// trains' glass again for the cab's: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrCharcoal, Map3DPalette.tymetroDark, Map3DPalette.roofSlate, Map3DPalette.steel,
        Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.platformEdge, Map3DPalette.ballast, Map3DPalette.mtrCharcoal,
        Map3DPalette.rail, Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: the body's charcoal again,
    /// kept as its own index in ``encoded`` so that a door's faces can be
    /// told from the wall's.
    static let doorIndex = 10

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 4

    /// Decision 2206: the palette index of the windscreen's, the driver's
    /// side windows' and the crew doors' glass: glass by day, dark at night
    /// (``cabReach``).
    static let cabGlassIndex = 12

    /// Decision 1323: where a cab car's cab glass begins, metres ahead of
    /// its middle: the windscreen, the driver's side windows and the crew
    /// doors' glass all lie beyond it, the first saloon window ends 0.45 m
    /// short of it.
    static let cabGlassFrom: Float = 7.0

    /// Decision 1323: how far from a lamp end its windows stay dark at
    /// night (``Map3DTrainLights/cabReach(for:)``): the cab car's half
    /// length less ``cabGlassFrom``, wider than the 2.8 m every other
    /// train's cab has, so that the cab's glass stays dark as the real
    /// cab's is.
    static let cabReach: Float = Unit.cab.pitch / 2 - cabGlassFrom

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, near or `far`, from its front to its back, the left
    /// wall's before the right's at each place, as the studio's report
    /// gives them (its GLB's nodes `…-door-left-1` and so on, and their
    /// triangles): a cab car's crew door behind the cab and its passenger
    /// door at its back, a middle car's one door near its back.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, left then right, and the
        // end of the last: the doors are each model's last triangles.
        let firsts: [Int]
        switch (unit, far) {
        case (.cab, false): firsts = [8838, 8908, 8982, 9052, 9126]
        case (.cab, true): firsts = [3558, 3580, 3606, 3628, 3654]
        case (.cabPantograph, false): firsts = [11068, 11138, 11208, 11278, 11348]
        case (.cabPantograph, true): firsts = [4066, 4088, 4110, 4132, 4154]
        case (.middlePantograph, false): firsts = [4838, 4908, 4978]
        case (.middlePantograph, true): firsts = [1168, 1188, 1208]
        case (.middle, false): firsts = [3508, 3578, 3648]
        case (.middle, true): firsts = [972, 992, 1012]
        }
        let places: [ClosedRange<Float>] = unit.isCab ? [7.36...8.02, -10.1 ... -9.15] : [-7.72 ... -6.77]
        let n = places.count
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.1...3.08, crew: unit.isCab && i == 0, side: 1, wall: 1.3,
                  left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.1...3.08, crew: unit.isCab && i == 0, side: -1, wall: 1.3,
                  right: firsts[i + n]..<firsts[i + n + 1])]
        }
    }

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,012 to 11,348, decision 2206) and
    /// lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu787",
        sets: [Map3DTrainSet.kyushu787(), .kyushu787(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 787 series", "JR 九州 787 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_000...11_400, length: 20.4...21.7)
}

extension Map3DTrainSet {
    /// Decision 1028 (continued), decision 1323: the 787 series
    /// (``Map3DKyushu787``), each car its own length, as the BM sets run:
    /// the first car, the second car with its pantograph, the middle cars
    /// (the back half's turned round) and the last car, with its
    /// pantograph, turned round at the back. The front's white lamps and
    /// the back's red ones lit (``litEnd(_:leading:)``): the two share
    /// each lamp housing, so the model itself lights neither; the amber
    /// fog lamps stay unlit lenses.
    static func kyushu787(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu787.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1], ownLengths: true,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKyushu787.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushu787.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let middle = model(.middle)
            return Cars(head: litEnd(model(.cab), leading: true), middle: middle,
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph), middleBack: middle.turned)
        }
    }
}

extension Map3DKyushu787 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu787Mesh.encoded }
}
