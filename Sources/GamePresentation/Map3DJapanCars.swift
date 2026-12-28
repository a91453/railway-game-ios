import Foundation
import Map3DMeshData

// Decision 1203 (JP-KEI-CARS-1203): studio-modelled Japanese kei cars
// (the private assets repository's `jp-kei-cars-2026-12/revision-2/`), replacing
// the reverted decision 1181 prototype. Built from scratch in Blender 5.3 in
// the game's flat-shaded palette style, 0 coplanar faces (different-colour and
// same-colour alike), zero text or marque badges, encoded via
// `tools/train-models/glb_to_swift.py`.

/// Decision 1203: Japan's compact kei vehicles — the tall-box kei wagon
/// (``Map3DStreetModel/keiWagon``, N-BOX / Spacia proportions) and the
/// cab-over kei truck (``Map3DStreetModel/keiTruck``, Carry proportions).
public enum Map3DJapanCars {
    /// Both Japanese kei vehicle models, placed in ``Map3DModelPack/standard``
    /// after ``Map3DWaterfowl/drawn`` and before ``Map3DBusRegistry/drawn``.
    public static let models: [Map3DStreetModel] = [.keiWagon, .keiTruck]

    /// Their keys in ``encoded``.
    static let meshNames: [Map3DStreetModel: String] = [
        .keiWagon: "jp-kei-wagon",
        .keiTruck: "jp-kei-truck",
    ]

    /// Eight-slot palette in `Map3DJapanCarsMesh.swift` order:
    /// tyre, trim, steel, glass, body (alpha 0 instance tint), headlamp,
    /// tailLamp, plateYellow — 100% from ``Map3DPalette``.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrCharcoal,
        Map3DPalette.slateRoofTile,
        Map3DPalette.steel,
        Map3DPalette.paneSky,
        Map3DPalette.tileWhite & 0x00FF_FFFF,
        Map3DPalette.tunnelLamp,
        Map3DPalette.containers[0],
        Map3DPalette.taipeiTempleRidgeGold,
    ]

    /// Palette indices lit at night: headlamps (slot 5) and tail lamps (slot 6) only.
    static let lampIndices: Set<Int> = [5, 6]

    /// Dimensions in metres, matching Japan's kei regulations (`≤ 3.40 × 1.48 m`):
    /// tall-box kei wagon (`3.40 × 1.48 × 1.76 m`) and kei truck (`3.39 × 1.48 × 1.75 m`).
    public static func size(_ model: Map3DStreetModel) -> (length: Float, width: Float, height: Float) {
        switch model {
        case .keiTruck: (3.39, 1.48, 1.75)
        default: (3.40, 1.48, 1.76)
        }
    }

    /// The models for ``Map3DModelPack/standard``.
    static var drawn: [Map3DModelPack.Model] { models.map { model($0) } }

    /// Decodes `model` from ``encoded`` (+x front, +y left, +z up, wheels on z = 0),
    /// with instance-tinted body paint and night-glowing head/tail lamps.
    public static func model(_ model: Map3DStreetModel) -> Map3DModelPack.Model {
        guard let name = meshNames[model], let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: model.modelName,
                                                          palette: meshPalette, lamps: lampIndices)
        else { preconditionFailure("Map3DJapanCars: missing encoded mesh for \(model)") }
        return decoded
    }

    /// Vehicle mix on Japanese roads (non-bus, non-scooter slots):
    /// decision 2313: 22% tall-box kei wagon, 8% kei truck (30% kei
    /// vehicles, 40% before), some 4% taxis (``Map3DTaxis``), the rest
    /// regular sedans, SUVs and vans at ``Map3DTaiwanCars`` ratios.
    static func streetModel(_ share: Float) -> Map3DStreetModel {
        if share < 0.22 { return .keiWagon }
        if share < 0.30 { return .keiTruck }
        let taxis = 0.30 + Map3DTaxis.carShare(.japan)
        if share < taxis { return .yellowTaxi }
        return Map3DTaiwanCars.streetModel((share - taxis) / (1 - taxis))
    }

    /// Paint override for Japanese kei vehicles: kei trucks run almost
    /// exclusively in white (80%) or silver (20%) from ``Map3DStreetLife/carPaints``;
    /// kei wagons and other private cars return `nil` to take the regular
    /// non-taxi private car palette.
    static func paint(_ model: Map3DStreetModel, pick: Float) -> UInt32? {
        guard model == .keiTruck else { return nil }
        return pick < 0.80 ? Map3DStreetLife.carPaints[0] : Map3DStreetLife.carPaints[2]
    }
}

extension Map3DJapanCars {
    static var encoded: [String: String] { Map3DMeshData.Map3DJapanCarsMesh.encoded }
}
