import Map3DMeshData

/// Decision 1931: Taipei Dome (臺北大巨蛋) between the Sun Yat-sen
/// Memorial Hall and the Songshan tobacco factory: the oval stadium's
/// shallow roof, 64 m over the street (its field is 10.5 m under it), in
/// three rings that lean to the west, over a band of glass and a dark
/// stepped base. The stadium alone, not the shopping centre against its
/// west side. Modelled by the local studio on OpenStreetMap's outline
/// (way 442195153, ODbL), its shape read from photographs, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre` (``encoded``). Decision 895: a registered landmark.
enum Map3DTaipeiDome {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-dome", map: "taiwan",
        // The studio's origin is 25.0423747, 121.5595522; the footprint's
        // middle 3.04 m east and 1.50 m north of it.
        latitude: 25.0423882, longitude: 121.5595823,
        // titanLight, titanMid, titanDeep, titanShade, seam, plinthDark,
        // plinthTread, paneSky: all existing slots.
        palette: [Map3DPalette.hallWalls[0], Map3DPalette.tankSteel, Map3DPalette.shutterGrey, Map3DPalette.hallWalls[2],
                  Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.paneSky],
        glass: [7], floodlit: [4],
        encoded: encoded,
        // The shopping centre (OpenStreetMap way 442195152) is wrapped
        // round the west of it, 0.2 m from its wall: the middle of its
        // corners is in the dome, so it is kept by a point inside it.
        keeps: [(-133.0, 38.5)],
        // The map's ground rises up to 1 m to the west under it: it stands
        // on the highest, on a base of its own steps' colour.
        plinth: Map3DPalette.slateRoofTile,
        // 64 m over its ground, its foot 0.25 m under it.
        size: (225.71, 168.00, 64.25))
}

extension Map3DTaipeiDome {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiDomeMesh.encoded }
}
