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
        let counts = Self.trainCounts(in: world)
        fleet = world.trains.count
        running = counts.running
        late = counts.late
        lines = world.lines.count
        stations = world.stations.count
        depots = world.stations.filter(\.isDepot).count
        trackMetres = world.network.edges.reduce(0) { $0 + $1.length } / WorldCoordinate.unitsPerMetre
    }

    static func trainCounts(in world: GameWorld) -> (running: Int, late: Int) {
        var running = 0, late = 0
        for train in world.trains where train.position != nil {
            running += 1
            if isLate(train.id, in: world) { late += 1 }
        }
        return (running, late)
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
        let bands = world.lines.isEmpty ? [metrics.status] : wallBands(for: world)
        let hotspots = facility.hotspotKinds.map { kind in
            Map3DCutawayHotspot(kind: kind, title: kind.title(in: language),
                                summary: summary(kind, metrics: metrics, language: language))
        }
        return Map3DCutawaySnapshot(facility: facility, metrics: metrics, status: metrics.status,
                                    occWallStatusBands: bands, hotspots: hotspots)
    }

    /// The wall lamps alone, without counting depots, measuring track or formatting cards.
    public static func wallBands(for world: GameWorld) -> [Map3DCutawayStatus] {
        if world.lines.isEmpty {
            let counts = Map3DCutawayMetrics.trainCounts(in: world)
            return [.of(running: counts.running, late: counts.late)]
        }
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

// MARK: - Standing in the scene (decision 1615)

/// A box in a cutaway building's own metres (x along, y up, z right)
/// (decision 1615).
public struct Map3DCutawayBounds: Equatable, Hashable, Sendable {
    public let min: Map3DPoint
    public let max: Map3DPoint

    public init(min: Map3DPoint, max: Map3DPoint) {
        self.min = min
        self.max = max
    }

    public var centre: Map3DPoint { (min + max) * 0.5 }
    public var size: Map3DPoint { max - min }

    /// Whether `point` is within the box, `margin` metres round it.
    public func contains(_ point: Map3DPoint, margin: Float = 0) -> Bool {
        point.x >= min.x - margin && point.x <= max.x + margin
            && point.y >= min.y - margin && point.y <= max.y + margin
            && point.z >= min.z - margin && point.z <= max.z + margin
    }

    /// The box round the parts of `meshes` (none: a point at the origin).
    static func round(_ meshes: [Map3DMesh]) -> Map3DCutawayBounds {
        let boxes = meshes.compactMap(\.bounds)
        guard let first = boxes.first else { return Map3DCutawayBounds(min: .zero, max: .zero) }
        var low = first.min, high = first.max
        for box in boxes.dropFirst() {
            low = Map3DPoint(Swift.min(low.x, box.min.x), Swift.min(low.y, box.min.y), Swift.min(low.z, box.min.z))
            high = Map3DPoint(Swift.max(high.x, box.max.x), Swift.max(high.y, box.max.y), Swift.max(high.z, box.max.z))
        }
        return Map3DCutawayBounds(min: low, max: high)
    }
}

/// Where a cutaway building stands in the 3D map, beside a depot
/// (decision 1615): its floor's middle at ``origin`` (the building's own
/// origin, ``Map3DCutawayMeshBuilder``'s metres), its long side along
/// level ``forward``, and the foot of the concrete base under it at
/// ``baseY`` (its floor's height when it has none). Its own axes are
/// those of ``Map3DMesh``'s `append(_:at:forward:)`: x along `forward`, y
/// up, z to the right of `forward` seen from above.
public struct Map3DCutawayPlacement: Equatable, Hashable, Sendable {
    /// How near the camera's eye a cutaway building is drawn, in metres.
    public static let drawRange: Float = 600
    /// The least opacity the lifting roof is still drawn at; under it the
    /// roof is left out.
    public static let roofShownOpacity: Float = 0.08

    public let facility: Map3DCutawayFacilityKind
    public let origin: Map3DPoint
    /// Level and one metre long.
    public let forward: Map3DPoint
    public let baseY: Float

    /// A `forward` that is not level is laid level; one with no level part
    /// is +x. A `baseY` over the floor, or not a number, is the floor's.
    public init(facility: Map3DCutawayFacilityKind, origin: Map3DPoint, forward: Map3DPoint, baseY: Float? = nil) {
        self.facility = facility
        self.origin = origin
        self.forward = Map3DPoint(forward.x, 0, forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let base = baseY ?? origin.y
        self.baseY = base.isFinite ? Swift.min(base, origin.y) : origin.y
    }

    /// The building's +z, to the right of ``forward`` seen from above.
    public var right: Map3DPoint { forward.cross(.up) }

    /// Whether a concrete base stands under its floor.
    public var hasBase: Bool { origin.y - baseY > 0.001 }

    /// The scene point of the building's own point `local`.
    public func worldPoint(fromLocal local: Map3DPoint) -> Map3DPoint {
        origin + forward * local.x + Map3DPoint(0, local.y, 0) + right * local.z
    }

    /// The building's own point of the scene point `world`.
    public func localPoint(fromWorld world: Map3DPoint) -> Map3DPoint {
        localDirection(fromWorld: world - origin)
    }

    /// A scene direction turned into the building's own axes.
    public func localDirection(fromWorld direction: Map3DPoint) -> Map3DPoint {
        Map3DPoint(direction.dot(forward), direction.y, direction.dot(right))
    }

    /// The box round the whole building, its roof closed, in its own metres.
    public var localBounds: Map3DCutawayBounds { Self.bounds(of: facility) }

    /// The box round `facility`'s three parts, its roof closed.
    public static func bounds(of facility: Map3DCutawayFacilityKind) -> Map3DCutawayBounds {
        extents[facility]?.all ?? Map3DCutawayBounds(min: .zero, max: .zero)
    }

    /// The box round `facility`'s floor and walls alone: what its base
    /// stands under.
    static func shellBounds(of facility: Map3DCutawayFacilityKind) -> Map3DCutawayBounds {
        extents[facility]?.shell ?? Map3DCutawayBounds(min: .zero, max: .zero)
    }

    private struct Extents: Sendable {
        let all: Map3DCutawayBounds
        let shell: Map3DCutawayBounds
    }

    /// Each building's boxes, measured once from its geometry.
    private static let extents: [Map3DCutawayFacilityKind: Extents] = {
        var table: [Map3DCutawayFacilityKind: Extents] = [:]
        for facility in Map3DCutawayFacilityKind.allCases {
            let assembly = Map3DCutawayMeshBuilder.assembly(for: facility)
            table[facility] = Extents(all: Map3DCutawayBounds.round([assembly.shell, assembly.roof, assembly.interior]),
                                      shell: Map3DCutawayBounds.round([assembly.shell]))
        }
        return table
    }()

    /// The four corners of the ground it takes, roof and all, at its
    /// floor's height, in ``Map3DMesh/footprint(centre:forward:length:width:)``'s
    /// order (front left, front right, back right, back left).
    public var footprint: [Map3DPoint] {
        let box = localBounds
        return Map3DMesh.footprint(centre: worldPoint(fromLocal: Map3DPoint(box.centre.x, 0, box.centre.z)), forward: forward,
                                   length: box.size.x, width: box.size.z)
    }

    /// How far along `ray` it enters and leaves the building's box, in
    /// metres; `nil` when the ray misses it (or it is behind the ray).
    public func span(of ray: Map3DRay) -> (enter: Float, exit: Float)? {
        let o = localPoint(fromWorld: ray.origin), d = localDirection(fromWorld: ray.direction), box = localBounds
        guard o.x.isFinite, o.y.isFinite, o.z.isFinite, d.x.isFinite, d.y.isFinite, d.z.isFinite else { return nil }
        var enter: Float = 0, exit = Float.infinity
        for (from, step, low, high) in [(o.x, d.x, box.min.x, box.max.x), (o.y, d.y, box.min.y, box.max.y), (o.z, d.z, box.min.z, box.max.z)] {
            if abs(step) < 1e-6 {
                guard from >= low, from <= high else { return nil }
                continue
            }
            let a = (low - from) / step, b = (high - from) / step
            enter = Swift.max(enter, Swift.min(a, b))
            exit = Swift.min(exit, Swift.max(a, b))
            guard enter <= exit else { return nil }
        }
        return (enter, exit)
    }

    /// Where `ray` first meets the building's box, in the scene; the ray's
    /// own start when it starts inside; `nil` when it misses.
    public func intersect(ray: Map3DRay) -> Map3DPoint? {
        span(of: ray).map { ray.point(at: $0.enter) }
    }

    /// Whether its floor's middle is within `range` metres of `eye`.
    public func isNear(_ eye: Map3DPoint, range: Float = Map3DCutawayPlacement.drawRange) -> Bool {
        (origin - eye).length <= range
    }

    /// `assembly`'s floor, walls and inside stood here, with the concrete
    /// base under its walls when it has one.
    public func addBody(of assembly: Map3DCutawayAssembly, to mesh: inout Map3DMesh) {
        mesh.append(assembly.shell, at: origin, forward: forward)
        mesh.append(assembly.interior, at: origin, forward: forward)
        guard hasBase else { return }
        let shell = Self.shellBounds(of: facility)
        let middle = worldPoint(fromLocal: Map3DPoint(shell.centre.x, 0, shell.centre.z))
        mesh.addBox(base: Map3DPoint(middle.x, baseY, middle.z), forward: forward, length: shell.size.x, width: shell.size.z,
                    height: origin.y - baseY, top: Map3DPalette.concrete, side: Map3DPalette.concrete, capped: false)
    }

    /// `assembly`'s roof stood here as it is at `progress` of the cutaway
    /// (``Map3DCutawayAssembly/roofTransform(progress:)``): lifted, and
    /// left out once it has faded under ``roofShownOpacity``. Whether it
    /// was drawn.
    @discardableResult
    public func addRoof(of assembly: Map3DCutawayAssembly, progress: Float, to mesh: inout Map3DMesh) -> Bool {
        let roof = assembly.roofTransform(progress: progress)
        guard roof.isVisible, roof.opacity > Self.roofShownOpacity else { return false }
        mesh.append(assembly.roof, at: origin + Map3DPoint(0, roof.lift, 0), forward: forward)
        return true
    }

    /// The spot of one of `placements` a tap along `ray` lands on, with
    /// the card for it from `world` as it stands, in `language`: within
    /// the first building along the ray that has a spot near it, the spot
    /// the ray passes nearest (``Map3DCutawayHitTest/pick(point:in:)``
    /// at the ray's point nearest each spot, inside the building's box).
    /// `nil` when the ray passes no spot. Reads the world only.
    public static func pickHotspot(ray: Map3DRay, placements: [Map3DCutawayPlacement], world: GameWorld,
                                   language: DisplayLanguage) -> Map3DCutawayPick? {
        let crossed = placements.compactMap { placement in placement.span(of: ray).map { (placement, $0) } }
            .sorted { $0.1.enter < $1.1.enter }
        for (placement, span) in crossed {
            let o = placement.localPoint(fromWorld: ray.origin), d = placement.localDirection(fromWorld: ray.direction)
            var best: (kind: Map3DCutawayHotspotKind, distance: Float)?
            for kind in placement.facility.hotspotKinds {
                let spot = Map3DCutawayHotspot(kind: kind, title: "", summary: "")
                let t = Swift.min(Swift.max((spot.position - o).dot(d), span.enter), span.exit)
                let nearest = o + d * t
                guard Map3DCutawayHitTest.pick(point: nearest, in: [spot]) != nil else { continue }
                let distance = (nearest - spot.position).length
                if distance < best?.distance ?? .infinity { best = (kind, distance) }
            }
            guard let found = best else { continue }
            let snapshot = Map3DCutawayTelemetryBuilder.snapshot(from: world, facility: placement.facility, language: language)
            guard let hotspot = snapshot.hotspots.first(where: { $0.kind == found.kind }) else { continue }
            return Map3DCutawayPick(placement: placement, snapshot: snapshot, hotspot: hotspot)
        }
        return nil
    }
}

/// A tap on a cutaway's spot (decision 1615): the building, its card's
/// numbers as the world stands and the spot.
public struct Map3DCutawayPick: Equatable, Sendable {
    public let placement: Map3DCutawayPlacement
    public let snapshot: Map3DCutawaySnapshot
    public let hotspot: Map3DCutawayHotspot

    public var facility: Map3DCutawayFacilityKind { placement.facility }
}
