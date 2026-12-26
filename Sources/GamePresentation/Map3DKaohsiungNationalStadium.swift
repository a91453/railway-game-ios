import Map3DMeshData

/// Decision 1961: Kaohsiung's National Stadium (高雄國家體育場), built for the
/// 2009 World Games: the open C of its roof under dark solar panels, white
/// ribs and crossed steel tubes, its tail running out to the south-east; the
/// two-tier stand in blue and green, the low south stand with its arches and
/// big screen, the pitch and running track, and the red flame by the tail's
/// end. The stadium of `EventVenueCatalog`'s `tw18`. Modelled by the local
/// studio on OpenStreetMap's outlines (ODbL), its shape read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py`
/// (``encoded``; decision 1961 has the command). Decision 895: a registered
/// landmark.
enum Map3DKaohsiungNationalStadium {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-national-stadium", map: "taiwan",
        // The studio's origin, by the pitch, is 22.7031689, 120.2945698;
        // the footprint's middle, its long tail in it, 43.24 m east and
        // 38.54 m south of it.
        latitude: 22.70282269, longitude: 120.29499085,
        // The map's ground is highest by the pitch and falls away all
        // round it, up to 1 m under the tail: it stands level, its walls
        // and piers 0.75 m deeper than the studio's. No `plinth`: that is a
        // base over the open side and the ground inside the tail's curve.
        sink: 1.25,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.paneSky, Map3DPalette.tunnelLining, Map3DPalette.slateRoofTile, Map3DPalette.ground,
                  Map3DPalette.railTop, Map3DPalette.steel, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.tunnelWall, Map3DPalette.signBracket, Map3DPalette.hallRoofs[1], Map3DPalette.canopy,
                  Map3DPalette.water, Map3DPalette.embankment, Map3DPalette.hallRoofs[3], Map3DPalette.heritageBrick,
                  Map3DPalette.trainRed],
        floodlit: [1, 8],
        encoded: encoded,
        // 35 m over the street.
        size: (346.55, 369.71, 36.25))
}

extension Map3DKaohsiungNationalStadium {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungNationalStadiumMesh.encoded }
}
