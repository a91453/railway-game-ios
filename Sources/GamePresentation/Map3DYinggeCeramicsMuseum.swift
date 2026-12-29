import Map3DMeshData

/// The Yingge Ceramics Museum (新北市立鶯歌陶瓷博物館) in New Taipei, decision
/// 2321, between the West Coast Line and the Sanying Line: the four dark
/// galleries side by side, the bare concrete frame of the hall between them,
/// the long glass wing that bows out along the garden, the pools either side
/// of the footbridge to its door and the gateway wall along Wenhua Road, from
/// the author's studio's model. Its outline and place © OpenStreetMap
/// contributors, way 238680127, ODbL 1.0; its fronts from photographs. No
/// writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.60 --centre`: the
/// studio's origin is 24.949306, 121.352028; it is registered at the middle
/// of its footprint, 0.63 m west and 0.52 m north of that, so it stands where
/// it was surveyed.
enum Map3DYinggeCeramicsMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-yingge-ceramics-museum", map: "taiwan", latitude: 24.949310674744, longitude: 121.352021753448,
        // Its floor no lower than the 42 m it was surveyed at; the map draws
        // the ground at its middle about 1 m higher, and it stands on that.
        baseHeight: 42, sink: 1.6,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.paneSky,
            Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.shopInterior,
            Map3DPalette.tankSteel, Map3DPalette.signBracket, Map3DPalette.water, Map3DPalette.limestoneWarm, Map3DPalette.terracottaTile,
            Map3DPalette.patinaGreen,
        ],
        // Its upright panes: the hall's front, the two ends of the glass wing
        // and the galleries' ground floor. The concrete is not floodlit
        // (decision 2242): most of it is the forecourt's paving.
        glass: [4],
        source: .packed(Map3DYinggeCeramicsMuseumMesh.self),
        size: (120.94, 100.42, 23.04),
        clearsProps: true)
}
