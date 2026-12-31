import Map3DMeshData

/// The Kyoto Railway Museum's main hall (京都鉄道博物館), decision 2328, with
/// the promenade's long open roof and the entrance beside it, west and north
/// of the Umekoji roundhouse (``Map3DUmekojiRoundhouse``), from the author's
/// studio's model: the two high roofs in grey, the skylights, the terrace on
/// the south over the tracks its exhibits come in by. Its outlines and place
/// © OpenStreetMap contributors, relation 15752395 and way 1164606405, ODbL
/// 1.0; its roofs from Project PLATEAU's Kyoto (2025), PDL 1.0; its ground
/// from the Geospatial Information Authority of Japan's elevation tiles; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.6 --centre`, which
/// moves it 0.08 m east and 1.69 m south, and set that much west and north
/// of the studio's place (34.9865151090, 135.7421916903), so that every wall
/// of it stands where it was surveyed: the roundhouse is half a metre from
/// it.
enum Map3DKyotoRailwayMuseum {
    static let latitude = 34.9865302907, longitude = 135.7421908680

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kyoto-railway-museum-main-hall", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // Its walls go down 3.6 m under its floor, which is set on the ground
        // at its middle.
        sink: 3.6,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.rail,
            Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.concrete,
            Map3DPalette.platform, Map3DPalette.plaza, Map3DPalette.ballast, Map3DPalette.embankment,
            Map3DPalette.cityRoof, Map3DPalette.tunnelLining, Map3DPalette.tunnelWall,
        ],
        glass: [7],
        // Lit at night (decision 2242): the entrance's white walls.
        floodlit: [0],
        source: .packed(Map3DKyotoRailwayMuseumMesh.self),
        // The old Nijo Station (way 191034998) and the shed and the hut east
        // of the hall (ways 555314120 and 561753200).
        keeps: [(92.98, 74.11), (-4.42, -41.69), (59.18, 77.61)],
        // Its outline, bend and all: the roundhouse stands in the bend.
        body: [
            (-86.00, -11.10), (37.05, 116.94), (54.55, 100.81), (56.93, 102.75), (88.14, 104.27), (30.11, 68.32), (27.34, 70.76),
            (-30.03, 12.66), (5.58, -97.38), (-50.34, -117.05),
        ],
        size: (170.17, 232.04, 24.36),
        clearsProps: true)
}
