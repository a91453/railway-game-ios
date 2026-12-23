import Map3DMeshData

/// Decision 1931: Tao Zhu Yin Yuan (陶朱隱園, 93.2 m) in Xinyi: twenty
/// planted floors round a glass core, each turned 4.5 degrees clockwise
/// from the one under it, so the tower twists a quarter turn from its
/// foot to its roof. Modelled by the local studio on OpenStreetMap's
/// outline (way 383731055, ODbL), its shape read from photographs, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre` (``encoded``). Decision 895: a registered landmark.
enum Map3DTaoZhuYinYuan {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tao-zhu-yin-yuan", map: "taiwan",
        // The studio's origin, which is its footprint's middle too.
        latitude: 25.0385389, longitude: 121.5703608,
        // The map's ground is level under it.
        sink: 0.25,
        // slabBand, terrace, soffit, wingGlass, coreGlassDeep,
        // coreGlassLight, braceColumn, planterWall, greenery, louvre,
        // canopySteel, roofDisc, baseStone: all existing slots.
        palette: [Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.slateRoofTile,
                  Map3DPalette.playerRim, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.hallWalls[0],
                  Map3DPalette.embankment, Map3DPalette.shutterGrey, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.arcade],
        glass: [3, 4, 5],
        encoded: encoded,
        // 93.2 m over its ground, its foot 0.25 m under it.
        size: (69.20, 69.46, 93.45))
}

extension Map3DTaoZhuYinYuan {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaoZhuYinYuanMesh.encoded }
}
