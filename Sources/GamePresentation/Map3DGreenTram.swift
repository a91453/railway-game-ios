import Foundation
import Map3DMeshData

/// The three-section low-floor tram (#954; decision 331 runs it as the
/// light metro, type C). Decision 1347: the local studio's second round,
/// reviewed by another studio, in place of the sections drawn here before:
/// a head section (the cab at +x, two white headlamps), a middle section
/// and a tail section (its own cab at -x, two red tail lamps and the
/// train's only pantograph), each a closed shell 10.88 m long and 2.62 m
/// wide over its silver end frames, the dark gangway hood a node of its
/// own beyond them; the roof 3.18 m up, the air conditioners 3.35 m and
/// the raised pantograph 4.25 m. Two single doors a side on the head and
/// tail sections, one wide double door a side on the middle section. One
/// palette colour a triangle, written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``); no company mark,
/// number or lettering is drawn.
///
/// The sections are laid 11.04 m apart (``pitch``), none turned round:
/// their hoods meet with a 50 mm fold between them. A game car is two of
/// them (``cars``, ``coupled(_:_:far:named:)``).
public enum Map3DGreenTram {
    public static let sectionLength: Float = 10.88
    public static let gap: Float = 0.16
    /// Decision 1347: how far apart two sections' middles are, the
    /// studio's 11.04 m.
    static var pitch: Float { sectionLength + gap }
    public static let body = Map3DPalette.shopAwnings[0] // muted game teal; legacy asset IDs stay stable
    public static let roof = Map3DPalette.tileWhite
    public static let glass = Map3DTrainStyle.glass

    public enum Section: String, CaseIterable, Sendable {
        case head, middle, tail

        /// Decision 1347: its studio mesh's name (``encoded``), and its
        /// model's in the pack.
        public var meshName: String { "green-tram-\(rawValue)" }
    }

    /// Decision 1347: the colours of the mesh's palette indices, in the
    /// order `glb_to_swift.py --materials` gave them: the studio's
    /// material names white, bodyTeal, limeStripe, roofSilver, charcoal,
    /// dark, steel, glass, headlamp, taillamp. Every one a colour the game
    /// already has: the tile white, the tram's own teal (``body``), the
    /// Nagasaki trams' spring green for its waist line and cab brow, the
    /// Hong Kong trains' roof silver and charcoal, the palette's dark and
    /// steel, the trains' glass and headlamp, and the lantern red. The
    /// tail's GLB has no headlamp material and the others no tail lamp,
    /// so the tool gives each material its index by name.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, body, Map3DPalette.nagasakiSpring, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DPalette.steel, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Decision 1347: the palette index of the studio's glass material:
    /// its faces, and only they, are the windows the game lights at night
    /// (the charcoal of the rubber, grilles and louvres is near the glass
    /// in colour and stays dark).
    static let glassIndex = 7

    /// `section` as the studio made it; `far`, its light version, drawn
    /// from 500 m out. Should its mesh not decode, a plain car rather than
    /// nothing.
    public static func model(_ section: Section, far: Bool = false) -> Map3DModelPack.Model {
        let name = section.meshName + (far ? "-far" : "")
        if let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
           let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex) {
            return model
        }
        return Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: section != .middle).model(named: name)
    }

    /// The whole tram, the head section at the front: the sections laid
    /// as they are, ``pitch`` apart, for scene authors.
    public static func formation() -> Map3DModelPack.Model {
        joined([(model(.head), pitch), (model(.middle), 0), (model(.tail), -pitch)], named: "green-tram-formation")
    }

    /// Decision 331: the set's cars (``Map3DTrainSet/lowFloorTram(far:)``)
    /// by their role, each two sections: the front one and the back one.
    static let cars: [(role: String, front: Section, back: Section)] = [
        ("head", .head, .middle), ("car", .middle, .middle), ("tail", .middle, .tail), ("single", .head, .tail),
    ]

    /// A car of the set: `front`'s section half a ``pitch`` ahead of the
    /// car's middle and `back`'s half a pitch behind it, `front`'s
    /// triangles first, in their order (``doors(front:back:)``).
    static func coupled(_ front: Section, _ back: Section, far: Bool = false, named name: String) -> Map3DModelPack.Model {
        joined([(model(front, far: far), pitch / 2), (model(back, far: far), -pitch / 2)], named: name)
    }

    /// `parts`, each moved its distance along the car, one after another.
    static func joined(_ parts: [(model: Map3DModelPack.Model, x: Float)], named name: String) -> Map3DModelPack.Model {
        var vertices: [Map3DVertex] = []
        vertices.reserveCapacity(parts.reduce(0) { $0 + $1.model.vertices.count })
        var low = Map3DPoint(.infinity, .infinity, .infinity), high = Map3DPoint(-.infinity, -.infinity, -.infinity)
        for (model, x) in parts {
            for vertex in model.vertices {
                var moved = vertex
                moved.x += x
                vertices.append(moved)
            }
            low = Map3DPoint(min(low.x, model.minimum.x + x), min(low.y, model.minimum.y), min(low.z, model.minimum.z))
            high = Map3DPoint(max(high.x, model.maximum.x + x), max(high.y, model.maximum.y), max(high.z, model.maximum.z))
        }
        return Map3DModelPack.Model(name: name, vertices: vertices, minimum: low, maximum: high)
    }

    /// Decision 1347: the doors of a near car of `front` and `back`
    /// (``coupled(_:_:far:named:)``), as the studio's mesh of each section
    /// has them (``Map3DTrainDoorTable``): `front`'s half a ``pitch``
    /// ahead, `back`'s half a pitch behind and their triangles after all
    /// of `front`'s.
    static func doors(front: Section, back: Section) -> [Map3DCarDoor] {
        func moved(_ section: Section, by dx: Float, after first: Int) -> [Map3DCarDoor] {
            func shifted(_ range: Range<Int>) -> Range<Int> {
                range.isEmpty ? range : range.lowerBound + first ..< range.upperBound + first
            }
            return (Map3DTrainDoorTable.doors[section.meshName] ?? []).map { door in
                Map3DCarDoor(x: door.x.lowerBound + dx ... door.x.upperBound + dx, z: door.z, crew: door.crew, side: door.side,
                             top: door.top.map { SIMD2($0.x + dx, $0.y) }, wall: door.wall,
                             left: shifted(door.left), right: shifted(door.right))
            }
        }
        return moved(front, by: pitch / 2, after: 0) + moved(back, by: -pitch / 2, after: model(front).triangleCount)
    }
}

extension Map3DGreenTram {
    static var encoded: [String: String] { Map3DMeshData.Map3DGreenTramMesh.encoded }
}
