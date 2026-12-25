import Foundation
import Map3DMeshData

/// Decision 1028 (continued): JR Kyushu's 885 series, the Relay Kamome's
/// train between Hakata and Takeo-Onsen, the owner's old cars ported by
/// the local studio and written here by `tools/train-models/glb_to_swift.py`
/// (``encoded``, millimetres). Decision 1327: the studio's second round
/// (reviewed) in its place, near and far: the same nose and body, two
/// aluminium-grey covers over the roof's brow, bogies with axle boxes and
/// springs, a third car, the middle car with a single-arm pantograph and
/// its insulators, and the cab's glass its own material. Decision 2154: all
/// three cars made again, near and far, in the same size, colours, doors and
/// formation: a smooth, rounded nose measured from photographs, twelve
/// windows a side on the cab car, and the studio's standard narrow-gauge
/// bogies and single-arm pantograph.
///
/// The real cars' size: the cab car 21.65 m from its nose to its coupling,
/// the middle cars 20.50 m, 2.91 m wide, the cab car's roof 3.825 m up,
/// the middle car's air conditioners 3.734 m and 4.85 m over the
/// pantograph car's raised pantograph, on the 1,067 mm gauge. The livery
/// since 2012: a white body, the blue frame round the front window and a
/// thin blue line along the skirts, in the palette's colours (the owner,
/// 2026-11-27: the game's own colours). Each coupled end has a white hood
/// all the way round whose mouth, seen from above, is a shallow V. No
/// company mark, lettering or number is drawn.
public enum Map3DKyushu885 {
    /// The cars the game draws: the cab car, the middle car and the middle
    /// car with a pantograph (the studio's, the middle car turned round,
    /// its door and its pantograph at +x).
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-885-cab"
        case middle = "kyushu-885-middle"
        case pantograph = "kyushu-885-middle-panto"

        public var isCab: Bool { self == .cab }
        public var pitch: Float { isCab ? 21.65 : 20.5 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushu885"

    /// How many cars its trains have: the SM sets' six.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, blue, grey, glass,
    /// dark, headlamp, taillamp, insulator, door, cab_glass. The body's
    /// white is the high-speed trains' white (``Map3DPalette/shopAwnings``'
    /// last), the blue the Airport Express's (``Map3DPalette/mtrAirportBlue``,
    /// nearest the photographs' front frame), the door frames, the roof's
    /// covers and the pantograph steel, the trains' glass, the dark masks,
    /// bogies and floor, the lamps, the insulators concrete's pale grey
    /// (decision 1327), and the trains' glass again for the cab's: no new
    /// colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.shopAwnings[3], Map3DPalette.mtrAirportBlue, Map3DPalette.steel, Map3DTrainStyle.glass,
        Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.concrete,
        Map3DPalette.shopAwnings[3], Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: the body's white again, kept
    /// as its own index in ``encoded`` so that a door's faces can be told
    /// from the wall's.
    static let doorIndex = 8

    /// The palette index of the glass: the saloon's windows and its
    /// passenger doors' windows, lit at night.
    static let glassIndex = 3

    /// Decision 1327: the palette index of the cab's own glass: its
    /// windscreen, the driver's side windows and the crew doors' windows,
    /// glass by day and dark at night (``cabReach``).
    static let cabGlassIndex = 9

    /// Decision 1327: the cab car's glass from 6.5 m before its middle on
    /// is the cab's (the crew door's window starts 6.96 m out); the
    /// saloon's first window ends 5.79 m out (decision 2154).
    static let cabGlassFrom: Float = 6.5
    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab car's half length
    /// less ``cabGlassFrom``, 4.325 m, past the default 2.8 m, which would
    /// light the cab's side windows and the crew doors' windows.
    static let cabReach: Float = Unit.cab.pitch / 2 - cabGlassFrom

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, near or `far`, from its front to its back, the left
    /// wall's before the right's at each place, as the studio's report
    /// gives them (its GLB's nodes `…-door-left-1` and so on, and their
    /// triangles, each model's last): the cab car's crew doors and the
    /// passenger door in its middle, the middle car's one door at its back
    /// and the pantograph car's at its front.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node (left 1, left 2, right 1,
        // right 2) and the end of the last.
        switch (unit, far) {
        case (.cab, _):
            let f = far ? [3476, 3516, 3538, 3578, 3600] : [9854, 9980, 10032, 10158, 10210]
            return [
                Door(x: 6.818...7.524, z: 1.118...3.063, crew: true, side: 1, wall: 1.3, left: f[0]..<f[1]),
                Door(x: 6.818...7.524, z: 1.118...3.063, crew: true, side: -1, wall: 1.3, right: f[2]..<f[3]),
                Door(x: -1.536 ... -0.615, z: 1.12...3.044, side: 1, wall: 1.3, left: f[1]..<f[2]),
                Door(x: -1.536 ... -0.615, z: 1.12...3.044, side: -1, wall: 1.3, right: f[3]..<f[4]),
            ]
        case (.middle, _), (.pantograph, _):
            let f: [Int]
            switch (unit, far) {
            case (.middle, false): f = [3104, 3156, 3208]
            case (.middle, true): f = [1132, 1154, 1176]
            case (_, false): f = [3892, 3944, 3996]
            case (_, true): f = [1404, 1426, 1448]
            }
            let x: ClosedRange<Float> = unit == .middle ? -9.104 ... -8.202 : 8.202...9.104
            return [
                Door(x: x, z: 1.12...3.044, side: 1, wall: 1.3, left: f[0]..<f[1]),
                Door(x: x, z: 1.12...3.044, side: -1, wall: 1.3, right: f[1]..<f[2]),
            ]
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

    /// Decision 782: its set, near and far (decision 1327), its showcase
    /// row (six cars) and its cars' triangles (1,176 to 10,210, decision 2154)
    /// and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu885",
        sets: [Map3DTrainSet.kyushu885(), .kyushu885(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 885 series", "JR 九州 885 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_100...10_300, length: 20.4...21.7)
}

extension Map3DTrainSet {
    /// Decision 1028 (continued): the 885 series (``Map3DKyushu885``), each
    /// car its own length. Decision 1327: as the studio's SM set runs: the
    /// cab car, the pantograph car second, two middle cars (the back one
    /// turned round), the pantograph car turned round fifth and the cab car
    /// turned round at the back, so the two pantographs face the train's
    /// ends. The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``): the two share each lamp housing, so the
    /// model itself lights neither.
    static func kyushu885(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu885.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 4], ownLengths: true,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKyushu885.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushu885.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litEnd(cab, leading: true), middle: middle, tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}

extension Map3DKyushu885 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu885Mesh.encoded }
}
