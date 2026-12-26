import Map3DMeshData

/// Decision 2235: Zuoying Station (高鐵左營站) with TRA's Xinzuoying Station
/// (臺鐵新左營站) beside it, in Zuoying, Kaohsiung, in place of decision
/// 625's study: the high-speed station's silver roof swept up over the
/// east forecourt on rows of forked columns, its fourteen skylights, the
/// valley between the two stations and Xinzuoying's long white fold with
/// its three dark fields, the concourse over the tracks, the taxi canopies
/// and the five platforms with their roofs (three of the high-speed
/// line's, two of TRA's). Modelled by the local studio on OpenStreetMap's
/// outlines (ways 111991261 and 303296097) and tracks (ODbL), the Ministry
/// of the Interior's heights and photographs, with no lettering, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 4`
/// (``encoded``): its feet reach 4 m under its floor, which is level with
/// its rails. The game's rails run up to 2.6 m over the ground there, so the
/// feet are seen, in the stone every landmark's foot is drawn in and not
/// the ballast the studio gave what it took to be underground.
enum Map3DZuoyingStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-zuoying", map: "taiwan",
        // The study's origin, on the real tracks; the middle of the model's
        // footprint is off it (``Map3DStationLandmark/middle``).
        latitude: 22.68726485, longitude: 120.3074864,
        sink: 4,
        palette: [LandmarkMesh.plinthStone, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete,
                  Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.paneSky, Map3DPalette.paved,
                  Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel],
        // paneSkyWindow: the rooms' windows. The skylights and the glazed
        // ends over the tracks are the paneSky before it, not lit.
        glass: [6],
        encoded: encoded,
        // Its rails on the game's, not moved off the real tracks; the model
        // has all five platforms, so the game lays none.
        station: Map3DStationLandmark(railHeight: 4, suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true,
                                      middle: (17.00, 22.80)),
        size: (257.22, 274.42, 35.45))
}

extension Map3DZuoyingStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DZuoyingStationMesh.encoded }
}
