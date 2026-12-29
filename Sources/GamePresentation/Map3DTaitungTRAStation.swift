import Map3DMeshData

/// Decision 2385: Taitung Station (臺鐵臺東站), in place of decision 625's
/// study: the hall of warm stone, the two rows of steel trees in front that
/// carry the waves of the roof with strips of daylight between them, and the
/// three platforms under their long sheds. Modelled by the local studio on
/// OpenStreetMap's outlines, platforms and tracks (ODbL), the open elevation
/// model and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.5`: its feet reach
/// 3.5 m under its lowest floor.
///
/// Its middle is 14 m north of the point it was surveyed from, so it is not
/// centred (``Map3DStationLandmark/middle``), and it stands on its real
/// tracks, so it is not moved across them.
enum Map3DTaitungTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-taitung", map: "taiwan",
        latitude: 22.79349185, longitude: 121.12276045,
        sink: 3.5,
        palette: [Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
                  Map3DPalette.paved, Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.bridge,
                  Map3DPalette.timber, Map3DPalette.steel, Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.playerRim,
                  Map3DPalette.paneSky, Map3DPalette.tunnelWall, Map3DPalette.embankment],
        // paneSky: the hall's upright panes. (tunnelWall is the strips of
        // daylight in the roof, seen from above, and stays dark.)
        glass: [15], floodlit: [2, 3, 8, 9, 10], glowing: [14],
        source: .packed(Map3DTaitungTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 3.5, suppressesPlatforms: .all, keepsBelow: 1.5, maxShift: 0,
                                      ownsPlatforms: true, middle: (1.32, 13.87)),
        // The covered walkway north of the hall and the annex south of it.
        keeps: [(52, 88.5), (14, -23)],
        size: (144.74, 298.95, 23.60))
}
