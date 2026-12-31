import Map3DMeshData

/// The Tseung Kwan O Cross Bay Link's main span (將軍澳跨灣大橋), decision
/// 2396: two steel arches leaning outwards, 200 m between their feet, with
/// 17 hangers each, over a road of two carriageways, a cycle track and a
/// footpath, on two great piers in Junk Bay, from the author's studio's
/// model. Its outlines and place © OpenStreetMap contributors, ODbL 1.0; its
/// proportions from photographs. The viaducts at its ends are the map's.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --pack`; the middle of
/// its footprint is 0.2 m from the studio's origin.
enum Map3DHKCrossBayLink {
    static let latitude = 22.293350, longitude = 114.261090

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-cross-bay-link", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 4,
        palette: [
            Map3DPalette.ground, Map3DPalette.roof, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.slateRoofTile,
            Map3DPalette.patinaGreen, Map3DPalette.crown, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.arcade,
            Map3DPalette.redBrick,
        ],
        // Its white arches and hangers lit at night (decision 2242).
        floodlit: [0],
        source: .packed(Map3DHKCrossBayLinkMesh.self),
        size: (243.66, 131.45, 77))

    /// The deck the model carries the map's two carriageways on (decision
    /// 944): its line 114.06 degrees from north, 106.5 m either side of its
    /// middle; its road 27.2 m over the water there, 0.65 m lower at its ends.
    static let deck = Map3DArchBridgeDeck(
        latitude: latitude, longitude: longitude, bearing: 114.06, half: 106.5, width: 19, top: 27.2)
}
