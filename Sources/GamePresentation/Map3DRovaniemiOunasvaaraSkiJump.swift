import Map3DMeshData

/// Decision 1965: Ounasvaara's ski jumps on their hillside: the large hill's
/// tower and inrun, the normal hill's beside it, the coaches' stand and the
/// judges' tower. Every support reaches down to the level of the judges'
/// tower, so the hill covers what is too long. Modelled by the local studio on
/// the National Land Survey of Finland's laser scans (2011 and 2022), Buildings
/// 3D and elevation models (CC BY 4.0), photographs and OpenStreetMap's
/// outlines (ways 1047101946, 263355345 and 894233354, ODbL), and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DRovaniemiOunasvaaraSkiJump {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-ounasvaara-ski-jump", map: "rovaniemi",
        // The studio's origin, the foot of the judges' tower, is 66.506246,
        // 25.780918; the footprint's middle 10.94 m east and 63.95 m south of
        // it, 15.6 m up the hill.
        latitude: 66.50567051, longitude: 25.78116496,
        // The judges' tower on the ground at its own foot, not at the middle.
        sink: 15.7,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.tankSteel,
                  Map3DPalette.steel, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.redBrick,
                  Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky],
        glass: [10],
        encoded: encoded,
        // 67.85 m over the foot of the judges' tower.
        size: (34.05, 129.62, 68.10))
}

extension Map3DRovaniemiOunasvaaraSkiJump {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiOunasvaaraSkiJumpMesh.encoded }
}
