import Foundation
import Map3DMeshData

// Decision 838: the cars of Taiwan's streets. Decision 259's were a box
// with a glass wedge on it (110 triangles), its wheels inside the body.
// These are four Kenney Car Kit models (CC0) from the owner's reference
// repository (`Railway/town-scene-reference-clean`), reshaped by
// `tools/tw-cars/reshape.mjs`: each face in the game's colour for its part,
// ten-sided wheels, the cabin's sides in glass, stretched to a real car's
// size (a Corolla Altis, a Corolla Cross, a Town Ace van; the taxi the
// saloon with its roof sign), about a thousand triangles each, half Hong
// Kong's taxi. Decision 1084: stored as palette-indexed Swift meshes
// (`Map3DTaiwanCarsMesh.swift`) rather than `.m3dmodel` bundle files.

/// Decision 838: Taiwan's saloon, SUV, van and yellow taxi.
public enum Map3DTaiwanCars {
    /// The four, the saloon and the van in their old places in the pack
    /// (decision 259's), the SUV and the taxi after the winter
    /// decorations and Santa's sleigh, before the route bus.
    public static let models: [Map3DStreetModel] = [.car, .van, .suv, .yellowTaxi]
    /// The two the pack had no place for.
    static let added: [Map3DStreetModel] = [.suv, .yellowTaxi]

    /// Their keys in ``encoded``.
    static let meshNames: [Map3DStreetModel: String] = [.car: "tw-sedan", .van: "tw-van", .suv: "tw-suv", .yellowTaxi: "tw-taxi"]

    /// The colours of the mesh's palette indices, in the order
    /// `Map3DTaiwanCarsMesh.swift` encodes them: tyre, trim, steel, glass,
    /// instance-tinted body, headlamp, tail lamp, taxi roof sign.
    static let meshPalette: [UInt32] = [
        Map3DStreetModel.tyre, Map3DStreetModel.trim, Map3DStreetModel.steel, Map3DStreetModel.glass,
        Map3DPalette.sidewalk & 0x00FF_FFFF, Map3DStreetModel.headlamp, Map3DStreetModel.tailLamp, Map3DHongKongVehicles.roofSign,
    ]
    /// The palette indices of the lamps and taxi roof sign, lit at night.
    static let lampIndices: Set<Int> = [5, 6, 7]

    /// Their sizes, metres, as `reshape.mjs` makes them: a Corolla Altis
    /// (4.63 × 1.78 × 1.44 m), a Corolla Cross (4.46 × 1.83 × 1.62), a
    /// Town Ace or short Hiace van (4.7 × 1.75 × 1.95), the taxi the
    /// saloon with its sign on top.
    public static func size(_ model: Map3DStreetModel) -> (length: Float, width: Float, height: Float) {
        switch model {
        case .suv: (4.46, 1.83, 1.62)
        case .van: (4.7, 1.75, 1.95)
        case .yellowTaxi: (4.63, 1.78, 1.66)
        default: (4.63, 1.78, 1.44)
        }
    }

    /// Which car a draw `share` from 0 to 1 is, among the cars of a
    /// Taiwanese street: saloons 45 %, SUVs 40 % (most new cars sold in
    /// Taiwan this decade are crossovers), vans 15 %.
    static func streetModel(_ share: Float) -> Map3DStreetModel {
        share < 0.45 ? .car : share < 0.85 ? .suv : .van
    }

    /// The models of ``added``, for the pack.
    static var drawn: [Map3DModelPack.Model] { added.map { model($0) } }

    /// Decision 1084: `model` decoded from ``encoded`` (its middle at the
    /// origin and its wheels on the ground, in metres), named as `model`,
    /// its body in the instance's colour.
    public static func model(_ model: Map3DStreetModel) -> Map3DModelPack.Model {
        guard let name = meshNames[model], let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: model.modelName, palette: meshPalette, lamps: lampIndices)
        else { preconditionFailure("Map3DTaiwanCars: missing encoded mesh for \(model)") }
        return decoded
    }
}

extension Map3DTaiwanCars {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaiwanCarsMesh.encoded }
}
