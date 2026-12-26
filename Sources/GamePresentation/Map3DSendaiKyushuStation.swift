import Map3DMeshData

/// Decision 2225: JR Sendai Station (JR 川内駅) in Satsumasendai, Kagoshima,
/// on Kyushu's map (not Tohoku's Sendai, 仙台): the great vault bent round
/// three sides of it, the west front's louvres over a blue band, the
/// platforms of the Kyushu Shinkansen through its east wing, the JR and
/// Hisatsu Orange Railway platforms on the ground, and the covered ways of
/// both forecourts. Modelled by the local studio on OpenStreetMap's outlines
/// and tracks (ODbL), the Geospatial Information Authority of Japan's
/// heights and vector tiles, and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0`, `--raise 1.50` and
/// `--raise 2.50`: how far their feet reach under its forecourts.
///
/// The game lays the Shinkansen here 8.33 m over the ground, the real rails
/// are 3.80 m up. The building goes up with them (``registration``); in one
/// piece with it the canopies, trees and clocks of the forecourts were
/// stretched to twice their height, so those and the platforms on the
/// ground are a landmark of their own that stays there (``grounds``), from
/// the same origin.
enum Map3DSendaiKyushuStation {
    /// The building with the Shinkansen's platforms and viaduct. Its feet
    /// are 1.5 m deep, not 2.5: a player's track on the ground through it is
    /// then under half its rails' height and leaves it where it is
    /// (``Map3DScene/Builder/stationRailsShare``).
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-sendai", map: "fukuoka",
        latitude: 31.8135795, longitude: 130.3120804,
        sink: 1.50,
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.terrazzo, Map3DPalette.plaza,
                  Map3DPalette.platform, Map3DPalette.limestoneWarm, Map3DPalette.tankSteel, Map3DPalette.concrete,
                  Map3DPalette.roof, Map3DPalette.cityRoof, Map3DPalette.bridge, Map3DPalette.paneSky,
                  Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.canopy,
                  Map3DPalette.arcade],
        // paneSky: upright panes only.
        glass: [11],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 5.30, suppressesPlatforms: .all, keepsBelow: 2.65, maxShift: 0, ownsPlatforms: true,
                                      middle: (17.55, -5.46)),
        // The house north of it and the one across the western forecourt,
        // inside its bounds but not under it.
        keeps: [(27.6, 94.4), (-81.7, 75.5)],
        size: (105.08, 207.29, 26.90))

    /// The platforms on the ground, their roofs and houses, and all that
    /// stands on the two forecourts.
    static let grounds = Map3DLandmarkRegistration(
        id: "jp-station-sendai-grounds", map: "fukuoka",
        latitude: 31.8135795, longitude: 130.3120804,
        sink: 2.50,
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.terrazzo, Map3DPalette.platform,
                  Map3DPalette.limestoneWarm, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.roof,
                  Map3DPalette.cityRoof, Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.signBracket,
                  Map3DPalette.canopy, Map3DPalette.embankment, Map3DPalette.arcade],
        // Floodlit forecourt walls and covered platform canopies at night.
        floodlit: [4, 12],
        encoded: groundsEncoded,
        // A player's own stop on the JR tracks uses these platforms.
        station: Map3DStationLandmark(suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true, middle: (-0.01, 4.44)),
        keeps: [(27.6, 94.4), (-81.7, 75.5)],
        size: (171.64, 209.31, 13.80))
}

extension Map3DSendaiKyushuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DSendaiKyushuStationMesh.encoded }
    static var groundsEncoded: [String: String] { Map3DMeshData.Map3DSendaiKyushuStationGroundsMesh.encoded }
}
