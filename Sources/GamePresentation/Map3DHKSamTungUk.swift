import Map3DMeshData

/// The Sam Tung Uk Museum (三棟屋博物館) in Tsuen Wan, decision 2402: the Chan
/// clan's walled Hakka village of 1786, its three halls in a row, the houses
/// on their two sides and behind, and the paved forecourt, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outline © OpenStreetMap contributors, way 29703210,
/// ODbL 1.0. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint, forecourt and all.
enum Map3DHKSamTungUk {
    static let latitude = 22.371964989539315, longitude = 114.12026784802778

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-sam-tung-uk", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its foot 9.54 m over the datum whatever the ground at its middle:
        // the studio's 0, 3 m over its foot, is at the surveyed 12.54 m.
        baseHeight: 20, sink: 10.46,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.ground, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.ballast,
            Map3DPalette.rail, Map3DPalette.timber, Map3DPalette.heritageBrick, Map3DPalette.arcade, Map3DPalette.embankment,
            Map3DPalette.crown, Map3DPalette.trunk, Map3DPalette.terrazzo,
        ],
        // Its white walls lit at night (decision 2242), its roofs dark.
        floodlit: [1],
        source: .packed(Map3DHKSamTungUkMesh.self),
        size: (49.72, 57.44, 11.76),
        clearsProps: true)

    /// The 64 m corners round it, a hand under its courts: the map's own
    /// ground climbs 1.7 m from its forecourt to its rear, over the foot of
    /// its doors. With the Tsuen Wan Line laid under its corner the track
    /// holds these cells, and the ground is the world's again.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: latitude, longitude: longitude,
        corners: [
            (-40.4, 34.4, 11.6), (23.6, 34.4, 12.5),
            (-40.4, -29.6, 11.2), (23.6, -29.6, 12.4), (87.6, -29.6, 12.4),
        ])
}
