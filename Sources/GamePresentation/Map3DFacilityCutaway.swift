import Foundation
import GameCore

// Decision 1589: three railway buildings drawn as cutaways, their roof
// lifting off to show the work inside, with spots the player taps for a
// card of the company's live numbers. The geometry is low-poly and built
// as the depot kit builds (``Map3DDepotYardKit``: x along, y up, z right,
// metres, ``StationKitBuilder`` boxes in ``Map3DPalette`` and
// ``Map3DDepotFacilities`` colours, no texture); the numbers are read from
// the ``GameWorld`` and never change it.

// MARK: - The buildings

/// A building drawn as a cutaway (decision 1589).
public enum Map3DCutawayFacilityKind: String, CaseIterable, Codable, Sendable {
    /// The depot's inspection shed: pit, overhead crane, bogies, tools.
    case depotWorkshop
    /// The operations control centre: the dispatch desks and the network wall.
    case operationsControlCenter
    /// The signal and power room: relay cabinets and transformers.
    case signalAndPowerRoom

    /// The building's name in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .depotWorkshop: language.text("Depot Workshop", "機廠檢修庫")
        case .operationsControlCenter: language.text("Operations Control Centre", "行控中心")
        case .signalAndPowerRoom: language.text("Signal and Power Room", "號誌與供電室")
        }
    }

    /// Its spots, in the order its card lists them.
    public var hotspotKinds: [Map3DCutawayHotspotKind] {
        Map3DCutawayHotspotKind.allCases.filter { $0.facility == self }
    }
}

/// How the network runs, as the control centre's wall shows it
/// (decision 1589).
public enum Map3DCutawayStatus: String, CaseIterable, Codable, Sendable {
    case nominal, watch, congested

    /// The most late trains in a thousand running that are still
    /// ``nominal``, and that are still ``watch``.
    public static let nominalLatePermille: Int = 50
    public static let watchLatePermille: Int = 150

    /// The status of `running` trains of which `late` are late: nominal
    /// with none running.
    public static func of(running: Int, late: Int) -> Map3DCutawayStatus {
        guard running > 0 else { return .nominal }
        let permille = min(max(late, 0), running) * 1_000 / running
        return permille <= nominalLatePermille ? .nominal : permille <= watchLatePermille ? .watch : .congested
    }

    /// What the status means for the player, in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .nominal: language.text("Running normally", "營運正常")
        case .watch: language.text("Some delays", "部分誤點")
        case .congested: language.text("Heavy delays", "嚴重誤點")
        }
    }

    /// The lamp's colour on the wall.
    public var lampColor: UInt32 {
        switch self {
        case .nominal: Map3DStudyColor.lampGreen
        case .watch: Map3DPalette.warningYellow
        case .congested: Map3DStudyColor.lampRed
        }
    }
}

// MARK: - The geometry

/// A cutaway building's three parts, each a mesh of its own so the roof can
/// be lifted or faded alone (decision 1589).
public struct Map3DCutawayAssembly: Sendable {
    /// The most triangles one building's three parts take together.
    public static let triangleBudget = 1_800

    public let facility: Map3DCutawayFacilityKind
    /// The floor and the outer walls.
    public let shell: Map3DMesh
    /// The roof, which lifts and fades as the cutaway opens.
    public let roof: Map3DMesh
    /// What the cutaway shows inside.
    public let interior: Map3DMesh
    /// How far the roof rises when the cutaway is fully open, in metres.
    public let roofLift: Float

    public var triangleCount: Int { shell.triangleCount + roof.triangleCount + interior.triangleCount }

    /// Where the roof stands at `progress` (0 closed, 1 open) of the
    /// cutaway: eased in and out, rising by up to ``roofLift`` and fading
    /// out. A progress outside 0–1 counts as its nearest end, and one that
    /// is not a number as closed.
    public func roofTransform(progress: Float) -> Map3DCutawayRoofTransform {
        Map3DCutawayRoofTransform(progress: progress, lift: roofLift)
    }
}

/// The roof's place and look at one moment of the cutaway (decision 1589).
public struct Map3DCutawayRoofTransform: Equatable, Sendable {
    /// The progress as used, 0–1.
    public let progress: Float
    /// How far up the roof is moved, in metres.
    public let lift: Float
    /// How opaque the roof is drawn, 1 closed to 0 open.
    public let opacity: Float
    /// Whether the roof is drawn at all.
    public var isVisible: Bool { opacity > 0 }

    public init(progress: Float, lift: Float) {
        let p = progress.isFinite ? min(max(progress, 0), 1) : 0
        let eased = p * p * (3 - 2 * p)
        self.progress = p
        self.lift = eased * (lift.isFinite ? max(lift, 0) : 0)
        opacity = 1 - eased
    }
}

/// Builds the cutaway buildings (decision 1589).
public enum Map3DCutawayMeshBuilder {
    /// The control centre's wall carries this many lamps, one for each of
    /// the first lines (``Map3DCutawaySnapshot/occWallStatusBands``).
    public static let wallBandCount = 8

    /// `facility` as a cutaway; the control centre's wall lamps lit as
    /// `wallBands` (a lamp past their end is left dark).
    public static func assembly(for facility: Map3DCutawayFacilityKind,
                                wallBands: [Map3DCutawayStatus] = []) -> Map3DCutawayAssembly {
        var shell = StationKitBuilder(), roof = StationKitBuilder(), interior = StationKitBuilder()
        let lift: Float
        switch facility {
        case .depotWorkshop:
            lift = depotWorkshop(&shell, &roof, &interior)
        case .operationsControlCenter:
            lift = controlCentre(&shell, &roof, &interior, wallBands: wallBands)
        case .signalAndPowerRoom:
            lift = signalRoom(&shell, &roof, &interior)
        }
        return Map3DCutawayAssembly(facility: facility, shell: shell.mesh, roof: roof.mesh, interior: interior.mesh, roofLift: lift)
    }

    // MARK: The depot workshop

    /// The workshop's shed: two of the depot kit's 12 m bays of the
    /// Taiwan Railway's clearance and two tracks.
    static var workshopPart: Map3DDepotYardKit.Part { Map3DDepotYardKit.part(.shedMiddle, system: .taiwanRail, tracks: 2) }
    static let workshopLength: Float = 24
    static let floor: Float = 0.2

    private static func depotWorkshop(_ shell: inout StationKitBuilder, _ roof: inout StationKitBuilder,
                                      _ interior: inout StationKitBuilder) -> Float {
        let part = workshopPart, w = part.width, length = workshopLength
        let h = part.system.clearHeight + 0.45 + 0.625, dado = Map3DDepotFacilities.dado
        let cladding = Map3DDepotFacilities.claddings[0]
        // The shell: the kit's floor and its walls in two bands.
        shell.box(0, 0, 0, length, w, floor, Map3DPalette.concrete)
        func wall(_ x: Float, _ z: Float, _ along: Float, _ across: Float) {
            shell.box(x, floor, z, along, across, dado - floor, Map3DDepotFacilities.wall)
            shell.box(x, dado, z, along, across, h - dado, cladding)
        }
        for side: Float in [-1, 1] {
            wall(0, side * (w / 2 - 0.18), length, 0.36)
            for x: Float in [-7, 0, 7] { shell.box(x, 3.425, side * (w / 2 + 0.03), 2.2, 0.08, 1.25, Map3DDepotFacilities.glass) }
        }
        wall(-length / 2 + 0.18, 0, 0.36, w - 0.72)
        for i in 0...part.tracks {
            shell.box(length / 2 - 0.18, floor, -w / 2 + Float(i) * w / Float(part.tracks), 0.52, 0.42, h - 0.16 - floor, Map3DDepotFacilities.steel)
        }
        shell.box(length / 2 - 0.18, h - 0.625, 0, 0.36, w - 0.72, 0.55, Map3DPalette.canopy)
        // The roof: the kit's two pitched sides and its ridge.
        let rise: Float = 2.6, slope = hypotf(w / 2, rise)
        for side: Float in [-1, 1] {
            roof.slab(centre: Map3DPoint(0, h + rise / 2, side * w / 4), up: Map3DPoint(0, rise / slope, -side * w / 2 / slope),
                      length: length + 0.7, wide: slope, thickness: 0.22, color: Map3DDepotFacilities.roof)
        }
        roof.box(0, h + 2.64, 0, length - 1, 0.28, 0.24, Map3DDepotFacilities.steel)
        // Inside: the two tracks, the first over the inspection pit.
        let pitTrack = part.trackCentres[0], bogieTrack = part.trackCentres[1]
        interior.box(-1, floor, pitTrack, length - 6, 1.1, 0.06, Map3DPalette.dark)
        for side: Float in [-1, 1] {
            interior.box(-1, floor, pitTrack + side * 0.95, length - 6, 0.14, 0.06, Map3DPalette.warningYellow)
        }
        for track in [pitTrack, bogieTrack] {
            for rail: Float in [-0.5335, 0.5335] {
                interior.box(0, floor, track + rail, length - 0.6, 0.075, 0.25, Map3DPalette.railTop)
            }
        }
        // The overhead crane: runways along both walls, its bridge across
        // in warning yellow, the hoist over the pit.
        let runway: Float = h - 1.7
        for side: Float in [-1, 1] {
            interior.box(0, runway, side * (w / 2 - 0.6), length - 0.8, 0.3, 0.4, Map3DDepotFacilities.steel)
            interior.box(2, runway + 0.4, side * (w / 2 - 0.6), 1.6, 0.5, 0.35, Map3DPalette.warningYellow)
        }
        interior.box(2, runway + 0.45, 0, 0.6, w - 1.0, 0.5, Map3DPalette.warningYellow)
        interior.box(2, runway - 0.4, pitTrack, 0.9, 0.9, 0.85, Map3DPalette.dark)
        interior.box(2, runway - 2.6, pitTrack, 0.06, 0.06, 2.2, Map3DDepotFacilities.steel)
        interior.box(2, runway - 3.0, pitTrack, 0.35, 0.3, 0.4, Map3DPalette.warningYellow)
        // Spare bogies on their trolleys and jacks on the second track.
        for x: Float in [-6, -1] {
            interior.box(x, floor + 0.25, bogieTrack, 2.4, 1.3, 0.12, Map3DDepotFacilities.steel)
            interior.box(x, floor + 0.55, bogieTrack, 2.6, 2.0, 0.3, Map3DPalette.dark)
            for dx: Float in [-0.9, 0.9] {
                for dz: Float in [-0.62, 0.62] {
                    interior.box(x + dx, floor + 0.37, bogieTrack + dz, 0.86, 0.12, 0.86, Map3DDepotFacilities.steel)
                }
            }
            for dz: Float in [-1.25, 1.25] { interior.box(x, floor, bogieTrack + dz, 0.3, 0.3, 1.1, Map3DPalette.warningYellow) }
        }
        // Tool racks and cabinets against the far wall.
        let rack = w / 2 - 0.65
        for x: Float in [6, 9] {
            for dx: Float in [-1.1, 1.1] { interior.box(x + dx, floor, rack, 0.08, 0.5, 2.1, Map3DDepotFacilities.steel) }
            for y: Float in [0.6, 1.3, 2.0] { interior.box(x, floor + y, rack, 2.3, 0.5, 0.06, Map3DDepotFacilities.steel) }
            interior.box(x, floor, rack - 0.55, 0.9, 0.55, 1.0, Map3DPalette.canopy)
        }
        return h + rise
    }

    // MARK: The control centre

    static let centreLength: Float = 22
    static let centreWidth: Float = 16
    static let centreHeight: Float = 4.6
    /// The desks' arc: its middle and radius, facing the wall at -x.
    static let deskArcCentre = Map3DPoint(6, 0, 0)
    static let deskArcRadius: Float = 9
    static let deskCount = 6

    private static func controlCentre(_ shell: inout StationKitBuilder, _ roof: inout StationKitBuilder,
                                      _ interior: inout StationKitBuilder, wallBands: [Map3DCutawayStatus]) -> Float {
        let length = centreLength, w = centreWidth, h = centreHeight
        room(&shell, &roof, length: length, width: w, height: h, cladding: Map3DDepotFacilities.claddings[1])
        // The network wall: a dark frame, two rows of screens, and a band
        // of lamps along its top, one for each line.
        let wallX = -length / 2 + 0.55
        interior.box(wallX, floor + 0.6, 0, 0.3, w - 2.4, 3.3, Map3DPalette.dark)
        let columns = 6, span = w - 3.2
        for row in 0..<2 {
            for column in 0..<columns {
                let z = -span / 2 + (Float(column) + 0.5) * span / Float(columns)
                let colour = (row + column).isMultiple(of: 2) ? Map3DPalette.canopy : Map3DDepotFacilities.glass
                interior.box(wallX + 0.19, floor + 0.85 + Float(row) * 1.25, z, 0.08, span / Float(columns) - 0.15, 1.1, colour)
            }
        }
        let bands = wallBandCount, bandSpan = w - 3.2
        for index in 0..<bands {
            let z = -bandSpan / 2 + (Float(index) + 0.5) * bandSpan / Float(bands)
            let colour = index < wallBands.count ? wallBands[index].lampColor : Map3DDepotFacilities.glass
            interior.box(wallX + 0.19, floor + 3.45, z, 0.08, bandSpan / Float(bands) - 0.2, 0.3, colour)
        }
        // The dispatch desks along an arc facing the wall, each with its
        // screens and chair.
        let first = Float.pi * 5 / 6, last = Float.pi * 7 / 6
        for index in 0..<deskCount {
            let a = first + (last - first) * Float(index) / Float(deskCount - 1)
            let radial = Map3DPoint(cosf(a), 0, sinf(a)), tangent = Map3DPoint(-sinf(a), 0, cosf(a))
            let base = deskArcCentre + radial * deskArcRadius + Map3DPoint(0, floor, 0)
            interior.mesh.addBox(base: base, forward: tangent, length: 2.5, width: 0.9, height: 0.75,
                                 top: Map3DPalette.counters[2], side: Map3DDepotFacilities.steel, capped: true)
            for along: Float in [-0.75, 0, 0.75] {
                let screen = base + tangent * along + radial * 0.25 + Map3DPoint(0, 0.75, 0)
                interior.mesh.addBox(base: screen, forward: tangent, length: 0.62, width: 0.06, height: 0.42,
                                     top: Map3DPalette.dark, side: Map3DPalette.dark)
            }
            interior.mesh.addBox(base: base - radial * 0.9, forward: tangent, length: 0.55, width: 0.55, height: 0.5,
                                 top: Map3DPalette.canopy, side: Map3DPalette.dark)
        }
        // The passenger information desk behind them, straight across.
        let infoX = deskArcCentre.x + 1
        interior.box(infoX, floor, 0, 0.9, 4.2, 0.75, Map3DPalette.counters[2])
        for z: Float in [-1.4, 0, 1.4] { interior.box(infoX - 0.2, floor + 0.75, z, 0.06, 0.62, 0.42, Map3DPalette.dark) }
        return h + 3
    }

    // MARK: The signal and power room

    static let roomLength: Float = 18
    static let roomWidth: Float = 12
    static let roomHeight: Float = 4.4

    private static func signalRoom(_ shell: inout StationKitBuilder, _ roof: inout StationKitBuilder,
                                   _ interior: inout StationKitBuilder) -> Float {
        let length = roomLength, w = roomWidth, h = roomHeight
        room(&shell, &roof, length: length, width: w, height: h, cladding: Map3DDepotFacilities.claddings[2])
        // Two rows of interlocking relay cabinets, a lamp on each.
        for row: Float in [-3, -0.5] {
            for index in 0..<6 {
                let x = -7 + Float(index) * 0.95
                interior.box(x, floor, row, 0.85, 0.6, 2.2, Map3DDepotFacilities.steel)
                interior.box(x, floor + 0.2, row + 0.34, 0.7, 0.08, 1.8, Map3DPalette.dark)
                let lamp = index.isMultiple(of: 3) ? Map3DPalette.warningYellow : Map3DStudyColor.lampGreen
                interior.box(x, floor + 1.85, row + 0.40, 0.12, 0.06, 0.12, lamp)
            }
        }
        // The transformers: each a cored tank with cooling fins and three
        // bushings on top.
        for x: Float in [3.5, 5.5, 7.5] {
            interior.box(x, floor, 3, 1.4, 1.2, 1.8, Map3DPalette.patinaGreen)
            for side: Float in [-1, 1] {
                for dx: Float in [-0.35, 0.35] { interior.box(x + dx, floor + 0.2, 3 + side * 0.68, 0.08, 0.16, 1.4, Map3DPalette.patinaGreen) }
            }
            for dx: Float in [-0.45, 0, 0.45] {
                interior.cylinder(x + dx, floor + 1.8, 3, radius: 0.09, height: 0.55, color: Map3DDepotFacilities.glass, sides: 6)
            }
        }
        // The cable tray along the far wall, which carries the track
        // circuits' cables.
        interior.box(0, h - 1.0, w / 2 - 1.4, length - 1.6, 0.6, 0.12, Map3DDepotFacilities.steel)
        for x: Float in [-6, -2, 2, 6] { interior.box(x, h - 0.88, w / 2 - 1.4, 0.06, 0.06, 0.88, Map3DDepotFacilities.steel) }
        return h + 3
    }

    /// A flat-roofed room `length` by `width`, its walls `height` high in
    /// the depot's two bands, windows along its +x front and its roof a
    /// slab with a parapet.
    private static func room(_ shell: inout StationKitBuilder, _ roof: inout StationKitBuilder,
                             length: Float, width: Float, height: Float, cladding: UInt32) {
        let dado: Float = 1.0, t: Float = 0.3
        shell.box(0, 0, 0, length, width, floor, Map3DPalette.concrete)
        func wall(_ x: Float, _ z: Float, _ along: Float, _ across: Float) {
            shell.box(x, floor, z, along, across, dado - floor, Map3DDepotFacilities.wall)
            shell.box(x, dado, z, along, across, height - dado, cladding)
        }
        for side: Float in [-1, 1] {
            wall(0, side * (width / 2 - t / 2), length, t)
            wall(side * (length / 2 - t / 2), 0, t, width - 2 * t)
        }
        for z in stride(from: -width / 2 + 2, through: width / 2 - 2, by: Float(3)) {
            shell.box(length / 2 + 0.03, 1.4, z, 0.08, 2.0, 1.6, Map3DDepotFacilities.glass)
        }
        roof.box(0, height, 0, length + 0.4, width + 0.4, 0.3, Map3DDepotFacilities.roof)
        for side: Float in [-1, 1] {
            roof.box(0, height + 0.3, side * (width / 2 + 0.05), length + 0.4, 0.3, 0.45, Map3DDepotFacilities.wall)
        }
    }
}

// MARK: - The spots

/// A spot inside a cutaway the player taps for a card (decision 1589).
public enum Map3DCutawayHotspotKind: String, CaseIterable, Codable, Sendable {
    case inspectionPit, overheadCrane, bogieBay
    case occNetworkWall, dispatchDesks, passengerInformation
    case signalInterlocking, tractionSubstation, trackCircuits

    /// The building it is in.
    public var facility: Map3DCutawayFacilityKind {
        switch self {
        case .inspectionPit, .overheadCrane, .bogieBay: .depotWorkshop
        case .occNetworkWall, .dispatchDesks, .passengerInformation: .operationsControlCenter
        case .signalInterlocking, .tractionSubstation, .trackCircuits: .signalAndPowerRoom
        }
    }

    /// Where it is, in its building's metres (x along, y up, z right).
    public var anchor: Map3DPoint {
        let part = Map3DCutawayMeshBuilder.workshopPart
        let pitTrack = part.trackCentres[0], bogieTrack = part.trackCentres[1]
        let runway = part.system.clearHeight + 0.45 + 0.625 - 1.7
        switch self {
        case .inspectionPit: return Map3DPoint(-4, 0.4, pitTrack)
        case .overheadCrane: return Map3DPoint(2, runway + 0.5, 0)
        case .bogieBay: return Map3DPoint(-3.5, 0.9, bogieTrack)
        case .occNetworkWall: return Map3DPoint(-Map3DCutawayMeshBuilder.centreLength / 2 + 0.7, 2.4, 0)
        case .dispatchDesks:
            let c = Map3DCutawayMeshBuilder.deskArcCentre
            return Map3DPoint(c.x - Map3DCutawayMeshBuilder.deskArcRadius, 1.0, c.z)
        case .passengerInformation: return Map3DPoint(Map3DCutawayMeshBuilder.deskArcCentre.x + 1, 1.0, 0)
        case .signalInterlocking: return Map3DPoint(-4.6, 1.2, -1.75)
        case .tractionSubstation: return Map3DPoint(5.5, 1.2, 3)
        case .trackCircuits: return Map3DPoint(-3, Map3DCutawayMeshBuilder.roomHeight - 1.0, Map3DCutawayMeshBuilder.roomWidth / 2 - 1.4)
        }
    }

    /// How near a tap must come to ``anchor``, in metres.
    public var radius: Float {
        switch self {
        case .overheadCrane, .occNetworkWall: 3
        case .inspectionPit, .bogieBay, .dispatchDesks, .signalInterlocking, .tractionSubstation: 2.5
        case .passengerInformation, .trackCircuits: 2
        }
    }

    /// Its name in `language`.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .inspectionPit: language.text("Inspection Pit", "檢修坑")
        case .overheadCrane: language.text("Overhead Crane", "天車")
        case .bogieBay: language.text("Bogie Bay", "轉向架整備區")
        case .occNetworkWall: language.text("Network Status Wall", "路網狀態大螢幕")
        case .dispatchDesks: language.text("Dispatch Desks", "調度台")
        case .passengerInformation: language.text("Passenger Information Desk", "旅客資訊台")
        case .signalInterlocking: language.text("Interlocking Relays", "聯鎖繼電器")
        case .tractionSubstation: language.text("Traction Substation", "牽引變電站")
        case .trackCircuits: language.text("Track Circuits", "軌道電路")
        }
    }
}

/// One spot of a cutaway with its card's text (decision 1589).
public struct Map3DCutawayHotspot: Equatable, Hashable, Sendable {
    public let kind: Map3DCutawayHotspotKind
    public let title: String
    /// The card's line of live numbers.
    public let summary: String
    /// Where it is, in its building's metres.
    public let position: Map3DPoint
    /// How near a tap must come, in metres.
    public let radius: Float

    public var facility: Map3DCutawayFacilityKind { kind.facility }

    public init(kind: Map3DCutawayHotspotKind, title: String, summary: String,
                position: Map3DPoint? = nil, radius: Float? = nil) {
        self.kind = kind
        self.title = title
        self.summary = summary
        self.position = position ?? kind.anchor
        self.radius = radius ?? kind.radius
    }
}

/// Which spot a tap lands on (decision 1589).
public enum Map3DCutawayHitTest {
    /// The spot `point` lies within the radius of, the nearest when it is
    /// within several; `nil` when it is within none or is not a point.
    public static func pick(point: Map3DPoint, in hotspots: [Map3DCutawayHotspot]) -> Map3DCutawayHotspot? {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
        var best: (spot: Map3DCutawayHotspot, distance: Float)?
        for spot in hotspots {
            let distance = (point - spot.position).length
            guard distance <= spot.radius, distance < best?.distance ?? .infinity else { continue }
            best = (spot, distance)
        }
        return best?.spot
    }
}

// MARK: - The live numbers

/// The company's numbers a cutaway's cards show, read from the world
/// (decision 1589).
public struct Map3DCutawayMetrics: Equatable, Hashable, Sendable {
    /// Every train the company has.
    public let fleet: Int
    /// The trains on the track.
    public let running: Int
    /// The trains on the track more than ``CompanyFigures/onTimeSeconds`` late.
    public let late: Int
    public let lines: Int
    public let stations: Int
    /// The stations that are depots.
    public let depots: Int
    /// The track laid, in whole metres.
    public let trackMetres: Int64

    /// The trains not on the track: in a depot.
    public var inDepot: Int { fleet - running }

    /// The running trains on time, in a thousand; `nil` with none running.
    public var punctualityPermille: Int? {
        running > 0 ? (running - late) * 1_000 / running : nil
    }

    public var status: Map3DCutawayStatus { .of(running: running, late: late) }

    /// Reads `world`, changing nothing.
    public init(world: GameWorld) {
        var running = 0, late = 0
        for train in world.trains where train.position != nil {
            running += 1
            if Self.isLate(train.id, in: world) { late += 1 }
        }
        fleet = world.trains.count
        self.running = running
        self.late = late
        lines = world.lines.count
        stations = world.stations.count
        depots = world.stations.filter(\.isDepot).count
        trackMetres = world.network.edges.reduce(0) { $0 + $1.length } / WorldCoordinate.unitsPerMetre
    }

    static func isLate(_ id: TrainID, in world: GameWorld) -> Bool {
        (world.lateness(of: id) ?? 0) > CompanyFigures.onTimeSeconds
    }
}

/// A cutaway's cards and wall, as the world stands (decision 1589).
public struct Map3DCutawaySnapshot: Equatable, Sendable {
    public let facility: Map3DCutawayFacilityKind
    public let metrics: Map3DCutawayMetrics
    /// The whole network's status.
    public let status: Map3DCutawayStatus
    /// The control centre wall's lamps: the status of each of the first
    /// ``Map3DCutawayMeshBuilder/wallBandCount`` lines in the world's
    /// order, or the whole network's alone when there is no line.
    public let occWallStatusBands: [Map3DCutawayStatus]
    /// The building's spots with their cards' text.
    public let hotspots: [Map3DCutawayHotspot]
}

/// Builds a cutaway's cards from the world (decision 1589).
public enum Map3DCutawayTelemetryBuilder {
    /// `facility`'s cards and wall for `world` as it stands, in
    /// `language`. Reads the world only.
    public static func snapshot(from world: GameWorld, facility: Map3DCutawayFacilityKind,
                                language: DisplayLanguage) -> Map3DCutawaySnapshot {
        let metrics = Map3DCutawayMetrics(world: world)
        let bands = wallBands(for: world, overall: metrics.status)
        let hotspots = facility.hotspotKinds.map { kind in
            Map3DCutawayHotspot(kind: kind, title: kind.title(in: language),
                                summary: summary(kind, metrics: metrics, language: language))
        }
        return Map3DCutawaySnapshot(facility: facility, metrics: metrics, status: metrics.status,
                                    occWallStatusBands: bands, hotspots: hotspots)
    }

    /// The wall's lamps: each of the first lines' running trains' status.
    static func wallBands(for world: GameWorld, overall: Map3DCutawayStatus) -> [Map3DCutawayStatus] {
        guard !world.lines.isEmpty else { return [overall] }
        return world.lines.prefix(Map3DCutawayMeshBuilder.wallBandCount).map { line in
            var running = 0, late = 0
            for id in line.trains {
                guard world.train(id: id)?.position != nil else { continue }
                running += 1
                if Map3DCutawayMetrics.isLate(id, in: world) { late += 1 }
            }
            return .of(running: running, late: late)
        }
    }

    /// The share on time as the card shows it, or a dash with none running.
    static func percentText(_ permille: Int?) -> String {
        guard let permille else { return "—" }
        return "\((permille + 5) / 10)%"
    }

    /// Whole metres as kilometres to a tenth.
    static func kilometresText(_ metres: Int64) -> String {
        let tenths = (max(metres, 0) + 50) / 100
        return "\(tenths / 10).\(tenths % 10)"
    }

    static func summary(_ kind: Map3DCutawayHotspotKind, metrics m: Map3DCutawayMetrics, language: DisplayLanguage) -> String {
        switch kind {
        case .inspectionPit:
            return language.text("Trains in the depot: \(m.inDepot) of \(m.fleet)", "在機廠的列車：\(m.inDepot)／\(m.fleet) 列")
        case .overheadCrane:
            return language.text("Depots on the network: \(m.depots)", "路網上的機廠：\(m.depots) 座")
        case .bogieBay:
            return language.text("Trains in the fleet: \(m.fleet)", "車隊列車：\(m.fleet) 列")
        case .occNetworkWall:
            let status = m.status.title(in: language), onTime = percentText(m.punctualityPermille)
            return language.text("\(status) · Lines: \(m.lines) · On time: \(onTime)", "\(status) · 路線：\(m.lines) 條 · 準點：\(onTime)")
        case .dispatchDesks:
            return language.text("Trains running: \(m.running) · Late: \(m.late)", "運行中列車：\(m.running) 列 · 誤點：\(m.late) 列")
        case .passengerInformation:
            return language.text("Stations served: \(m.stations)", "服務車站：\(m.stations) 座")
        case .signalInterlocking:
            return language.text("Stations under signal control: \(m.stations)", "號誌控制的車站：\(m.stations) 座")
        case .tractionSubstation:
            return language.text("Trains drawing power: \(m.running)", "正在用電的列車：\(m.running) 列")
        case .trackCircuits:
            let km = kilometresText(m.trackMetres)
            return language.text("Track watched: \(km) km", "監控中的軌道：\(km) 公里")
        }
    }
}
