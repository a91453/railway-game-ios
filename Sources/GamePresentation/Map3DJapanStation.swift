import Foundation
import GameCore
import Map3DMeshData

/// Decision 922: a small station in Japan (decision 802's ``Map3DRegionLook/Buildings/japan``)
/// is a wooden station of a Japanese country line, not Taiwan's studio
/// station. Since decision 922's later note (2026-11-29) it is the local
/// studio's redrawn one (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/old-port-japan-wooden-station-2026-11/revision-1`),
/// not the earlier version's mesh: a hip-and-gable (入母屋) roof of grey
/// tiles, a porch at the front under its own small gable, white plaster
/// over a timber wainscot on a stone plinth, two-tier lattice windows, and
/// over the platform a monopitch canopy apart from the roof on posts with
/// knee braces (``Map3DJapanStationMesh``, 22.8 × 12.3 m, 8.3 m high).
/// The far version leaves out the panes.
///
/// The model's own space is the generic station's (decision 899):
/// metres, +x along the platforms, +y towards them (the back), +z up,
/// the ground at z 0.
enum Map3DJapanStation {
    /// The colours of the mesh's palette indices, in the studio's material
    /// order (its README §3): timber, dark timber, plaster, roof tiles,
    /// glass, dark, stone, concrete. Each is a slot the game's own wooden
    /// stations use for the same part (Rinan's and Jingtong's).
    static let meshPalette: [UInt32] = [
        Map3DPalette.timber, Map3DPalette.timberSiding, Map3DPalette.tileWhite, Map3DPalette.arcade,
        Map3DPalette.glazing, Map3DPalette.dark, Map3DPalette.stone, Map3DPalette.concrete,
    ]

    /// The model, near or `far`; `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = "japan-wooden-station" + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Whether a station of `profile` with `expansion` is drawn as the
    /// wooden station in Japan: a regional station not yet expanded. A
    /// halt keeps its shelter. Decision 1042 asks first: a station of two
    /// platforms or more, or an expanded one, takes the earlier version's
    /// ground station (``Map3DOldGroundStation/building(profile:tier:expansion:)``),
    /// so the wooden one is left the stations of one platform. Its later
    /// note (2026-12-02) gives some of those the modern station
    /// (``Map3DJapanModernStation/replaces(profile:expansion:commerce:seed:)``).
    static func replaces(profile: Map3DStationKit.Profile, expansion: StationExpansion?) -> Bool {
        profile == .regional && expansion == nil
    }
}

extension StationKitBuilder {
    /// Decision 922: the wooden station with its back (+y, the canopy's
    /// edge) at x `back`, towards −x, the kit's platform side, as
    /// ``genericStation(_:at:far:)`` lays the studio's.
    mutating func japanStation(back: Float, far: Bool = false) {
        guard let model = Map3DJapanStation.model(far: far) else { return }
        add(model, at: Map3DPoint(back + model.maximum.y, 0.25, 0), angle: -Float.pi / 2)
    }
}

extension Map3DJapanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DJapanStationMesh.encoded }
}
