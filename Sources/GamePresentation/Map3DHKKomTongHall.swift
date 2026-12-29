import Map3DMeshData

/// Kom Tong Hall (甘棠第), the Dr Sun Yat-sen Museum in Hong Kong's
/// Mid-Levels, decision 2404: the Edwardian mansion of 1914 in red brick with
/// its curved front of white columns between two turrets, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Digital Map. Its outlines © OpenStreetMap contributors, ODbL 1.0; its
/// fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DHKKomTongHall {
    static let latitude = 22.28196809808377, longitude = 114.15080019386424

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kom-tong-hall", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its foot 77.18 m over the datum whatever the ground at its middle:
        // the studio's 0, 3 m over its foot, is at the surveyed 80.18 m.
        baseHeight: 90, sink: 12.82,
        palette: [
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm,
            Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.arcade, Map3DPalette.ballast,
            Map3DPalette.paneSky, Map3DPalette.slatGold, Map3DPalette.steel, Map3DPalette.redBrick, Map3DPalette.tunnelLining,
        ],
        // Its windows, and the white columns, cornices and window frames, lit
        // at night (decision 2242); the brick stays dark.
        glass: [9], floodlit: [2, 3],
        source: .packed(Map3DHKKomTongHallMesh.self),
        // The podium of the tower behind it.
        keeps: [(-15, -33)],
        size: (38.16, 32.88, 25.12),
        clearsProps: true)

    /// The 64 m corners round it, in whole metres, fitted to the surveyed
    /// levels at its walls and of Castle Road and Caine Road: the map's own
    /// ground stands some 4 m under them, its footings in the air.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-47.8, 66.9, 76), (16.2, 66.9, 66),
            (-47.8, 2.9, 87), (16.2, 2.9, 79), (80.2, 2.9, 63),
            (-47.8, -61.1, 97), (16.2, -61.1, 84),
        ])
}
