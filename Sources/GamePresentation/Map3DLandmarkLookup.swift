// Decision 2501: looking a landmark up in the list, apart from
// `Map3DLandmarkRegistry.swift`, which every landmark is built on and which
// so does not ask for the list of them.

extension Map3DLandmarkRegistry {
    /// The registered landmark `id`, if it is one.
    static func registration(_ id: String) -> Map3DLandmarkRegistration? {
        landmarks.first { $0.id == id }
    }
}
