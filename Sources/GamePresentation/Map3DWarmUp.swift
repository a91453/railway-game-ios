// Decision 2311: what the 3D map's first frame needs is ready before it:
// the tables it reads, made on another thread, and its pipelines, used once
// off the screen, so that frame is not also the first time the GPU sees them.

/// When the 3D map warms up, and what it draws then.
public struct Map3DWarmUp: Equatable, Sendable {
    /// The moment it draws, in seconds: one frame of 60 a second after the
    /// start, always the same, whatever the clock says.
    public static let step = 1.0 / 60
    /// The side of the picture nobody sees, in pixels.
    public static let side = 16

    /// Whether it has been done.
    public private(set) var isDone = false

    public init() {}

    /// Whether to warm up now: once a view, on a screen, before a scene's
    /// chunks are there, and not while a picture of the map is asked for.
    public mutating func begins(onScreen: Bool, hasScene: Bool, isCapturing: Bool) -> Bool {
        guard !isDone, onScreen, !isCapturing else { return false }
        isDone = true
        return !hasScene
    }

    /// What every frame reads and the first one made: the vegetation models'
    /// table (``Map3DFoliage/models``, out of the whole models' catalog),
    /// through one frame's step at ``step``. Nothing of the step is kept.
    /// For another thread than the main one, which waited for it some 95 ms
    /// (Debug, in the Simulator).
    public static func readyTables() {
        var rows: [Int: [Float]] = [:]
        Map3DFoliage.updateTable(&rows, wind: 0, seconds: step, season: Map3DSeason(gameSecond: 0), region: .taiwan, snow: false)
    }

    /// A flat square round what `camera` looks at, wide enough to lie in
    /// the middle of its picture.
    public static func mesh(before camera: Map3DCamera) -> Map3DMesh {
        let at = camera.target, reach = max(camera.distance, 1)
        var mesh = Map3DMesh()
        mesh.addQuad(at + Map3DPoint(-reach, 0, reach), at + Map3DPoint(reach, 0, reach), at + Map3DPoint(reach, 0, -reach),
                     at + Map3DPoint(-reach, 0, -reach), color: Map3DPalette.ground)
        return mesh
    }

    /// One model left where it is.
    public static var instance: Map3DInstance {
        Map3DInstance(model: 0, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (1, 1, 1))
    }
}

extension Map3DCabModels {
    /// `variant`'s interior read for the GPU and kept by nobody:
    /// ``model(for:)`` keeps each it has read until ``evictCachedModels()``.
    public static func modelToUpload(for variant: Map3DCabVariant) -> Map3DModelPack.Model? { decodeModel(variant) }
}
