import Foundation
import Map3DMeshData

/// Decision 1174: Nangang's station with the two towers on its roof and
/// block C beside it, one model from the local studio (the private assets
/// repository's `game-art-previews/docs/art/tw-station-exteriors-taichung-nangang-2026-12/revision-2`,
/// #1109; lessons in `docs/studio/lessons/tw-station-exteriors-taichung-nangang.md`),
/// in place of the first batch's grey-green boxes: the seven-storey body in red-brown
/// brick with its dark glass concourse on the south side and the white
/// frame of dark glass at its north-east end, the pair of thirty-storey
/// towers of pale blue-grey glass between pale mullions (139 m), and
/// block C's white lower walls, glass upper storeys and rounded west end
/// (70 m). The east-side building is not part of it and stays the
/// study's own. (Taichung's 2016 station of the same ticket is
/// ``Map3DTaichungTRAStation`` since decision 2293.)
enum Map3DNangangStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`: roof,
    /// heritageBrick, paneSky, tileWhite, steel, mtrPearl, officeWalls1,
    /// bracketGreen.
    static let meshPalette: [UInt32] = [
        Map3DPalette.roof, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.tileWhite,
        Map3DPalette.steel, Map3DPalette.mtrPearl, Map3DPalette.officeWalls[1], Map3DPalette.bracketGreen,
    ]

    /// The middle of the station's body, metres east and north of the
    /// study's origin; the mesh is written turned 10.1304° from east
    /// towards north about it.
    static let origin: (east: Float, north: Float) = (-5.75, 0.31)

    /// The model (x east, y north, z up, centimetres), near or `far`;
    /// `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = "tw-station-nangang" + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: 100)
    }
}

extension Map3DNangangStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DNangangStationMesh.encoded }
}
