import Map3DMeshData

/// Decision 2233: Saidaiji (西大寺) in Nara, one of the city's seven great
/// temples, south of the Kintetsu station named after it, the whole precinct
/// in one model: the main hall, the Aizen hall, the vermilion Shio hall on
/// its terrace, the square platform of the lost eastern pagoda with its
/// foundation stones, the belfry, the Komyo hall, the abbot's quarters, the
/// two gates and the walls round them, from the studio's model (outlines
/// © OpenStreetMap contributors, ODbL 1.0; heights from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.5 --centre`. The
/// studio measured from 34.693500, 135.779500 and its heights from the low
/// ground at the eastern gate, 72.50 m over the sea; it is registered at the
/// middle of its footprint, 23.65 m east and 30.57 m south of that point, so
/// every building stands on its own outline.
enum Map3DSaidaijiNara {
    static let latitude = 34.6932244, longitude = 135.7797593

    /// The 64 m corners under the precinct, fitted to the elevation tiles
    /// and under its courts, which step down 2 m from west to east: as the
    /// map had it the ground was up to 1.3 m over them, the eastern half
    /// most of all. Nothing of it is over a court, a path or a step, and none
    /// is under the model's walls' feet.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-saidaiji-nara", latitude: latitude, longitude: longitude, corners: [
        (-146.5, 94.6, 74.3), (-82.5, 94.6, 75.0), (-18.5, 94.6, 74.5), (45.5, 94.6, 72.7), (109.5, 94.6, 72.5),
        (-146.5, 30.6, 74.4), (-82.5, 30.6, 74.4), (-18.5, 30.6, 73.9), (45.5, 30.6, 72.6), (109.5, 30.6, 72.6), (173.5, 30.6, 72.7),
        (-146.5, -33.4, 73.9), (-82.5, -33.4, 74.4), (-18.5, -33.4, 74.1), (45.5, -33.4, 73.0), (109.5, -33.4, 72.5), (173.5, -33.4, 72.4),
        (-82.5, -97.4, 73.2), (-18.5, -97.4, 72.4),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-saidaiji-nara", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's zero is 2.50 m over the model's foot; the fitted
        // ground at its middle is 1.18 m over that zero.
        sink: 3.68,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.paved,
            Map3DPalette.platform, Map3DPalette.terrazzo, Map3DPalette.trunk, Map3DPalette.crown, Map3DPalette.limestoneWarm,
            Map3DPalette.embankment, Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.plaza, Map3DPalette.heritageBrick,
            Map3DPalette.terracottaTile, Map3DPalette.slatGold,
        ],
        // Floodlit limestone walls, vermilion halls and gold trim at night.
        floodlit: [9, 14, 16],
        encoded: encoded,
        // Neighbours 2 to 6 m from its walls.
        keeps: [(-123, -13), (-111, -11), (-107, -48), (-106, -65), (-38, -85), (70, 66), (31, 49), (112, -7), (93, -9)],
        size: (245.31, 156.05, 21.50),
        // It has its own pines.
        clearsProps: true)
}

extension Map3DSaidaijiNara {
    static var encoded: [String: String] { Map3DMeshData.Map3DSaidaijiNaraMesh.encoded }
}
