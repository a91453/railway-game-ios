import GameCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Interactive build, fleet dispatch, save/load, and new-game C bridge for
// Android Phase 4B (decision 1253). Depends strictly on GameCore and
// FoundationEssentials (decision 1117), mutating GameWorld exclusively through
// its authoritative public commands on atomic draft copies.

public let catalogLineStride = 8
public let lineDispatchStride = 8

public let rgStatusOk: Int32 = 0
public let rgStatusAlreadyOwned: Int32 = 1
public let rgStatusInsufficientFunds: Int32 = 2
public let rgStatusInvalidTarget: Int32 = 3
public let rgStatusFailed: Int32 = 4
public let rgStatusLocked: Int32 = 5

struct CatalogLineQuote {
    let costCents: Int64
    let trackLengthMetres: Int64
    let valid: Bool
}

struct SuspendedLineSnapshot: Equatable {
    let window: ServiceWindow
    let trainsInService: TrainsInService
    let targetHeadways: TargetHeadways
    let runHours: LineRunHours?
}

struct CatalogStopSpec {
    let name: String
    let latitude: Double
    let longitude: Double
    let demandKind: StationDemandKind
    let dailyTrips: Int64
    /// Decision 2229: which way the line runs through the station, in degrees clockwise from
    /// north, where the way from the station before to the one after turns too sharply.
    var headingDegrees: Double?
    /// Decision 2241: how much higher the line's track is here than along the rest of it, in
    /// metres, over another line's on the ground; it climbs and falls on the way to the next.
    var raisedMetres: Int64 = 0
}

/// Decision 2241: how long the pieces of track at a catalog line's stations are, in metres.
struct CatalogTrackLayout: Equatable {
    /// A platform, long enough for the line's trains.
    var platformMetres: Int64 = 160
    /// From an end station's two platforms to where their tracks meet.
    var throatMetres: Int64 = 160
    /// From there (or from an end's only platform) to where the line's two tracks are apart.
    var turnoutMetres: Int64 = 240
    /// How far a curve between two stations reaches out along their headings at least.
    var shortestCurveReachMetres: Int64 = 80

    static let standard = CatalogTrackLayout()
    /// A line whose first stations stand close together.
    static func compact(platformMetres: Int64) -> CatalogTrackLayout {
        CatalogTrackLayout(platformMetres: platformMetres, throatMetres: 60, turnoutMetres: 80, shortestCurveReachMetres: 10)
    }
    /// A street tram's stops, 115 m apart at the least.
    static let streetTram = CatalogTrackLayout(platformMetres: 26, throatMetres: 20, turnoutMetres: 30, shortestCurveReachMetres: 10)
}

struct CatalogLineSpec {
    let key: String
    let code: String
    let name: String
    let colorRgb: Int
    let isElevated: Bool
    let isLightRail: Bool
    let elevationMetres: Int64
    /// `nil` for the game's first type, as a branch line's (decision 315).
    let trainType: TrainType?
    let carsPerTrain: Int
    let initialTrains: Int
    let defaultHeadwayMinutes: Int64
    let stops: [CatalogStopSpec]
    /// Decision 2229: laid on the ground, neither raised nor underground.
    var isAtGrade = false
    /// Decision 2229: on the state's track (decision 828), which the
    /// company does not pay for: Finland's.
    var isStateTrack = false
    /// Decision 2229: how far its track lies to the right of its stations'
    /// points, in metres, clear of another line's at a station both call at.
    var trackOffsetMetres: Int64 = 0
    /// Decision 2229: whether its trains keep to the right (decision 564).
    var keepsRight = true
    /// Decision 2229: two platforms at each end instead of one, room for
    /// the fleet the line is sold with.
    var hasTwoPlatformEnds = false
    /// Decision 2229: how far a curve between two stations reaches out along their headings at
    /// most, in metres: farther on a long stretch, so its bends are wide.
    var longestCurveReachMetres: Int64 = 600
    /// Decision 2241: how long its platforms and turnouts are.
    var layout = CatalogTrackLayout.standard
    /// Decision 2241: a ring, whose trains run on from the last station to the first, both ways.
    var isRing = false
    /// Decision 2241: whether its track is of the real line's own gauge, and of its trains'
    /// guideway, as the purchase on iOS lays it.
    var hasRealGauge = false
    /// Decision 2241: whether all its trains run all day at one headway. With half of them stood
    /// down off-peak, and no depot, those left standing hold the end stations' platforms.
    var runsWholeFleet = false
    /// Decision 2241: its trains' top speed, in km/h, where it is not their type's.
    var topSpeed: Int64?
}

// Authentic Greater Taipei & Taoyuan rail corridors sourced from RealRailways
// coordinates, vertically separated by >= 10 m (>= TrackStructure.clearance 8 m)
// so any subset can be constructed in any order without track conflicts.
let taiwanLineCatalog: [CatalogLineSpec] = [
    CatalogLineSpec(
        key: "tymc:A",
        code: "A",
        name: "桃園機場捷運",
        colorRgb: 0x8246AF,
        isElevated: true,
        isLightRail: false,
        elevationMetres: 26,
        trainType: .b,
        carsPerTrain: 4,
        initialTrains: 4,
        defaultHeadwayMinutes: 8,
        stops: [
            CatalogStopSpec(name: "台北車站", latitude: 25.048545, longitude: 121.514122, demandKind: .office, dailyTrips: 14_000),
            CatalogStopSpec(name: "三重", latitude: 25.055840, longitude: 121.484660, demandKind: .residential, dailyTrips: 7_500),
            CatalogStopSpec(name: "新北產業園區", latitude: 25.061266, longitude: 121.459831, demandKind: .office, dailyTrips: 6_500),
            CatalogStopSpec(name: "長庚醫院", latitude: 25.060556, longitude: 121.370000, demandKind: .civic, dailyTrips: 8_000),
            CatalogStopSpec(name: "機場第一航廈", latitude: 25.081111, longitude: 121.238333, demandKind: .scenic, dailyTrips: 12_000),
            CatalogStopSpec(name: "高鐵桃園站", latitude: 25.013056, longitude: 121.214722, demandKind: .shopping, dailyTrips: 9_000),
        ]
    ),
    CatalogLineSpec(
        key: "trtc:BL",
        code: "BL",
        name: "板南線",
        colorRgb: 0x0070BD,
        isElevated: false,
        isLightRail: false,
        elevationMetres: -24,
        trainType: .b,
        carsPerTrain: 4,
        initialTrains: 4,
        defaultHeadwayMinutes: 4,
        stops: [
            CatalogStopSpec(name: "頂埔", latitude: 24.959351, longitude: 121.418744, demandKind: .residential, dailyTrips: 6_500),
            CatalogStopSpec(name: "海山", latitude: 24.985348, longitude: 121.448787, demandKind: .residential, dailyTrips: 8_000),
            CatalogStopSpec(name: "板橋", latitude: 25.014098, longitude: 121.462671, demandKind: .shopping, dailyTrips: 13_500),
            CatalogStopSpec(name: "台北車站", latitude: 25.046310, longitude: 121.517415, demandKind: .office, dailyTrips: 18_000),
            CatalogStopSpec(name: "忠孝復興", latitude: 25.041633, longitude: 121.543769, demandKind: .shopping, dailyTrips: 14_500),
            CatalogStopSpec(name: "市政府", latitude: 25.041135, longitude: 121.565685, demandKind: .office, dailyTrips: 15_000),
            CatalogStopSpec(name: "南港展覽館", latitude: 25.054919, longitude: 121.616861, demandKind: .civic, dailyTrips: 10_000),
        ]
    ),
    CatalogLineSpec(
        key: "trtc:R",
        code: "R",
        name: "淡水信義線",
        colorRgb: 0xE3002C,
        isElevated: false,
        isLightRail: false,
        elevationMetres: -36,
        trainType: .b,
        carsPerTrain: 4,
        initialTrains: 4,
        defaultHeadwayMinutes: 5,
        stops: [
            CatalogStopSpec(name: "象山", latitude: 25.032816, longitude: 121.570080, demandKind: .residential, dailyTrips: 7_000),
            CatalogStopSpec(name: "台北101/世貿", latitude: 25.033028, longitude: 121.562755, demandKind: .office, dailyTrips: 14_000),
            CatalogStopSpec(name: "中正紀念堂", latitude: 25.032767, longitude: 121.518273, demandKind: .civic, dailyTrips: 10_500),
            CatalogStopSpec(name: "台北車站", latitude: 25.046310, longitude: 121.517415, demandKind: .office, dailyTrips: 16_000),
            CatalogStopSpec(name: "劍潭", latitude: 25.084201, longitude: 121.524955, demandKind: .shopping, dailyTrips: 11_000),
            CatalogStopSpec(name: "北投", latitude: 25.131819, longitude: 121.498648, demandKind: .residential, dailyTrips: 9_000),
            CatalogStopSpec(name: "淡水", latitude: 25.167745, longitude: 121.445805, demandKind: .scenic, dailyTrips: 12_000),
        ]
    ),
    CatalogLineSpec(
        key: "trtc:G",
        code: "G",
        name: "松山新店線",
        colorRgb: 0x008659,
        isElevated: false,
        isLightRail: false,
        elevationMetres: -48,
        trainType: .b,
        carsPerTrain: 4,
        initialTrains: 4,
        defaultHeadwayMinutes: 5,
        stops: [
            CatalogStopSpec(name: "新店", latitude: 24.958181, longitude: 121.537700, demandKind: .scenic, dailyTrips: 8_000),
            CatalogStopSpec(name: "景美", latitude: 24.992824, longitude: 121.540697, demandKind: .residential, dailyTrips: 7_500),
            CatalogStopSpec(name: "古亭", latitude: 25.026373, longitude: 121.522868, demandKind: .office, dailyTrips: 11_000),
            CatalogStopSpec(name: "北門", latitude: 25.049554, longitude: 121.510184, demandKind: .civic, dailyTrips: 9_500),
            CatalogStopSpec(name: "南京復興", latitude: 25.052044, longitude: 121.544303, demandKind: .office, dailyTrips: 13_000),
            CatalogStopSpec(name: "松山", latitude: 25.050118, longitude: 121.577706, demandKind: .shopping, dailyTrips: 11_500),
        ]
    ),
    CatalogLineSpec(
        key: "trtc:BR",
        code: "BR",
        name: "文湖線",
        colorRgb: 0xC48C31,
        isElevated: true,
        isLightRail: false,
        elevationMetres: 18,
        trainType: .apm,
        carsPerTrain: 4,
        initialTrains: 4,
        defaultHeadwayMinutes: 4,
        stops: [
            CatalogStopSpec(name: "動物園", latitude: 24.998205, longitude: 121.579501, demandKind: .scenic, dailyTrips: 8_500),
            CatalogStopSpec(name: "麟光", latitude: 25.018495, longitude: 121.558834, demandKind: .residential, dailyTrips: 6_500),
            CatalogStopSpec(name: "南京復興", latitude: 25.052044, longitude: 121.544303, demandKind: .office, dailyTrips: 12_500),
            CatalogStopSpec(name: "劍南路", latitude: 25.084830, longitude: 121.555582, demandKind: .shopping, dailyTrips: 9_000),
            CatalogStopSpec(name: "大湖公園", latitude: 25.083805, longitude: 121.602214, demandKind: .scenic, dailyTrips: 6_000),
            CatalogStopSpec(name: "南港展覽館", latitude: 25.054919, longitude: 121.616861, demandKind: .office, dailyTrips: 9_500),
        ]
    ),
    CatalogLineSpec(
        key: "trtc:Y",
        code: "Y",
        name: "環狀線",
        colorRgb: 0xC99700,
        isElevated: true,
        isLightRail: false,
        elevationMetres: 36,
        trainType: .c,
        carsPerTrain: 4,
        initialTrains: 3,
        defaultHeadwayMinutes: 6,
        stops: [
            CatalogStopSpec(name: "大坪林", latitude: 24.982923, longitude: 121.541643, demandKind: .residential, dailyTrips: 8_000),
            CatalogStopSpec(name: "景平", latitude: 24.992144, longitude: 121.516278, demandKind: .residential, dailyTrips: 6_500),
            CatalogStopSpec(name: "橋和", latitude: 25.004607, longitude: 121.490250, demandKind: .office, dailyTrips: 7_000),
            CatalogStopSpec(name: "新埔民生", latitude: 25.026177, longitude: 121.466666, demandKind: .shopping, dailyTrips: 9_500),
            CatalogStopSpec(name: "新北產業園區", latitude: 25.061266, longitude: 121.459831, demandKind: .office, dailyTrips: 8_500),
        ]
    ),
    CatalogLineSpec(
        key: "ntdlrt:V",
        code: "V",
        name: "淡海輕軌綠山線",
        colorRgb: 0xE03C31,
        isElevated: true,
        isLightRail: true,
        elevationMetres: 18,
        trainType: .c,
        carsPerTrain: 2,
        initialTrains: 3,
        defaultHeadwayMinutes: 7,
        stops: [
            CatalogStopSpec(name: "紅樹林", latitude: 25.155597, longitude: 121.458851, demandKind: .office, dailyTrips: 6_000),
            CatalogStopSpec(name: "淡江大學", latitude: 25.176959, longitude: 121.456082, demandKind: .civic, dailyTrips: 5_000),
            CatalogStopSpec(name: "淡水行政中心", latitude: 25.189017, longitude: 121.444482, demandKind: .civic, dailyTrips: 4_500),
            CatalogStopSpec(name: "濱海沙崙", latitude: 25.190501, longitude: 121.431589, demandKind: .scenic, dailyTrips: 4_000),
            CatalogStopSpec(name: "崁頂", latitude: 25.200994, longitude: 121.434651, demandKind: .residential, dailyTrips: 4_500),
        ]
    ),
    CatalogLineSpec(
        key: "ntalrt:K",
        code: "K",
        name: "安坑輕軌",
        colorRgb: 0x9E925E,
        isElevated: true,
        isLightRail: true,
        elevationMetres: 18,
        trainType: .c,
        carsPerTrain: 2,
        initialTrains: 2,
        defaultHeadwayMinutes: 8,
        stops: [
            CatalogStopSpec(name: "雙城", latitude: 24.946321, longitude: 121.489645, demandKind: .residential, dailyTrips: 3_500),
            CatalogStopSpec(name: "耕莘安康院區", latitude: 24.954463, longitude: 121.504803, demandKind: .civic, dailyTrips: 4_000),
            CatalogStopSpec(name: "陽光運動公園", latitude: 24.972351, longitude: 121.519509, demandKind: .scenic, dailyTrips: 4_200),
            CatalogStopSpec(name: "十四張", latitude: 24.984328, longitude: 121.527247, demandKind: .office, dailyTrips: 5_500),
        ]
    ),
    CatalogLineSpec(
        key: "sanying:LB",
        code: "LB",
        name: "三鶯線",
        colorRgb: 0x2D86C4,
        isElevated: true,
        isLightRail: false,
        elevationMetres: 18,
        trainType: .c,
        carsPerTrain: 2,
        initialTrains: 3,
        defaultHeadwayMinutes: 6,
        stops: [
            CatalogStopSpec(name: "頂埔", latitude: 24.959591, longitude: 121.419368, demandKind: .office, dailyTrips: 6_000),
            CatalogStopSpec(name: "橫溪", latitude: 24.937469, longitude: 121.391247, demandKind: .residential, dailyTrips: 4_200),
            CatalogStopSpec(name: "臺北大學", latitude: 24.938990, longitude: 121.367158, demandKind: .civic, dailyTrips: 5_500),
            CatalogStopSpec(name: "國華", latitude: 24.954664, longitude: 121.342446, demandKind: .residential, dailyTrips: 4_500),
            CatalogStopSpec(name: "鶯桃福德", latitude: 24.966786, longitude: 121.329856, demandKind: .residential, dailyTrips: 5_000),
        ]
    ),
]

private func catalogSpecs(for box: WorldBox) -> [CatalogLineSpec] {
    guard let frame = box.frame else { return [] }
    let margin: Int64 = 64 * 500
    let w = box.world.bounds.width
    let h = box.world.bounds.height
    return (taiwanLineCatalog + overseasLineCatalog).filter { spec in
        spec.stops.allSatisfy { stop in
            let pt = frame.planPoint(latitude: stop.latitude, longitude: stop.longitude)
            return pt.x >= margin && pt.x <= w - margin && pt.y >= margin && pt.y <= h - margin
        }
    }
}

private func isCatalogLineOwned(_ spec: CatalogLineSpec, in world: GameWorld) -> Bool {
    if world.acquisitions.contains(where: { $0.realLine == spec.key }) {
        return true
    }
    return world.lines.contains { line in
        line.code?.text == spec.code || line.name == spec.name
    }
}

private func ensureGroundBlocks(for points: [PlanPoint], in world: inout GameWorld) throws(GameError) {
    guard world.ground.isMapped else { return }
    // Sample intermediate points along each segment so every 1024 m block crossed by
    // track edges is mapped before calling buildTrackNode / buildTrackEdges.
    var sampled: [PlanPoint] = []
    sampled.reserveCapacity(points.count * 12)
    for idx in points.indices {
        sampled.append(points[idx])
        if idx + 1 < points.count {
            let a = points[idx], b = points[idx + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let dist = Int64((Double(dx) * Double(dx) + Double(dy) * Double(dy)).squareRoot())
            let steps = max(1, Int(dist / (Land.blockLength / 2)))
            for s in 1..<steps {
                let x = a.x + dx * Int64(s) / Int64(steps)
                let y = a.y + dy * Int64(s) / Int64(steps)
                sampled.append(PlanPoint(x: x, y: y))
            }
        }
    }
    // Expand 1 block padding around sampled points so offset double-track curves stay mapped.
    var expanded: [PlanPoint] = []
    expanded.reserveCapacity(sampled.count * 5)
    let pad = Land.blockLength / 2
    for pt in sampled {
        expanded.append(pt)
        expanded.append(PlanPoint(x: pt.x + pad, y: pt.y))
        expanded.append(PlanPoint(x: pt.x - pad, y: pt.y))
        expanded.append(PlanPoint(x: pt.x, y: pt.y + pad))
        expanded.append(PlanPoint(x: pt.x, y: pt.y - pad))
    }

    try mapGround(world.missingGroundBlocks(under: expanded), in: &world)
}

/// Lays `missing` level, at the height of a map whose heights this target does not read.
private func mapGround(_ missing: [LandBlock], in world: inout GameWorld) throws(GameError) {
    guard !missing.isEmpty else { return }

    let defaultMetres: Int16 = 6
    let cornerCount = GroundBlock.side * GroundBlock.side
    let blocks: [GroundBlock] = missing.compactMap { block in
        GroundBlock(block: block, heights: [Int16](repeating: defaultMetres, count: cornerCount))
    }
    if !blocks.isEmpty {
        try world.setGround(blocks)
    }
}

/// Points along a curve some 100 m apart, closer together than a ground block is wide.
private func pointsAlongCurve(_ p0: PlanPoint, _ c1: PlanPoint, _ c2: PlanPoint, _ p3: PlanPoint) -> [PlanPoint] {
    let length = hypot(Double(p3.x - p0.x), Double(p3.y - p0.y))
    let count = max(1, Int(length / Double(100 * WorldCoordinate.unitsPerMetre)))
    return (0...count).map { step in
        let t = Double(step) / Double(count), rest = 1 - t
        let w0 = rest * rest * rest, w1 = 3 * rest * rest * t, w2 = 3 * rest * t * t, w3 = t * t * t
        return PlanPoint(
            x: Int64((w0 * Double(p0.x) + w1 * Double(c1.x) + w2 * Double(c2.x) + w3 * Double(p3.x)).rounded()),
            y: Int64((w0 * Double(p0.y) + w1 * Double(c1.y) + w2 * Double(c2.y) + w3 * Double(p3.y)).rounded())
        )
    }
}

private func normalize2D(_ dx: Double, _ dy: Double) -> (Double, Double) {
    let len = (dx * dx + dy * dy).squareRoot()
    guard len > 1e-6 else { return (1.0, 0.0) }
    return (dx / len, dy / len)
}

private func offsetPoint(_ p: PlanPoint, along t: (Double, Double), dist: Double) -> PlanPoint {
    PlanPoint(
        x: p.x + Int64((t.0 * dist).rounded()),
        y: p.y + Int64((t.1 * dist).rounded())
    )
}

/// Attempts to place an already-purchased unplaced `trainID` onto any free platform
/// across `stationIDs` in `world`, returning `true` when placed and enabled for movement.
private func placeAndEnableTrain(
    _ trainID: TrainID,
    onStations stationIDs: [StationID],
    preferSecondPlatform: Bool = false,
    in world: inout GameWorld
) -> Bool {
    guard let train = world.train(id: trainID) else { return false }
    let trainLen = train.length
    for stationID in stationIDs {
        let rawPlatforms = world.trackPlatforms(of: stationID)
        let platforms = preferSecondPlatform ? Array(rawPlatforms.reversed()) : rawPlatforms
        for platform in platforms {
            guard let geom = world.trackGeometry(of: platform.edge) else { continue }
            let edgeLen = geom.length
            let fwdOffset = min(edgeLen, platform.end)
            let bwdOffset = min(edgeLen, edgeLen - platform.start)
            var candidates: [TrainPosition] = []
            if preferSecondPlatform {
                if bwdOffset >= trainLen && (trainLen == 0 || bwdOffset > 0) {
                    candidates.append(.onEdge(TrackTraversal(edge: platform.edge, direction: .backward), offset: bwdOffset))
                }
                if fwdOffset >= trainLen && (trainLen == 0 || fwdOffset > 0) {
                    candidates.append(.onEdge(TrackTraversal(edge: platform.edge, direction: .forward), offset: fwdOffset))
                }
            } else {
                if fwdOffset >= trainLen && (trainLen == 0 || fwdOffset > 0) {
                    candidates.append(.onEdge(TrackTraversal(edge: platform.edge, direction: .forward), offset: fwdOffset))
                }
                if bwdOffset >= trainLen && (trainLen == 0 || bwdOffset > 0) {
                    candidates.append(.onEdge(TrackTraversal(edge: platform.edge, direction: .backward), offset: bwdOffset))
                }
            }
            for pos in candidates {
                do {
                    try world.placeTrain(trainID, at: pos)
                    try world.useTrainPerformanceForMovement(trainID)
                    return true
                } catch {
                    continue
                }
            }
        }
    }
    return false
}

/// Constructs `spec` on `draft` using only authoritative `GameWorld` commands:
/// smooth double-track corridor with single-track terminal turnback platforms
/// (or two platforms at each end, decision 2229),
/// level 160 m station platforms, grade-separated elevation, and initial rolling stock.
private func constructCatalogLine(
    _ spec: CatalogLineSpec,
    frame: WorldFrame,
    in draft: inout GameWorld
) throws(GameError) -> (lineID: LineID, trackMetres: Int64) {
    let stopPoints: [PlanPoint] = spec.stops.map {
        frame.planPoint(latitude: $0.latitude, longitude: $0.longitude)
    }
    try ensureGroundBlocks(for: stopPoints, in: &draft)

    // Choose a uniform rail elevation z (units) that satisfies TrackStructure rules
    // across all stations (level grade everywhere -> zero steepness / platform issues).
    let groundUnits: [Int64] = stopPoints.compactMap { draft.groundHeight(at: $0) }
    let minGround = groundUnits.min() ?? 0
    let maxGround = groundUnits.max() ?? 0
    let targetZ: Int64
    let structure: TrackStructure
    if spec.isAtGrade {
        targetZ = (minGround + maxGround) / 2
        structure = .automatic
    } else if spec.isElevated {
        let wanted = spec.elevationMetres * WorldCoordinate.unitsPerMetre
        targetZ = max(wanted, maxGround + 8 * WorldCoordinate.unitsPerMetre)
        structure = .elevated
    } else {
        let wanted = spec.elevationMetres * WorldCoordinate.unitsPerMetre
        targetZ = min(wanted, minGround - 12 * WorldCoordinate.unitsPerMetre)
        structure = .tunnel
    }

    let count = stopPoints.count
    var tangents: [(Double, Double)] = []
    tangents.reserveCapacity(count)
    for i in 0..<count {
        if let heading = spec.stops[i].headingDegrees {
            let radians = heading * .pi / 180
            tangents.append((sin(radians), -cos(radians)))
            continue
        }
        let prev = i > 0 ? stopPoints[i - 1] : stopPoints[spec.isRing ? count - 1 : 0]
        let next = i + 1 < count ? stopPoints[i + 1] : stopPoints[spec.isRing ? 0 : count - 1]
        tangents.append(normalize2D(Double(next.x - prev.x), Double(next.y - prev.y)))
    }

    let heights = spec.stops.map { targetZ + $0.raisedMetres * WorldCoordinate.unitsPerMetre }

    // Platform length 160 m (10,240 units) easily fits 4-car metro & light rail consists.
    let halfPlat = Double(spec.layout.platformMetres * WorldCoordinate.unitsPerMetre) / 2
    // Track centre-to-centre separation 10 m (±5 m = ±320 units, well above 4 m trackSpacing).
    // Track A, the one trains leave the first station on, lies to the right of the way they
    // go, or to the left where they keep left (decision 2229).
    let halfTrackSep = Double((spec.keepsRight ? 5 : -5) * WorldCoordinate.unitsPerMetre)
    // Turnout transition length 240 m (< 512 m partingReach) so Track A and Track B
    // reach full 10 m separation well before spacing checks begin.
    let turnoutLen = Double(spec.layout.turnoutMetres * WorldCoordinate.unitsPerMetre)
    let turnoutHandle = turnoutLen * 2 / 5

    // Decision 2241: with ground under it, far from the station as it may be.
    func node(at point: PlanPoint, height: Int64) throws(GameError) -> TrackNodeID {
        try mapGround(draft.missingGroundBlocks(under: [point]), in: &draft)
        return try draft.buildTrackNode(at: WorldCoordinate(x: point.x, y: point.y, z: height))
    }

    struct StationTrackNodes {
        let inA: TrackNodeID
        let outA: TrackNodeID
        let inB: TrackNodeID?
        let outB: TrackNodeID?
        let ptInA: PlanPoint
        let ptOutA: PlanPoint
        let ptInB: PlanPoint?
        let ptOutB: PlanPoint?
    }

    var stationNodes: [StationTrackNodes] = []
    stationNodes.reserveCapacity(count)

    for i in 0..<count {
        let t = tangents[i]
        let n = (-t.1, t.0) // to the right of the way it goes: y runs south
        let c = offsetPoint(stopPoints[i], along: n, dist: Double(spec.trackOffsetMetres * WorldCoordinate.unitsPerMetre))
        let isTerminus = !spec.isRing && !spec.hasTwoPlatformEnds && (i == 0 || i == count - 1)
        let height = heights[i]

        if isTerminus {
            let pIn = offsetPoint(c, along: t, dist: -halfPlat)
            let pOut = offsetPoint(c, along: t, dist: halfPlat)
            let nIn = try node(at: pIn, height: height)
            let nOut = try node(at: pOut, height: height)
            stationNodes.append(StationTrackNodes(
                inA: nIn, outA: nOut, inB: nil, outB: nil,
                ptInA: pIn, ptOutA: pOut, ptInB: nil, ptOutB: nil
            ))
        } else {
            let cA = offsetPoint(c, along: n, dist: halfTrackSep)
            let cB = offsetPoint(c, along: n, dist: -halfTrackSep)
            let pInA = offsetPoint(cA, along: t, dist: -halfPlat)
            let pOutA = offsetPoint(cA, along: t, dist: halfPlat)
            let pInB = offsetPoint(cB, along: t, dist: -halfPlat)
            let pOutB = offsetPoint(cB, along: t, dist: halfPlat)

            let nInA = try node(at: pInA, height: height)
            let nOutA = try node(at: pOutA, height: height)
            let nInB = try node(at: pInB, height: height)
            let nOutB = try node(at: pOutB, height: height)
            stationNodes.append(StationTrackNodes(
                inA: nInA, outA: nOutA, inB: nInB, outB: nOutB,
                ptInA: pInA, ptOutA: pOutA, ptInB: pInB, ptOutB: pOutB
            ))
        }
    }

    // Where the first and last stations' platforms meet the line's turnouts: the platform's
    // own end, or, with two platforms (decision 2229), the node both run into 160 m on.
    struct StationEnd {
        let node: TrackNodeID
        let point: PlanPoint
    }
    let throatLen = Double(spec.layout.throatMetres * WorldCoordinate.unitsPerMetre)
    let throatHandle = throatLen * 2 / 5
    func stationEnd(_ index: Int, outward: Bool) throws(GameError) -> StationEnd {
        let nodes = stationNodes[index]
        guard spec.hasTwoPlatformEnds else {
            return StationEnd(node: outward ? nodes.outA : nodes.inA, point: outward ? nodes.ptOutA : nodes.ptInA)
        }
        let t = tangents[index]
        let centre = offsetPoint(outward ? nodes.ptOutA : nodes.ptInA, along: (-t.1, t.0), dist: -halfTrackSep)
        let point = offsetPoint(centre, along: t, dist: outward ? throatLen : -throatLen)
        return StationEnd(node: try node(at: point, height: heights[index]), point: point)
    }
    // Decision 2241: a ring has neither end nor turnout, and its last station runs on to its first.
    let start = try spec.isRing ? nil : stationEnd(0, outward: true)
    let end = try spec.isRing ? nil : stationEnd(count - 1, outward: false)

    // Short double-track turnout nodes 240 m past terminus 0 and 240 m before terminus count-1.
    struct Turnout {
        let trackA: TrackNodeID
        let trackB: TrackNodeID
        let pointA: PlanPoint
        let pointB: PlanPoint
    }
    func turnout(_ index: Int, from end: StationEnd, outward: Bool) throws(GameError) -> Turnout {
        let t = tangents[index]
        let n = (-t.1, t.0)
        let base = offsetPoint(end.point, along: t, dist: outward ? turnoutLen : -turnoutLen)
        let pointA = offsetPoint(base, along: n, dist: halfTrackSep)
        let pointB = offsetPoint(base, along: n, dist: -halfTrackSep)
        return Turnout(
            trackA: try node(at: pointA, height: heights[index]),
            trackB: try node(at: pointB, height: heights[index]),
            pointA: pointA, pointB: pointB
        )
    }
    var diverging: Turnout?
    var converging: Turnout?
    if let start { diverging = try turnout(0, from: start, outward: true) }
    if let end { converging = try turnout(count - 1, from: end, outward: false) }

    // Build all platform, turnout, and mainline edges in one batch so diverging/converging
    // turnouts pass spacing validation cleanly.
    var plans: [TrackEdgePlan] = []
    var platformPlanIndices: [(stationIndex: Int, planIndex: Int)] = []

    for i in 0..<count {
        let sn = stationNodes[i]
        platformPlanIndices.append((i, plans.count))
        plans.append(TrackEdgePlan(from: sn.inA, to: sn.outA, curve: .straight, profile: .uniform, structure: structure))
        if let inB = sn.inB, let outB = sn.outB {
            platformPlanIndices.append((i, plans.count))
            plans.append(TrackEdgePlan(from: inB, to: outB, curve: .straight, profile: .uniform, structure: structure))
        }
    }

    if let start, let end, let diverging, let converging {
        let t0 = tangents[0], tLast = tangents[count - 1]
        // Start terminus turnout: S0.outA -> divA and S0.outA -> divB
        for (node, point) in [(diverging.trackA, diverging.pointA), (diverging.trackB, diverging.pointB)] {
            plans.append(TrackEdgePlan(
                from: start.node, to: node,
                curve: .cubic(offsetPoint(start.point, along: t0, dist: turnoutHandle), offsetPoint(point, along: t0, dist: -turnoutHandle)),
                profile: .uniform, structure: structure
            ))
        }
        // End terminus turnout: convA -> SLast.inA and convB -> SLast.inA
        for (node, point) in [(converging.trackA, converging.pointA), (converging.trackB, converging.pointB)] {
            plans.append(TrackEdgePlan(
                from: node, to: end.node,
                curve: .cubic(offsetPoint(point, along: tLast, dist: turnoutHandle), offsetPoint(end.point, along: tLast, dist: -turnoutHandle)),
                profile: .uniform, structure: structure
            ))
        }

        // Decision 2229: each end's two platforms into the node they share.
        if spec.hasTwoPlatformEnds {
            let first = stationNodes[0], last = stationNodes[count - 1]
            for (node, point) in [(first.outA, first.ptOutA), (first.outB ?? first.outA, first.ptOutB ?? first.ptOutA)] {
                plans.append(TrackEdgePlan(
                    from: node, to: start.node,
                    curve: .cubic(offsetPoint(point, along: t0, dist: throatHandle), offsetPoint(start.point, along: t0, dist: -throatHandle)),
                    profile: .uniform, structure: structure
                ))
            }
            for (node, point) in [(last.inA, last.ptInA), (last.inB ?? last.inA, last.ptInB ?? last.ptInA)] {
                plans.append(TrackEdgePlan(
                    from: end.node, to: node,
                    curve: .cubic(offsetPoint(end.point, along: tLast, dist: throatHandle), offsetPoint(point, along: tLast, dist: -throatHandle)),
                    profile: .uniform, structure: structure
                ))
            }
        }
    }

    let longestReach = Double(spec.longestCurveReachMetres * WorldCoordinate.unitsPerMetre)
    let shortestReach = Double(spec.layout.shortestCurveReachMetres * WorldCoordinate.unitsPerMetre)
    for i in 0..<(spec.isRing ? count : count - 1) {
        let j = (i + 1) % count
        let a = stationNodes[i]
        let b = stationNodes[j]
        let leaving = i == 0 ? diverging : nil
        let arriving = j == count - 1 ? converging : nil

        func plan(from: TrackNodeID, _ start: PlanPoint, to: TrackNodeID, _ end: PlanPoint) -> TrackEdgePlan {
            let distance = hypot(Double(end.x - start.x), Double(end.y - start.y))
            let reach = max(shortestReach, min(distance * 0.30, longestReach))
            return TrackEdgePlan(
                from: from, to: to,
                curve: .cubic(offsetPoint(start, along: tangents[i], dist: reach), offsetPoint(end, along: tangents[j], dist: -reach)),
                profile: .uniform, structure: structure
            )
        }
        plans.append(plan(
            from: leaving?.trackA ?? a.outA, leaving?.pointA ?? a.ptOutA, to: arriving?.trackA ?? b.inA, arriving?.pointA ?? b.ptInA
        ))
        plans.append(plan(
            from: leaving?.trackB ?? a.outB ?? a.outA, leaving?.pointB ?? a.ptOutB ?? a.ptOutA,
            to: arriving?.trackB ?? b.inB ?? b.inA, arriving?.pointB ?? b.ptInB ?? b.ptInA
        ))
    }

    // Ensure every Bézier control point's ground block is also mapped before building edges.
    var controlPoints: [PlanPoint] = []
    for plan in plans {
        if case .cubic(let c1, let c2) = plan.curve {
            controlPoints.append(c1)
            controlPoints.append(c2)
        }
    }
    try ensureGroundBlocks(for: controlPoints, in: &draft)
    // Decision 2241: and the ground a long curve runs over between those points.
    var curvePoints: [PlanPoint] = []
    for plan in plans {
        if case .cubic(let c1, let c2) = plan.curve, let from = draft.trackNode(plan.from), let to = draft.trackNode(plan.to) {
            curvePoints += pointsAlongCurve(from.position.plan, c1, c2, to.position.plan)
        }
    }
    try mapGround(draft.missingGroundBlocks(under: curvePoints), in: &draft)

    let builtEdges: [TrackEdgeID]
    if spec.isStateTrack || spec.hasRealGauge {
        // The line's own gauge, or its trains' guideway (decision 2241).
        let gauge = TrackGauge.ofRealLine(spec.key)
        let system = spec.trainType.flatMap { $0.trackSystem.isGuideway ? $0.trackSystem : nil }
        plans = plans.map {
            TrackEdgePlan(from: $0.from, to: $0.to, curve: $0.curve, profile: $0.profile, structure: $0.structure, system: system, gauge: gauge)
        }
    }
    if spec.isStateTrack {
        // Decision 2229: as the purchase on iOS lays it (decision 828).
        var laid: [TrackEdgeID] = []
        try draft.layStateTrack { (world: inout GameWorld) throws(GameError) in laid = try world.buildTrackEdges(plans) }
        builtEdges = laid
    } else {
        builtEdges = try draft.buildTrackEdges(plans)
    }
    let totalTrackUnits: Int64 = builtEdges.reduce(0) { acc, edgeID in
        acc + (draft.trackGeometry(of: edgeID)?.length ?? 0)
    }

    // Decision 1446: on a map with no population source, use the catalog's
    // ridership from the first purchase. Managed land demand would reject
    // setStationDemand and refresh every station from empty catchments.
    // Leave populated maps and maps that read land on demand alone.
    if draft.accounts.mode == .management, draft.landDemand, draft.ground.isMapped,
       draft.land.isEmpty, draft.landBlocks == nil, draft.stations.isEmpty, draft.placedBuildings.isEmpty {
        draft.setLandDemand(false)
    }

    // Build stations and attach level platforms on their platform edges.
    var stationIDs: [StationID] = []
    stationIDs.reserveCapacity(count)
    for i in 0..<count {
        let stopSpec = spec.stops[i]
        let station = try draft.buildStation(named: stopSpec.name, at: stopPoints[i])
        stationIDs.append(station.id)
        if !draft.landDemand || draft.accounts.mode == .free {
            let demand = StationDemand(kind: stopSpec.demandKind, dailyTrips: stopSpec.dailyTrips)
            try draft.setStationDemand(station.id, to: demand)
        }
    }

    for (stationIdx, planIdx) in platformPlanIndices {
        let edgeID = builtEdges[planIdx]
        guard let geom = draft.trackGeometry(of: edgeID) else { continue }
        try draft.addTrackPlatform(stationIDs[stationIdx], on: edgeID, from: 0, to: geom.length)
    }

    // Create the ServiceLine with authentic branding and headway service.
    let line = try draft.createLine(named: spec.name, stops: stationIDs)
    if let color = LineColor(rgb: spec.colorRgb) {
        try draft.setLineColor(line.id, to: color)
    }
    if let code = LineCode(spec.code) {
        try draft.setLineCode(line.id, to: code)
    }
    try draft.setLineKeepsRight(line.id, to: spec.keepsRight)
    if spec.isRing { try draft.setLineRing(line.id, to: true) }
    let performance = spec.topSpeed.map { topSpeed in
        let base: TrainPerformance = spec.trainType == .highSpeed ? .highSpeed : .metro
        return TrainPerformance(
            acceleration: base.acceleration, braking: base.braking, topSpeed: topSpeed,
            alternativeAcceleration: base.alternativeAcceleration, alternativeBraking: base.alternativeBraking, coast: base.coast
        )
    }
    if let performance { try draft.setLinePerformance(line.id, to: performance) }
    try draft.setLineServiceWindow(line.id, to: .allDay)
    try draft.setLineTrainsInService(
        line.id,
        to: TrainsInService(
            peak: spec.initialTrains,
            offPeak: spec.initialTrains,
            low: spec.runsWholeFleet ? spec.initialTrains : max(1, (spec.initialTrains + 1) / 2)
        )
    )
    try draft.setLineTargetHeadways(
        line.id,
        to: TargetHeadways(
            peak: spec.defaultHeadwayMinutes,
            offPeak: spec.defaultHeadwayMinutes + (spec.runsWholeFleet ? 0 : 2),
            low: spec.defaultHeadwayMinutes + (spec.runsWholeFleet ? 0 : 4)
        )
    )

    // Buy, configure, place on distinct platforms (leaving the far terminus free
    // initially so the first outbound train can reserve straight through), enable
    // movement, and assign initial trains.
    let placementOrder: [StationID] = {
        var order: [StationID] = []
        if let first = stationIDs.first { order.append(first) }
        for idx in 1..<max(1, stationIDs.count - 1) {
            order.append(stationIDs[idx])
        }
        if let last = stationIDs.last, last != stationIDs.first { order.append(last) }
        return order
    }()

    for tIdx in 0..<spec.initialTrains {
        let trainName = "\(spec.name) #\(tIdx + 1)"
        let train = if let type = spec.trainType {
            try draft.purchaseTrain(named: trainName, as: type)
        } else {
            try draft.purchaseTrain(named: trainName)
        }
        if spec.carsPerTrain > 1 {
            try draft.setTrainCars(train.id, to: spec.carsPerTrain)
        }
        if let performance { try draft.setTrainPerformance(train.id, to: performance) }
        let rotatedStations = Array(placementOrder.dropFirst(tIdx % placementOrder.count)) + Array(placementOrder.prefix(tIdx % placementOrder.count))
        guard placeAndEnableTrain(train.id, onStations: rotatedStations, preferSecondPlatform: spec.isRing ? tIdx % 2 == 1 : tIdx > 0, in: &draft) else {
            throw .invalidTrainPosition
        }
        try draft.assignTrain(train.id, to: line.id)
    }

    // Track length reported to the player is route corridor length (half of double-track total).
    let corridorMetres = max(1_000, (totalTrackUnits / 2) / WorldCoordinate.unitsPerMetre)
    return (line.id, corridorMetres)
}

private func quoteCatalogLine(_ spec: CatalogLineSpec, box: WorldBox) -> CatalogLineQuote {
    if let cached = box.cachedCatalogQuotes[spec.key] {
        return cached
    }
    guard let frame = box.frame else {
        let fallback = CatalogLineQuote(costCents: 0, trackLengthMetres: 0, valid: false)
        box.cachedCatalogQuotes[spec.key] = fallback
        return fallback
    }
    // If already owned (e.g., Airport MRT in demo.json), measure approximate straight-line corridor
    // length and standard construction quote cleanly without duplicating its track.
    var probe = box.world
    probe.setEconomyMode(.management)
    probe.setUnlimitedFunds(true)
    let beforeAssets = probe.accounts.assets.count

    do {
        let (_, metres) = try constructCatalogLine(spec, frame: frame, in: &probe)
        let spent = probe.accounts.assets.dropFirst(beforeAssets).reduce(Int64(0)) { $0 + $1.cost.amount }
        let quote = CatalogLineQuote(costCents: spent, trackLengthMetres: metres, valid: true)
        box.cachedCatalogQuotes[spec.key] = quote
        return quote
    } catch {
        // Fallback geometric estimate if already owned and overlapping in-place.
        var totalMetres: Double = 0
        for i in 0..<(spec.stops.count - 1) {
            let p1 = frame.planPoint(latitude: spec.stops[i].latitude, longitude: spec.stops[i].longitude)
            let p2 = frame.planPoint(latitude: spec.stops[i + 1].latitude, longitude: spec.stops[i + 1].longitude)
            totalMetres += hypot(Double(p2.x - p1.x), Double(p2.y - p1.y)) / Double(WorldCoordinate.unitsPerMetre)
        }
        let metres = max(1_000, Int64(totalMetres.rounded()))
        let pricingLengths = max(1, (metres * 2) / 16)
        let factor: Int64 = spec.isStateTrack ? 0 : spec.isAtGrade ? 1 : spec.isElevated ? 3 : 5
        let trackCost = pricingLengths * box.world.economy.costs.track.amount * factor
        let stationCost = Int64(spec.stops.count) * box.world.economy.costs.station.amount
        let trainCost = Int64(spec.initialTrains) * box.world.purchaseCost(of: spec.trainType, cars: spec.carsPerTrain).amount
        let quote = CatalogLineQuote(
            costCents: trackCost + stationCost + trainCost,
            trackLengthMetres: metres,
            valid: isCatalogLineOwned(spec, in: box.world)
        )
        box.cachedCatalogQuotes[spec.key] = quote
        return quote
    }
}

private func lineTemplateRollingStock(for line: ServiceLine, in world: GameWorld) -> (type: TrainType?, cars: Int) {
    if let firstID = line.assignedTrains.first, let first = world.train(id: firstID) {
        return (first.type, first.cars)
    }
    if line.isHighSpeed { return (.highSpeed, 6) }
    return (.b, 4)
}

// MARK: - Save & Fresh Taiwan New Game C Exports

/// Encodes `world` as a standard `SavedGame` JSON (no schema change).
/// Pass `out == NULL` first to obtain the required byte count; then call again
/// with a buffer of at least that capacity to copy the cached JSON bytes.
@c(rg_world_save)
public func worldSave(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<UInt8>?,
    _ capacity: Int64
) -> Int64 {
    guard let box = WorldBox.from(handle), let data = box.saveData() else { return 0 }
    let count = Int64(data.count)
    guard let out, capacity >= count else { return count }
    data.withUnsafeBytes { raw in
        if let base = raw.baseAddress {
            out.initialize(from: base.assumingMemoryBound(to: UInt8.self), count: data.count)
        }
    }
    return count
}

/// Creates a fresh Taipei–Taoyuan Taiwan `GameWorld` ready for expansion in
/// either Management mode (`managementMode != 0`, NT$ 150M starting capital)
/// or Free Play (`managementMode == 0`, unlimited funds).
@c(rg_world_create_taiwan_new)
public func worldCreateTaiwanNew(_ managementMode: Int32) -> UnsafeMutableRawPointer? {
    // Match ConstructionCosts.newGame. The regional frame and larger cash
    // balance let the player buy a whole corridor from the Taiwan catalog.
    let costs = ConstructionCosts(
        track: Money(480_000),
        station: Money(60_000_000),
        train: Money(45_000_000),
        car: Money(12_000_000)
    )
    let startingBalance = Money(15_000_000_000) // NT$ 150,000,000
    let eventSeed: UInt32 = 1
    guard let bounds = try? WorldBounds(width: 4_194_304, height: 4_194_304),
          let anchor = GeoAnchor(latitude: 250_414_751, longitude: 1_213_111_694),
          let disruptions = Disruptions(level: .light, country: HolidayCalendar.home, seed: eventSeed)
    else { return nil }
    var world = GameWorld(
        bounds: bounds,
        economy: GameEconomy(balance: startingBalance, costs: costs)
    )
    // Decision 1446: mirror GamePresentation's newGame(rules: .realistic)
    // using GameCore commands. Free play changes only the funding rules.
    world.setGeoAnchor(anchor)
    let isManagement = managementMode != 0
    world.setEconomyMode(isManagement ? .management : .free)
    world.setUnlimitedFunds(!isManagement)
    do {
        try world.setTrafficControl(true)
        try world.setFareBaseline(FareRules.standardFare)
        try world.mapGround()
    } catch {
        return nil
    }
    world.setPassengerRoutingMode(.network)
    world.setWeeklyDemand(true)
    world.setBusSubsidies(true)
    world.setBusSatisfactionFeedback(true)
    world.setTransitDisruptions(true)
    world.setDemandEvents(seed: eventSeed)
    world.setDisruptions(disruptions)
    world.setTownGrowth(true)
    world.setDistanceDemand(true)
    world.setOutsideConnections(true) // The regional map ends on land.
    world.setDoorCrowding(true)
    world.setKeepLeft(true)
    world.setRealisticOperation(true)
    world.setBlockSections(true)
    world.setCurveSpeedLimits(true)
    world.setRealCarLengths(true)
    world.setRollingStockEconomics(true)
    world.setLineAccounts(true)
    world.setFlexDispatch(true)
    // Match newGame(land: []) with an empty road grid. GameCoreC has no
    // importer for people, roads, water or slopes. Only heights are filled
    // by ensureGroundBlocks when buying a line. Without GamePresentation's
    // catalogs, leave tourism off, festival sites, venues and airports
    // empty, and let city requests draw only from available candidates.
    world.enableRoads()
    world.setLandDemand(true)
    world.setTidalDemand(true)
    world.setCityBuildings(true)
    world.setCityDemand(true)
    world.setCityFootprints(true)
    world.setAreaBuyOut(true)
    world.enableBuildingMaterials()
    world.setCityRequests(seed: eventSeed)
    // Start morning operations at 07:00 on Day 1 (42 ticks × 10 min/tick = 420 min).
    world.setSpeed(.fast)
    do {
        try world.advance(ticks: 42)
    } catch {
        return nil
    }
    world.setSpeed(.x10)
    return Unmanaged.passRetained(WorldBox(world: world)).toOpaque()
}

// MARK: - Build Catalog & Purchase C Exports

/// Number of real lines in the build catalog for `world`'s map: Taiwan's, Hong Kong's or
/// Rovaniemi's (decision 2229), Kansai's or Kyushu's (decision 2241); 0 on a map with none.
@c(rg_world_catalog_count)
public func worldCatalogCount(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    return Int32(catalogSpecs(for: box).count)
}

/// Writes `catalogLineStride` Int64 metrics and UTF-8 `key`, `name`, and `code`
/// for catalog line `index`. Returns key byte length, or -1 if out of bounds.
@c(rg_world_catalog_info)
public func worldCatalogInfo(
    _ handle: UnsafeMutableRawPointer?,
    _ index: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32,
    _ keyOut: UnsafeMutablePointer<CChar>?,
    _ keyCap: Int32,
    _ nameOut: UnsafeMutablePointer<CChar>?,
    _ nameCap: Int32,
    _ codeOut: UnsafeMutablePointer<CChar>?,
    _ codeCap: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return -1 }
    let specs = catalogSpecs(for: box)
    let i = Int(index)
    guard specs.indices.contains(i) else { return -1 }
    let spec = specs[i]
    let quote = quoteCatalogLine(spec, box: box)
    let owned = isCatalogLineOwned(spec, in: box.world)
    let affordable = box.world.economy.unlimitedFunds || box.world.economy.balance.amount >= quote.costCents

    var flags: Int64 = 0
    if owned { flags |= 1 }
    if affordable { flags |= 2 }
    if spec.isElevated { flags |= 4 }
    if spec.isLightRail { flags |= 8 }
    if !spec.isElevated, !spec.isAtGrade { flags |= 16 }

    let values: [Int64] = [
        Int64(spec.colorRgb),
        Int64(spec.stops.count),
        quote.trackLengthMetres,
        quote.costCents,
        flags,
        Int64(spec.initialTrains),
        Int64(spec.carsPerTrain),
        spec.defaultHeadwayMinutes,
    ]
    if let out, outCount > 0 {
        let n = min(Int(outCount), values.count)
        for idx in 0..<n { out[idx] = values[idx] }
    }
    _ = write(spec.name, to: nameOut, capacity: Int(nameCap))
    _ = write(spec.code, to: codeOut, capacity: Int(codeCap))
    return Int32(write(spec.key, to: keyOut, capacity: Int(keyCap)))
}

/// Atomically constructs & purchases the catalog line identified by UTF-8 `key`.
/// Returns `rgStatusOk` (0), `rgStatusAlreadyOwned` (1), `rgStatusInsufficientFunds` (2),
/// `rgStatusInvalidTarget` (3), or `rgStatusFailed` (4).
@c(rg_world_buy_line)
public func worldBuyLine(
    _ handle: UnsafeMutableRawPointer?,
    _ keyPtr: UnsafePointer<CChar>?,
    _ outSpentCents: UnsafeMutablePointer<Int64>?,
    _ outLineIndex: UnsafeMutablePointer<Int32>?
) -> Int32 {
    guard let box = WorldBox.from(handle), let frame = box.frame, let keyPtr else {
        return rgStatusInvalidTarget
    }
    let key = String(cString: keyPtr)
    guard let spec = catalogSpecs(for: box).first(where: { $0.key == key }) else {
        return rgStatusInvalidTarget
    }
    if isCatalogLineOwned(spec, in: box.world) {
        return rgStatusAlreadyOwned
    }

    var draft = box.world
    let beforeBalance = draft.economy.balance.amount
    do {
        let (lineID, _) = try constructCatalogLine(spec, frame: frame, in: &draft)
        let spent = max(0, beforeBalance - draft.economy.balance.amount)
        box.world = draft
        // Decision 2241: Kansai's and Kyushu's quotes stay: each line lies on ground or at a height
        // of its own, so none changes another's price, and laying them all again takes seconds on a phone.
        let quotes = spec.hasRealGauge ? box.cachedCatalogQuotes : [:]
        box.invalidateGeometryAndTelemetryCaches()
        box.cachedCatalogQuotes = quotes
        outSpentCents?.pointee = spent
        let lineIdx = box.world.lines.firstIndex { $0.id == lineID } ?? -1
        outLineIndex?.pointee = Int32(lineIdx)
        return rgStatusOk
    } catch let err {
        if case .insufficientFunds = err {
            return rgStatusInsufficientFunds
        }
        return rgStatusFailed
    }
}

// MARK: - Line Dispatch & Fleet Control C Exports

/// Writes `lineDispatchStride` Int64 dispatch control fields for line `lineIndex`:
/// `[isOperating, canAdjustHeadway, targetHeadwayMinutes, minHeadway, maxHeadway, addTrainCostCents, canAffordAdd, assignedCount]`.
@c(rg_world_line_dispatch_info)
public func worldLineDispatchInfo(
    _ handle: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let out, outCount > 0 else { return 0 }
    let w = box.world
    let idx = Int(lineIndex)
    guard w.lines.indices.contains(idx) else { return 0 }
    let line = w.lines[idx]
    let now = w.clock.now
    let isOperating = isLineOperatingNow(line, at: now)
    let canAdjustHeadway = !line.hasRuns
    let targetHeadway: Int64 = if canAdjustHeadway {
        line.targetHeadways.peak
            ?? line.targetHeadways.offPeak
            ?? line.targetHeadways.low
            ?? w.lineHeadway(line.id, at: w.serviceLevel(of: line.id, at: now) ?? .peak)
            ?? -1
    } else {
        -1
    }
    let template = lineTemplateRollingStock(for: line, in: w)
    let addCost = w.purchaseCost(of: template.type, cars: template.cars).amount
    let canAffordAdd = w.economy.unlimitedFunds || w.economy.balance.amount >= addCost

    let values: [Int64] = [
        isOperating ? 1 : 0,
        canAdjustHeadway ? 1 : 0,
        targetHeadway,
        ServiceLine.minimumHeadwayMinutes,
        60,
        addCost,
        canAffordAdd ? 1 : 0,
        Int64(line.assignedTrains.count),
    ]
    let n = min(Int(outCount), values.count)
    for i in 0..<n { out[i] = values[i] }
    return Int32(n)
}

/// Suspends (`operating == 0`) or resumes (`operating != 0`) service on `lineIndex`
/// using genuine `GameWorld` service window / trains-in-service / run-hours commands.
@c(rg_world_line_set_operating)
public func worldLineSetOperating(
    _ handle: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ operating: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    let idx = Int(lineIndex)
    guard box.world.lines.indices.contains(idx) else { return rgStatusInvalidTarget }

    var draft = box.world
    let line = draft.lines[idx]
    let wantOpen = operating != 0
    box.pruneSuspendedLineSnapshots()

    do {
        if line.hasRuns {
            if wantOpen {
                let saved = box.suspendedLineSnapshots.removeValue(forKey: line.id)
                try draft.setLineServiceWindow(line.id, to: saved?.window ?? .allDay)
                try draft.setLineRunHours(line.id, to: saved?.runHours)
            } else {
                if box.suspendedLineSnapshots[line.id] == nil {
                    box.suspendedLineSnapshots[line.id] = SuspendedLineSnapshot(
                        window: line.window,
                        trainsInService: line.trainsInService,
                        targetHeadways: line.targetHeadways,
                        runHours: line.runHours
                    )
                }
                // Close the service window away from current clock and narrow runHours to the
                // single run farthest from now so no runs dispatch during current operations.
                let nowMin = draft.clock.now.minuteOfDay
                let awayOpen = (nowMin + 720) % 1440
                try draft.setLineServiceWindow(line.id, to: .hours(open: awayOpen, close: awayOpen + 1))
                let nowSec = Int64(nowMin) * GameTime.secondsPerMinute
                if let farthest = line.runs
                    .compactMap({ $0.times.first?.departure })
                    .max(by: { abs($0 - nowSec) < abs($1 - nowSec) }) {
                    try draft.setLineRunHours(line.id, to: LineRunHours(first: farthest, last: farthest))
                }
            }
        } else {
            if wantOpen {
                let saved = box.suspendedLineSnapshots.removeValue(forKey: line.id)
                let fallbackCount = max(1, line.assignedTrains.count)
                let restoredWindow: ServiceWindow = if let w = saved?.window, w.contains(minuteOfDay: draft.clock.now.minuteOfDay) {
                    w
                } else {
                    .allDay
                }
                let restoredTrains = saved?.trainsInService ?? TrainsInService(
                    peak: fallbackCount,
                    offPeak: fallbackCount,
                    low: max(1, (fallbackCount + 1) / 2)
                )
                let savedHeadways = saved?.targetHeadways ?? TargetHeadways.none
                let finalTrains = (restoredTrains == TrainsInService.none && savedHeadways == TargetHeadways.none)
                    ? TrainsInService(peak: fallbackCount, offPeak: fallbackCount, low: max(1, (fallbackCount + 1) / 2))
                    : restoredTrains
                try draft.setLineServiceWindow(line.id, to: restoredWindow)
                try draft.setLineTrainsInService(line.id, to: finalTrains)
                if savedHeadways != TargetHeadways.none {
                    try draft.setLineTargetHeadways(line.id, to: savedHeadways)
                }
            } else {
                if box.suspendedLineSnapshots[line.id] == nil && isLineOperatingNow(line, at: draft.clock.now) {
                    box.suspendedLineSnapshots[line.id] = SuspendedLineSnapshot(
                        window: line.window,
                        trainsInService: line.trainsInService,
                        targetHeadways: line.targetHeadways,
                        runHours: line.runHours
                    )
                }
                try draft.setLineTargetHeadways(line.id, to: .none)
                try draft.setLineTrainsInService(line.id, to: .none)
            }
        }
        box.world = draft
        box.cachedLineHeadway.removeValue(forKey: line.id.rawValue)
        box.invalidateSaveCache()
        return rgStatusOk
    } catch {
        return rgStatusFailed
    }
}

/// Purchases a matching consist, places it on a free platform or depot of `lineIndex`,
/// enables performance movement, and assigns it to the line atomically.
@c(rg_world_line_add_train)
public func worldLineAddTrain(
    _ handle: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ outCostCents: UnsafeMutablePointer<Int64>?
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    let idx = Int(lineIndex)
    guard box.world.lines.indices.contains(idx) else { return rgStatusInvalidTarget }

    var draft = box.world
    let line = draft.lines[idx]
    let template = lineTemplateRollingStock(for: line, in: draft)
    let beforeBalance = draft.economy.balance.amount

    do {
        let number = line.assignedTrains.count + 1
        let name = "\(line.name) #\(number)"
        let train: Train
        if let type = template.type {
            train = try draft.purchaseTrain(named: name, as: type)
        } else {
            train = try draft.purchaseTrain(named: name)
        }
        if template.cars > 1 {
            try draft.setTrainCars(train.id, to: template.cars)
        }

        // Prefer first stop, then depots, then remaining stops so train dispatches promptly.
        var candidateStations: [StationID] = []
        if let first = line.stops.first { candidateStations.append(first) }
        candidateStations.append(contentsOf: line.depots)
        for st in line.stops.dropFirst() { candidateStations.append(st) }

        guard placeAndEnableTrain(train.id, onStations: candidateStations, preferSecondPlatform: true, in: &draft) else {
            return rgStatusFailed
        }
        try draft.assignTrain(train.id, to: line.id)

        if !line.hasRuns && isLineOperatingNow(line, at: draft.clock.now) {
            let newCount = draft.lines[idx].trains.count
            let cur = draft.lines[idx].trainsInService
            let bumped = TrainsInService(
                peak: max(cur.peak, newCount),
                offPeak: max(cur.offPeak, newCount),
                low: max(cur.low, max(1, (newCount + 1) / 2))
            )
            try draft.setLineTrainsInService(line.id, to: bumped)
        }

        let spent = max(0, beforeBalance - draft.economy.balance.amount)
        box.world = draft
        box.cachedLineHeadway.removeValue(forKey: line.id.rawValue)
        box.invalidateSaveCache()
        outCostCents?.pointee = spent
        return rgStatusOk
    } catch let err {
        if case .insufficientFunds = err {
            return rgStatusInsufficientFunds
        }
        return rgStatusFailed
    }
}

/// Unassigns, safely removes from track, and sells one train assigned to `lineIndex`
/// (preferring an idle consist), refunding its 70% book value in management mode.
@c(rg_world_line_remove_train)
public func worldLineRemoveTrain(
    _ handle: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ outRefundCents: UnsafeMutablePointer<Int64>?
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    let idx = Int(lineIndex)
    guard box.world.lines.indices.contains(idx) else { return rgStatusInvalidTarget }

    var draft = box.world
    let line = draft.lines[idx]
    guard !line.assignedTrains.isEmpty else { return rgStatusInvalidTarget }

    // Prefer an idle waiting train, then a deadheading train, else the newest assigned train.
    let chosenID = line.assignedTrains.last(where: { draft.train(id: $0)?.execution == nil })
        ?? line.assignedTrains.last(where: { draft.train(id: $0)?.isDeadheading == true })
        ?? line.assignedTrains.last!

    let beforeBalance = draft.economy.balance.amount
    do {
        try draft.unassignTrain(chosenID)
        if draft.train(id: chosenID)?.execution != nil {
            try draft.stopTrainService(chosenID)
        }
        if draft.train(id: chosenID)?.position != nil {
            try draft.unplaceTrain(chosenID)
        }
        try draft.sellTrain(chosenID)

        if !line.hasRuns {
            let remaining = draft.lines[idx].trains.count
            let cur = draft.lines[idx].trainsInService
            if cur != .none {
                let capped = TrainsInService(
                    peak: min(cur.peak, remaining),
                    offPeak: min(cur.offPeak, remaining),
                    low: min(cur.low, remaining)
                )
                try draft.setLineTrainsInService(line.id, to: capped)
            }
        }

        let refund = max(0, draft.economy.balance.amount - beforeBalance)
        box.world = draft
        box.cachedLineHeadway.removeValue(forKey: line.id.rawValue)
        box.invalidateSaveCache()
        outRefundCents?.pointee = refund
        return rgStatusOk
    } catch {
        return rgStatusFailed
    }
}

/// Sets the target headway (in minutes, `2...60`) of a headway-based line.
/// Returns `rgStatusLocked` (5) for real-timetable lines (`hasRuns == true`).
@c(rg_world_line_set_headway)
public func worldLineSetHeadway(
    _ handle: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ headwayMinutes: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgStatusInvalidTarget }
    let idx = Int(lineIndex)
    guard box.world.lines.indices.contains(idx) else { return rgStatusInvalidTarget }
    let line = box.world.lines[idx]
    if line.hasRuns { return rgStatusLocked }
    let minutes = Int64(headwayMinutes)
    guard minutes >= ServiceLine.minimumHeadwayMinutes && minutes <= 60 else {
        return rgStatusInvalidTarget
    }

    var draft = box.world
    do {
        let targets = TargetHeadways(
            peak: minutes,
            offPeak: minutes,
            low: min(60, minutes + 2)
        )
        try draft.setLineTargetHeadways(line.id, to: targets)
        if !draft.lines[idx].window.contains(minuteOfDay: draft.clock.now.minuteOfDay) {
            try draft.setLineServiceWindow(line.id, to: .allDay)
        }
        box.world = draft
        // Decision 1283: a new headway runs the line again, so what it ran
        // before a pause is no longer what it resumes to; a later pause
        // keeps the new service instead.
        box.suspendedLineSnapshots.removeValue(forKey: line.id)
        box.cachedLineHeadway.removeValue(forKey: line.id.rawValue)
        box.invalidateSaveCache()
        return rgStatusOk
    } catch {
        return rgStatusFailed
    }
}
