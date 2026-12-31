import Map3DMeshData

/// Decision 1933: the Chimei Museum (奇美博物館) in Tainan Metropolitan Park,
/// beside the main line at Bao'an: the great dome with its gilded angel
/// (42 m), the pedimented portico on free-standing columns between two
/// corner domes, the long wings with their arched windows, the vaulted
/// skylight and the round eastern pavilion. Modelled by the local studio
/// inside OpenStreetMap's outline (way 273394749, ODbL), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.05 --centre --slope 0,0
/// --feet-deeper 2.25` (``encoded``). A registered landmark (decision 895).
enum Map3DChimeiMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-chimei-museum", map: "taiwan",
        // The studio's origin is 22.9343946, 120.2262936; the footprint's
        // middle 17.37 m east and 8.67 m north of it.
        latitude: 22.93447249, longitude: 120.22646304,
        // The map's ground falls up to 2.2 m from its middle to its corners:
        // its ground floor's level on the ground at the middle, its own
        // walls and steps 2.5 m down into the ground. No `plinth`: that is a
        // base over the hollows beside the portico too.
        sink: 2.5,
        // granite, graniteLight, graniteShade, domeStone, roofGrey,
        // roofGravel, lawn, sedum, pane, paneEdge, vaultPane, shadeDark
        // and gold: all existing slots.
        palette: [Map3DPalette.mtrPearl, Map3DPalette.tankWhite, Map3DPalette.mastSteel, Map3DPalette.concrete,
                  Map3DPalette.tymetroRoof, Map3DPalette.trackPaving, Map3DPalette.trackLawn, Map3DPalette.embankment,
                  Map3DPalette.tymetroHardware, Map3DPalette.tymetroHardware, Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark,
                  Map3DPalette.gold],
        glass: [8], floodlit: [1, 12],
        source: .packed(Map3DChimeiMuseumMesh.self),
        // 42 m over its ground.
        size: (169.35, 160.75, 44.50))
}

extension Map3DChimeiMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DChimeiMuseumMesh.encoded }
}
