import Foundation
import Map3DMeshData

// The Kaohsiung Music Center (高雄流行音樂中心), decision 592 rebuilt by
// decision 1884: the local studio's model, made on OpenStreetMap's outline
// (way 913343429, ODbL) and its shape read from photographs, written here
// by `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``).

/// The Kaohsiung Music Center: the high tower (85 m) and the low one (58 m)
/// with the glass canyon between them, and the auditorium's hall (its dome
/// 28 m) north-east of them.
enum Map3DKaohsiungMusicCenter {
    /// frameWhite, panelWhite, revealSilver, roofSeam, louvreShade,
    /// wallSlate, wallDark, canyonPane, baseStone: all existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.hallWalls[0],
        Map3DPalette.tymetroSilver,
        Map3DPalette.tymetroRoof,
        Map3DPalette.tymetroSteel,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
        Map3DPalette.concrete,
    ]
    /// The canyon's upright panes, the only glass.
    static let glass: Set<Int> = [7]

    /// The model in full close by, or its far model; empty if it does not
    /// decode (`Map3DRoundhouseStockTests` keeps that from happening). The
    /// studio's points lie as the building does, +x east and +y north;
    /// ``Map3DTaipeiLandmark`` keeps its landmarks along their own axes
    /// (+x along the building to its hall, north-east), as its body and the
    /// ground it clears are measured, and turns them by
    /// ``Map3DTaipeiLandmark/rotation`` where they stand. So the points are
    /// turned back by it here: standing, they are the studio's again.
    static func model(full: Bool) -> LandmarkMesh {
        let name = full ? "tw-kaohsiung-music-center" : "tw-kaohsiung-music-center-far"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: glass)
        else { return LandmarkMesh(full: full) }
        return mesh.turned(-Map3DTaipeiLandmark.kaohsiungMusicCenter.rotation)
    }
}

extension Map3DKaohsiungMusicCenter {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungMusicCenterMesh.encoded }
}

extension LandmarkMesh {
    /// The model turned `degrees` anticlockwise, seen from above, about its
    /// middle.
    func turned(_ degrees: Float) -> LandmarkMesh {
        let r = degrees * .pi / 180, c = cos(r), s = sin(r)
        var mesh = self
        for at in mesh.vertices.indices {
            let v = vertices[at]
            mesh.vertices[at] = Map3DVertex(Map3DPoint(v.x * c - v.y * s, v.x * s + v.y * c, v.z),
                                            normal: Map3DPoint(v.nx * c - v.ny * s, v.nx * s + v.ny * c, v.nz),
                                            color: v.color, u: v.u, v: v.v, layer: v.layer)
        }
        return mesh
    }
}
