// Decision 2508: re-export the `Map3DKit` module (`Map3DMesh`, `Map3DPalette`,
// `Map3DLandmarkRegistration` and the types they are made of), so everything
// that imports `GamePresentation` keeps resolving it with no source changes.
@_exported import Map3DKit
