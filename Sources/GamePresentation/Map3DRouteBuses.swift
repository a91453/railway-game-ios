import Foundation
import GameCore
import Map3DMeshData

/// Palette-styled 3D models for every player ``BusVehicleKind`` tier.
/// All surfaces reuse the existing ``Map3DPalette`` swatches and white-shell
/// silhouettes (``Map3DMidiBus``, ``Map3DLowFloorBus``, ``Map3DCoachBus``, and
/// the studio-reviewed ``Map3DArticulatedBusMesh``) with tintable route accent
/// bands (`0x00FF_FFFF` alpha-0 mask).
public enum Map3DRouteBuses {
    /// Tintable white accent mask (alpha = 0 → tinted by the route's line colour).
    public static let tintableAccent: UInt32 = Map3DColor.rgb(0xFFFFFF) & 0x00FF_FFFF

    public static let minibusModelName = "life-midiBus-route"
    public static let electricModelName = "life-electricBus-route"
    public static let articulatedModelName = "life-articulatedBus-route"
    public static let coachModelName = "life-coachBus-route"

    public static let articulatedLength: Float = 17.11
    public static let articulatedHeight: Float = 3.32
    public static let electricHeight: Float = 3.56
    public static let minibusHeight: Float = 3.26

    /// Palette colours for `Map3DArticulatedBusMesh.swift` in the exact encoded order:
    /// body, accent (route-tinted), glazing (lit passenger panes), windshield (unlit cab/front/rear glass),
    /// trim, dark, tyre, steel, roof, headlamp, taillamp, marker, destBoard.
    static let articulatedPalette: [UInt32] = [
        Map3DLowFloorBus.bodyColor,
        tintableAccent,
        Map3DPalette.glazing,
        Map3DPalette.glazing,
        Map3DStreetModel.trim,
        Map3DPalette.dark,
        Map3DStreetModel.tyre,
        Map3DPalette.steel,
        Map3DPalette.roof,
        Map3DStreetModel.headlamp,
        Map3DStreetModel.tailLamp,
        Map3DPalette.platformEdge,
        Map3DPalette.amberHeadlightPool,
    ]
    static let articulatedGlassIndex = 2
    static let articulatedLampIndices: Set<Int> = [9, 10, 11, 12]

    /// Model name in ``Map3DModelPack/standard`` for `kind`.
    public static func modelName(for kind: BusVehicleKind) -> String {
        switch kind {
        case .minibus: minibusModelName
        case .standard: Map3DLowFloorBus.routeModelName
        case .electric: electricModelName
        case .articulated: articulatedModelName
        case .coach: coachModelName
        }
    }

    /// Physical length in metres for follow-camera framing and spacing.
    public static func length(for kind: BusVehicleKind) -> Float {
        switch kind {
        case .minibus: Map3DMidiBus.length
        case .standard, .electric: Map3DLowFloorBus.length
        case .articulated: articulatedLength
        case .coach: Map3DCoachBus.length
        }
    }

    /// Physical height in metres for follow-camera and tap hit-testing.
    public static func height(for kind: BusVehicleKind) -> Float {
        switch kind {
        case .minibus: minibusHeight
        case .standard: Map3DLowFloorBus.height
        case .electric: electricHeight
        case .articulated: articulatedHeight
        case .coach: Map3DCoachBus.height
        }
    }

    /// The four registered route bus models placed right before
    /// ``Map3DLowFloorBus/routeModel()`` in ``Map3DModelPack/standard``.
    public static var additionalDrawn: [Map3DModelPack.Model] {
        Map3DBusRegistry.drawn
    }

    public static let minibusRegistration = Map3DBusRegistration(
        id: "midi-bus-route",
        modelName: minibusModelName,
        length: Map3DMidiBus.length,
        height: minibusHeight,
        triangles: 1_500...3_500,
        build: { minibusModel() }
    )

    public static let electricRegistration = Map3DBusRegistration(
        id: "electric-bus-route",
        modelName: electricModelName,
        length: Map3DLowFloorBus.length,
        height: electricHeight,
        triangles: 1_500...3_500,
        build: { electricModel() }
    )

    public static let articulatedRegistration = Map3DBusRegistration(
        id: "articulated-bus-route",
        modelName: articulatedModelName,
        length: articulatedLength,
        height: articulatedHeight,
        triangles: 1_500...3_500,
        build: { articulatedModel(far: false) }
    )

    public static let coachRegistration = Map3DBusRegistration(
        id: "coach-bus-route",
        modelName: coachModelName,
        length: Map3DCoachBus.length,
        height: Map3DCoachBus.height,
        triangles: 1_500...3_500,
        build: { coachModel() }
    )

    /// Midibus route model: reuses ``Map3DMidiBus`` white shell with white roof,
    /// compact palette roof HVAC pod, and tintable waist/arch accents.
    public static func minibusModel() -> Map3DModelPack.Model {
        var b = StationKitBuilder()
        b.midiBus(accent: tintableAccent, roofColor: Map3DMidiBus.bodyColor, roofPod: true)
        return .flat(named: minibusModelName, from: b.mesh)
    }

    /// Electric low-floor route model: reuses ``Map3DLowFloorBus`` white shell
    /// with full-length roof battery fairing, patina-green eco trim, and clean EV rear.
    public static func electricModel() -> Map3DModelPack.Model {
        var b = StationKitBuilder()
        b.lowFloorBus(accent: tintableAccent, electric: true)
        return .flat(named: electricModelName, from: b.mesh)
    }

    /// Articulated trunk bus route model decoded from the studio-reviewed
    /// `Map3DArticulatedBusMesh.swift` (derived from the owner's `A1.glb`).
    /// Road vehicles keep plain glazing (only rail cars and cableway cabins
    /// mark `Map3DVertex.trainGlass`) and glowing lamps/destination board.
    public static func articulatedModel(far: Bool = false) -> Map3DModelPack.Model {
        let key = far ? "articulated-bus-far" : "articulated-bus-near"
        guard let text = encoded[key],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = Map3DRedCommuter.decodedMesh(
                  [UInt8](data),
                  named: far ? articulatedModelName + "-far" : articulatedModelName,
                  palette: articulatedPalette,
                  glass: nil,
                  lamps: articulatedLampIndices
              )
        else {
            preconditionFailure("Map3DRouteBuses: missing encoded mesh for \(key)")
        }
        return mesh
    }

    /// Express coach route model: reuses ``Map3DCoachBus`` 3-axle high-deck
    /// white shell with tintable rising belt, wheel arches and accent panels.
    public static func coachModel() -> Map3DModelPack.Model {
        var b = StationKitBuilder()
        b.coachBus(accent: tintableAccent)
        return .flat(named: coachModelName, from: b.mesh)
    }
}

extension Map3DRouteBuses {
    static var encoded: [String: String] { Map3DMeshData.Map3DArticulatedBusMesh.encoded }
}
