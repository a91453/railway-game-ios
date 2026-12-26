import Map3DMeshData

/// Decision 2047: the Osaka City Central Public Hall (大阪市中央公会堂,
/// 1918, an Important Cultural Property) on Nakanoshima: red brick banded
/// in white, the great arch over its front steps, the green copper vault
/// with round windows down both sides and eight small domed towers, from
/// the studio's model (the outline © OpenStreetMap contributors, way
/// 162382613, ODbL 1.0, checked with its roofs against `3D都市モデル（Project
/// PLATEAU）大阪市（2025）（国土交通省／大阪市）`, PDL 1.0; the heights from
/// photographs and the Geospatial Information Authority of Japan's
/// elevation data).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.60 --centre`. The
/// studio measured from 34.69356, 135.50400; it is registered at the middle
/// of its own footprint, 3.15 m east and 3.04 m south of that.
enum Map3DOsakaCentralPublicHall {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-osaka-central-public-hall", map: OverseasMap.kansai.packFolder,
        latitude: 34.6935326, longitude: 135.5040345,
        // The 1.6 m its walls go down, less 0.1 m: the map's ground is
        // 0.18 m higher at the south end of the front steps than at the
        // studio's datum, and would lie over the lowest of them.
        sink: 1.50,
        // brick, brickDeep, stone, white, cornice, copper, slate, lead,
        // glass, stained (the half-round window over the entrance).
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paved,
                  Map3DPalette.concrete, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.tunnelLining, Map3DPalette.paneSky],
        glass: [8, 9], floodlit: [2],
        encoded: encoded,
        size: (69.84, 56.06, 31.90))
}

extension Map3DOsakaCentralPublicHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaCentralPublicHallMesh.encoded }
}
