import GameCore
import Map3DTrackLayout

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

// GameCore's C interface (decision 1117, Android Spike 2): the few functions
// an app that is not written in Swift needs to load a save, let game time
// run and draw the trains over a map. Each is exported with `@c` under the
// name `Sources/GameCoreJNI/include/GameCoreC.h` declares; on Android the
// JNI functions beside that header call them, and Kotlin calls those.
//
// A world is a handle the caller frees. Nothing here locks: one thread at
// a time uses a handle (the Android app keeps its world on one thread).
// Every function takes whole numbers and doubles only, and the buffers are
// the caller's, so a frame's train positions cross without a copy.
//
// Only FoundationEssentials is used (its JSONDecoder), not all of
// Foundation: on Android that leaves out the 44 MB of ICU.

/// A world behind a handle, and how it lies over the Earth.
final class WorldBox {
    struct Scene3DCacheKey: Equatable {
        let centerX: Float
        let centerZ: Float
        let radius: Float
        /// Decision 1366: deterministic signature of active quad-track groups,
        /// member edge topology/splits and covered platforms (`0` on non-quad worlds).
        let quadSignature: UInt64
        /// Decision 2349: what of the lines the track's cant comes from.
        let cantSignature: Map3DTrackCantSignature
    }

    var world: GameWorld
    let frame: WorldFrame?
    let sceneOrigin: (x: Double, y: Double)
    var cachedScene3D: Scene3DMesh?
    var cachedScene3DKey: Scene3DCacheKey?
    /// Decision 2349: how the rails of the last scene mesh lean, for the
    /// trains on them (``rg_world_car_poses_3d_v1``); level before one.
    var drawnTrackCant = Map3DTrackCantField()
    /// Decision 2461: the world's tunnels as drawn, worked out once until its track changes.
    private var cachedTunnels: Scene3DTunnelNetwork?
    /// Decision 2289: the station landmarks the app has stood on the land; the
    /// drawing's own, never saved.
    var stationLandmarks: [StationLandmarkSite] = []
    var cachedLineHeadway: [Int: (level: ServiceLevel?, assignedCount: Int, minutes: Int64?)] = [:]
    var cachedStationSceneXYZ: [Float]?
    var cachedSaveData: Data?
    var cachedCatalogQuotes: [String: CatalogLineQuote] = [:]
    /// What each line the player paused ran before (decision 1253), kept
    /// until it runs again. Decision 1283: written beside a save
    /// (``rg_world_suspended_export``) and read back with it
    /// (``rg_world_suspended_import``), so a reloaded line resumes as it ran.
    var suspendedLineSnapshots: [LineID: SuspendedLineSnapshot] = [:]
    /// Decision 1283 / 1296: the fingerprint of the save bytes this world was
    /// read from (``saveFingerprint(_:)``), `nil` for a world made here or
    /// mutated since it was loaded; a paused lines' file is read only beside
    /// the unmutated save it was written with.
    var loadedSaveFingerprint: String?
    /// Decision 1980: how many turnouts the followed train has crossed; the
    /// bridge's own, never saved.
    var followedTurnouts = FollowedTurnoutCounter()
    /// Decision 2451: the track of the run last taken over by hand, for
    /// ``rg_manual_drive_clear_end``; the bridge's own, never saved.
    var drivenRunTrack: DrivenRunTrack?

    init(world: GameWorld) {
        self.world = world
        frame = WorldFrame(world: world)
        sceneOrigin = Scene3DBuilder.sceneOrigin(of: world)
    }

    func invalidateSaveCache() {
        cachedSaveData = nil
        loadedSaveFingerprint = nil
    }

    /// The world as a `SavedGame` JSON, encoded once until the world
    /// changes (``invalidateSaveCache()``): what ``rg_world_save`` copies
    /// out and decision 1283's paused lines' file names by its
    /// fingerprint. `nil` when it cannot be encoded.
    func saveData() -> Data? {
        if let cachedSaveData { return cachedSaveData }
        guard let encoded = try? JSONEncoder().encode(SavedGame(world: world)) else { return nil }
        cachedSaveData = encoded
        return encoded
    }

    var tunnels: Scene3DTunnelNetwork {
        if let cachedTunnels { return cachedTunnels }
        let made = Scene3DTunnelNetwork(world: world)
        cachedTunnels = made
        return made
    }

    func invalidateGeometryAndTelemetryCaches() {
        cachedTunnels = nil
        cachedScene3D = nil
        cachedScene3DKey = nil
        cachedStationSceneXYZ = nil
        cachedLineHeadway.removeAll(keepingCapacity: true)
        cachedCatalogQuotes.removeAll(keepingCapacity: true)
        invalidateSaveCache()
    }

    static func from(_ handle: UnsafeMutableRawPointer?) -> WorldBox? {
        handle.map { Unmanaged<WorldBox>.fromOpaque($0).takeUnretainedValue() }
    }
}

/// A train's state for ``rg_world_trains``: 1 when its service is on its
/// way to a stop (0 when it waits at one, or has no service), plus 2 when
/// it runs empty.
public func trainState(_ train: Train) -> Double {
    var state = 0.0
    if case .travellingToStop? = train.execution { state += 1 }
    if train.isDeadheading { state += 2 }
    return state
}

/// How many doubles ``rg_world_trains`` writes for a train.
public let trainStride = 5

/// Copies `text` into `buffer` as UTF-8 with a closing zero, cut to the
/// whole characters that fit. The bytes written, without the zero.
func write(_ text: String, to buffer: UnsafeMutablePointer<CChar>?, capacity: Int) -> Int {
    guard let buffer, capacity > 0 else { return 0 }
    var written = 0
    for scalar in text.unicodeScalars {
        guard written + UTF8.width(scalar) < capacity else { break }
        UTF8.encode(scalar) { byte in
            buffer[written] = CChar(bitPattern: byte)
            written += 1
        }
    }
    buffer[written] = 0
    return written
}

/// Reads a save file (`SavedGame` in JSON, any version this build reads)
/// and gives its world's handle, or `nil` with the reason in `error`.
@c(rg_world_load)
public func worldLoad(
    _ json: UnsafePointer<UInt8>?, _ length: Int64, _ error: UnsafeMutablePointer<CChar>?, _ errorCapacity: Int64
) -> UnsafeMutableRawPointer? {
    guard let json, length > 0 else {
        _ = write("an empty save", to: error, capacity: Int(errorCapacity))
        return nil
    }
    do {
        let data = Data(bytes: json, count: Int(length))
        let saved = try JSONDecoder().decode(SavedGame.self, from: data)
        let box = WorldBox(world: saved.world)
        box.loadedSaveFingerprint = saveFingerprint(data)
        return Unmanaged.passRetained(box).toOpaque()
    } catch let reason {
        _ = write("\(reason)", to: error, capacity: Int(errorCapacity))
        return nil
    }
}

/// Frees a world. The handle is not used again.
@c(rg_world_free)
public func worldFree(_ handle: UnsafeMutableRawPointer?) {
    guard let handle else { return }
    Unmanaged<WorldBox>.fromOpaque(handle).release()
}

/// Sets how much game time a tick is, in tenths of a second: one of
/// `GameSpeed`'s (0 pauses; 1, 10, 60, 600, 1200, 6000). 1 when set, 0 for
/// any other number.
@c(rg_world_set_speed)
public func worldSetSpeed(_ handle: UnsafeMutableRawPointer?, _ tenthsPerTick: Int32) -> Int32 {
    guard let box = WorldBox.from(handle),
          let speed = GameSpeed.allCases.first(where: { $0.tenthsPerTick == Int64(tenthsPerTick) }) else { return 0 }
    box.world.setSpeed(speed)
    box.invalidateSaveCache()
    return 1
}

/// Lets `ticks` ticks of game time run (a tick is a tenth of a second of
/// the player's time). 1 when it ran, 0 when it could not (the world is
/// left as it was).
@c(rg_world_advance)
public func worldAdvance(_ handle: UnsafeMutableRawPointer?, _ ticks: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), ticks >= 0 else { return 0 }
    do {
        try box.world.advance(ticks: Int(ticks))
        box.invalidateSaveCache()
        return 1
    } catch {
        return 0
    }
}

/// The game's time, in seconds since its first midnight.
@c(rg_world_seconds)
public func worldSeconds(_ handle: UnsafeMutableRawPointer?) -> Int64 {
    WorldBox.from(handle)?.world.clock.now.seconds ?? 0
}

/// The middle of the map on the Earth, in degrees. 0 for a blank map (no
/// place on the Earth), and nothing is written.
@c(rg_world_anchor)
public func worldAnchor(
    _ handle: UnsafeMutableRawPointer?, _ longitude: UnsafeMutablePointer<Double>?, _ latitude: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let frame = WorldBox.from(handle)?.frame else { return 0 }
    longitude?.pointee = frame.anchorLongitude
    latitude?.pointee = frame.anchorLatitude
    return 1
}

/// Writes every train that is on the track, in the world's order, five
/// doubles each: its number, longitude, latitude, the way it faces in
/// degrees clockwise from north, and its state (``trainState(_:)``). Writes at most `capacity` trains and gives how
/// many there are; 0 for a blank map.
@c(rg_world_trains)
public func worldTrains(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<Double>?, _ capacity: Int32) -> Int32 {
    guard let box = WorldBox.from(handle), let frame = box.frame else { return 0 }
    var count = 0
    for train in box.world.trains {
        guard let position = train.position, let location = box.world.location(of: position) else { continue }
        if let out, count < Int(capacity) {
            let place = frame.coordinate(of: location.position)
            let at = out + count * trainStride
            at[0] = Double(train.id.rawValue)
            at[1] = place.longitude
            at[2] = place.latitude
            at[3] = WorldFrame.bearing(of: location.direction)
            at[4] = trainState(train)
        }
        count += 1
    }
    return Int32(count)
}

/// Writes the centre line of every piece of track: for each, how many
/// points it has, then each point's longitude and latitude. Gives how many
/// doubles that is in all; nothing is written unless `capacity` holds them
/// all (ask with no buffer first).
@c(rg_world_tracks)
public func worldTracks(_ handle: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<Double>?, _ capacity: Int64) -> Int64 {
    guard let box = WorldBox.from(handle), let frame = box.frame else { return 0 }
    let lines = box.world.network.edges.compactMap { box.world.trackGeometry(of: $0.id)?.points }
    let needed = lines.reduce(0) { $0 + 1 + 2 * $1.count }
    guard let out, Int64(needed) <= capacity else { return Int64(needed) }
    var index = 0
    for points in lines {
        out[index] = Double(points.count)
        index += 1
        for point in points {
            let place = frame.coordinate(of: point)
            out[index] = place.longitude
            out[index + 1] = place.latitude
            index += 2
        }
    }
    return Int64(needed)
}

/// How many stations the world has (depots among them).
@c(rg_world_station_count)
public func worldStationCount(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    Int32(WorldBox.from(handle)?.world.stations.count ?? 0)
}

/// Station `index`'s place and name (UTF-8, closed with a zero, cut to
/// `capacity`). 1 for a station, 2 for a depot, 0 when there is none at
/// `index` or the map is blank.
@c(rg_world_station)
public func worldStation(
    _ handle: UnsafeMutableRawPointer?, _ index: Int32, _ longitude: UnsafeMutablePointer<Double>?,
    _ latitude: UnsafeMutablePointer<Double>?, _ name: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), let frame = box.frame, box.world.stations.indices.contains(Int(index)) else { return 0 }
    let station = box.world.stations[Int(index)]
    let place = frame.coordinate(of: WorldCoordinate(x: station.point.x, y: station.point.y))
    longitude?.pointee = place.longitude
    latitude?.pointee = place.latitude
    _ = write(station.name, to: name, capacity: Int(capacity))
    return station.isDepot ? 2 : 1
}
