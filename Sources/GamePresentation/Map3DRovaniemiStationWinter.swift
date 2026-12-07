import Foundation
import GameCore
import Map3DMeshData

/// Rovaniemi station (ROI, 1954 brick-and-stucco fifth-generation station
/// building, winter snow-roofed edition), modelled by the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/rovaniemi-station-winter-2026-12/revision-1`,
/// #852; lessons in `docs/studio/lessons/rovaniemi-station-winter.md`), and
/// written in with `tools/train-models/glb_to_swift.py`
/// (``Map3DRovaniemiStationWinterMesh``): asymmetric two-storey ochre stucco
/// main block with a single-storey left wing, snow-blanketed hipped roofs
/// exposing red-brown eaves and brick chimneys, street-side dark canopy over
/// warm-gold entrance doors, and platform-side concrete canopy over the
/// recessed red-brick bay window (no lettering or station text).
///
/// The model's own space follows ``Map3DFinlandStation`` (decision 899):
/// metres, +x along the platforms (`-24...24`), +y towards them (the back
/// wall flush at `y = +6`, with only high eaves and the platform canopy
/// overhanging to `y = +7.5` at `z >= 3.52`), +z up (`0...11.66`), ground at
/// `z = 0`.
enum Map3DRovaniemiStationWinter {
    /// Rovaniemi station (ROI) coordinates from the bundled Rovaniemi rail pack
    /// (`RailwayGameApp/Resources/MapPacks/rovaniemi/vr.json`).
    static let latitude = 66.498014
    static let longitude = 25.705335

    /// The colours of the mesh's palette indices, in the order the studio's
    /// material names were given to `tools/train-models/glb_to_swift.py`:
    /// ochreWall, redRoof, redBrick, snow, ballast, concrete, steel, gold,
    /// signBlue, dark (every slot an existing game palette colour).
    static let meshPalette: [UInt32] = [
        Map3DPalette.houseWalls[4].color, Map3DPalette.cityRoofs[5].color, Map3DPalette.redBrick,
        Map3DPalette.sidewalk, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.steel,
        Map3DPalette.gold, Map3DPalette.finnishSignBlue, Map3DPalette.dark,
    ]

    /// How far the platform-side main wall stands behind the model's origin.
    static let backWall: Float = 6

    /// The model, near or `far`; `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = "station-rovaniemi-winter" + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// Whether a surface station of `profile` at Rovaniemi (ROI) uses the
    /// dedicated winter station building instead of the generic Finnish
    /// country station (kept across expansions).
    static func replaces(profile: Map3DStationKit.Profile) -> Bool {
        profile == .regional || profile == .halt
    }

    /// Whether a station centred at world units `point` (with optional `frame`
    /// and display `name`) is Rovaniemi main station (ROI): matched by
    /// proximity within ``Map3DStationKit/realReach`` of ROI when a real-world
    /// frame is available, or by station name when built without one.
    static func isMainStation(at point: (x: Double, y: Double), frame: RealWorldFrame?, name: String?) -> Bool {
        if let frame {
            let roi = frame.worldPosition(latitude: latitude, longitude: longitude)
            let distance = hypot(roi.x - point.x, roi.y - point.y)
            return distance <= Map3DStationKit.realReach * Double(WorldCoordinate.unitsPerMetre)
        }
        return name == "羅瓦涅米" || name == "Rovaniemi"
    }
}

extension StationKitBuilder {
    /// Rovaniemi's dedicated winter station with its platform-side wall at
    /// x `back`, facing −x (the kit's platform side), as ``finlandStation(back:far:)``
    /// lays the Finnish country station.
    mutating func rovaniemiStationWinter(back: Float, far: Bool = false) {
        guard let model = Map3DRovaniemiStationWinter.model(far: far) else { return }
        add(model, at: Map3DPoint(back + Map3DRovaniemiStationWinter.backWall, 0.25, 0), angle: -Float.pi / 2)
    }
}

/// VR double-deck car-carrier loading ramp at Rovaniemi station (winter
/// edition), from the same studio ticket (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/rovaniemi-station-winter-2026-12/revision-1`,
/// #852; lessons in `docs/studio/lessons/rovaniemi-station-winter.md`),
/// turned −7.37° to run parallel to Rovaniemi's east car-loading siding
/// (bearing 97.37°, buffer-stop coupling end towards WNW and sloped car entry
/// towards ESE) and written with `tools/landmarks/glb_to_swift.py --centre
/// --turn -7.37` (``encoded``).
enum Map3DRovaniemiCarLoadingRamp {
    /// concrete, portal, steel, tankSteel, dark, mtrRed, snow — all existing
    /// ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.portal, Map3DPalette.steel,
        Map3DPalette.tankSteel, Map3DPalette.dark, Map3DPalette.mtrRed,
        Map3DPalette.sidewalk,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-car-loading-ramp", map: "rovaniemi",
        // East car-loading yard of Rovaniemi station (125 m ESE along the main
        // line from ROI 66.498014, 25.705335 and 37 m NNE of the main track,
        // clear of both acquired VR lines' station throat tracks, platforms,
        // station building and Ratakatu), plus `--centre` shift.
        latitude: 66.4982015, longitude: 25.7082370,
        palette: palette,
        encoded: encoded,
        // 26.0 × 5.2 m turned −7.37° (parallel to bearing 97.37°).
        body: [(-13.23, -0.91), (12.56, -4.25), (13.23, 0.91), (-12.56, 4.25)],
        size: (26.15, 8.07, 4.60))
}

extension Map3DRovaniemiCarLoadingRamp {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiCarLoadingRampMesh.encoded }
}

extension Map3DRovaniemiStationWinter {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiStationWinterMesh.encoded }
}
