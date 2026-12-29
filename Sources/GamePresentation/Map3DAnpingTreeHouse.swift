import Map3DMeshData

/// Decision 2395: the Anping Tree House and the former Tait & Co. Merchant
/// House (安平樹屋・原英商德記洋行), Tainan: the roofless warehouses under their
/// banyans with the walkway over them, the white arcaded house with its two
/// roofs and its stair to the street, the small houses round the yards and
/// the ponds behind with their boardwalks. Modelled by the author's studio on
/// OpenStreetMap's outlines (ODbL), the author's own model of the merchant
/// house and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1 --pack`. The bridge
/// over Gubao Street's lane 90 is left out, for the lane to stay clear.
enum Map3DAnpingTreeHouse {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-anping-tree-house", map: "taiwan",
        latitude: 23.00390186989828, longitude: 120.15977475531818,
        sink: 1,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.gold,
            Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.park,
            Map3DPalette.patinaGreen, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.timber,
            Map3DPalette.trunk, Map3DPalette.water,
        ],
        glass: [8], floodlit: [5, 6, 11],
        source: .packed(Map3DAnpingTreeHouseMesh.self),
        keeps: [(50.909, 25.696), (57.163, -37.105), (59.967, -53.458)],
        size: (85.32, 148, 20.8),
        clearsProps: true)

    /// One level under the whole of it, the middle of the map's heights
    /// there: the map's ground falls a metre to the harbour, and the ponds'
    /// north end would stand out of it.
    static let ground = Map3DSurveyedGround(id: registration.id, latitude: registration.latitude, longitude: registration.longitude,
                                            corners: [], level: (1, [(-42.7, -74), (-42.7, 74), (42.7, 74), (42.7, -74)]))
}
