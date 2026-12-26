import Foundation
import Map3DMeshData

/// Decision 2269: the Kyushu Shinkansen's 800 series (the "Tsubame", the
/// first six trains of 2004), the author's studio's cars, shaped after
/// photographs of the real train and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). They take the place
/// of the owner's old cars (decision 978) and keep their measures: the cab
/// car 27.35 m and the others 25 m from joint to joint, 3.38 m wide, 3.65 m
/// to the roof, on the 1,435 mm gauge; the doors where they were
/// (``doors(_:)``), fourteen windows a side on the cab car and sixteen on
/// the others; the bogies 3.75 m from a joint and 17.5 m apart, each in the
/// middle of its opening in the skirts; a dark hood all the way round each
/// coupled end, 2 cm short of the joint, its mouth a shallow V, so that two
/// cars turned up to 4 degrees to each other keep their hoods apart.
///
/// The nose is one smooth surface with the black mask, three white lamps
/// one above another on each shoulder and two red bars under it; the
/// windows are cut 78 mm into the wall; the white skirts hide the bogies'
/// legs; the second and the fifth car have a pantograph with no covers at
/// its sides; and a lighter far set is drawn from 500 m out (``farKey``).
/// No company mark, lettering or number is drawn.
public enum Map3DKyushu800 {
    /// The cars the game draws: the cab car, the middle car and the middle
    /// car under the pantograph (at its back end).
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-800-cab"
        case middle = "kyushu-800-middle"
        case pantograph = "kyushu-800-pantograph"

        public var isCab: Bool { self == .cab }
        public var pitch: Float { isCab ? 27.35 : 25 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushu800"

    /// The key of its far set, the lighter cars drawn from 500 m out.
    static let farKey = key + "Far"

    /// How many cars its trains have.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, red, grey, glass,
    /// dark, headlamp, taillamp, door, gold, rail, insulator, cab_glass.
    /// The body's white is the clinics' tile white
    /// (``Map3DPalette/tileWhite``), the roof and the line the old red
    /// commuter's deep red (``Map3DPalette/trainRed``), the door frames and
    /// the grilles in the skirts steel, the trains' glass, the dark cab
    /// mask, car ends, bogies and floor, the lamps, the thin line under the
    /// red one gold, the bogies' springs rail, the insulators concrete, and
    /// the windscreen the glass again: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.trainRed, Map3DPalette.steel, Map3DTrainStyle.glass,
        Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.tileWhite,
        Map3DPalette.gold, Map3DPalette.rail, Map3DPalette.concrete, Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: the body's white again, kept
    /// as its own index in ``encoded`` so that the faces of a door can be
    /// told from the wall's (to open the doors at a station one day). A
    /// door's window is the glass's faces, inside the panel's frame.
    static let doorIndex = 7

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night and mirrors the sky in.
    static let glassIndex = 3

    /// The palette index of the windscreen: glass by day, never lit.
    static let cabGlassIndex = 11

    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): past the crew doors' windows,
    /// short of the first window of the saloon.
    static let cabReach: Float = 8.40

    /// A door of a car: its frame, its panel and the window in it, on one
    /// of the car's two side walls (the old car's two sides lie up to 8 mm
    /// apart along it, so each side's door is its own). The mesh is cut along this outline, so
    /// every triangle is wholly a door's or wholly the wall's (the tool
    /// writes each door as a node of its own too): the doors can be moved
    /// apart from the wall, to open at a station, without the mesh being
    /// cut again, and the wall is whole without them. A passenger door's
    /// outline is this box; the driver's door's top is lower towards the
    /// nose (``top``), and the outline follows it. The same shape as the
    /// N700S's doors (`Map3DN700S.Door`).
    /// SPLIT-HOTSPOTS-2: the doors every ported car shares (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, from its front to its back, the left wall's before
    /// the right's at each place: where decision 978's cars had them, and
    /// the new cars' door nodes lie in the same outlines.
    public static func doors(_ unit: Unit) -> [Door] {
        let z: ClosedRange<Float> = 1.247...3.119
        switch unit {
        case .cab:
            return [
                Door(x: 5.454...6.191, z: z, crew: true, side: 1,
                     top: [SIMD2(5.454, 3.119), SIMD2(5.484, 3.119), SIMD2(5.915, 3.011), SIMD2(6.191, 2.915)]),
                Door(x: 5.446...6.19, z: z, crew: true, side: -1,
                     top: [SIMD2(5.446, 3.119), SIMD2(5.477, 3.119), SIMD2(5.911, 3.011), SIMD2(6.19, 2.915)]),
                Door(x: -12.784 ... -11.774, z: z, crew: false, side: 1), Door(x: -12.784 ... -11.774, z: z, crew: false, side: -1),
            ]
        case .middle, .pantograph:
            return [
                Door(x: 10.531...11.647, z: z, crew: false, side: 1), Door(x: 10.531...11.647, z: z, crew: false, side: -1),
                Door(x: -8.438 ... -7.276, z: z, crew: false, side: 1), Door(x: -8.438 ... -7.276, z: z, crew: false, side: -1),
            ]
        }
    }

    /// `unit`'s car, its cab (if it has one) at +x; `far`, its lighter
    /// model. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex, cabGlass: cabGlassIndex)
    }
}

extension Map3DKyushu800 {
    /// Decision 782: its sets, near and far, its showcase row (six cars)
    /// and its cars' triangles (9,764 the cab car, 3,964 the middle car,
    /// 4,740 the car under the pantograph; the far ones 4,342, 1,740 and
    /// 1,908) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu800",
        sets: [Map3DTrainSet.kyushu800(), Map3DTrainSet.kyushu800(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kyushu Shinkansen 800 series", "九州新幹線 800 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_700...12_000, length: 24.9...27.4)
}

extension Map3DTrainSet {
    /// The 800 series (``Map3DKyushu800``), each car its own length: the
    /// cab car, the car under the pantograph, two middle cars, the
    /// pantograph car and the cab car again, the back three turned round,
    /// so that the two pantographs are at the ends nearer the train's
    /// middle. The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``).
    static func kyushu800(far: Bool = false) -> Map3DTrainSet {
        Map3DTrainSet(key: far ? Map3DKyushu800.farKey : Map3DKyushu800.key, pantographCars: [1, 4], ownLengths: true,
                      fixedCars: Map3DKyushu800.cars, far: far ? nil : Map3DKyushu800.farKey) {
            func model(_ unit: Map3DKyushu800.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushu800.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litEnd(cab, leading: true), middle: middle, tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}

extension Map3DKyushu800 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu800Mesh.encoded }
}
