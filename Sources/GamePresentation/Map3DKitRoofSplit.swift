/// Decision 1820: a studio kit's building in two parts, its shell and the
/// roof that can be lifted off it. The kits' roofs have a palette slot of
/// their own (`ceil`), so the parts are told apart by that slot's colour
/// and `tools/train-models/glb_to_swift.py` stays as it is.
struct Map3DKitRoofSplit: Sendable {
    let shell: Map3DModelPack.Model
    let roof: Map3DModelPack.Model

    /// `model` parted at the faces drawn in `palette`'s slot `roofSlot`;
    /// `nil` where another slot has that colour too, or either part would
    /// have no face.
    init?(_ model: Map3DModelPack.Model, roofSlot: Int, palette: [UInt32]) {
        guard palette.indices.contains(roofSlot),
              palette.indices.allSatisfy({ $0 == roofSlot || palette[$0] != palette[roofSlot] }) else { return nil }
        var parts: (shell: [Map3DVertex], roof: [Map3DVertex]) = ([], [])
        for start in stride(from: 0, to: model.vertices.count - 2, by: 3) {
            let face = model.vertices[start..<start + 3]
            if model.vertices[start].color == palette[roofSlot] { parts.roof += face } else { parts.shell += face }
        }
        guard let shell = Self.part(parts.shell, named: model.name),
              let roof = Self.part(parts.roof, named: model.name + "-roof") else { return nil }
        self.shell = shell
        self.roof = roof
    }

    private static func part(_ vertices: [Map3DVertex], named name: String) -> Map3DModelPack.Model? {
        guard let first = vertices.first?.position else { return nil }
        var low = first, high = first
        for p in vertices.lazy.map(\.position) {
            low = Map3DPoint(min(low.x, p.x), min(low.y, p.y), min(low.z, p.z))
            high = Map3DPoint(max(high.x, p.x), max(high.y, p.y), max(high.z, p.z))
        }
        return Map3DModelPack.Model(name: name, vertices: vertices, minimum: low, maximum: high)
    }
}
