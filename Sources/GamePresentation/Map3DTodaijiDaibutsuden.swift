import Map3DMeshData

/// Decision 2025: the Great Buddha Hall of Todaiji in Nara, with the stone
/// approach, the octagonal bronze lantern and the hedges before it, from the
/// studio's model (outline © OpenStreetMap contributors, way 43558119,
/// ODbL 1.0; heights from the Geospatial Information Authority of Japan's
/// elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.60 --centre`. The
/// studio measured from the middle of the hall (34.6889931, 135.8398732); it
/// is registered at the middle of its footprint, 17.20 m south of that, for
/// the approach. The map's ground climbs 3 m from the hall's west side to its
/// east, on the slope of Mount Wakakusa: the hall stays level, its datum on
/// the ground at the foot of its front steps, and the ground is cut away
/// where it lies over its terrace and its approach.
enum Map3DTodaijiDaibutsuden {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-todaiji-daibutsuden", map: OverseasMap.kansai.packFolder,
        latitude: 34.6888380, longitude: 135.8398732,
        // The 1.60 m its foot goes down, and the 0.09 m the ground at the
        // foot of the steps is lower than at the registered point.
        sink: 1.69,
        // roof, ridge, gold, copper, wood, shade, white, door, lattice, dark,
        // granite, stone, band, foot, hedge; it has no glass.
        palette: [Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.patinaGreen, Map3DPalette.arcade,
                  Map3DPalette.signBracket, Map3DPalette.paved, Map3DPalette.ballast, Map3DPalette.signBracket, Map3DPalette.signBracket,
                  Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.ballast, Map3DPalette.embankment],
        floodlit: [2, 4, 6],
        encoded: encoded,
        // The cloisters that come up to it on either side (ways 591639944
        // and 591639942): their outlines' middles are beside its approach.
        keeps: [(-75, -42.8), (72, -42.8)],
        size: (73.30, 99.60, 52.20),
        terraces: terraces)

    static let terraces: [Map3DLandmarkTerrace] = [
        // The hall's lower terrace, and the part of it before the steps.
        .init([(-35.20, -14.20, 2.02), (35.20, -14.20, 2.02), (35.20, 48.60, 2.02), (-35.20, 48.60, 2.02)]),
        .init([(-16.60, -18.80, 2.02), (16.60, -18.80, 2.02), (16.60, -14.20, 2.02), (-16.60, -14.20, 2.02)]),
        // The lowest step.
        .init([(-15.90, -19.22, 1.81), (15.90, -19.22, 1.81), (15.90, -18.80, 1.81), (-15.90, -18.80, 1.81)]),
        // The approach, between its hedges.
        .init([(-7.70, -49.80, 1.72), (7.70, -49.80, 1.72), (7.70, -19.22, 1.72), (-7.70, -19.22, 1.72)], open: [0, 1, 3]),
    ]
}

extension Map3DTodaijiDaibutsuden {
    static var encoded: [String: String] { Map3DMeshData.Map3DTodaijiDaibutsudenMesh.encoded }
}
