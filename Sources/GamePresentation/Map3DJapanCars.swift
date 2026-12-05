import Foundation

/// Decision 1181 (TRAIN-SIM-PROPS-WATER-KCAR): Japanese kei car
/// (``Map3DStreetModel/keiCar``, 214 triangles, `3.45 × 1.48 × 1.68 m`)
/// converted from `road_kei.glb` via `tools/train-models/glb_to_swift.py --turn 90`.
///
/// Its body takes alpha-0 ``Map3DPalette/sidewalk`` so street lanes tint it
/// in regular non-taxi traffic colours, and its headlamps and tail lamps glow
/// at night. Drawn in ~35% of passenger-car slots on Japan maps.
public enum Map3DJapanCars {
    public static let size: (length: Float, width: Float, height: Float) = (3.45, 1.48, 1.68)

    /// Six-slot palette in `Map3DJapanCarsMesh.swift` order:
    /// tyre, trim, glass, body (alpha 0 tint), headlamp, tailLamp.
    static let meshPalette: [UInt32] = [
        Map3DStreetModel.tyre, Map3DStreetModel.trim, Map3DStreetModel.glass,
        Map3DPalette.sidewalk & 0x00FF_FFFF, Map3DStreetModel.headlamp, Map3DStreetModel.tailLamp,
    ]
    static let lampIndices: Set<Int> = [4, 5]

    public static func model() -> Map3DModelPack.Model {
        guard let text = encoded["road_kei"],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: Map3DStreetModel.keiCar.modelName,
                                                          palette: meshPalette, lamps: lampIndices)
        else { preconditionFailure("Map3DJapanCars: missing encoded mesh for road_kei") }
        return decoded
    }

    /// Vehicle mix on Japanese roads: ~35% kei car, remainder shared among
    /// sedans, SUVs and vans at Taiwan's ratios.
    static func streetModel(_ share: Float) -> Map3DStreetModel {
        share < 0.35 ? .keiCar : Map3DTaiwanCars.streetModel((share - 0.35) / 0.65)
    }
}
