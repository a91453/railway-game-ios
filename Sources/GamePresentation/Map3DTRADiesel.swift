import Foundation
import Map3DMeshData

/// Decision 1099: the Taiwan Railway's DR3100 diesel Tze-Chiang (its
/// DR3100 cab car and DR3150 power trailer) and the 45DR1000 branch-line
/// railcar, built by the local studio (the private assets repository's
/// `game-art-previews/docs/art/tra-diesel-dr3100-dr1000-2026-12/revision-1/`,
/// its `tools/build.py`) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). They take the place
/// of #1530's drawn 45DR1000 and of decision 511's DR3100 painted on that
/// shape. Decision 1328: the studio's second round (`revision-2`,
/// reviewed) in its place: each wide side window split in two by a thin
/// dark mullion, and the cab's glass a material of its own.
///
/// The real cars' size: the DR3100 and DR3150 20.274 m long and 2.885 m
/// wide, the 45DR1000 19.774 m long and 2.690 m wide (some 20 cm
/// narrower), each 4.07 m up to the roof's coolers, on the 1,067 mm gauge.
/// The DR3100's cab is at one end only, its other end a flat stainless
/// face with a gangway; the DR3150 has a gangway at both ends and no
/// lamps; the 45DR1000 has a cab at both ends. No company mark, lettering
/// or number is drawn.
public enum Map3DTRADiesel {
    /// The cars the game draws.
    public enum Unit: String, CaseIterable, Sendable {
        /// The DR3100 cab car, its cab at +x.
        case dr3100Cab = "tra-dr3100-cab"
        /// The DR3150 power trailer, between two DR3100s.
        case dr3150Middle = "tra-dr3150-mid"
        /// The 45DR1000 railcar, a cab at each end.
        case dr1000 = "tra-45dr1000"

        /// The name of its GLB, near or far.
        func meshName(far: Bool) -> String { far ? rawValue + "-far" : rawValue }
    }

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, yellow, orange, roof,
    /// mask, glass, hardware, dark, taillamp, headlamp. The stainless body
    /// the Hong Kong trains' roof silver (``Map3DPalette/mtrRoofSilver``),
    /// the face and the thin line over the windows the platform edge's
    /// yellow (``Map3DPalette/platformEdge``), the band and the V the
    /// high-speed orange (``Map3DPalette/highSpeedOrange``), the roof and
    /// its coolers slate, the window frames dark, the trains' glass (``Map3DTrainStyle/glass``, the studio's shaded glass),
    /// the couplers steel, the bogies and the engines under the floor
    /// charcoal (``Map3DPalette/mtrCharcoal``), the red tail lamps and the
    /// warm white headlamps; decision 1328: cab_glass, the trains' glass
    /// again for the cab's windscreen, gangway door, side and crew doors'
    /// windows: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRoofSilver, Map3DPalette.platformEdge, Map3DPalette.highSpeedOrange, Map3DPalette.roofSlate,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DPalette.steel, Map3DPalette.mtrCharcoal,
        Map3DPalette.lantern, Map3DPalette.tunnelLamp, Map3DTrainStyle.glass,
    ]

    /// The palette index of the glass: the saloon's windows and the
    /// passenger doors', lit at night.
    static let glassIndex = 5

    /// Decision 1328: the palette index of the cab's own glass, glass by
    /// day and dark at night: all of it lies within 2.2 m of the DR3100's
    /// cab end and 0.73 m of the 45DR1000's, inside how far from a lamp
    /// end the lit windows stop (``Map3DTrainLights/cabReach(for:)``:
    /// 2.8 m, and the 45DR1000's ``railcarCabReach``).
    static let cabGlassIndex = 10

    /// Decision 1328: how far from a lamp end the 45DR1000's lit windows
    /// stop (``Map3DTrainLights/cabReach(for:)``): its cab glass ends
    /// 0.73 m from each end and its first saloon windows begin 2.29 m from
    /// it, which the default 2.8 m would leave dark.
    static let railcarCabReach: Float = 1.5
    /// The red tail lamps' and the white headlamps' colours.
    static let tailLamp = Map3DPalette.lantern, headLamp = Map3DPalette.tunnelLamp

    /// `unit`'s car, its cab (if it has one) at +x, near or `far` (its
    /// light version, drawn from 500 m out). `nil` if its mesh does not
    /// decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.meshName(far: far)
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// `model` with the lamps a train shows lit: the white headlamps at
    /// its front end (+x) when `front`, the red tail lamps at its back end
    /// (-x) when `back`. Every other lens stays unlit, so a car in the
    /// middle of a train shows none.
    static func litEnds(_ model: Map3DModelPack.Model, front: Bool, back: Bool) -> Map3DModelPack.Model {
        var vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let x = (vertices[start].x + vertices[start + 1].x + vertices[start + 2].x) / 3
            let colour = vertices[start].color
            guard (front && colour == headLamp && x > 0) || (back && colour == tailLamp && x < 0) else { continue }
            for i in start..<start + 3 { vertices[i].layer = Map3DVertex.glowing }
        }
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }

    /// `unit`'s car, or a plain car of its length if its mesh does not
    /// decode, rather than nothing.
    static func car(_ unit: Unit, far: Bool) -> Map3DModelPack.Model {
        model(unit, far: far)
            ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit != .dr3150Middle).model(named: unit.meshName(far: far))
    }
}

extension Map3DTrainSet {
    /// Decision 1099: the DR3100 diesel Tze-Chiang (`dieselExpress`) and
    /// the 45DR1000 railcar (`dieselRailcar`), each car its own length,
    /// near and, from 500 m out, `far`.
    ///
    /// The DR3100: a DR3100 cab car at the front, DR3150 power trailers
    /// between (the same both ways round: a gangway at each end), a
    /// DR3100 turned round at the back, as the real DR3100 + DR3150 + DR3100 sets run; its front
    /// lamps white, its back ones red. One or two cars are drawn as the
    /// 45DR1000 (``set(forKey:count:locked:)``), so it has no car alone:
    /// a DR3100 has its cab at one end only.
    ///
    /// The 45DR1000: the same car at every place, its cab at each end, the
    /// last one turned round as before; the white lamps lit at the train's
    /// front, the red at its back, a car alone both.
    static func traDiesel(express: Bool, far: Bool = false) -> Map3DTrainSet {
        let key = express ? "dieselExpress" : "dieselRailcar"
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, far: far ? nil : key + "Far") {
            typealias Diesel = Map3DTRADiesel
            if express {
                let cab = Diesel.car(.dr3100Cab, far: far), middle = Diesel.car(.dr3150Middle, far: far)
                return Cars(head: Diesel.litEnds(cab, front: true, back: false), middle: middle,
                            tail: Diesel.litEnds(cab.turned, front: false, back: true), single: nil)
            }
            let car = Diesel.car(.dr1000, far: far)
            return Cars(head: Diesel.litEnds(car, front: true, back: false), middle: car,
                        tail: Diesel.litEnds(car.turned, front: false, back: true),
                        single: Diesel.litEnds(car, front: true, back: true))
        }
    }
}

extension Map3DTRADiesel {
    static var encoded: [String: String] { Map3DMeshData.Map3DTRADieselMesh.encoded }
}
