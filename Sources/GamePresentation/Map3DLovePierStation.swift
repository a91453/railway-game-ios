import Map3DMeshData

/// Decision 1902: Love Pier (真愛碼頭, C11), the Kaohsiung Circular Light
/// Rail's elevated station by the mouth of the Love River: two side
/// platforms under two wave-shaped roofs with a strip of sky between them,
/// their white fins and slanting posts, a lift tower and stairs down each
/// side. Modelled by the local studio on OpenStreetMap's roofs (ways
/// 488045301 and 488045302) and track lines (ODbL), its heights read from
/// photographs (within a metre), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``): its feet reach 0.25 m into the ground.
enum Map3DLovePierStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-kaohsiung-c11-love-pier", map: "taiwan",
        // The middle of the model's footprint: 9.94 m west and 4.11 m
        // south of the stop itself (22.619326, 120.289463).
        latitude: 22.6192891, longitude: 120.2893663,
        sink: 0.25,
        // finWhite, steelWhite, finShade, soffitGrey, roseRoof, roseRib,
        // slabConcrete, floorTile, deckGrey, fencePane, flankPanel,
        // liftPane, liftPanel, stepDark, roomShade: all existing slots.
        palette: [Map3DPalette.tileWhite, Map3DPalette.tankWhite, Map3DPalette.tymetroRoof, Map3DPalette.steel,
                  Map3DPalette.tymetroLilac, Map3DPalette.steel, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.cityRoof, Map3DPalette.commPanelGlass, Map3DPalette.commPanelGlass, Map3DPalette.commPanelGlass,
                  Map3DPalette.commPanelGlass, Map3DPalette.tymetroHardware, Map3DPalette.arcade],
        // The platforms' glass fences and the lift towers' upper panes.
        glass: [9, 11], floodlit: [0],
        encoded: encoded,
        // Its rails 6.15 m over the street, its own platforms 0.35 m over
        // them; it stands on the real tracks, which the game's follow (one
        // each side of its middle), and is not moved off them.
        station: Map3DStationLandmark(railHeight: 6.40, suppressesPlatforms: .elevated, maxShift: 0, ownsPlatforms: true),
        size: (46.56, 32.59, 17.15))
}

extension Map3DLovePierStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DLovePierStationMesh.encoded }
}
