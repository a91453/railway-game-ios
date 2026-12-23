import Foundation
import Map3DMeshData

/// Kaohsiung 85 Sky Tower (高雄 85 大樓, 378 m), decision 548 rebuilt by
/// decision 1902: the local studio's model, made on OpenStreetMap's
/// outline (way 34170948 and its parts, ODbL) and its shape read from
/// photographs: the podium, the two wings either side of the open gate
/// (28.9 m wide, up to 142.8 m), the tower that stands over them on the
/// gate's lintel, its four pointed corners and the spire. Written here by
/// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``).
enum Map3DKaohsiung85Tower {
    /// curtainGreen, paneBlue, panePale, graniteWarm, podiumStone,
    /// copingPale, graniteRed, baseStone, gateDark, wallSlate, slotSlate,
    /// mastGrey, mastSilver, mastWhite: all existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.patinaGreen,
        Map3DPalette.paneSky,
        Map3DPalette.glazing,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.limestoneWarm,
        Map3DPalette.terrazzo,
        Map3DPalette.redBrick,
        Map3DPalette.concrete,
        Map3DPalette.tymetroDark,
        Map3DPalette.tymetroHardware,
        Map3DPalette.slateRoofTile,
        Map3DPalette.steel,
        Map3DPalette.tankSteel,
        Map3DPalette.tileWhite,
    ]
    /// The tower's windows and the wings' bays.
    static let glass: Set<Int> = [1, 2]

    /// A green wall at least this tall (metres) is one of the wings' or
    /// the tower's; the bands between the bays' windows are lower.
    static let sectionLeast: Float = 30
    /// The tower's crown from here up (metres): its corners' points, the
    /// pyramid and the mast.
    static let crownFrom: Float = 328
    /// The mast's last length, up to its tip (metres).
    static let tipFrom: Float = 366

    /// The model after dark, as decision 548 lit the tower before it: the
    /// green glass glows up to each section's top
    /// (``Map3DVertex/towerGlass``), the crown is floodlit and the mast's
    /// tip is a light. Only the faces' layers and their u and v: no point,
    /// normal or colour moves.
    static func light(_ mesh: inout LandmarkMesh) {
        for start in stride(from: 0, to: mesh.vertices.count, by: 3) {
            let corners = start..<start + 3
            let heights = mesh.vertices[corners].map(\.z), first = mesh.vertices[start]
            guard first.layer == Map3DVertex.plain, let low = heights.min(), let high = heights.max() else { continue }
            if first.color == palette[11], low >= tipFrom {
                for at in corners { mesh.vertices[at].layer = Map3DVertex.glowing }
            } else if low >= crownFrom {
                for at in corners { mesh.vertices[at].layer = Map3DVertex.floodlit }
            } else if first.color == palette[0], high - low >= sectionLeast, let along = Map3DPoint(-first.ny, first.nx, 0).normalized {
                for at in corners {
                    mesh.vertices[at].layer = Map3DVertex.towerGlass
                    mesh.vertices[at].u = mesh.vertices[at].x * along.x + mesh.vertices[at].y * along.y
                    mesh.vertices[at].v = mesh.vertices[at].z - high
                }
            }
        }
    }
}
