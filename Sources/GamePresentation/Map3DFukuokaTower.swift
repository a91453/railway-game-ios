import Map3DMeshData

/// FUKUOKA-LANDMARKS (decision 854's later note): Fukuoka Tower at
/// Momochihama, the owner's own model from the earlier version
/// (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/fukuoka-landmarks-2026-11/old-version`),
/// its body stretched to about 150 m and its mast to the real 234 m,
/// turned as OpenStreetMap's outline (FUKUOKA-TOWER-GLASS), its plan a
/// sixth wider so its triangle is as wide as that outline (decision 1411:
/// sides of 23.3 to 24.0 m for the earlier version's 20.0 to 20.6 m;
/// OpenStreetMap's are 23.5 to 24.2 m, PLATEAU's outline of its foot
/// 25.2 to 25.8 m), written here by `tools/fukuoka-map/fukuoka_tower.py`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DFukuokaTower {
    static let registration = Map3DLandmarkRegistration(
        id: "fukuoka-tower", map: "fukuoka",
        // The middle of the model's footprint (fukuoka_tower.py prints it).
        latitude: 33.5933004, longitude: 130.3514730,
        // glassSky (FUKUOKA-TOWER-COLOUR: mirror glass, the sky's blue in
        // it by day), steelGrey (the mast), mullionWhite (the lift shaft's
        // column and the southern faces' slits), bandDark (the slits'
        // notches, not lit).
        palette: [Map3DPalette.paneSky, Map3DPalette.tankSteel, Map3DPalette.cityOfficeWalls[4], Map3DPalette.dark],
        // FUKUOKA-TOWER-GLASS: its glass banded by its floors rather than
        // its mullions (``Map3DVertex/floorLines``), as its bands of
        // mirror panes; lit at night as the rest.
        bandedGlass: [0],
        encoded: encoded,
        // The earlier version's model, its mast to the real 234 m, its
        // plan a sixth wider (decision 1411; 19.8 m by 21.4 m before).
        size: (23.1, 24.99, 234.0))
}

extension Map3DFukuokaTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DFukuokaTowerMesh.encoded }
}
