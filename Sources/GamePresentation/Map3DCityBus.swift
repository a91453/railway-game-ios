import Foundation

/// What the 3D map's street buses share (decision 259's traffic): the
/// lamps the code-built ones light at night and the check a model file
/// must pass before it is stretched to a vehicle's size. Decision 317
/// drew the city bus from the owner's Meshy model
/// (`docs/art/meshy-city-bus-2026-10-18/`); since 317's later note of
/// 2026-11-29 the app no longer bundles it, and ``Map3DStreetModel/bus``
/// is the game's low-floor bus (``Map3DLowFloorBus``) in the city's paints.
public enum Map3DCityBus {
    /// A 12 m city bus's size, metres, where the lamps go.
    public static let length: Float = 12
    public static let width: Float = 2.5
    public static let height: Float = 3.3

    /// Whether `model` has some size along every axis, so a loader can
    /// stretch it to a vehicle's: a flat one would be stretched by an
    /// infinite scale (B6 of the #911–#944 review).
    static func canFit(_ model: Map3DModelPack.Model) -> Bool {
        let size = model.maximum - model.minimum
        return !model.vertices.isEmpty && size.x > 0 && size.y > 0 && size.z > 0
    }

    static let destinationBoard = Map3DColor.rgb(0xF0A93C)
}

extension Map3DModelPack {
    /// This pack with `model` in place of the one of the same name, at its
    /// index; unchanged when it has none of that name. The trains keep their
    /// indices, so their lamps and windows (decision 449) come along.
    public func replacing(_ model: Model) -> Map3DModelPack {
        guard let index = index(of: model.name) else { return self }
        var models = models
        models[index] = model
        var pack = Map3DModelPack(models: models, lights: lights)
        pack.locked = locked
        return pack
    }
}
