import Foundation

/// Batch 8 D: the four civil aircraft models (19-seat commuter turboprop,
/// 70-seat regional turboprop, narrow-body jet and wide-body jet, near and
/// far) built by the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/aircraft-civil-4types-2026-12/revision-2`,
/// #885; lessons in `docs/studio/lessons/aircraft-civil-4types.md`), encoded
/// with `tools/train-models/glb_to_swift.py --centimetres`
/// (``Map3DAircraftStudioMesh``) because the wide-body jet spans 66.8 m
/// (past millimetre Int16's 32.7 m half-range).
///
/// The models' own space matches ``Map3DAircraftStudies``: metres, +x nose
/// forward, +y port wing, +z up, tyres flush at z = 0, origin at the fuselage
/// longitudinal midpoint.
enum Map3DAircraftStudio {
    /// Material slot 1 (`livery`) is tinted dynamically: ``Map3DAircraft/drawn``
    /// clears vertices matching ``Map3DAircraftStudies/paints``[0] so the
    /// renderer tints each aircraft into one of the seven ``Map3DAircraft/liveries``.
    /// Slots 4 (`cabinWindow`), 8 (`navRed`) and 9 (`navGreen`) glow at night.
    static let lamps: Set<Int> = [4, 8, 9]

    /// The ten fixed material slots in `glb_to_swift.py` order:
    /// fuselageWhite, livery, bellyGrey, cockpitDark, cabinWindow, metal,
    /// hubSilver, tyreDark, navRed, navGreen.
    ///
    /// All ten colours are distinct when `paint` is ``Map3DAircraftStudies/paints``[0],
    /// so clearing `paint` in ``Map3DAircraft/drawn`` affects only the livery slot.
    static func palette(paint: UInt32) -> [UInt32] {
        [
            Map3DStudyColor.white,
            paint,
            Map3DStudyColor.belly,
            Map3DStudyColor.cockpit,
            Map3DStudyColor.window,
            Map3DStudyColor.metal,
            Map3DStudyColor.hub,
            Map3DStudyColor.tyre,
            Map3DStudyColor.lampRed,
            Map3DStudyColor.lampGreen,
        ]
    }

    /// Decodes the studio mesh for `kind` (near or `far`) with livery colour
    /// `paint`, named `name`; `nil` if the encoded payload is missing or invalid.
    static func model(_ kind: Map3DAircraftStudies.Kind, far: Bool, paint: UInt32, named name: String) -> Map3DModelPack.Model? {
        let key = "aircraft-\(kind.rawValue)" + (far ? "-far" : "")
        guard let text = encoded[key],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: palette(paint: paint), lamps: lamps, perMetre: 100)
    }
}
