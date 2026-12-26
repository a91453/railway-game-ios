import Map3DMeshData

/// Decision 1927: Building 2 of the Tainan Art Museum (臺南市美術館二館,
/// 30 m) at Youai Street and Zhongyi Road: white exhibition boxes stacked
/// askew under Shigeru Ban's five-sided roof of open pyramids, on ten
/// leaning columns, with terraces to walk on round them. Modelled by the
/// local studio on OpenStreetMap's outline (relation 9272690, ODbL), its
/// shape read from photographs, its height the architects' association's,
/// and written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre
/// --slope 0,0 --feet-deeper 2` (``encoded``). Decision 895: a registered landmark.
enum Map3DTainanArtMuseum2 {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tainan-art-museum-2", map: "taiwan",
        // The studio's origin is 22.9904793, 120.2015454; the footprint's
        // middle 4.12 m east and 1.18 m south of it.
        latitude: 22.9904687, longitude: 120.2015856,
        // Its ground floor on the ground at its middle; the map's ground
        // falls 1.6 m under it to the west, so its walls go on 2 m
        // further into it.
        sink: 2.25,
        // wall, frame, floor, lattice (the roof's pyramids, not glass),
        // glass, louvre, step, planting, trunk, bed: all existing slots.
        palette: [Map3DPalette.paved, Map3DPalette.ground, Map3DPalette.concreteWalls[2], Map3DPalette.officeWalls[0],
                  Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.concreteWalls[1], Map3DPalette.crown,
                  Map3DPalette.trunk, Map3DPalette.park],
        glass: [4], floodlit: [1],
        encoded: encoded,
        // 30 m over its ground floor, its foot 2.25 m under it.
        size: (137.15, 121.39, 32.25))
}

extension Map3DTainanArtMuseum2 {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanArtMuseum2Mesh.encoded }
}
