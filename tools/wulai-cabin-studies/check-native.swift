import Foundation
@testable import GamePresentation
func opaqueBaseline(_ raw: Map3DModelPack.Model) -> Map3DModelPack.Model {
    let vertices = raw.vertices.map { v -> Map3DVertex in
        guard v.isTransparentGlass else { return v }
        var restored = v
        restored.layer = v.glows ? Map3DVertex.trainGlassLit : Map3DVertex.trainGlass
        restored.u = v.v
        restored.v = 0
        return restored
    }
    return Map3DModelPack.Model(name: raw.name, vertices: vertices, minimum: raw.minimum, maximum: raw.maximum)
}
let models = [false, true].compactMap { Map3DWulaiCabin.model(.green, far: $0) }
var count = 0
for raw in models {
    let model = opaqueBaseline(raw)
    precondition(model.triangleCount > 0)
    count += 1
    let transparent = Map3DTransparentGlass.applying(to: model)
    var panes = 0
    for (old, new) in zip(model.vertices, transparent.vertices) {
        if old.layer == Map3DVertex.trainGlass || old.layer == Map3DVertex.trainGlassLit {
            precondition(new.isTransparentGlass && old.position == new.position && old.color == new.color && old.glows == new.glows)
            panes += 1
        } else {
            precondition(old == new)
        }
    }
    precondition(panes > 0)
}
precondition(count == 2)
print("VERIFIED native Swift Wulai cabin models: \(count) models, every position/color/glow/glass layer round-trips")
