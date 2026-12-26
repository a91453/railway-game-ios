import Map3DMeshData

/// Decision 2247: the ruins of Oka Castle (岡城跡) on their ridge above
/// Taketa in Ōita: the stone walls of the west, third, second and main
/// baileys, the stairs up through the gate of the great approach, the turret
/// base of the main keep, the Tenman shrine under its pines and the statue of
/// Rentarō Taki, who wrote "Kōjō no Tsuki" of it. The local studio's model,
/// on OpenStreetMap's ways (© OpenStreetMap contributors, ODbL 1.0) and the
/// Geospatial Information Authority of Japan's elevation tiles.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.50 --centre`. The
/// studio measured from 32.9682934, 131.4059384 and its heights from 277 m
/// over the sea; it is registered at the middle of its footprint, 0.48 m
/// east and 0.69 m north of that.
enum Map3DOkaCastle {
    static let latitude = 32.9682996, longitude = 131.4059435

    /// The 64 m corners under it, fitted to the elevation tiles round the
    /// walls' feet: as the map had it the ridge fell away under the main and
    /// third baileys, up to 30 m under their walls, and stood over the
    /// stairs of the approach.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-oka-castle-ruins", latitude: latitude, longitude: longitude, corners: [
        (96.1, 204.2, 270.5), (160.1, 204.2, 273.8),
        (32.1, 140.2, 270.5), (96.1, 140.2, 271.0), (160.1, 140.2, 314.2), (224.1, 140.2, 292.0),
        (-31.9, 76.2, 270.5), (32.1, 76.2, 270.5), (96.1, 76.2, 291.4), (160.1, 76.2, 313.1), (224.1, 76.2, 310.3), (288.1, 76.2, 273.6),
        (-95.9, 12.2, 287.1), (-31.9, 12.2, 286.9), (32.1, 12.2, 310.1), (96.1, 12.2, 298.4), (160.1, 12.2, 304.1), (224.1, 12.2, 270.5),
        (-287.9, -51.8, 281.2), (-223.9, -51.8, 300.0), (-159.9, -51.8, 314.0), (-95.9, -51.8, 302.3), (-31.9, -51.8, 310.1), (32.1, -51.8, 309.4),
        (96.1, -51.8, 270.5),
        (-287.9, -115.8, 283.0), (-223.9, -115.8, 314.6), (-159.9, -115.8, 321.9), (-95.9, -115.8, 313.6), (-31.9, -115.8, 306.9), (32.1, -115.8, 314.2),
        (-223.9, -179.8, 307.0), (-159.9, -179.8, 308.9), (-95.9, -179.8, 289.6), (-31.9, -179.8, 294.9), (32.1, -179.8, 277.5),
        (-159.9, -243.8, 270.5), (-95.9, -243.8, 270.5),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-oka-castle-ruins", map: "fukuoka",
        latitude: latitude, longitude: longitude,
        // The studio's 277 m is 1.5 m over the model's foot; the fitted
        // ground at its middle, on the ridge, is 298.3 m.
        sink: 22.81,
        // Its materials' names are the palette's own; it has no glass.
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.limestoneWarm, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
            Map3DPalette.rail, Map3DPalette.shopInterior, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        encoded: encoded,
        // The house north of the western bailey is not of it.
        keeps: [(east: -75.1, north: -66.7)],
        size: (493.85, 367.42, 58.05),
        terraces: approach)

    /// The lowest flight of the great approach and the landing it climbs to,
    /// which the hillside covered by up to 2.6 m: it is cut away down to
    /// them, with a slope back up to the ground north, east and west.
    private static let approach: [Map3DLandmarkTerrace] = [
        Map3DLandmarkTerrace([(-86, -179, 14.6), (-58.5, -179, 20.7), (-58.5, -170.6, 20.7), (-86, -170.6, 14.6)], surface: .bank),
        Map3DLandmarkTerrace([(-86, -170.6, 14.6), (-58.5, -170.6, 20.7), (-58.5, -167, 22.3)], surface: .bank),
        Map3DLandmarkTerrace([(-86, -170.6, 14.6), (-58.5, -167, 22.3), (-86, -167, 20)], surface: .bank),
        Map3DLandmarkTerrace([(-95, -179, 14.8), (-86, -179, 14.6), (-86, -170.6, 14.6)], surface: .bank),
        Map3DLandmarkTerrace([(-95, -179, 14.8), (-86, -170.6, 14.6), (-95, -170.6, 17.9)], surface: .bank),
        Map3DLandmarkTerrace([(-86, -170.6, 14.6), (-86, -167, 20), (-95, -170.6, 17.9)], surface: .bank),
        Map3DLandmarkTerrace([(-58.5, -179, 21.1), (-50.5, -179, 21.1), (-50.5, -164.5, 21.1), (-58.5, -164.5, 21.1)], surface: .bank),
        Map3DLandmarkTerrace([(-58.5, -164.5, 21.1), (-50.5, -164.5, 21.1), (-50.5, -161.5, 25)], surface: .bank),
        Map3DLandmarkTerrace([(-58.5, -164.5, 21.1), (-50.5, -161.5, 25), (-58.5, -161.5, 24.4)], surface: .bank),
        Map3DLandmarkTerrace([(-50.5, -179, 21.1), (-47.5, -179, 18.7), (-47.5, -164.5, 24.1)], surface: .bank),
        Map3DLandmarkTerrace([(-50.5, -179, 21.1), (-47.5, -164.5, 24.1), (-50.5, -164.5, 21.1)], surface: .bank),
        Map3DLandmarkTerrace([(-50.5, -164.5, 21.1), (-47.5, -164.5, 24.1), (-50.5, -161.5, 25)], surface: .bank),
    ]
}

extension Map3DOkaCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DOkaCastleMesh.encoded }
}
