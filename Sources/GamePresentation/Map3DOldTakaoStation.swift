import Map3DMeshData

/// Decision 2042: the old Takao Station in Hamasen, Kaohsiung (舊打狗驛,
/// today the Takao Railway Museum): the one-storey station house of washed
/// grit under its hipped roof of grey-brown tile, the band of pale blue
/// boards round its eaves, the steel porch on its west front, and beside it
/// on the east the old Kaohsiung Port Station's 70 m platform under its long
/// canopy on two rows of posts.
/// Modelled by the local studio on OpenStreetMap's outlines (ways 203342621
/// and 435657348, ODbL), its heights solved from photographs, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.00 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DOldTakaoStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-old-takao-station", map: "taiwan",
        // The studio's origin, the middle of the station house, is
        // 22.6217311, 120.2755615; the middle of the whole, its platform in
        // it, 12.00 m east and 9.46 m north of it.
        latitude: 22.6218161, longitude: 120.2756783,
        // The ground in front of it 10 cm over the map's at its middle, its
        // walls' feet 2.90 m under that: the park the map lays there comes
        // 0.21 m over its ground, and would be in the plane of the paving
        // before the porch.
        sink: 2.90,
        // ballast, concrete, arcade, slateRoofTile, shopInterior, rail,
        // paneSky, patinaGreen, trunk, timber, paved, tunnelLining,
        // windowGlass.
        palette: [Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.slateRoofTile,
                  Map3DPalette.shopInterior, Map3DPalette.rail, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.paved, Map3DPalette.tunnelLining,
                  Map3DPalette.slateRoofTile],
        glass: [12], floodlit: [7, 9, 10],
        encoded: encoded,
        // Along the platform, 21.4° east of north: the box east and north
        // would reach over the light rail beside it, and the station would
        // go once that line is bought.
        body: [(-28.17, -24.96), (-3.13, -34.77), (22.61, 30.91), (-2.42, 40.73)],
        // 7.34 m over the ground in front of it.
        size: (45.14, 68.91, 10.34))
}

extension Map3DOldTakaoStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DOldTakaoStationMesh.encoded }
}
