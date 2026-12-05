import Foundation

/// A registered bus model that keeps its own geometry, registration and hash
/// lock in its own files (mirroring ``Map3DTrainRegistration``, decision 782),
/// so pull requests that each add a bus touch no file in common except
/// ``Map3DBusRegistry/buses``'s list (`Map3DBusRegistryList.swift`,
/// `merge=union` in `.gitattributes`).
///
/// Each registered bus declares a ``Map3DBusRegistration`` in its source file,
/// adds one line to `Map3DBusRegistryList.swift`, and keeps its vertex hash
/// and triangle pin in `tools/bus-models/locks/<id>.json`. ``Map3DModelPack``,
/// `Map3DBusRegistryTests`, `Map3DModelPackLockTests`, `Map3DModelPackSizeTests`
/// and `tools/train-models/export.swift --lock` read the registry automatically.
public struct Map3DBusRegistration: Sendable {
    /// Lock file stem (`tools/bus-models/locks/<id>.json`).
    public let id: String
    /// Model name in ``Map3DModelPack/standard``.
    public let modelName: String
    /// Physical length in metres (used by tests and camera framing).
    public let length: Float
    /// Physical height in metres (used by tests and tap hit-testing).
    public let height: Float
    /// Allowed triangle count range for ``Map3DBusRegistryTests``.
    public let triangles: ClosedRange<Int>
    /// Builds the model in pack space (+x front, +y left, +z up, wheels at z = 0).
    let build: @Sendable () -> Map3DModelPack.Model

    public init(
        id: String,
        modelName: String,
        length: Float,
        height: Float,
        triangles: ClosedRange<Int>,
        build: @escaping @Sendable () -> Map3DModelPack.Model
    ) {
        self.id = id
        self.modelName = modelName
        self.length = length
        self.height = height
        self.triangles = triangles
        self.build = build
    }

    /// Whether `name` is owned by this bus registration.
    public func owns(_ name: String) -> Bool {
        name == modelName
    }
}

public enum Map3DBusRegistry {
    /// Built models of every registered bus, in registration order, placed
    /// directly before ``Map3DLowFloorBus/routeModel()`` in ``Map3DModelPack/standard``.
    public static var drawn: [Map3DModelPack.Model] {
        buses.map { $0.build() }
    }

    /// The registration that owns `modelName`, if any.
    public static func registration(ofModel name: String) -> Map3DBusRegistration? {
        buses.first { $0.owns(name) }
    }

    /// The registration with lock identifier `id`, if any.
    public static func registration(ofId id: String) -> Map3DBusRegistration? {
        buses.first { $0.id == id }
    }
}
