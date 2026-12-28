/// Decision 2364: a frame's uniforms put together in one array kept from
/// frame to frame: `rows + more` appends to the array `rows` already holds,
/// where a chain of `[Float] + [Float]` grows a new one each frame.
public struct Map3DUniformFloats: Sendable {
    public private(set) var floats: [Float]

    /// Begins with `first`, in the room `store` has; `store` is left empty,
    /// to be given ``floats`` back.
    public init(_ first: [Float], reusing store: inout [Float]) {
        floats = []
        swap(&floats, &store)
        floats.removeAll(keepingCapacity: true)
        floats.append(contentsOf: first)
    }

    public static func + (rows: consuming Map3DUniformFloats, more: [Float]) -> Map3DUniformFloats {
        rows.floats.append(contentsOf: more)
        return rows
    }
}

extension Array where Element == Float {
    /// These, as the first of a frame's uniforms, in the room `store` has.
    public func asUniforms(reusing store: inout [Float]) -> Map3DUniformFloats {
        Map3DUniformFloats(self, reusing: &store)
    }
}
