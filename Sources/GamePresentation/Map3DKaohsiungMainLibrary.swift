import Map3DMeshData

/// Decision 1927: the Kaohsiung Main Public Library (高雄市立圖書館總館,
/// 48.3 m) on Xinguang Road by Asia New Bay: seven white floors hung over
/// an open square, deep blue glass to the north and east, planted
/// terraces to the south and west, the great stairs up from the north,
/// and on the roof its garden, the round court open to the sky and the
/// glass drum at the north-east corner. Modelled by the local studio on
/// OpenStreetMap's outline (way 239754110, ODbL), its shape read from
/// photographs, its height the published one, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.08 --centre
/// --slope 0,0 --feet-deeper 1.25` (``encoded``). Decision 895: a registered landmark.
enum Map3DKaohsiungMainLibrary {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-main-library", map: "taiwan",
        // The studio's origin, the footprint's own middle.
        latitude: 22.6100657, longitude: 120.3018585,
        // Its square on the ground at its middle; the map's ground falls
        // 0.6 m under it to the west, so its cores, columns and stairs go
        // on 1.25 m further into it.
        sink: 1.5,
        // slabWhite, slabUnder, ceilingBrown, paneBlue, paneDeep, paneSky,
        // panePale, railSteel, lawn, planting, mintWall, paving, screen,
        // shadeDark, timberDeck: all existing slots.
        palette: [Map3DPalette.tankWhite, Map3DPalette.concrete, Map3DPalette.timberSiding, Map3DPalette.r100BreezyRoof,
                  Map3DPalette.tymetroDark, Map3DPalette.tinAwnings[3], Map3DPalette.glazing, Map3DPalette.tymetroRoof,
                  Map3DPalette.park, Map3DPalette.embankment, Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.stone,
                  Map3DPalette.arcade, Map3DPalette.tymetroHardware, Map3DPalette.timber],
        glass: [3, 4, 5, 6],
        encoded: encoded,
        // 48.3 m over its square, its foot 1.5 m under it.
        size: (89.58, 89.26, 49.80))
}

extension Map3DKaohsiungMainLibrary {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungMainLibraryMesh.encoded }
}
