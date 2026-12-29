import Map3DMeshData

/// The Gaomei Wetlands (高美濕地) at Qingshui, Taichung, decision 2390: the
/// red and white lighthouse in its walled garden, the seawall, the timber
/// boardwalk that bends out over the flats and two of the wind turbines
/// behind them, from the author's studio's model. Its outlines and place ©
/// OpenStreetMap contributors, ODbL 1.0; the tower as tall as the cultural
/// heritage record says; its colours from photographs. The two turbines
/// stand nearer than the real ones do.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DGaomeiWetlands {
    static let latitude = 24.3127700981, longitude = 120.5500561256

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-gaomei-wetlands", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is 2 m over the foot, on the ground at its middle.
        sink: 2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.redBrick, Map3DPalette.roof, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terracottaTile,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        glass: [8],
        // Lit at night (decision 2242): the lighthouse's white and red bands.
        floodlit: [9, 15],
        source: .packed(Map3DGaomeiWetlandsMesh.self),
        size: (381.22, 195.68, 80.51),
        clearsProps: true)
}
