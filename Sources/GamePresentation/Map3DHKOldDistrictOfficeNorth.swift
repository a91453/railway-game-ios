import Map3DMeshData

/// The Old District Office North (舊北區理民府, now the Law Ting Pong Scout
/// Centre) on its hill in Tai Po, decision 2402: the red-brick offices of
/// 1907 with their arched verandas, seven chimneys and outside stair, from
/// the author's studio's model, its shape checked against the Lands
/// Department's 3D Visualisation Map. Its outline © OpenStreetMap
/// contributors, way 146471126, ODbL 1.0. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.8 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DHKOldDistrictOfficeNorth {
    static let latitude = 22.44567939934062, longitude = 114.17065444213675

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-old-district-office-north", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its foot 32.5 m over the datum, whatever the ground at its middle.
        baseHeight: 40, sink: 7.5,
        palette: [
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.ballast, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.arcade,
            Map3DPalette.embankment, Map3DPalette.signBracket, Map3DPalette.terrazzo,
        ],
        // Its windows, and the floors of its verandas, the trim of its doors
        // and windows lit at night (decision 2242); its brick stays dark, as
        // a floodlight would turn it yellow.
        glass: [6], floodlit: [2, 5, 12],
        source: .packed(Map3DHKOldDistrictOfficeNorthMesh.self),
        // The sheds behind it and south of it.
        keeps: [(11.6, 11.6), (1.2, -33.8)],
        size: (23.7, 58.04, 14.53),
        clearsProps: true)

    /// The 64 m corners round it, fitted to the surveyed levels of its drive
    /// (``StreetLevelGrid``, 29 to 35.5 m) and nearly level under it: the
    /// map's levelled ground cuts the top off its hill, 6 m under the drive
    /// and falling 4 m along its walls. The real house stands 12 m over the
    /// drive, on a bank steeper than this grid can hold.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-43.9, 81.4, 29.5), (20.1, 81.4, 32),
            (-43.9, 17.4, 32), (20.1, 17.4, 34.6),
            (-43.9, -46.6, 32.4), (20.1, -46.6, 35),
        ])
}
