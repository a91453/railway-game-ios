import Foundation
import Map3DMeshData

/// Taipei's Shin Kong Life Tower (新光人壽保險摩天大樓, 244.15 m), decision
/// 550 rebuilt by decision 1910: the local studio's model, made on
/// OpenStreetMap's outline (way 204711206 and its parts, ODbL) and its
/// shape read from photographs: the department store's stepped podium
/// (46.56, 63.20 and 78.56 m) with its tall glass bay (86.24 m) and three
/// gates to the north, the shaft in bands of stone and glass, and the
/// stepped crown under its pyramid and mast. Written here by
/// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``).
enum Map3DShinKongLifeTower {
    /// towerStone, graniteRose, graniteDeep, storeBrown, gateBrown,
    /// stoneSand, roofStone, panePale, paneBlue, paneMist, ribGrey,
    /// slotDark, frameSlate, pyramidSlate, mastGrey, mastSilver: all
    /// existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.redBrick,
        Map3DPalette.heritageBrick,
        Map3DPalette.timber,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.glazing,
        Map3DPalette.paneSky,
        Map3DPalette.commPanelGlass,
        Map3DPalette.arcade,
        Map3DPalette.tymetroDark,
        Map3DPalette.tymetroHardware,
        Map3DPalette.slateRoofTile,
        Map3DPalette.steel,
        Map3DPalette.tankSteel,
    ]
    /// The windows of the shaft, the store and the hall.
    static let glass: Set<Int> = [7, 8, 9]

    /// The crown over the shaft's roof, from here up (metres).
    static let crownFrom: Float = 211
    /// The mast's last length, up to its tip (metres).
    static let tipFrom: Float = 240

    /// The model after dark, as decision 550 lit the tower before it: the
    /// crown is floodlit and the mast's tip is a light; the windows are
    /// lit as any other. Only the faces' layers: no point, normal or
    /// colour moves.
    static func light(_ mesh: inout LandmarkMesh) {
        for start in stride(from: 0, to: mesh.vertices.count, by: 3) {
            let corners = start..<start + 3
            guard mesh.vertices[start].layer == Map3DVertex.plain, let low = mesh.vertices[corners].map(\.z).min(), low >= crownFrom
            else { continue }
            for at in corners { mesh.vertices[at].layer = low >= tipFrom ? Map3DVertex.glowing : Map3DVertex.floodlit }
        }
    }
}
