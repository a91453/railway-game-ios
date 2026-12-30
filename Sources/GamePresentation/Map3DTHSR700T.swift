import Foundation
import Map3DMeshData

/// Decision 2260: the Taiwan High Speed Rail 700T, the local studio's
/// photo-led cars, near and far (``encoded``, written by
/// `tools/train-models/glb_to_swift.py`). They take the place of the
/// owner's old 700 series cars painted as the 700T (decision 988), whose
/// nose was a few flat faces and which had no far set.
///
/// They keep the old cars' size, doors, bogies and formation: 25 m from
/// coupling to coupling, the cab car 27 m, 3.38 m wide and 3.65 m to the
/// roof, on the 1,435 mm gauge; the bogies 3.75 m from a coupling face and
/// 17.5 m apart, each in the middle of its skirt's opening; fourteen
/// windows a side on the cab car, twenty on the others.
///
/// The nose is one curved surface measured on photographs of the real
/// train, white where it looks up and orange round the cheeks; a black
/// mask runs from the lamps to the windscreen's top, with the white lamps
/// inside the red ones. The windscreen is lighter than the mask and the
/// lamps sit in light grey wells, so the three stand apart from above too
/// (decision 2453). Every window is set into the wall, the skirts hide
/// the bogies' frames, and the fourth and ninth cars have the shared parts
/// kit's low-noise pantograph between two white wind shields. The cab car
/// has only its passenger doors, as the real one. No company mark,
/// lettering or number is drawn.
public enum Map3DTHSR700T {
    /// The cars the game draws: the cab car, the middle car and the car
    /// under the pantograph.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "thsr-700t-cab"
        case middle = "thsr-700t-middle"
        case pantograph = "thsr-700t-pantograph"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``): the high-speed trains'.
    public static let key = "highSpeed"

    /// The key of its far set, the light cars drawn from 500 m out (the
    /// key the recipe's far set had, decision 422).
    static let formerFarKey = key + "Far"

    /// How many cars its trains have.
    public static let cars = 12

    /// A middle car's length (the pantograph car's too), coupling to
    /// coupling, metres.
    public static let pitch: Float = 25

    /// The cab car's length, its nose's tip to its coupling, metres: the
    /// real car's.
    public static let cabLength: Float = 27

    /// `unit`'s length, metres.
    public static func length(_ unit: Unit) -> Float { unit.isCab ? cabLength : pitch }

    /// How far short of its coupling a car's hood ends on the car's middle
    /// line, metres; it falls back 38 mm more for each metre to the side,
    /// so two cars' hoods do not meet on a curve. The real train covers the
    /// gap between two cars with a hood of the body's own outline
    /// (photographs): white over the skirt's grey, the band and the line
    /// not carried across it.
    public static let hoodGap: Float = 0.02

    /// What a car may have, triangles: near, 9,464 the cab car, 3,752 the
    /// middle car and 4,354 the car under the pantograph (57,652 a
    /// twelve-car train); far, 4,178, 1,400 and 1,716 (22,988).
    static let triangles = 1_300...12_000

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, orange, black,
    /// skirt, glass, dark, headlamp, taillamp, steel, rail, insulator, cab
    /// glass. The body's white and the band's orange are the 700T's
    /// (``Map3DTrainShapeRefresh/highSpeedBodyColor`` and
    /// ``Map3DTrainShapeRefresh/highSpeedBandColor``, the colour the teal
    /// paint of decision 983 swaps), the line black, the skirts a darker
    /// grey than the door frames' steel, the trains' glass, the dark
    /// bogies and gangways, the lamps, the bogies' springs, the
    /// pantograph's insulators, and the windscreen: the Puyuma's lighter
    /// glass, as the windows' own colour is almost the mask's (decision
    /// 2453). The steel and the insulators' grey line the lamps' wells too.
    static let meshPalette: [UInt32] = [
        Map3DTrainShapeRefresh.highSpeedBodyColor, Map3DTrainShapeRefresh.highSpeedBandColor, Map3DPalette.dark,
        Map3DPalette.tankStand, Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.concrete, Map3DTEMU2000.glass,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night and mirrors the sky in.
    static let glassIndex = 4

    /// The palette index of the cab's glass, which mirrors the sky by day
    /// and which the night's lit windows leave dark (``cabReach``).
    static let cabGlassIndex = 11

    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab car's half length
    /// less 5.80 m, between its passengers' glass (behind x 5.60) and its
    /// cab's (before x 6.00).
    static let cabReach: Float = cabLength / 2 - 5.8

    /// A door of a car: where its leaf, with its frame, its window and the
    /// piece of the band and line across it, is on each of the car's two
    /// side walls. The mesh is cut along this outline, so every triangle
    /// is wholly a door's or wholly the wall's (the tool writes each door
    /// as a node of its own too): the doors can be moved apart from the
    /// wall, to open at a station, without the mesh being cut again.
    /// SPLIT-HOTSPOTS-2: the doors every ported car shares (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, from its front to its back; each is on both sides.
    /// The outlines of the meshes' door nodes, the same near and far.
    public static func doors(_ unit: Unit) -> [Door] {
        switch unit {
        case .cab:
            [Door(x: 4.726...5.481, z: 1.38...3.07), Door(x: -10.778 ... -10.036, z: 1.38...3.07)]
        case .middle, .pantograph:
            [Door(x: 11.113...11.855, z: 1.38...3.07), Door(x: -11.851 ... -11.11, z: 1.38...3.07)]
        }
    }

    /// `unit`'s car, near or `far`, its cab (if it has one) at +x; the
    /// pantograph car's pantograph over its back half. `nil` if its mesh
    /// does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex, cabGlass: cabGlassIndex)
    }
}

extension Map3DTrainSet {
    /// Decision 2260: the 700T (``Map3DTHSR700T``), near or `far`: the cab
    /// car at the front and turned round at the back, middle cars between,
    /// the pantograph car fourth and ninth of twelve (as the real train's,
    /// and decision 408's), the back half's cars turned round so the two
    /// pantographs face each other.
    /// The front's white lamps and the back's red ones lit (``litEnd(_:leading:)``).
    static func highSpeed700T(far: Bool = false) -> Map3DTrainSet {
        Map3DTrainSet(key: far ? Map3DTHSR700T.formerFarKey : Map3DTHSR700T.key, pantographCars: [3, 8], ownLengths: true,
                      far: far ? nil : Map3DTHSR700T.formerFarKey) {
            func model(_ unit: Map3DTHSR700T.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DTHSR700T.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litEnd(cab, leading: true), middle: middle, tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }

    /// A cab car whose nose has a white lamp and a red one side by side
    /// (the 700T's and the 700 series'), with the lamps a train shows at that
    /// end lit: the white ones when the car leads, the red ones when it
    /// is last. The others stay as unlit lenses.
    static func litEnd(_ model: Map3DModelPack.Model, leading: Bool) -> Map3DModelPack.Model {
        let lamp = leading ? Map3DTrainStyle.headlamp : Map3DPalette.lantern
        var vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) where vertices[start].color == lamp {
            for i in start..<start + 3 { vertices[i].layer = Map3DVertex.glowing }
        }
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }
}

extension Map3DTHSR700T {
    static var encoded: [String: String] { Map3DMeshData.Map3DTHSR700TMesh.encoded }
}
