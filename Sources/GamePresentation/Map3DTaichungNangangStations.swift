import Foundation
import Map3DMeshData

/// Decision 1174: Taichung's 2016 elevated station, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-station-exteriors-taichung-nangang-2026-12/revision-2`,
/// #1109; lessons in `docs/studio/lessons/tw-station-exteriors-taichung-nangang.md`),
/// in place of the first batch's plain white box in
/// ``Map3DStationExteriorBatch1``'s Taichung study: the long white wave
/// roof (250 m by 75 m, its crown 37 m up) on tree columns, the white
/// sun-shade grilles down both sides, the open concourse under it, and at
/// its south-west end the 48 m flight of steps with an escalator up to the
/// entrance deck. The 1917 station (``Map3DTaichungOldStation``) stays
/// where it is beside it, no part of this one within 8 m of it.
enum Map3DTaichungNewStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// concrete, paneSky, mtrPearl, stone, steel, mtrRoofSilver, tileWhite,
    /// mtrCharcoal.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.mtrPearl, Map3DPalette.stone,
        Map3DPalette.steel, Map3DPalette.mtrRoofSilver, Map3DPalette.tileWhite, Map3DPalette.mtrCharcoal,
    ]

    /// The middle of its hall, metres east and north of the study's origin
    /// (``Map3DStationExteriorBatch1/origin(of:)``): where the first
    /// batch's hall stood. The mesh is written turned 20.9529° from east
    /// towards north about this point, and ``Map3DStationExteriorBatch1``
    /// places it at `bearing: 87` (+3° counter-clockwise to 23.9529°) to
    /// match the real tracks in station (decision 1175).
    static let origin: (east: Float, north: Float) = (18, -24)

    /// The model (x east, y north, z up, centimetres), near or `far`;
    /// `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = "tw-station-taichung-new" + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: 100)
    }
}

/// Decision 1174: Nangang's station with the two towers on its roof and
/// block C beside it, one model from the same studio ticket, in place of
/// the first batch's grey-green boxes: the seven-storey body in red-brown
/// brick with its dark glass concourse on the south side and the white
/// frame of dark glass at its north-east end, the pair of thirty-storey
/// towers of pale blue-grey glass between pale mullions (139 m), and
/// block C's white lower walls, glass upper storeys and rounded west end
/// (70 m). The east-side building is not part of it and stays the
/// study's own.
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

extension Map3DTaichungNewStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungNewStationMesh.encoded }
}
