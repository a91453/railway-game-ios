import Map3DMeshData

/// Decision 2247: Fukuoka Dome (みずほPayPayドーム福岡) at Momochihama, in
/// place of the plainer dome of decision 854: the three overlapping panels of
/// its opening roof, each a step over the next, on their drum,
/// the raised deck round it, its great stairs and its ring of windows. The
/// local studio's model, on OpenStreetMap's outline (way 28445837, ©
/// OpenStreetMap contributors, ODbL 1.0), the Geospatial Information
/// Authority of Japan's elevation tiles and photographs, with no sign or
/// emblem. Decision 895: a registered landmark.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.10 --centre`.
enum Map3DFukuokaDome {
    static let registration = Map3DLandmarkRegistration(
        id: "fukuoka-dome", map: "fukuoka",
        // The middle of the model's footprint, 4.61 m west and 16.67 m south
        // of the studio's origin, the outline's middle: its deck and stairs
        // reach further south.
        latitude: 33.5951002, longitude: 130.3621342,
        // 2.10 m of it is under the ground, and the studio's 0 is the lowest
        // ground round the deck, 0.55 m under the map's at its middle. North
        // of it the map's ground falls towards the sea, and the deck's stone
        // foot shows up to 1.5 m of its underground part there.
        sink: 2.65,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.slateRoofTile,
            Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.arcade, Map3DPalette.ballast,
            Map3DPalette.platform, Map3DPalette.embankment, Map3DPalette.shopInterior, Map3DPalette.trunk,
        ],
        // paneSky: the ring of windows and the entrances' doors.
        glass: [7],
        // Decision 2242: the galleries on its sides and the ring round the
        // roof, tankSteel in the far model.
        floodlit: [1, 5],
        encoded: encoded,
        // 84.80 m from the lowest ground to the top of the roof.
        size: (265.11, 309.37, 86.90))
}

extension Map3DFukuokaDome {
    static var encoded: [String: String] { Map3DMeshData.Map3DFukuokaDomeMesh.encoded }
}
