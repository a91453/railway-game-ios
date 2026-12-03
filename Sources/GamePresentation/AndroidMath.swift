// Decision 1103 (Android Spike 1): on Android, Foundation does not re-export
// the Float overloads of the C math functions (`sinf`, `cos(Float)`,
// `atan2f`, …) that GamePresentation's 3D recipes use; Glibc and Darwin do.
// Re-exporting the Android module brings them in for the whole target.
#if os(Android)
@_exported import Android
#endif
