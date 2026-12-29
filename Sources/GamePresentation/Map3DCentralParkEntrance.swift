import Map3DMeshData

/// Decision 2385: exit 1 of the Kaohsiung Metro's Central Park Station
/// (高雄捷運中央公園站, R9), in place of the kit's green wave roof: the wing of
/// a roof on its leaning columns over the open sunken court, the broad
/// stairs and planted slope beside the escalators, the water and the lift.
/// Modelled by the local studio on OpenStreetMap's outlines (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --centre --turn 0 --raise 2`, which
/// centres its plan: the point below is the surveyed one (22.624890,
/// 120.300700) moved 2.93 m west and 2.86 m south.
///
/// It is the exit alone, 44 m west of the platforms' middle, so it is no
/// station's building: the underground station keeps its other entrances.
enum Map3DCentralParkEntrance {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-krtc-central-park", map: "taiwan",
        latitude: 22.6248643, longitude: 120.3006715,
        sink: 2,
        palette: [Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.cityRoof, Map3DPalette.paneSky, Map3DPalette.slatGold,
                  Map3DPalette.steel, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.slateRoofTile,
                  Map3DPalette.water, Map3DPalette.arcade, Map3DPalette.park, Map3DPalette.embankment, Map3DPalette.crown,
                  Map3DPalette.playerRoof, Map3DPalette.terracottaTile, Map3DPalette.canopy, Map3DPalette.tunnelLining,
                  Map3DPalette.tunnelLining],
        // The first tunnelLining: the panes of the lobby and the lift. The
        // second, by `glb_to_swift.py --low-panes`: the glass of the
        // railings, no window, dark at night.
        glass: [18], floodlit: [2, 4],
        source: .packed(Map3DCentralParkEntranceMesh.self),
        size: (59.25, 54.71, 16.30), clearsProps: true)
}
