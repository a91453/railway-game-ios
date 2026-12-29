import Map3DMeshData

/// The brewery at Suita, Osaka, decision 2321, as the JR Kyoto Line's trains
/// pass it: the long hall set back over its lower front beside the line, the
/// four rows of silver fermenting tanks, the pale silos, the brewhouse with
/// its two vents, the old red brick malt house with its six bays of diamond
/// brickwork and the round-fronted visitors' hall, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors, ways 467740708,
/// 467740709, 501723955, 690242862, 690242837, 342462474 and 690242861,
/// ODbL 1.0; its roofs from the Geospatial Information Authority of Japan's
/// aerial photographs, its fronts from photographs. No name or mark of a
/// company is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 6`: the studio's origin
/// is the middle of its footprint already.
enum Map3DSuitaBrewery {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-suita-brewery", map: OverseasMap.kansai.packFolder,
        latitude: 34.76199418377283, longitude: 135.5195498301261,
        sink: 6,
        palette: [
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.slateRoofTile,
            Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.patinaGreen, Map3DPalette.paneSky, Map3DPalette.terrazzo,
            Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.tunnelWall,
        ],
        // The upright panes of the visitors' hall and of the halls' fronts.
        glass: [9],
        source: .packed(Map3DSuitaBreweryMesh.self),
        // The box along its halls, 42 m or more from the line beside it: the
        // one along the map reaches over the tracks, and buying the JR Kyoto
        // Line would have taken the whole of it away.
        body: [(-136.16, 11.10), (37.86, -145.52), (138.72, -33.46), (-35.30, 123.16)],
        size: (238.90, 234.27, 40.44),
        clearsProps: true)
}
