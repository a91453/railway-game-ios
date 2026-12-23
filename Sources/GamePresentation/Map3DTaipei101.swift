import Foundation
import Map3DMeshData

// Taipei 101 (台北 101), decision 370 rebuilt by decision 1899: the local
// studio's model, made on OpenStreetMap's outline (relation 11551064 and
// its parts, ODbL) and its shape read from photographs, written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``).

/// Taipei 101: the tower (508 m to its spire) with its eight flared
/// sections over the tapering base and its coins, and the mall wrapped
/// round it with the atrium's glass vault.
enum Map3DTaipei101 {
    /// towerGreen, trimWhite, cloudWhite, panelStone, ledgeSilver,
    /// frameSteel, louvreSteel, beltBrown, cornerSlate, crownDark,
    /// roofPale, vaultPane, mallPane, baseStone: all existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.patinaGreen,
        Map3DPalette.tileWhite,
        Map3DPalette.tankWhite,
        Map3DPalette.hallWalls[0],
        Map3DPalette.tymetroSilver,
        Map3DPalette.steel,
        Map3DPalette.tymetroSteel,
        Map3DPalette.arcade,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroHardware,
        Map3DPalette.roof,
        Map3DPalette.commPanelGlass,
        Map3DPalette.paneSky,
        Map3DPalette.concrete,
    ]
    /// The mall's upright panes.
    static let glass: Set<Int> = [12]

    /// The model in full close by, or its far model; empty if it does not
    /// decode (`Map3DRoundhouseStockTests` keeps that from happening). The
    /// studio's points lie as the building does, +x east and +y north, so
    /// it is not turned where it stands.
    static func model(full: Bool) -> LandmarkMesh {
        let name = full ? "tw-landmark-taipei-101" : "tw-landmark-taipei-101-far"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              var mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: glass)
        else { return LandmarkMesh(full: full) }
        light(&mesh)
        return mesh
    }

    /// A green wall at least this tall (metres) is one of the tower's
    /// sections (its base, the eight flared ones, the top floors); the
    /// mall's walls and the coins' faces are lower.
    static let sectionLeast: Float = 30
    /// The white trim from here up (metres) is the sections' lips and
    /// corner strips; under it, the coins' frames and the mall's cornice.
    static let trimFrom: Float = 121
    /// The spire's tip (metres).
    static let tipFrom: Float = 500

    /// The tower after dark, as decision 370 lit it: each section's glass
    /// glows up to its top (``Map3DVertex/towerGlass``), the white lips and
    /// corner strips are floodlit, and the spire's tip is a light. Only the
    /// faces' layers and their u and v: no point, normal or colour moves.
    private static func light(_ mesh: inout LandmarkMesh) {
        for start in stride(from: 0, to: mesh.vertices.count, by: 3) {
            let corners = start..<start + 3
            let heights = mesh.vertices[corners].map(\.z), first = mesh.vertices[start]
            guard let low = heights.min(), let high = heights.max() else { continue }
            switch first.color {
            case palette[0] where high - low >= sectionLeast:
                guard let along = Map3DPoint(-first.ny, first.nx, 0).normalized else { continue }
                for at in corners {
                    mesh.vertices[at].layer = Map3DVertex.towerGlass
                    mesh.vertices[at].u = mesh.vertices[at].x * along.x + mesh.vertices[at].y * along.y
                    mesh.vertices[at].v = mesh.vertices[at].z - high
                }
            case palette[1] where low >= trimFrom:
                for at in corners { mesh.vertices[at].layer = Map3DVertex.floodlit }
            case palette[4] where low >= tipFrom:
                for at in corners { mesh.vertices[at].layer = Map3DVertex.glowing }
            default: break
            }
        }
    }
}

extension Map3DTaipei101 {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipei101Mesh.encoded }
}
