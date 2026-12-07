import Foundation
import GameCore
import Map3DMeshData

/// Decision 922's later note (2026-12-02): beside the wooden station, a
/// small station in Japan may be a modern one of JR Kyushu's Fukuoka
/// suburbs, modelled by the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/jp-modern-small-station-2026-12/revision-1`,
/// #851; lessons in `docs/studio/lessons/jp-modern-small-station.md`) and
/// written in with `tools/train-models/glb_to_swift.py`
/// (``Map3DJapanModernStationMesh``): a fair-faced concrete box under a
/// 6° monopitch roof with a deep grey fascia, a lower flat-roofed white
/// wing at +x, a dark cantilevered entrance canopy over a recessed glass
/// front, a plain white name board with a red band (no lettering), and
/// over the platform a separate monopitch steel canopy on six columns
/// with knee braces (22.2 × 12.0 m, 5.8 m high). The far version keeps
/// four columns and leaves out the braces.
///
/// The model's own space is the generic station's (decision 899), as the
/// wooden one's: metres, +x along the platforms, +y towards them (the
/// canopy's edge at y 6.4), +z up, the ground at z 0.
enum Map3DJapanModernStation {
    /// The colours of the mesh's palette indices, in the studio's material
    /// order (its README §3): concrete wall, white panel, plinth, roof
    /// metal, dark trim, steel frame, silver louvres, dark glass, red band.
    /// Every slot is the game's own.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concreteWalls[2], Map3DPalette.tileWhite, Map3DPalette.concrete, Map3DPalette.roofSlate,
        Map3DPalette.dark, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.shadedGlass, Map3DPalette.trainRed,
    ]

    /// The model, near or `far`; `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = "japan-modern-station" + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Whether a station that would be the wooden one
    /// (``Map3DJapanStation/replaces(profile:expansion:)``) is the modern
    /// one instead: when the player has built shops in it (a rebuilt
    /// station; a mall already makes it the commercial building), and
    /// otherwise about half of them, picked by the station's `seed` so a
    /// station keeps its building from one load to the next.
    static func replaces(profile: Map3DStationKit.Profile, expansion: StationExpansion?,
                         commerce: StationCommerceLevel?, seed: UInt32) -> Bool {
        guard Map3DJapanStation.replaces(profile: profile, expansion: expansion) else { return false }
        return commerce != nil || (seed >> 16) & 1 == 1
    }
}

extension StationKitBuilder {
    /// Decision 922's later note (2026-12-02): the modern station with its
    /// back (+y, the canopy's edge) at x `back`, towards −x, as
    /// ``japanStation(back:far:)`` lays the wooden one.
    mutating func japanModernStation(back: Float, far: Bool = false) {
        guard let model = Map3DJapanModernStation.model(far: far) else { return }
        add(model, at: Map3DPoint(back + model.maximum.y, 0.25, 0), angle: -Float.pi / 2)
    }
}

extension Map3DJapanModernStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DJapanModernStationMesh.encoded }
}
