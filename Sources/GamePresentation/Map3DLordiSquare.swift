import Map3DMeshData

/// Lordi Square (Lordin aukio) in the middle of Rovaniemi, decision 2498: the
/// monument to the band that won Eurovision in 2006, two leaning supports
/// under a lantern of rings with the handprint casts at its foot, the paved
/// square with its winter market, and the office wing of the shopping centre
/// beside it, from the author's studio's model, on the National Land Survey
/// of Finland's Buildings 3D (2022, CC BY 4.0) and OpenStreetMap's outlines
/// (ODbL 1.0); its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.2 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DLordiSquare {
    static let latitude = 66.50231797774178, longitude = 25.730391820262703

    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-lordi-square", map: "rovaniemi", latitude: latitude, longitude: longitude,
        sink: 2.2,
        palette: [
            Map3DPalette.tunnelLining, Map3DPalette.heritageBrick, Map3DPalette.timber, Map3DPalette.cityRoof,
            Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.terrazzo,
            Map3DPalette.paneSky, Map3DPalette.slatGold, Map3DPalette.steel, Map3DPalette.ground,
            Map3DPalette.bridge, Map3DPalette.playerRoof, Map3DPalette.railTop, Map3DPalette.tankSteel,
            Map3DPalette.embankment, Map3DPalette.arcade, Map3DPalette.terracottaTile, Map3DPalette.portal,
            Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.limestoneWarm,
        ],
        // Its windows, the monument lit from below and the square's lamps
        // (decision 2242).
        glass: [8], floodlit: [10, 20], glowing: [13],
        source: .packed(Map3DLordiSquareMesh.self),
        size: (43.44, 79.92, 22.39),
        clearsProps: true)
}
