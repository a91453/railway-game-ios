import Foundation
import Map3DMeshData

// The Changhua Roundhouse (彰化扇形車庫, 1922), decision 581 rebuilt by
// decision 1154: the owner's earlier version's roundhouse (model
// `item_0b7296fe8458392569167aac.glb`, the same model decision 1135 laid
// at Bungo-Mori) laid on OpenStreetMap's fan (way 220285047, its turntable
// way 220285048 and its 12 stall tracks, ODbL) and coloured from
// photographs, by `tools/landmarks/changhua_roundhouse.py`, written here
// by `tools/landmarks/glb_to_swift.py` (``encoded``).

/// The Changhua Roundhouse, in ``Map3DTaipeiLandmark/changhuaRoundhouse``'s
/// own metres: +x east, +y north, z up, round the middle of OpenStreetMap's
/// box round the fan.
enum Map3DChanghuaRoundhouse {
    /// wall, opening, roof, frame, glass, gravel, rail, timber, edge,
    /// green, whiteRoof: all existing ``Map3DPalette`` slots (the tool's
    /// `MATERIALS`).
    static let palette: [UInt32] = [
        Map3DPalette.hallWalls[1],
        Map3DPalette.dark,
        Map3DPalette.steel,
        Map3DPalette.paneSky,
        Map3DPalette.slateRoofTile,
        Map3DPalette.ballast,
        Map3DPalette.rail,
        Map3DPalette.timber,
        Map3DPalette.terracottaTile,
        Map3DPalette.patinaGreen,
        Map3DPalette.hallWalls[0],
    ]

    /// The hall's windows, lit at night (decision 2242).
    static let glass: Set<Int> = [4]

    /// The model in full close by, or its far model; empty if it does not
    /// decode (`Map3DRoundhouseStockTests` keeps that from happening).
    static func model(full: Bool) -> LandmarkMesh {
        let name = full ? "tw-changhua-roundhouse" : "tw-changhua-roundhouse-far"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: glass)
        else { return LandmarkMesh(full: full) }
        return mesh
    }
}

extension Map3DChanghuaRoundhouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DChanghuaRoundhouseMesh.encoded }
}
