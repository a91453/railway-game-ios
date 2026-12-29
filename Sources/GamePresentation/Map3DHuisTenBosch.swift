import Map3DMeshData

/// Huis Ten Bosch (ハウステンボス) in Sasebo, decision 2280: the Domtoren,
/// the 105 m brick tower with its two balustrades and its octagonal
/// lantern, and the whole block of gabled Dutch houses round its foot, with
/// the courtyard behind them and the terrace in front, from the author's
/// studio's model. The block's outline from Sasebo's 3D city model
/// (Project PLATEAU, 2022, MLIT and Sasebo City) and © OpenStreetMap
/// contributors, relation 2838893, ODbL 1.0; the tower's tiers and the
/// fronts from photographs, the houses no photograph shows (north, west and
/// the north-eastern end) after their neighbours.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --centre`: the
/// studio's origin is 33.0847, 129.7860; it is registered at the middle of
/// its footprint, 8.40 m west and 0.90 m north of that.
enum Map3DHuisTenBosch {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-huis-ten-bosch", map: "fukuoka", latitude: 33.0847081, longitude: 129.7859099,
        // The studio's 0, the ground at its middle; its terrace is 2.15 m
        // over that, over the ground all round it.
        sink: 3,
        // The tower's piers and the lighter houses; its panels, the darker
        // houses and the terrace's wall; the brown houses; the cream ones;
        // the balustrades, pinnacles and cornices; the tower's tracery and
        // the lantern's stone; tiles; slates; the block's flat roofs, the
        // clock's boards and the vane's rod; the courtyard's roof; the
        // terrace; the windows; gilding.
        palette: [Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.trunk, Map3DPalette.terrazzo, Map3DPalette.concrete,
                  Map3DPalette.portal, Map3DPalette.terracottaTile, Map3DPalette.slateRoofTile, Map3DPalette.arcade,
                  Map3DPalette.cityRoof, Map3DPalette.paved, Map3DPalette.paneSky, Map3DPalette.slatGold],
        glass: [11], floodlit: [4, 5],
        source: .packed(Map3DHuisTenBoschMesh.self),
        // The block as the map has it, once 30 storeys high and once 6.
        replaces: [(4.6, 6.2)],
        // The shed off its south-western corner.
        keeps: [(-27.4, -33.3)],
        size: (90.80, 137.40, 110.15),
        clearsProps: true)
}
