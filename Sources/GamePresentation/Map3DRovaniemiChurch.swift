import Map3DMeshData

/// Rovaniemi Church (Rovaniemen kirkko, Bertel Liljequist, 1950), decision
/// 2317 in the place of decision 907's: the steep dark roof over pale walls,
/// the white belfry and the 54 m spire at its eastern end, the copper porch
/// before it, its three outside stairs and the south-western vestry, from
/// the author's studio's model. Its outline and place © OpenStreetMap
/// contributors, way 190256486, ODbL 1.0; its heights from the National Land
/// Survey of Finland's 3D buildings, CC BY 4.0; its fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --centre`: the studio's
/// origin, the middle of OpenStreetMap's outline, is 66.4946115, 25.7287903;
/// it is registered at the middle of its footprint, stairs and all, 0.20 m
/// east and 3.03 m north of that.
enum Map3DRovaniemiChurch {
    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-church", map: "rovaniemi",
        latitude: 66.4946388, longitude: 25.7287948,
        sink: 3,
        palette: [
            Map3DPalette.paneSky, Map3DPalette.terrazzo, Map3DPalette.paved, Map3DPalette.limestoneWarm, Map3DPalette.platform,
            Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.trunk,
            Map3DPalette.slatGold, Map3DPalette.concrete,
        ],
        // Its upright windows; the cross, the ball under it and the clocks'
        // hands shine as the cross did before (decision 2242).
        glass: [0], glowing: [10],
        source: .packed(Map3DRovaniemiChurchMesh.self),
        // The church itself, as OpenStreetMap has it.
        replaces: [(-2.40, 1.47)],
        size: (55.06, 28.91, 57.00))
}
