import Map3DMeshData

/// The National Library of Public Information's main building (國立公共資訊圖書館總館)
/// in Taichung's South District, decision 2477: the long white hall bent
/// round its court, the bands of windows that rise and fall along its street
/// front, the glass ends five storeys high, the open passage through its
/// ground floor and the lecture hall bulging behind, the author's own model.
/// Its outline and place © OpenStreetMap contributors, way 240137757, ODbL
/// 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.5 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DTaichungPublicLibrary {
    static let latitude = 24.127221124699016, longitude = 120.6705836121702

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-nlpi", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.15,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.paved,
            Map3DPalette.railTop, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        glass: [3],
        floodlit: [4],
        source: .packed(Map3DTaichungPublicLibraryMesh.self),
        // The six-storey block behind it, a hand's breadth off, and the nine
        // stair heads along its front.
        keeps: [
            (17.43, -65), (18.70, -54.93), (23.95, -56.02), (29.20, -56.98), (8.28, -55.07), (13.53, -55.07), (3.10, -55.20), (-2.69, -58.61),
            (38.67, -57.93), (34.51, -58.00),
        ],
        size: (146.35, 116.99, 29.85),
        clearsProps: true)
}
