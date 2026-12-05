import Foundation
import GameCore

/// Decision 1181 (TRAIN-SIM-PROPS-WATER-KCAR): low-poly swimming water duck
/// (`prop-duck`, 180 triangles, closed mesh facing `+x`) placed on calm inland
/// lakes and ponds (`area.isLake`) outside snowy regions.
///
/// Decoded from `duck_body.glb` via `tools/train-models/glb_to_swift.py --turn 90`
/// using three plumage luminance bands mapped to alpha-0/tint-blended
/// ``Map3DPalette`` slots so instances pick warm plumage tones from existing
/// ``Map3DPalette/trunk``, ``Map3DPalette/timber`` and ``Map3DPalette/ballast``.
public enum Map3DWaterDuck {
    public static let modelName = "prop-duck"

    /// Three-slot plumage palette in `Map3DWaterDuckMesh.swift` order:
    /// plumageShadow, plumageBase, plumageHighlight.
    static let meshPalette: [UInt32] = [
        (Map3DPalette.dark & 0x00FF_FFFF) | 0x3800_0000,
        Map3DPalette.sidewalk & 0x00FF_FFFF,
        (Map3DPalette.sidewalk & 0x00FF_FFFF) | 0x2000_0000,
    ]

    static let plumageTints: [UInt32] = [Map3DPalette.trunk, Map3DPalette.timber, Map3DPalette.ballast].map { Map3DLook.colour($0) }

    public static func model() -> Map3DModelPack.Model {
        guard let text = encoded["duck_body"],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: modelName, palette: meshPalette)
        else { preconditionFailure("Map3DWaterDuck: missing encoded mesh for duck_body") }
        return decoded
    }
}

extension Map3DScene.Builder {
    static let waterDuckModel: Int? = Map3DModelCatalog.standard.index(of: Map3DWaterDuck.modelName)

    /// Places small groups of swimming ducks on calm mapped lakes and ponds
    /// (``BaseMapState/lakeCells``) when not frozen under snow, keeping clear
    /// of roads and the cleared track/station corridor.
    mutating func addWaterDucks(clearOf cleared: Set<ChunkKey>) {
        guard !look.snow, !state.baseMap.lakeCells.isEmpty, let model = Self.waterDuckModel else { return }
        let cells = Set(state.baseMap.lakeCells.keys).subtracting(cleared)
        guard !cells.isEmpty else { return }
        let pieces = roadPieces(near: cells)
        let side = Float(Double(Land.cellLength) / Self.metre)
        let waterLift = Self.lift(of: .water)
        for key in cells.sorted() {
            let seed = (Int32(truncatingIfNeeded: key.column), Int32(truncatingIfNeeded: key.row))
            func r(_ salt: Int32) -> Float { map3DRandom(seed.0, seed.1, salt: salt) }
            guard r(120) < 0.45 else { continue }
            let west = Float(gridLine(key.column, origin: originX)), north = Float(gridLine(key.row, origin: originY))
            let baseHeading = r(121) * 2 * Float.pi
            let count = 1 + Int(r(122) * 3)
            for idx in 0..<count {
                let s = Int32(idx * 10)
                let x = west + side * (0.15 + 0.7 * r(123 + s))
                let z = north + side * (0.15 + 0.7 * r(124 + s))
                let spot = Map3DPoint(x, 0, z)
                guard isInside(spot, state.baseMap.lakeCells),
                      !Self.isNearRoad(x: x, z: z, pieces[key] ?? [], margin: 2) else { continue }
                let y = drawnGround(x: x, z: z) + waterLift
                let heading = baseHeading + (r(125 + s) - 0.5) * 0.7
                let tint = Self.pick(Map3DWaterDuck.plumageTints, r(126 + s))
                let foot = Map3DPoint(x, y, z)
                props[self.key(of: foot), default: []].append(
                    .prop(model, at: foot, forward: Map3DPoint(cosf(heading), 0, sinf(heading)),
                          scale: 0.9 + 0.25 * r(127 + s), tint: tint)
                )
            }
        }
    }
}
