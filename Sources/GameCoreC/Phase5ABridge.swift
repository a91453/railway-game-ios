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

// Decision 1283 (ANDROID-PHASE5A-BRIDGE): what the Android app needs before
// its 3D map follows a train and opens maps outside Taiwan.
//
// 1. A paused line's earlier service (decision 1253's
//    `SuspendedLineSnapshot`) is the bridge's own, not the world's, so a
//    save lost it. It now goes into a small file written beside the save
//    (the paused lines' file), named by the save's fingerprint: read back
//    only beside the very save it was written with, so a file left from
//    another save is never applied. GameCore and `SavedGame` do not change.
// 2. Read-only questions for one train (where it is in the 3D scene, which
//    way it faces, how fast it runs, the station it is at or left and the
//    one it runs to) and for the world's region and its border portals.

// MARK: - Save fingerprint

/// The fingerprint of save bytes: their 64-bit FNV-1a hash in sixteen
/// lowercase hex digits, a colon and their length. Only says whether two
/// saves are the same bytes; it is no protection against tampering.
func saveFingerprint(_ data: Data) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in data {
        hash ^= UInt64(byte)
        hash = hash &* 0x0000_0100_0000_01b3
    }
    var digits = String(hash, radix: 16)
    while digits.count < 16 { digits = "0" + digits }
    return "\(digits):\(data.count)"
}

// MARK: - Paused lines' file

/// The paused lines' file: each paused line's service before the pause,
/// and the fingerprint of the save it belongs beside.
struct SuspendedLinesFile: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let line: Int
        let window: ServiceWindow
        let trainsInService: TrainsInService
        let targetHeadways: TargetHeadways
        let runHours: LineRunHours?
    }

    /// The file's format; 1 is the only one.
    let format: Int
    /// ``saveFingerprint(_:)`` of the save it was written with.
    let save: String
    /// By line number, each line once.
    let lines: [Entry]

    static let currentFormat = 1
}

/// Statuses of ``rg_world_suspended_import``.
public let rgSuspendedUnreadable: Int32 = -1
public let rgSuspendedOtherSave: Int32 = -2

extension WorldBox {
    /// Drops what it keeps for lines the world no longer has.
    func pruneSuspendedLineSnapshots() {
        let lines = Set(world.lines.map(\.id))
        suspendedLineSnapshots = suspendedLineSnapshots.filter { lines.contains($0.key) }
    }

    /// Whether `snapshot` could be given back to `line` now: GameCore
    /// itself checks every value on a copy of the world.
    func canRestore(_ snapshot: SuspendedLineSnapshot, to line: ServiceLine) -> Bool {
        var trial = world
        do {
            try trial.setLineServiceWindow(line.id, to: snapshot.window)
            if line.hasRuns {
                try trial.setLineRunHours(line.id, to: snapshot.runHours)
            } else {
                try trial.setLineTrainsInService(line.id, to: snapshot.trainsInService)
                if snapshot.targetHeadways != .none {
                    try trial.setLineTargetHeadways(line.id, to: snapshot.targetHeadways)
                }
            }
            return true
        } catch {
            return false
        }
    }
}

/// Writes the paused lines' file of the world as it would be saved now
/// (``rg_world_save``'s bytes), as JSON: pass `out == NULL` first for its
/// length, then a buffer at least that long. Lines the world no longer has
/// are left out (and forgotten). 0 when there is no world, no paused lines
/// (decision 1296), or a world that cannot be saved. Call it right after
/// ``rg_world_save``, before the world changes: it names that save.
@c(rg_world_suspended_export)
public func worldSuspendedExport(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<UInt8>?,
    _ capacity: Int64
) -> Int64 {
    guard let box = WorldBox.from(handle) else { return 0 }
    box.pruneSuspendedLineSnapshots()
    guard !box.suspendedLineSnapshots.isEmpty, let save = box.saveData() else { return 0 }
    let entries = box.suspendedLineSnapshots
        .sorted { $0.key.rawValue < $1.key.rawValue }
        .map { id, snapshot in
            SuspendedLinesFile.Entry(
                line: id.rawValue,
                window: snapshot.window,
                trainsInService: snapshot.trainsInService,
                targetHeadways: snapshot.targetHeadways,
                runHours: snapshot.runHours
            )
        }
    let file = SuspendedLinesFile(format: SuspendedLinesFile.currentFormat, save: saveFingerprint(save), lines: entries)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(file) else { return 0 }
    let count = Int64(data.count)
    guard let out, capacity >= count else { return count }
    data.withUnsafeBytes { raw in
        if let base = raw.baseAddress {
            out.initialize(from: base.assumingMemoryBound(to: UInt8.self), count: data.count)
        }
    }
    return count
}

/// Reads a paused lines' file into a world read with ``rg_world_load``:
/// each paused line resumes (``rg_world_line_set_operating``) to the
/// service it ran before its pause. Gives how many lines it holds now
/// (0 or more), ``rgSuspendedUnreadable`` (-1) for a file that is not one
/// or holds a value GameCore refuses, ``rgSuspendedOtherSave`` (-2) for a
/// file written beside another save (or a world not read from a save, or
/// mutated since it was loaded, decision 1296).
/// All or nothing: on a negative answer the world keeps what it had. A
/// line the world does not have is skipped.
@c(rg_world_suspended_import)
public func worldSuspendedImport(
    _ handle: UnsafeMutableRawPointer?,
    _ json: UnsafePointer<UInt8>?,
    _ length: Int64
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return rgSuspendedUnreadable }
    guard let json, length > 0,
          let file = try? JSONDecoder().decode(SuspendedLinesFile.self, from: Data(bytes: json, count: Int(length))),
          file.format == SuspendedLinesFile.currentFormat
    else { return rgSuspendedUnreadable }
    guard let fingerprint = box.loadedSaveFingerprint, file.save == fingerprint else { return rgSuspendedOtherSave }
    var restored: [LineID: SuspendedLineSnapshot] = [:]
    for entry in file.lines {
        let id = LineID(rawValue: entry.line)
        guard restored[id] == nil else { return rgSuspendedUnreadable }
        guard let line = box.world.line(id: id) else { continue }
        let snapshot = SuspendedLineSnapshot(
            window: entry.window,
            trainsInService: entry.trainsInService,
            targetHeadways: entry.targetHeadways,
            runHours: entry.runHours
        )
        guard box.canRestore(snapshot, to: line) else { return rgSuspendedUnreadable }
        restored[id] = snapshot
    }
    box.suspendedLineSnapshots = restored
    return Int32(restored.count)
}

/// How many lines the world keeps an earlier service for: those paused and
/// not yet resumed.
@c(rg_world_suspended_count)
public func worldSuspendedCount(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    box.pruneSuspendedLineSnapshots()
    return Int32(box.suspendedLineSnapshots.count)
}

/// 1 when the line at `lineIndex` keeps an earlier service (it is paused
/// and resumes to it), 0 otherwise.
@c(rg_world_line_suspended)
public func worldLineSuspended(_ handle: UnsafeMutableRawPointer?, _ lineIndex: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), box.world.lines.indices.contains(Int(lineIndex)) else { return 0 }
    return box.suspendedLineSnapshots[box.world.lines[Int(lineIndex)].id] == nil ? 0 : 1
}

// MARK: - Following a train

/// How many doubles ``rg_world_train_follow`` writes for any train.
public let trainFollowStride = 16
/// How many it writes for the followed train, whose turnouts it counts
/// (decision 1980).
public let trainFollowCountedStride = 17

/// Decision 1980: how many turnouts the followed train has crossed since it
/// was first looked at, by the rule of GamePresentation's
/// `RailEventDetector` (this target has GameCore only; `GameCoreCTests`
/// holds the two equal): when the train is on another edge than at the last
/// look, the node it left the earlier edge by is a turnout if three edges or
/// more end there, or a train may leave it by more than one. One look counts
/// one at most, however many edges the train ran over since the last.
struct FollowedTurnoutCounter {
    private var train: TrainID?
    private var last: TrackTraversal?
    private(set) var crossed: Int32 = 0

    /// Looks at `train`, now on `traversal`, and gives its count. The first
    /// look at a train, or at another than the last, starts at 0.
    mutating func look(at train: TrainID, on traversal: TrackTraversal, in network: RailwayNetwork) -> Int32 {
        if self.train != train {
            self = FollowedTurnoutCounter()
            self.train = train
        } else if let last, last.edge != traversal.edge, let left = network.edge(last.edge),
                  let node = network.node(left.end(of: last.direction)), Self.isTurnout(node), crossed < .max {
            crossed += 1
        }
        last = traversal
        return crossed
    }

    static func isTurnout(_ node: TrackNode) -> Bool {
        node.ends.count >= 3 || node.ends.contains { $0.exits.count >= 2 }
    }
}

/// A train's speed in km/h: GamePresentation's `trainSpeedKMH(of:)` again
/// (this target has GameCore only; `GameCoreCTests` holds the two equal).
/// From the running curve of the run it is on, over the second round now;
/// a waiting, held or unplaced train is at rest; a train with no service
/// runs at its movement's rate.
func trainSpeedKMH(_ train: Train, in world: GameWorld) -> Double {
    guard train.movement.rate > 0,
          case .onEdge(let traversal, let offset)? = train.position,
          let edge = world.network.edge(traversal.edge) else { return 0 }
    if train.movement.remainingEdges.isEmpty, offset >= (train.movement.end ?? edge.length) { return 0 }
    if let execution = train.execution {
        let now = world.clock.now
        guard case .travellingToStop = execution,
              let run = train.times?.run, now > run.start, now < run.end,
              let curve = world.runCurve(of: run, for: train.performance) else { return 0 }
        let elapsed = (now.seconds - run.start.seconds) * 1000
        let first = max(0, elapsed - 500), last = min(curve.duration, elapsed + 500)
        guard last > first else { return 0 }
        return Double(curve.distance(at: last) - curve.distance(at: first)) * 3600
            / Double(WorldCoordinate.unitsPerMetre * (last - first))
    }
    return Double(train.movement.rate) * 60 / Double(WorldCoordinate.unitsPerMetre * 1000)
}

/// The timetable calls of `train`'s service round where it is: the station
/// it waits at or last left, the one it runs to and when it is due there
/// (game seconds, its lateness counted). Each `nil` when there is none: no
/// service, the first call of a trip that runs once, or past its last.
func trainCalls(_ train: Train, in world: GameWorld) -> (current: StationID?, next: StationID?, due: Int64?) {
    guard let execution = train.execution, train.timetable.indices.contains(execution.stop) else { return (nil, nil, nil) }
    let timetable = train.timetable
    let period = train.timetablePeriod
    let late = max(0, world.lateness(of: train.id) ?? 0)
    func due(_ index: Int, _ cycle: Int64) -> Int64 {
        timetable[index].arrival.seconds &+ (period ?? 0) &* cycle &+ late
    }
    switch execution {
    case .waitingAtStop(let stop, let cycle):
        if stop + 1 < timetable.count {
            return (timetable[stop].station, timetable[stop + 1].station, due(stop + 1, cycle))
        }
        if period != nil {
            return (timetable[stop].station, timetable[0].station, due(0, cycle + 1))
        }
        return (timetable[stop].station, nil, nil)
    case .travellingToStop(let stop, let cycle):
        let before: StationID? = stop > 0 ? timetable[stop - 1].station : (period != nil && cycle > 0 ? timetable.last?.station : nil)
        return (before, timetable[stop].station, due(stop, cycle))
    }
}

/// Writes train `trainID`'s state for a camera that follows it, at most
/// `count` of ``trainFollowCountedStride`` doubles, and gives how many it
/// wrote; 0 for no world, no such train or one off the track. In order:
///
/// 0. its number;
/// 1–3. x (east), y (up), z (south) in scene metres from
///    ``rg_world_scene_origin``, as ``rg_world_trains_3d``;
/// 4. its yaw in radians, as ``rg_world_trains_3d``;
/// 5. the way it faces in degrees clockwise from north, as
///    ``rg_world_trains``;
/// 6. its speed in km/h;
/// 7. its state (``trainState(_:)``);
/// 8. the index of its line (``rg_world_line_info``), -1 for none;
/// 9. the index of the station it waits at or last left
///    (``rg_world_station``), -1 for none;
/// 10. the index of the station it runs to next, -1 for none;
/// 11. when it is due there, in game seconds (``rg_world_seconds``), its
///     lateness counted; -1 for none;
/// 12. how late it runs, in seconds, 0 or more; -1 without a service;
/// 13. its cars; 14. how far apart they stand, in metres;
/// 15. 1 while it waits at a station of its timetable, else 0;
/// 16. how many turnouts it has crossed while followed (decision 1980).
///
/// Only a call with room for the last one follows the train: it counts from
/// 0 when the train is another than in the last such call, and a train that
/// is not there (-1 to stop following) ends the count. A shorter call, for
/// any train, leaves the count alone.
@c(rg_world_train_follow)
public func worldTrainFollow(
    _ handle: UnsafeMutableRawPointer?,
    _ trainID: Int64,
    _ out: UnsafeMutablePointer<Double>?,
    _ count: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let out, count > 0 else { return 0 }
    let counts = Int(count) >= trainFollowCountedStride
    guard let train = box.world.train(id: TrainID(rawValue: Int(trainID))),
          let position = train.position, let location = box.world.location(of: position) else {
        if counts { box.followedTurnouts = FollowedTurnoutCounter() }
        return 0
    }
    let world = box.world
    let upm = Double(WorldCoordinate.unitsPerMetre)
    let calls = trainCalls(train, in: world)
    func stationIndex(_ id: StationID?) -> Double {
        guard let id, let index = world.stations.firstIndex(where: { $0.id == id }) else { return -1 }
        return Double(index)
    }
    let lineIndex = world.assignedLine(of: train.id).flatMap { id in world.lines.firstIndex { $0.id == id } }
    var waiting = 0.0
    if case .waitingAtStop? = train.execution { waiting = 1 }
    var values: [Double] = [
        Double(train.id.rawValue),
        (Double(location.position.x) - box.sceneOrigin.x) / upm,
        Double(Float(Double(location.position.z) / upm) + Scene3DBuilder.railLift),
        (Double(location.position.y) - box.sceneOrigin.y) / upm,
        atan2(Double(location.direction.dy), Double(location.direction.dx)),
        WorldFrame.bearing(of: location.direction),
        trainSpeedKMH(train, in: world),
        trainState(train),
        lineIndex.map(Double.init) ?? -1,
        stationIndex(calls.current),
        stationIndex(calls.next),
        calls.due.map(Double.init) ?? -1,
        train.execution == nil ? -1 : Double(max(0, world.lateness(of: train.id) ?? 0)),
        Double(train.cars),
        Double(train.carPitch) / upm,
        waiting,
    ]
    if counts, case .onEdge(let traversal, _) = position {
        values.append(Double(box.followedTurnouts.look(at: train.id, on: traversal, in: world.network)))
    }
    let written = min(Int(count), values.count)
    for index in 0..<written { out[index] = values[index] }
    return Int32(written)
}

// MARK: - The world's region

/// Which region of the game (``RegionID``) a world's map is, from where it
/// lies on the Earth (``GameWorld/geoAnchor``): the middle of every map of
/// a region lies within the region's box here. GamePresentation knows the
/// region from the map packs, which this target does not read;
/// `GameCoreCTests` holds the two to the same answer for every pack. The
/// regions of Japan with no map yet have no box, and a map elsewhere (or a
/// blank one) has no region.
enum RegionLocator {
    struct Box {
        let region: RegionID
        let south: Int64, north: Int64, west: Int64, east: Int64

        func holds(_ anchor: GeoAnchor) -> Bool {
            (south...north).contains(anchor.latitude) && (west...east).contains(anchor.longitude)
        }
    }

    /// In ten-millionths of a degree, none overlapping another.
    static let boxes: [Box] = [
        // Taiwan with Penghu, Kinmen and Matsu.
        Box(region: .taiwan, south: 215_000_000, north: 266_000_000, west: 1_180_000_000, east: 1_225_000_000),
        Box(region: .hongKong, south: 220_000_000, north: 228_000_000, west: 1_135_000_000, east: 1_146_000_000),
        Box(region: .rovaniemi, south: 650_000_000, north: 680_000_000, west: 230_000_000, east: 300_000_000),
        // Kyushu with Yamaguchi.
        Box(region: .fukuoka, south: 300_000_000, north: 350_000_000, west: 1_280_000_000, east: 1_328_000_000),
        Box(region: .jpKansai, south: 333_000_000, north: 360_000_000, west: 1_340_000_000, east: 1_370_000_000),
    ]

    static func region(of world: GameWorld) -> RegionID? {
        guard let anchor = world.geoAnchor else { return nil }
        return boxes.first { $0.holds(anchor) }?.region
    }
}

/// How many whole numbers ``rg_world_region`` writes.
public let regionInfoStride = 9
/// How many doubles ``rg_world_region_portal`` writes.
public let regionPortalStride = 8

/// Writes the world's region, at most `count` of ``regionInfoStride`` whole
/// numbers, and its name (``RegionID``'s raw value, `taiwan`, `jp-kansai`;
/// empty for none) into `idOut`; gives how many numbers it wrote, 0 for no
/// world. In order: 1 when the region is known, else 0; 1 in Japan; 1
/// open for play; the world's width and height in world units (1/64 m);
/// the map's middle on the Earth in ten-millionths of a degree, latitude
/// then longitude (0 for a blank map); how many border portals the region
/// has (``rg_world_region_portal``); how many regions they reach.
@c(rg_world_region)
public func worldRegion(
    _ handle: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<Int64>?,
    _ count: Int32,
    _ idOut: UnsafeMutablePointer<CChar>?,
    _ idCapacity: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle) else { return 0 }
    let world = box.world
    let region = RegionLocator.region(of: world)
    _ = write(region?.rawValue ?? "", to: idOut, capacity: Int(idCapacity))
    guard let out, count > 0 else { return 0 }
    let values: [Int64] = [
        region == nil ? 0 : 1,
        region?.isJapanRegion == true ? 1 : 0,
        region?.isOpenForGameplay == true ? 1 : 0,
        world.bounds.width,
        world.bounds.height,
        world.geoAnchor?.latitude ?? 0,
        world.geoAnchor?.longitude ?? 0,
        Int64(region.map { BorderPortalCatalog.portals(touching: $0).count } ?? 0),
        Int64(region.map { BorderPortalCatalog.neighbours(of: $0).count } ?? 0),
    ]
    let written = min(Int(count), values.count)
    for index in 0..<written { out[index] = values[index] }
    return Int32(written)
}

/// Writes border portal `index` of the world's region (in
/// ``BorderPortalCatalog/portals(touching:)``'s order), at most `count` of
/// ``regionPortalStride`` doubles, its name into `idOut` and the region it
/// leads to into `toRegionOut`; gives how many doubles it wrote, 0 when
/// there is no such portal (or no region, or a blank map). In order: its
/// latitude and longitude in degrees; x (east) and z (south) in scene
/// metres from ``rg_world_scene_origin``; the way a train leaving the
/// region through it runs, in degrees clockwise from north; the speed it
/// is handed over at, in km/h; 1 when it is in a tunnel; 1 when it lies on
/// the world's map.
@c(rg_world_region_portal)
public func worldRegionPortal(
    _ handle: UnsafeMutableRawPointer?,
    _ index: Int32,
    _ out: UnsafeMutablePointer<Double>?,
    _ count: Int32,
    _ idOut: UnsafeMutablePointer<CChar>?,
    _ idCapacity: Int32,
    _ toRegionOut: UnsafeMutablePointer<CChar>?,
    _ toRegionCapacity: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let frame = box.frame,
          let region = RegionLocator.region(of: box.world) else { return 0 }
    let portals = BorderPortalCatalog.portals(touching: region)
    guard portals.indices.contains(Int(index)) else { return 0 }
    let portal = portals[Int(index)]
    _ = write(portal.id, to: idOut, capacity: Int(idCapacity))
    _ = write(portal.region(across: region)?.rawValue ?? "", to: toRegionOut, capacity: Int(toRegionCapacity))
    guard let out, count > 0 else { return 0 }
    let latitude = Double(portal.position.latitude) / 10_000_000
    let longitude = Double(portal.position.longitude) / 10_000_000
    let point = frame.planPoint(latitude: latitude, longitude: longitude)
    let upm = Double(WorldCoordinate.unitsPerMetre)
    let bounds = box.world.bounds
    let onMap = (0...bounds.width).contains(point.x) && (0...bounds.height).contains(point.y)
    let values: [Double] = [
        latitude,
        longitude,
        (Double(point.x) - box.sceneOrigin.x) / upm,
        (Double(point.y) - box.sceneOrigin.y) / upm,
        Double(portal.heading(leaving: region) ?? portal.headingDegrees),
        Double(portal.handoverSpeedLimitKmh),
        portal.tunnelSectionID == nil ? 0 : 1,
        onMap ? 1 : 0,
    ]
    let written = min(Int(count), values.count)
    for index in 0..<written { out[index] = values[index] }
    return Int32(written)
}
