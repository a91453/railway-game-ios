import Map3DMeshData

/// Gushan Ferry Terminal (鼓山輪渡站), decision 2280: the terminal on
/// Hamasen's first dock as it is since its rebuilding of 2026, from the
/// author's studio's model: the two-storey hall with its four bays of paired
/// windows between sloping piers, the two ways through it for scooters, the
/// one thin canopy over the lanes with its rounded prow, the waiting hall
/// for people on foot at its south end and the quay on the water's side. It
/// takes the place of decision 592's, and is registered as every remade
/// landmark is. Its plan and place © OpenStreetMap contributors, ways
/// 205060865 and 588103933, ODbL 1.0; its heights and fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --centre
/// --allow-ground-plate` (its paved quay is its own): the studio's origin is
/// 22.6198008, 120.2700518; it is registered at the middle of its
/// footprint, 3.56 m east and 0.17 m north of that. The floating pier it
/// faces (way 388956314) is the ferry's own (``Map3DFerry``).
enum Map3DGushanFerry {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-gushan-ferry", map: "taiwan", latitude: 22.619802327135975, longitude: 120.27008644500997,
        // The studio's 0, the ground it was built on; its quay 0.31 m over
        // that.
        sink: 2,
        // The hall's walls, piers and the letters over its entrance; the
        // copings and railings; its roof; the lanes; the canopy and the
        // southern hall's walls; that hall's sign band; the quay's sides;
        // frames; the windows; the southern roof and the quay; the lamps
        // and the quay's rail; the planting.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel,
                  Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.playerRim, Map3DPalette.cityRoof,
                  Map3DPalette.slatGold, Map3DPalette.patinaGreen],
        // Decision 2242: its white walls, piers and railings; the canopy
        // shares its colour with roofs, which stay dark.
        glass: [8], floodlit: [0, 1],
        source: .packed(Map3DGushanFerryMesh.self),
        // Two buildings of their own beside the southern hall, two corners
        // of each against it: the old fish market company's office (way
        // 588103932) and the fish market south of it (way 114252589).
        keeps: [(24.0, -27.0), (7.7, -87.4)],
        size: (29.85, 58.05, 11.66),
        clearsProps: true)
}
