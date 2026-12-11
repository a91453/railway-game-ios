import Foundation
import Map3DMeshData

/// Breezy Blue's restored non-air-conditioned passenger cars: the
/// 40TPK32200 mixed coach (India's ICF shell, its lower side tucked in),
/// the 35TP32850 (exhibition and long-seat) and the 35SPK32700
/// rotating-seat coach (both Japanese, straight-sided).
/// Decision 1130: the local studio's coaches
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-breezy-blue-r200-2026-12/revision-1`,
/// #985, reviewed twice; decision 1302: its `revision-2`, #1349, the end
/// markers a red reflector ring round a raised dark lamp; lessons in
/// `docs/studio/lessons/tra-breezy-blue-r200.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``encoded``), in place of #1671's
/// drawn recipe. Native metres: +X one end (which end is the lavatory end
/// and which way each coach faces in the dated fleet stay unverified), +Y
/// left looking toward +X, +Z up, rail Z=0, the coupling faces at +/-10 m.
public enum Map3DBreezyBlueCoaches {
    public enum Role: String, CaseIterable, Sendable {
        case mixed, exhibition, longSeat = "long-seat", rotatingSeat = "rotating-seat"
        public var identifier: String { "tra-breezy-blue-coach-" + rawValue }
        public var family: String {
            switch self {
            case .mixed: return "40TPK32200"
            case .exhibition, .longSeat: return "35TP32850"
            case .rotatingSeat: return "35SPK32700"
            }
        }
        public var height: Float { self == .longSeat || self == .exhibition ? 3.963 : 3.953 }
        /// The studio's mesh: the exhibition and long-seat coaches are both
        /// 35TP32850s, the same outside.
        var meshName: String {
            switch self {
            case .mixed: return "tra-breezy-blue-tpk32200"
            case .exhibition, .longSeat: return "tra-breezy-blue-tp32850"
            case .rotatingSeat: return "tra-breezy-blue-spk32700"
            }
        }
    }
    public static let length: Float = 20
    public static let width: Float = 2.864
    /// The restored coaches' blue (decision 1130).
    public static let blue = Map3DPalette.breezyBlue
    public static let bogieCentres: [Float] = [-6.75, 6.75]
    public static let axleOffsets: [Float] = [-1.05, 1.05]

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, white, roof, frame,
    /// frosted (the lavatory's opaque pane, not lit), glass, hardware,
    /// dark, taillamp.
    static let meshPalette: [UInt32] = [
        blue, Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.tankSteel, Map3DPalette.glazing,
        Map3DTrainStyle.glass, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.lantern,
    ]
    static let glassIndex = 5

    /// `role`'s coach, near or `far` (from 500 m out), its end markers
    /// unlit.
    public static func model(_ role: Role, far: Bool = false) -> Map3DModelPack.Model {
        let name = role.identifier + (far ? "-far" : ""), file = role.meshName + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return model
    }

    /// Decision 1302: whether the triangle at `start` of `model` is one of
    /// the end markers' raised lamps (the studio's `dark` core, 0.130 m
    /// across, at |x| 9.71–9.78, |y| 1.00–1.12, z 1.60–1.72, inside the red
    /// ring): the face a tail lamp lights, the ring being a reflector.
    static func isMarkerLamp(_ model: Map3DModelPack.Model, at start: Int) -> Bool {
        model.vertices[start ..< start + 3].allSatisfy { vertex in
            vertex.color == Map3DPalette.mtrCharcoal && abs(vertex.x) > 9.69
                && (0.98 ... 1.14).contains(abs(vertex.y)) && (1.58 ... 1.74).contains(vertex.z)
        }
    }

    /// Photo-recorded rhythms; not a surveyed dimensional drawing. A TP/SPK
    /// lavatory pane is opaque, a TPK additionally has a conductor end pane.
    public static func windowStations(_ role: Role) -> [Float] {
        if role == .rotatingSeat { return (0..<16).map { -7.65 + Float($0) * 1.02 } }
        return [-8.75, -7.15, -6.30, -5.45, -3.35, -2.45, -1.55, -0.65,
                 0.25, 1.15, 2.05, 2.95, 5.55, 6.40, 7.25, 8.75]
    }
    public static func doorStations(_ role: Role) -> [Float] {
        role == .rotatingSeat ? [-8.92, 8.92] : [-4.36, 4.36]
    }
}

extension Map3DPalette {
    /// Decision 1130: the restored Breezy Blue coaches' blue, sampled by
    /// the studio from photographs of the restored train (#045F85) and
    /// the classic blue (#2B6EA8), between the two.
    public static let breezyBlue = Map3DColor.rgb(0x265E86)
}

extension Map3DBreezyBlueCoaches {
    static var encoded: [String: String] { Map3DMeshData.Map3DBreezyBlueCoachesMesh.encoded }
}
