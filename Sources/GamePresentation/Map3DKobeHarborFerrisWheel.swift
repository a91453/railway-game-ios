import Map3DMeshData

/// Decision 2099: the red big wheel on Kobe's waterfront, across the
/// harbour basin from Kobe Port Tower (``Map3DKobePortTower``): 50 m high,
/// 32 red cabins with white roofs, spokes that go from red through green
/// and yellow to gold, two thick yellow rims, a red column and three
/// slanting legs on each side, a tall white lightning rod on the harbour
/// side, and at its foot the boat-shaped boarding deck with its two stairs
/// under pale blue vaults. From the studio's model (its size as published;
/// its place and bearing from three photographs and two years' aerial
/// photographs, and the ground from the elevation data, of the Geospatial
/// Information Authority of Japan). No sign, name or logo is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.00`: the wheel's axle
/// is over the origin and its bearing (340.35°) is in the mesh.
enum Map3DKobeHarborFerrisWheel {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kobe-mosaic-ferris-wheel", map: OverseasMap.kansai.packFolder,
        latitude: 34.6786482, longitude: 135.1852483,
        sink: 3,
        // Red, shade, gold, yellow, green, white, base, steel, sky, glass.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.slatGold, Map3DPalette.playerRoof,
                  Map3DPalette.crown, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.steel,
                  Map3DPalette.water, Map3DPalette.slateRoofTile],
        glass: [9], glowing: [2, 3, 4],
        encoded: encoded,
        size: (24.50, 45.48, 56.80))
}

extension Map3DKobeHarborFerrisWheel {
    static var encoded: [String: String] { Map3DMeshData.Map3DKobeHarborFerrisWheelMesh.encoded }
}
