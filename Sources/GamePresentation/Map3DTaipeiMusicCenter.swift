import Map3DMeshData

/// Decision 1969: the concert hall of the Taipei Music Center (臺北流行音樂中心)
/// in Nangang, north of Civic Boulevard: the folded champagne-grey shell like
/// a range of hills, its dark louvred underside, the slanting glass of the
/// lobby between concrete props, and the raised terrace and steps on its
/// south-east side. The hall of `EventVenueCatalog`'s `tw06`. Modelled by the
/// local studio on OpenStreetMap's outline (way 558011738, ODbL), its folds
/// read from photographs, and written here by `tools/landmarks/glb_to_swift.py`
/// (``encoded``; decision 1969 has the command). Decision 895: a registered
/// landmark.
enum Map3DTaipeiMusicCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-music-center", map: "taiwan",
        // The studio's origin, 0.17 m west and 0.47 m north of the
        // footprint's middle.
        latitude: 25.0527429, longitude: 121.5983891,
        // The map's ground falls 0.5 m from its south side to its north, and
        // it leans with it; its feet 0.25 m deeper than the studio's, its
        // floor 6 cm under the ground at its middle.
        sink: 0.8,
        // Its materials' names are the palette's own. None is `glass`: all
        // of its panes slant, and the map draws glass only upright.
        palette: [Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.hallWalls[1],
                  Map3DPalette.paved, Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.limestoneWarm],
        floodlit: [0, 4],
        encoded: encoded,
        // 35.5 m over the street.
        size: (119.64, 120.28, 36.22))
}

extension Map3DTaipeiMusicCenter {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiMusicCenterMesh.encoded }
}
