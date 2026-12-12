import Foundation
import Map3DMeshData

/// Decision 998 (continued): the Nishi-Kyushu Shinkansen's N700S series
/// 8000, the "Kamome", in its own livery: the owner's old Kamome cars cut
/// by the local studio into faces of the game's palette colours and
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``).
/// Decision 1327: the studio's second round (reviewed) in its place, near
/// and far: the same shape and colours, the hoods' inner faces gone, the
/// pantograph car's folded single-arm pantograph, its insulators and base
/// between the covers, and the cab's glass its own material.
///
/// The same body as the Tokaido N700S (``Map3DN700S``, decision 979), at
/// the real cars' size: 25 m from coupling to coupling (the cab car 27.35 m,
/// one window more than the old one, eleven a side, and its nose the old
/// one's shape), 3.36 m wide and 3.60 m to the roof (4.645 m over the
/// pantograph car's cover), on the 1,435 mm gauge.
/// A white body, a red skirt and nose foot, one thin red line under the
/// windows (5.9 cm, broken at each door) and a curved one along the nose,
/// a black cab mask, the windows' corners cut off as the real ones are
/// rounded. No lettering, swallow mark, company mark or number is drawn.
/// Each coupled end has a hood of the body's outline (white over the red
/// skirt), its mouth a shallow V seen from above, so two cars turned up to
/// 4 degrees to each other on a curve keep their hoods apart; only the
/// couplers' tips meet at the joint. Each door is a node of its own in the
/// studio's GLB and a run of triangles here (``doors(_:)``).
public enum Map3DN700SKamome {
    /// The cars the game draws: the cab car, the middle car and the car
    /// under the pantograph (its pantograph and cover at its back, -x).
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "n700s-kamome-cab"
        case middle = "n700s-kamome-middle"
        case pantograph = "n700s-kamome-pantograph"

        public var isCab: Bool { self == .cab }
        public var pitch: Float { isCab ? 27.35 : 25 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "n700sKamome"

    /// How many cars its trains have: the real six.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, red, grey, glass,
    /// dark, headlamp, taillamp, door, cab_glass. The body's white is the N700S's (the
    /// 700T's, ``Map3DTrainShapeRefresh/highSpeedBodyColor``), the skirt and
    /// the lines the old red commuter's deep red (``Map3DPalette/trainRed``,
    /// within what photographs of the real skirt measure, #861E25 to
    /// #8B1A16), the door frames and the pantograph steel, the trains'
    /// glass, the dark cab mask, bogies, couplers and hoods' mouths, and the
    /// lamps: no new colour. The doors are the body's white again, kept as
    /// their own index so a door's faces can be told from the wall's, and
    /// the cab's glass the trains' glass again (decision 1327).
    static let meshPalette: [UInt32] = [
        Map3DTrainShapeRefresh.highSpeedBodyColor, Map3DPalette.trainRed, Map3DPalette.steel, Map3DTrainStyle.glass,
        Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DTrainShapeRefresh.highSpeedBodyColor,
        Map3DTrainStyle.glass,
    ]

    /// The palette index of the glass: the saloon's windows and its
    /// passenger doors' windows, lit at night and mirroring the sky.
    static let glassIndex = 3

    /// Decision 1327: the palette index of the cab's own glass: its
    /// windscreen, the driver's side windows and the crew doors' windows,
    /// glass by day and dark at night (``cabReach``).
    static let cabGlassIndex = 8

    /// Decision 1327: the cab car's glass from 5.0 m before its middle on
    /// is the cab's (the crew door's window starts 5.43 m out); the
    /// passenger door behind it, the saloon's first glass, ends 4.86 m out.
    static let cabGlassFrom: Float = 5.0
    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab car's half length
    /// less ``cabGlassFrom``, 8.675 m, the long nose's and the cab's, past
    /// the default 2.8 m, which would light the cab's side windows and the
    /// crew doors' windows.
    static let cabReach: Float = Unit.cab.pitch / 2 - cabGlassFrom

    /// A door of a car (``Map3DCarDoor``): its frame, its panel and the
    /// window in it, on one of the two side walls, and its run of the
    /// model's triangles (the GLB's node `…-door-left-N` or `…-door-right-N`).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, near or `far`, from its front to its back, the left
    /// wall's before the right's at each place. As the studio's report
    /// gives them (each node's outline, `first` and `triangles`; the far
    /// models' outlines within the near ones'). The driver's door is on the
    /// nose's taper, its outline not square to the car, so its box is only
    /// its place and its triangles its piece.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, the left wall's from the
        // front, then the right's, and the end of the last: the doors are
        // each model's last triangles.
        switch unit {
        case .cab:
            let f = far ? [1431, 1468, 1497, 1524, 1563, 1592, 1618] : [2732, 2811, 2881, 2965, 3063, 3152, 3240]
            return [Door(x: 5.248...5.799, z: 1.327...2.75, crew: true, side: 1, left: f[0]..<f[1]),
                    Door(x: 5.248...5.799, z: 1.327...2.75, crew: true, side: -1, right: f[3]..<f[4]),
                    Door(x: 4.326...5.035, z: 1.303...2.926, side: 1, left: f[1]..<f[2]),
                    Door(x: 4.326...5.035, z: 1.304...2.926, side: -1, right: f[4]..<f[5]),
                    Door(x: -10.982 ... -10.183, z: 1.253...3.052, side: 1, left: f[2]..<f[3]),
                    Door(x: -10.983 ... -10.184, z: 1.253...3.052, side: -1, right: f[5]..<f[6])]
        case .middle:
            let f = far ? [1471, 1499, 1530, 1560, 1596] : [2875, 2957, 3033, 3109, 3196]
            return [Door(x: 8.71...9.477, z: 1.253...3.052, side: 1, left: f[0]..<f[1]),
                    Door(x: 8.71...9.477, z: 1.253...3.052, side: -1, right: f[2]..<f[3]),
                    Door(x: -11.824 ... -11.027, z: 1.252...3.058, side: 1, left: f[1]..<f[2]),
                    Door(x: -11.824 ... -11.027, z: 1.252...3.058, side: -1, right: f[3]..<f[4])]
        case .pantograph:
            let f = far ? [1774, 1802, 1828, 1856, 1882] : [3472, 3542, 3618, 3685, 3768]
            return [Door(x: 11.235...12.032, z: 1.265...3.06, side: 1, left: f[0]..<f[1]),
                    Door(x: 11.168...11.965, z: 1.265...3.06, side: -1, right: f[2]..<f[3]),
                    Door(x: -11.99 ... -11.194, z: 1.265...3.06, side: 1, left: f[1]..<f[2]),
                    Door(x: -11.99 ... -11.194, z: 1.265...3.06, side: -1, right: f[3]..<f[4])]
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
}

extension Map3DN700SKamome {
    /// Decision 782: its set, near and far (decision 1327), its showcase
    /// row (six cars) and its cars' triangles (decision 1327: 1,596 to
    /// 3,768) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "n700sKamome",
        sets: [Map3DTrainSet.n700sKamome(), .n700sKamome(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nishi-Kyushu Shinkansen N700S Kamome", "西九州新幹線 N700S かもめ", .japan, cars: cars,
                                fixed: true, gauge: 1.435),
        ],
        triangles: 1_500...3_900, length: 24.9...27.4)
}

extension Map3DTrainSet {
    /// Decision 998 (continued): the Kamome's six cars as the real train
    /// runs them (``Map3DN700SKamome``): the cab car at the front and
    /// turned round at the back, the pantograph car second and fifth, the
    /// back half's cars turned round so the two pantographs face each
    /// other, as the N700S's (decision 979). The white lamps lit on the
    /// car that leads and the red ones on the last car
    /// (``litEnd(_:leading:)``). Decision 1327: and its far set, the
    /// studio's light models of the same cars.
    static func n700sKamome(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DN700SKamome.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 4], ownLengths: true,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DN700SKamome.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DN700SKamome.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litEnd(cab, leading: true), middle: middle, tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}

extension Map3DN700SKamome {
    static var encoded: [String: String] { Map3DMeshData.Map3DN700SKamomeMesh.encoded }
}
