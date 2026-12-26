import Map3DMeshData

/// Decision 1934: the Grand Hotel Kaohsiung (高雄圓山大飯店, 36 m) on its
/// hill by Chengcing Lake: the palace hall of five storeys under a double
/// roof of dark brown tiles between two lower wings, red colonnades all
/// round, and its porch towards the south-south-west. Modelled by the
/// local studio inside OpenStreetMap's outline (way 120683728, ODbL), its
/// shape and height read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --slope 0,0
/// --feet-deeper 1.75` (``encoded``). Decision 895: a registered landmark.
enum Map3DKaohsiungGrandHotel {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-grand-hotel", map: "taiwan",
        // The outline's centroid, which the studio built it round.
        latitude: 22.6549443, longitude: 120.3464792,
        // The map's ground falls up to 1.6 m from its middle to its two
        // ends: the forecourt at its steps level with the ground at the
        // middle, the terrace's own walls 2 m down into the ground.
        sink: 2,
        // baseDark, baseTop, coping, white, wall, beamGreen, columnRed,
        // railRed, glassDark, tileBrown, tileRib, eaveRed, gableGold,
        // gableBlue, soffit, gableRed: all existing slots.
        palette: [Map3DPalette.arcade, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.ground,
                  Map3DPalette.houseWalls[1].color, Map3DPalette.patinaGreen, Map3DPalette.trainRed, Map3DPalette.hallWalls[3],
                  Map3DPalette.slateRoofTile, Map3DPalette.cityRoofs[2].color, Map3DPalette.arcade, Map3DPalette.heritageBrick,
                  Map3DPalette.gold, Map3DPalette.hallRoofs[3], Map3DPalette.trunk, Map3DPalette.terracottaTile],
        glass: [8], floodlit: [3, 6, 12],
        encoded: encoded,
        // 35.98 m over its forecourt.
        size: (115.87, 69.28, 37.98))
}

extension Map3DKaohsiungGrandHotel {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungGrandHotelMesh.encoded }
}
