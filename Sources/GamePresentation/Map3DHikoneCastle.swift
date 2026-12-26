import Map3DMeshData

/// Decision 2029: the keep of Hikone Castle in Shiga (1606, a National
/// Treasure): the three-storey keep, the turret and the long gallery built
/// onto it and their stone walls down the hilltop's north slope, from the
/// studio's model (the outline © OpenStreetMap contributors, way 363244224,
/// ODbL 1.0; the heights from the Geospatial Information Authority of
/// Japan's elevation data).
///
/// Converted with `glb_to_swift.py --turn -39 --raise 10.0 --centre`: the
/// studio's origin is the middle of the outline (35.2765012, 136.2518978);
/// it is registered at the middle of its own footprint, 2.62 m east and
/// 1.74 m south of that.
enum Map3DHikoneCastle {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hikone-castle", map: OverseasMap.kansai.packFolder,
        latitude: 35.2764856, longitude: 136.2519266,
        sink: 10,
        // plasterWhite, roofTile, tileEdge, timberDark, timberBrown, gold,
        // stoneGrey, stoneWarm, stoneDeep.
        palette: [Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.signBracket,
                  Map3DPalette.shopInterior, Map3DPalette.slatGold, Map3DPalette.ballast, Map3DPalette.limestoneWarm, Map3DPalette.arcade],
        floodlit: [0, 5],
        encoded: encoded,
        size: (43.16, 32.33, 31.44))
}

extension Map3DHikoneCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DHikoneCastleMesh.encoded }
}
