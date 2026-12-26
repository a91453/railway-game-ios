import Map3DMeshData

/// Decision 1898: the old Kaohsiung station (高雄車站帝冠式舊站房, 1941),
/// moved whole and kept on the south plaza of today's station, in place of
/// decision 431's boxes: the Imperial Crown roof over the hall, the curved
/// gable and the round windows of its front, and the deep porch before it.
/// Modelled by the local studio on OpenStreetMap's outline (way 257770396,
/// ODbL), its shape and heights read from photographs (the north side is a
/// guess: no photograph shows it), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``).
enum Map3DKaohsiungOldStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-kaohsiung-old-station", map: "taiwan",
        // The middle of OpenStreetMap's outline: 5.119 m west and
        // 125.058 m south of ``Map3DTaipeiLandmark/kaohsiungMainStation``.
        latitude: 22.6383169, longitude: 120.3025156,
        // wallWhite, trimCream, ochreTile, columnStone, roofGroove,
        // roofRib, roofRidge, deckGrey, terraceGrey, stepStone,
        // porchShade, doorDark, windowPane: all existing slots.
        palette: [Map3DPalette.tankWhite, Map3DPalette.plaza, Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.limestoneWarm,
                  Map3DPalette.commDarkRoof, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.ballast,
                  Map3DPalette.concrete, Map3DPalette.stone, Map3DPalette.arcade, Map3DPalette.tymetroDark,
                  Map3DPalette.tymetroHardware],
        glass: [12], floodlit: [1],
        encoded: encoded,
        // The stone of its steps carried down where the plaza falls.
        plinth: Map3DPalette.stone,
        // With its eaves; the finial 15.96 m.
        size: (26.52, 30.97, 15.96))
}

extension Map3DKaohsiungOldStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungOldStationMesh.encoded }
}
