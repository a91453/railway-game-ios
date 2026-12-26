import Map3DMeshData

/// Decision 2226: Yufuin Station (JR 九州 由布院駅) on the Kyudai Main Line,
/// in Yufu, Oita Prefecture, on Kyushu's map: Arata Isozaki's station hall
/// of 1990, its square tower of charred cedar under a crossed barrel vault
/// with an arched clerestory on each side, the two wings under rounded
/// metal roofs, and along platform 1 the bamboo screen, the changing
/// shelter and the hot-spring foot bath under its timber roof. Modelled by
/// the local studio on OpenStreetMap's outlines and tracks (ODbL), the
/// Geospatial Information Authority of Japan's maps and heights and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.0` (``encoded``):
/// its feet reach 2 m under the forecourt, which stands 0.25 m over the
/// ground at its middle: the game's ground rises 0.2 m to its east corner.
enum Map3DYufuinStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-yufuin", map: "fukuoka",
        // The studio's origin, 5 cm off the middle of the model's footprint.
        latitude: 33.2626962, longitude: 131.3549999,
        sink: 1.75,
        palette: [Map3DPalette.signBracket, Map3DPalette.steel, Map3DPalette.timber, Map3DPalette.trunk,
                  Map3DPalette.paneSky, Map3DPalette.tankSteel, Map3DPalette.slateRoofTile, Map3DPalette.concrete,
                  Map3DPalette.platform, Map3DPalette.limestoneWarm, Map3DPalette.water, Map3DPalette.ground,
                  Map3DPalette.arcade],
        // paneSky: upright panes only.
        glass: [4],
        encoded: encoded,
        // On its forecourt, not set on the rails, and not moved off its
        // survey: the Kyudai Main Line's first track runs 3.3 m clear of it.
        // Platform 1 with the foot bath is the model's own: a player's stop
        // there uses it, and only the trains' room is cut out of it.
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true),
        size: (54.15, 71.33, 14.00))
}

extension Map3DYufuinStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DYufuinStationMesh.encoded }
}
