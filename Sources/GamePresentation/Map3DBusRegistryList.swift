// Every registered bus (``Map3DBusRegistration``), one line each.
// A new bus adds its line at the end and changes nothing else in this file:
// `.gitattributes` merges it with `merge=union`, so two buses added on two
// branches keep both lines instead of conflicting. `Map3DBusRegistryTests`
// checks this list against all registrations in the sources and their lock files.
extension Map3DBusRegistry {
    public static let buses: [Map3DBusRegistration] = [
        Map3DRouteBuses.minibusRegistration,
        Map3DRouteBuses.electricRegistration,
        Map3DRouteBuses.articulatedRegistration,
        Map3DRouteBuses.coachRegistration,
    ]
}
