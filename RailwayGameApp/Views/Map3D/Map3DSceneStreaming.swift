import Foundation
import GameCore
import GamePresentation
import Map3DMeshData
import MetalKit
import os
import UIKit

/// Decision 546: the 3D map's train models (``Map3DView/makeModels()``), made
/// once, off the main thread: ahead, a while after a game opens (when 3D
/// is on and the device keeps a scene built, decision 460) or when a pinch
/// rests near the 3D map, or when the 3D map opens, which shows its scene
/// before them. Always at a low priority (`.utility`, a UI test's warm-up
/// too), never raised: they are made on every core at once
/// (``Map3DModelPack``, ``Map3DTrainOcclusion``), and made at the 3D map's
/// priority the Simulator's main thread stood still for 61 s (#1693). So
/// whoever waits for them waits on a continuation, which raises nothing,
/// not on the task's value, which would raise it to the waiter's priority.
///
/// Decision 608: then put on the GPU, on another task of the same low
/// priority, the first time a 3D map or the train showcase asks for them
/// (``make(priority:)``): the vertices go to the GPU once, off the main
/// thread, and the CPU keeps only their names, vertex counts, bounds,
/// lamps, signs and glass (``Map3DUploadedModels``), held for the app's
/// life and shared by the 3D map and the train showcase. Not when they
/// are made ahead (``start(priority:)``, ``makePack(priority:)``): made
/// over the 2D map with their buffers, the Simulator dropped a UI test's
/// pinch on the 2D map that came two seconds later (#1876's runs
/// 42125321805 and 42140345310, main's 42140330949 green), so over the 2D
/// map they stayed what they were before decision 608.
///
/// Decision 1678: since decision 750 "on the GPU" puts nothing there (each
/// model's buffer is made the first time it is drawn): it writes the
/// vertices to a mapped file and lets go of them. So it now follows the
/// making at once, wherever they were made: made ahead over the 2D map
/// and never asked for by a 3D map, the vertices (some 290 MB) stood in
/// memory for the whole session. And a launch after a build's first makes
/// no vertices at all: it maps the files that launch wrote, from the
/// manifest kept beside them (``Map3DModelManifest``).
@MainActor
final class Map3DTrainModels {
    static let shared = Map3DTrainModels()
    private var started = false
    private var made = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var uploading = false
    private var uploadedOrFailed = false
    private var waitingForUpload: [CheckedContinuation<Void, Never>] = []
    /// Decision 608: the models on the GPU, once uploaded (`nil` before, or
    /// where the device has no Metal or no memory for them).
    private(set) var uploaded: Map3DUploadedModels?

    /// Starts making them, unless made or under way.
    func start(priority: TaskPriority = .utility) {
        guard !started else { return }
        started = true
        Task.detached(priority: priority) {
            // Decision 1678: an earlier launch's files, if this build's.
            if let restored = Map3DUploadedModels.restored() {
                await Map3DTrainModels.shared.finished(restored: restored)
                return
            }
            // Decision 1766: else made a few groups at a time, each
            // written to the files and let go of before the next, so the
            // pack's vertices are never all in memory at once.
            if let batched = Map3DUploadedModels.madeInBatches() {
                await Map3DTrainModels.shared.finished(restored: batched)
                return
            }
            // Where the files cannot be written: made whole, as before.
            let pack = Map3DView.makeModels()
            await Map3DTrainModels.shared.finished(pack, priority: priority)
        }
    }

    /// Once they are made, starting them if nothing has; not yet on the GPU.
    func makePack(priority: TaskPriority = .utility) async {
        start(priority: priority)
        guard !made else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Once they are made and on the GPU (``uploaded``).
    func make(priority: TaskPriority = .utility) async {
        await makePack(priority: priority)
        // Decision 1678: ``finished(_:priority:)`` started it already.
        guard !uploadedOrFailed else { return }
        await withCheckedContinuation { waitingForUpload.append($0) }
    }

    /// Decision 1678: made, and at once readied off the main thread
    /// (``Map3DUploadedModels/make(from:)``: the vertices written to the
    /// mapped file and let go of), whether or not a 3D map has asked.
    private func finished(_ pack: Map3DModelPack?, priority: TaskPriority) {
        made = true
        let woken = waiting
        waiting = []
        for continuation in woken { continuation.resume() }
        guard !uploading, !uploadedOrFailed else { return }
        uploading = true
        // The task holds the vertices' last reference, so they are let go
        // of there, not on the main thread; MEM3D: one model at a time
        // where the file cannot be written.
        let handed = Map3DUploadedModels.Handed(pack)
        Task.detached(priority: priority) {
            let uploaded = Map3DUploadedModels.make(from: handed)
            await Map3DTrainModels.shared.finishedUpload(uploaded)
        }
    }

    /// Decision 1678: mapped from an earlier launch's files; no vertices
    /// were made, so there is nothing to ready. Decision 1766: or made in
    /// batches and written to the files as they were made, likewise
    /// with nothing left to ready.
    private func finished(restored: Map3DUploadedModels) {
        made = true
        let woken = waiting
        waiting = []
        for continuation in woken { continuation.resume() }
        finishedUpload(restored)
    }

    private func finishedUpload(_ uploaded: Map3DUploadedModels?) {
        UITestTrace.action("map3D.models uploaded: \(uploaded.map { "\($0.buffers.count) buffers" } ?? "none")")
        self.uploaded = uploaded
        uploadedOrFailed = true
        let woken = waitingForUpload
        waitingForUpload = []
        for continuation in woken { continuation.resume() }
    }

    /// How long after a game opens they are made ahead: past its first
    /// moves, which the cores are left to.
    static let aheadAfter: Duration = .seconds(8)
}

/// Decision 608: the 3D map's train and street models on the GPU, one
/// buffer each, made once off the main thread and never changed, so any
/// thread may read them; the CPU keeps the pack without its vertices
/// (names, vertex counts, bounds, lamps) and the glass
/// the transparent-glass pass sorts each frame, taken before the
/// vertices are let go of.
/// Decision 750: each model's buffer made the first time it is drawn
/// (``Map3DModelBuffers``), so only the models a game draws are on the GPU.
final class Map3DUploadedModels: @unchecked Sendable {
    let pack: Map3DModelPack
    let buffers: Map3DModelBuffers
    let glass: Map3DTransparentGlass.Cache
    /// Decision 617: every model's glow spots, and a buffer of them
    /// (`nil` when no model glows).
    let glows: Map3DGlow.Table
    let glowBuffer: MTLBuffer?
    /// Decision 1217 (PR 2B): models verified as closed outward CCW solids,
    /// safe for GPU `.back` face culling.
    let closedCCWModels: Set<Int>

    private init(pack: Map3DModelPack, buffers: Map3DModelBuffers, glass: Map3DTransparentGlass.Cache,
                 glows: Map3DGlow.Table, glowBuffer: MTLBuffer?, closedCCWModels: Set<Int>) {
        self.pack = pack
        self.buffers = buffers
        self.glass = glass
        self.glows = glows
        self.glowBuffer = glowBuffer
        self.closedCCWModels = closedCCWModels
    }

    /// MEM3D (2026-11-14): the pack handed to ``make(from:)``, which takes
    /// it out, so the caller's task holds no reference to its vertices.
    final class Handed: @unchecked Sendable {
        private var pack: Map3DModelPack?
        init(_ pack: Map3DModelPack?) { self.pack = pack }
        func take() -> Map3DModelPack? {
            defer { pack = nil }
            return pack
        }
    }

    /// Readies the vertices of `handed`'s pack (``Map3DView/makeModels()``)
    /// for the system's Metal device (the one every 3D view draws with),
    /// letting go of them on the CPU: ``Map3DModelPack/standard``'s, which
    /// it was made from, first. Decision 750: written to a mapped file
    /// (``Map3DModelVertexFile``), each model put on the GPU the first
    /// time it is drawn; where the file cannot be written, every model on
    /// the GPU now, one at a time, as MEM3D did. Slow: never on the main
    /// thread.
    static func make(from handed: Handed) -> Map3DUploadedModels? {
        guard var full = handed.take() else { return nil }
        // `full` holds the vertices now; the standard pack's copy of them
        // goes, so each model's are let go of with `full`'s.
        Map3DModelPack.letGoOfStandardVertices()
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        // What is read from the vertices, before they go.
        let glass = Map3DTransparentGlass.Cache(models: full.models)
        let glows = Map3DGlow.Table(models: full.models)
        let closedCCWModels = Map3DClosedMeshAudit.closedCCWModelIndices(in: full.models)
        let glowBuffer = glows.floats.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
        let buffers: Map3DModelBuffers
        // Decision 1063: kept in the caches (the system may clear them), so
        // only the first launch of a version writes it.
        let caches = Self.caches
        let doors = full.mapDoorVertices(in: caches)
        var keptFile: Map3DModelVertexFile?
        if let file = Map3DModelVertexFile.kept(full, in: caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)) {
            buffers = Map3DModelBuffers(device: device, file: file, doors: doors)
            keptFile = file
        } else {
            var made: [MTLBuffer] = []
            made.reserveCapacity(full.models.count)
            for index in full.models.indices {
                let packed = Map3DPackedVertex.pack(full.models[index].vertices)
                guard let buffer = packed.withUnsafeBytes({ bytes in
                    bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
                }) else { return nil }
                made.append(buffer)
                full.letGoOfVertices(at: index)
            }
            buffers = Map3DModelBuffers(device: device, all: made, doors: doors)
        }
        let slim = full.withoutVertices()
        // Decision 1678: and what the next launch needs to draw from the
        // files without making the pack (``restored()``).
        if let keptFile {
            Map3DModelManifest.save(build: cacheBuild, pack: slim, file: keptFile, doors: doors, glass: glass, glows: glows,
                                    closedCCW: closedCCWModels, in: caches)
        }
        return Map3DUploadedModels(pack: slim, buffers: buffers, glass: glass, glows: glows,
                                   glowBuffer: glowBuffer, closedCCWModels: closedCCWModels)
    }

    private static var caches: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    }

    /// Decision 1678: what a manifest is kept for: this app's version and
    /// build number. A Debug build keeps its number while its models
    /// change, so there the newest file of the app's bundle counts too.
    static var cacheBuild: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        #if DEBUG
        let manager = FileManager.default
        let newest = ((try? manager.contentsOfDirectory(atPath: Bundle.main.bundlePath)) ?? []).compactMap { name -> Date? in
            let path = (Bundle.main.bundlePath as NSString).appendingPathComponent(name)
            return (try? manager.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }.max()
        return "\(version) (\(build)) \(Int(newest?.timeIntervalSince1970 ?? 0))"
        #else
        return "\(version) (\(build))"
        #endif
    }

    /// Decision 1766: the models made a few groups of recipes at a time
    /// (``Map3DModelPack/batched(styles:in:groupsABatch:)``), each batch's
    /// vertices written to the kept files and let go of before the next is
    /// made, then drawn from those files as a later launch draws them
    /// (``restored()``), with the manifest kept for it. Making the pack
    /// whole held every vertex at once, more than once over (about 1.2 GB
    /// at the highest on Linux for this build's 454 MB of vertices; the
    /// system closes a 4 GB iPhone's app at 1.4 GB). `nil` where there is
    /// no Metal or the files cannot be written (a full disk), and then the
    /// pack is made whole as before (``make(from:)``).
    /// ``Map3DModelPack/standard`` becomes the pack made, without its
    /// vertices, as ``make(from:)`` leaves it.
    static func madeInBatches() -> Map3DUploadedModels? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let caches = Self.caches
        guard let made = Map3DModelPack.batched(in: caches) else { return nil }
        Map3DModelPack.adoptStandard(made.pack)
        Map3DModelManifest.save(build: cacheBuild, pack: made.pack, file: made.file, doors: made.doors, glass: made.glass,
                                glows: made.glows, closedCCW: made.closedCCW, in: caches)
        let glowBuffer = made.glows.floats.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
        return Map3DUploadedModels(pack: made.pack, buffers: Map3DModelBuffers(device: device, file: made.file, doors: made.doors),
                                   glass: made.glass, glows: made.glows, glowBuffer: glowBuffer, closedCCWModels: made.closedCCW)
    }

    /// Decision 1678: the models an earlier launch of this build readied
    /// (``make(from:)``), drawn from the files it wrote with no vertices
    /// made: `nil` on a build's first launch, after the system cleared the
    /// caches, or when anything of the manifest does not hold
    /// (``Map3DModelManifest/restore(build:in:)``), and then the pack is
    /// made as before. ``Map3DModelPack/standard`` becomes the pack kept,
    /// as ``make(from:)`` leaves it.
    static func restored() -> Map3DUploadedModels? {
        guard let device = MTLCreateSystemDefaultDevice(),
              let kept = Map3DModelManifest.restore(build: cacheBuild, in: caches) else { return nil }
        Map3DModelPack.adoptStandard(kept.pack)
        let glowBuffer = kept.glows.floats.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
        return Map3DUploadedModels(pack: kept.pack, buffers: Map3DModelBuffers(device: device, file: kept.file, doors: kept.doors),
                                   glass: kept.glass, glows: kept.glows, glowBuffer: glowBuffer, closedCCWModels: kept.closedCCW)
    }
}

/// Decision 750: the models' vertex buffers, each made the first time it
/// is asked for, from the mapped file (``Map3DModelVertexFile``): a game
/// draws a few train sets of the hundreds in the pack, so the rest never
/// reach the GPU. Made where it is drawn, in the frame that first draws
/// it (a few MB, read from the file), so no car is ever left out of a
/// frame for want of its buffer.
/// Decision 1759: no longer kept for the app's life. A ledger
/// (``Map3DModelBufferLedger``) counts each buffer's bytes and the frame
/// it was last drawn in; past the device's budget the least recently
/// drawn go after each frame (``finishFrame(byteLimit:)``), the ones not
/// drawn in the last frame go when memory runs short
/// (``releaseColdBuffers()``), and all of them when the game or its map
/// changes (``releaseAllBuffers()``). Each is made again from the mapped
/// file (a liveried one from the model's own) the next time it is drawn.
/// A frame already encoded keeps its own references: Metal's command
/// buffers retain the buffers they draw until the GPU is done with them.
final class Map3DModelBuffers: @unchecked Sendable {
    let device: MTLDevice
    private let file: Map3DModelVertexFile?
    private let lock = NSLock()
    private var buffers: [MTLBuffer?]
    private let doors: Map3DModelPack.DoorFile?
    private var doorBuffers: [Int: MTLBuffer] = [:]
    /// Decision 795 + Decision 1214 (PR 2A): the models' buffers in the
    /// Christmas livery, made once per model as they are first drawn (train
    /// and pedestrian liveries are applied dynamically on the GPU via `paintLUT`).
    private var liveried: [Int: MTLBuffer] = [:]
    /// Decision 2173: and those in the opening livery, the same way.
    private var openingLiveried: [Int: MTLBuffer] = [:]
    /// Decision 1759: every buffer that can be made again, with its bytes
    /// and the frame it was last drawn in.
    private var ledger = Map3DModelBufferLedger()
    /// Bytes of the buffers made before and never let go (no file to make
    /// them again from).
    private let pinnedBytes: Int

    init(device: MTLDevice, file: Map3DModelVertexFile, doors: Map3DModelPack.DoorFile?) {
        self.device = device
        self.doors = doors
        self.file = file
        buffers = Array(repeating: nil, count: file.count)
        pinnedBytes = 0
    }

    /// Every model's buffer made already (no file to make them from):
    /// those stay; only doors and liveries are let go.
    init(device: MTLDevice, all: [MTLBuffer], doors: Map3DModelPack.DoorFile?) {
        self.device = device
        self.doors = doors
        file = nil
        buffers = all
        pinnedBytes = all.reduce(0) { $0 + $1.length }
    }

    /// How many models it can give a buffer of.
    var count: Int { buffers.count }

    /// How many of them have their buffer made.
    var made: Int {
        lock.lock()
        defer { lock.unlock() }
        return buffers.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
    }

    /// Bytes of the buffers currently cached.
    var bytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinnedBytes + ledger.bytes
    }

    /// Model `index`'s buffer, made now if it is not yet; `nil` when it
    /// cannot be (out of memory), and it is asked again next time.
    subscript(index: Int) -> MTLBuffer? {
        lock.lock()
        defer { lock.unlock() }
        if let buffer = buffers[index] {
            ledger.touch(.base(index))
            return buffer
        }
        guard let file else { return nil }
        let buffer = upload(file, at: index, as: .base(index))
        buffers[index] = buffer
        return buffer
    }

    func doorBuffer(_ index: Int) -> MTLBuffer? {
        guard let doors, let slot = doors.slots[index] else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let buffer = doorBuffers[index] {
            ledger.touch(.door(index))
            return buffer
        }
        let buffer = upload(doors.file, at: slot, as: .door(index))
        doorBuffers[index] = buffer
        return buffer
    }

    /// The frame being drawn keeps its own references. The next one that
    /// needs these doors can upload them again from the mapped file.
    func releaseDoorBuffers() {
        lock.withLock {
            for index in doorBuffers.keys { drop(.door(index)) }
        }
    }

    /// Decision 1759: a frame is drawn (its command buffer committed).
    /// Past `byteLimit`, the buffers least recently drawn go, never one
    /// this frame drew; then the next frame starts.
    func finishFrame(byteLimit: Int) {
        lock.withLock {
            let gone = ledger.trim(toByteLimit: max(0, byteLimit - pinnedBytes), preservingUsedSince: ledger.frame)
            for key in gone { forgetBuffer(key) }
            ledger.finishFrame()
        }
    }

    /// Decision 1759: memory runs short. Every buffer not drawn in the
    /// last frame or the one being drawn goes; the 3D map on screen keeps
    /// what it draws, so it does not make them all again next frame.
    func releaseColdBuffers() {
        lock.withLock {
            let since = ledger.frame == 0 ? 0 : ledger.frame - 1
            for key in ledger.evictUnused(usedBefore: since) { forgetBuffer(key) }
        }
    }

    /// Decision 1759: the game or its map changed. Every buffer that can
    /// be made again goes; the next frame makes only what it draws.
    func releaseAllBuffers() {
        lock.withLock {
            for key in ledger.evictAll() { forgetBuffer(key) }
        }
    }

    /// Drops `key`'s buffer and its bytes; called with the lock held.
    private func drop(_ key: Map3DModelBufferKey) {
        ledger.remove(key)
        forgetBuffer(key)
    }

    /// Lets go of `key`'s buffer (the ledger already let go of its
    /// bytes); called with the lock held.
    private func forgetBuffer(_ key: Map3DModelBufferKey) {
        switch key {
        case .base(let index): if file != nil { buffers[index] = nil }
        case .liveried(let index): liveried[index] = nil
        case .opening(let index): openingLiveried[index] = nil
        case .door(let index): doorBuffers[index] = nil
        }
    }

    private func upload(_ file: Map3DModelVertexFile, at index: Int, as key: Map3DModelBufferKey) -> MTLBuffer? {
        let buffer = file.withBytes(of: index) { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
        if let buffer { ledger.recordUpload(key, bytes: buffer.length) }
        return buffer
    }

    /// Decisions 795, 806, and 1214: `model`'s vertices in the Christmas livery
    /// (``Map3DChristmasLivery/dressed(_:minimum:maximum:wear:)``: its roof
    /// under snow and the decoration's own triangles after its own), built once
    /// per `model` from its base vertex buffer and reused across all paints via
    /// the GPU Paint LUT (`paintLUT` buffer(3)). Returns `nil` when `wear` is
    /// `nil` or the base buffer is not yet ready.
    ///
    /// Decision 2173: or in the opening livery (``Map3DOpeningLivery``).
    func dressed(_ index: Int, in livery: Map3DCarLivery, wear: Map3DChristmasLivery.Wear?, model: Map3DModelPack.Model) -> MTLBuffer? {
        let stride = MemoryLayout<Map3DPackedVertex>.stride
        guard livery != .own, let wear, let plain = self[index], plain.length == model.vertexCount * stride else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let key: Map3DModelBufferKey = livery == .opening ? .opening(index) : .liveried(index)
        if let buffer = livery == .opening ? openingLiveried[index] : liveried[index] {
            ledger.touch(key)
            return buffer
        }
        let packedPlain = UnsafeBufferPointer(
            start: plain.contents().bindMemory(to: Map3DPackedVertex.self, capacity: model.vertexCount),
            count: model.vertexCount
        )
        let baseVertices = packedPlain.map(\.unpacked)
        let dressedVertices = livery == .opening
            ? Map3DOpeningLivery.dressed(baseVertices, minimum: model.minimum, maximum: model.maximum, wear: wear,
                                         keepsPaint: Map3DOpeningLivery.keepsPaint(model.name))
            : Map3DChristmasLivery.dressed(baseVertices, minimum: model.minimum, maximum: model.maximum, wear: wear)
        let packed = Map3DPackedVertex.pack(dressedVertices)
        let buffer = packed.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
        if livery == .opening { openingLiveried[index] = buffer } else { liveried[index] = buffer }
        if let buffer { ledger.recordUpload(key, bytes: buffer.length) }
        return buffer
    }
}

/// Decision 269: the last scene built, kept while the world it shows
/// stays the same, so the 3D map opens at once when a pinch hands the 2D
/// map over; the 2D map starts it (``prepare(for:)``) as the pinch comes
/// near. One build at a time for each world. Kept for one game: the key
/// counts only what changes within a game, and two new games (a lesson,
/// then free play) both start with no track, no buildings, in week 0.
/// Decision 269, later (#785's review): let go on the start screen and
/// when the system is short of memory (``clear()``); a 3D map on screen
/// keeps its own scene.
@MainActor
final class Map3DSceneCache {
    static let shared = Map3DSceneCache()
    private var key: Map3DSceneKey?
    private weak var game: GameSession?
    /// Decision 1451: `nil` for a first build cancelled before it was
    /// done (no scene before it to fall back to), which then builds no
    /// chunk buffers and logs nothing.
    private var building: Task<Map3DBuiltScene?, Never>?
    /// Decision 1183: whether `building` has completed and whether it is a
    /// whole-scene rebuild (so incremental player edits never block behind an
    /// in-flight 600-chunk rebuild when the screen already displays a `base`).
    private var buildingDone = false
    /// Decision 1863: what `building` built, once done, to tell a scene
    /// whose meshes a view has taken (``isSpent``).
    private var finishedScene: Map3DBuiltScene?
    /// Decision 1863: whether the scene kept can no longer be shown by a
    /// view made anew: its meshes went to the view that drew it.
    private var isSpent: Bool { finishedScene.map { !$0.scene.chunksWithoutMeshes().isEmpty } ?? false }
    /// Decision 1597 (REVIEW-L55 P3-2): whether `building` builds the whole
    /// scene, set by the build itself when one meant to follow another
    /// falls back to building it whole.
    private var buildingWhole = OSAllocatedUnfairLock(initialState: false)
    private var buildingIsFull: Bool { buildingWhole.withLock { $0 } }
    /// Decision 1678: whether `building` was started only because a game
    /// week went by (no edit of the player's, nothing else of the key's):
    /// what a memory warning cancels (``memoryRunsShort()``).
    private var buildingWeeklyOnly = false
    /// Review L-1: a build still running when let go is held until it ends.
    private var hold = Map3DSceneHold()
    /// What the scene built or building covers.
    private var region: WorldRegion?
    /// Decision 517 續 (PR 3b): the point it is built round.
    private var builtFocus: (x: Double, y: Double)?
    /// Playable 3D (Step 2): the build number currently displayed by the live
    /// 3D view, so chained background rebuilds pre-upload the cumulative diff
    /// from that exact build off the main thread instead of stalling the UI.
    var lastShownBuild: Int?
    /// Decision 1892: whether the 3D map's camera rests, on a map that
    /// does not build ahead.
    var cameraRest = Map3DCameraRest()
    private var memoryWarning: NSObjectProtocol?
    private(set) var lastMemoryWarning: CFTimeInterval?

    func memoryRunsShort() {
        lastMemoryWarning = CACurrentMediaTime()
        // Both the system warning and the renderer's early warning come here.
        Map3DTrainModels.shared.uploaded?.buffers.releaseDoorBuffers()
        // Decision 1759: and the models' buffers the map no longer draws.
        Map3DTrainModels.shared.uploaded?.buffers.releaseColdBuffers()
        // Decision 2361: and the shared meshes read for the GPU, which has
        // those it draws; another is read again when it is first drawn.
        Map3DLandmarkPrototypes.evictCachedPrototypes()
        Map3DCityKitPrototypes.evictCachedPrototypes()
        Map3DCabModels.evictCachedModels()
        // Decision 2598: release mapped `.m3mp` mesh packs too; bytes already
        // handed out keep their mapping, and future reads reopen on demand.
        Map3DMeshPack.evictCache()
        // Decision 1678: a build under way only for the week's growth is
        // cancelled, not held until it ends: until then the scene shown
        // and the one being built stand together, and the city's growth
        // can wait for the next week, which compares with the scene shown.
        if buildingWeeklyOnly, !buildingDone { building?.cancel() }
        clear()
    }

    private init() {
        memoryWarning = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { Map3DSceneCache.shared.memoryRunsShort() }
        }
    }

    /// Lets go of the scene built; one still building is let go once it
    /// ends, and a 3D map opened meanwhile takes it (review L-1). The
    /// next 3D map after that builds anew.
    func clear() {
        if hold.clear() { drop() }
    }

    private func drop() {
        key = nil
        game = nil
        building = nil
        buildingDone = false
        finishedScene = nil
        buildingWhole = OSAllocatedUnfairLock(initialState: false)
        buildingWeeklyOnly = false
        region = nil
        builtFocus = nil
        lastShownBuild = nil
    }

    private func finished(_ number: Int) {
        if hold.finished(number) { drop() }
    }

    /// Starts building `session`'s scene round `focus` (decision 313,
    /// later: the point the 2D map looks at), unless it is built or
    /// building round a point near it (``Map3DScene/FocusArea``) and holds
    /// it (``Map3DScene/holds(_:in:world:)``).
    /// Decision 314: its lines' bands in `palette`, the player's.
    func prepare(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette) {
        _ = task(for: session, focus: focus, palette: palette)
    }

    func scene(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette,
               base: Map3DBuiltScene? = nil, pinWeek: Bool = false) async -> Map3DBuiltScene? {
        if !pinWeek, let kept = await keptThroughTheWeek(for: session, focus: focus, palette: palette, base: base) { return kept }
        let built = await task(for: session, focus: focus, palette: palette, prebuildBuffers: true, base: base, pinWeek: pinWeek).value
        // Decision 1863: a scene the screen cannot show, some chunk it does
        // not draw already having let go of its meshes, is built whole.
        guard let made = built, !Task.isCancelled, !canShow(made, over: base) else { return built }
        drop()
        return await task(for: session, focus: focus, palette: palette, prebuildBuffers: true, pinWeek: pinWeek).value
    }

    /// Decision 1892: on a map that does not build ahead, when only game
    /// weeks went by since the scene shown (`base`, or the one kept built
    /// when no 3D map shows one): that scene, if the city did not change.
    /// `nil` when it is to be built again now, which on screen is not
    /// before ``Map3DWeeklyRebuild/delay(speed:sinceBuilt:sinceCameraMoved:)``
    /// has run out. Anything else that changes meanwhile (the player lays
    /// track) changes the screen's key, which cancels this wait and asks
    /// again.
    private func keptThroughTheWeek(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette,
                                    base: Map3DBuiltScene?) async -> Map3DBuiltScene? {
        let world = session.map3DWorld
        guard let old = base ?? (buildingDone && !isSpent && game === session ? finishedScene : nil), let oldKey = old.key else { return nil }
        let key = sceneKey(for: session, focus: focus, palette: palette)
        guard Map3DWeeklyRebuild.holdsBack(from: oldKey, to: key, in: world),
              Map3DScene.holds(focus, in: old.scene.region, world: world) else { return nil }
        // One already being built for these weeks is waited for instead.
        if building != nil, !buildingDone, game === session, let current = self.key, current == key || current.differsOnlyInWeek(from: key) {
            return nil
        }
        let skyline = old.source.skyline
        // Decision 1941: the screen's key changing, or the map closing,
        // stops the comparison too; cut short it says unchanged, and the
        // caller, cancelled itself, drops the old scene it is given.
        let comparison = Task.detached(priority: .utility) { () -> Bool in
            guard !Task.isCancelled else { return false }
            let now = CitySkyline(world: world)
            guard !Task.isCancelled else { return false }
            return Map3DWeeklyRebuild.cityChanged(from: skyline, to: now)
        }
        let changed = await withTaskCancellationHandler {
            await comparison.value
        } onCancel: {
            comparison.cancel()
        }
        guard changed else { return old }
        // Nothing on screen to keep in its place: built now.
        guard base != nil else { return nil }
        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            let delay = Map3DWeeklyRebuild.delay(speed: session.map3DWorld.clock.speed, sinceBuilt: now - old.builtAt,
                                                 sinceCameraMoved: now - cameraRest.movedAt)
            guard delay > 0 else { return nil }
            // A second at most: the player may change the speed or move on.
            try? await Task.sleep(for: .seconds(min(delay, 1)))
        }
        return old
    }

    /// The key of `session`'s scene round `focus` as its world is now.
    private func sceneKey(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette) -> Map3DSceneKey {
        Map3DSceneKey(world: session.map3DWorld, hasHeights: session.heights != nil, hasRailways: session.railways != nil, focus: focus, palette: palette,
                      facades: Map3DQuality.scenesKeepFacades, vintageLines: session.vintageLineIDs, mapPackChanges: MapPackDownloads.changes,
                      taiwanOverlayChanges: TaiwanOverlayPackStore.changes)
    }

    /// Decision 1863: whether `made` has the meshes of every chunk that a
    /// screen showing `base` still has to be given.
    private func canShow(_ made: Map3DBuiltScene, over base: Map3DBuiltScene?) -> Bool {
        guard let base else { return made.scene.chunksWithoutMeshes().isEmpty }
        // The same scene again is not shown again.
        if let number = made.buildNumber, number == base.buildNumber { return true }
        let changed = (lastShownBuild ?? base.buildNumber).flatMap { made.rebuiltFrom[$0] }
        return made.scene.chunksWithoutMeshes(at: changed).isEmpty
    }

    private enum IncrementalSource: Sendable {
        case task(Task<Map3DBuiltScene?, Never>, focus: (x: Double, y: Double)?)
        case ready(Map3DBuiltScene, focus: (x: Double, y: Double)?)

        /// The scene to build from; `nil` when the build it waited for was
        /// cancelled with nothing to show (decision 1451).
        var scene: Map3DBuiltScene? {
            get async {
                switch self {
                case .task(let task, _): await task.value
                case .ready(let scene, _): scene
                }
            }
        }
    }

    /// Decision 2427: in the four functions below, a step each: in one, the
    /// frame was 57 KB on the main thread (Debug, arm64; decision 590),
    /// a copy of the world for each question asked about it.
    private func task(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette, prebuildBuffers: Bool = false,
                      base: Map3DBuiltScene? = nil, pinWeek: Bool = false) -> Task<Map3DBuiltScene?, Never> {
        let rawKey = sceneKey(for: session, focus: focus, palette: palette)
        let key = pinWeek ? rawKey.pinningWeek(to: base?.key) : rawKey
        if let ready = readyTask(for: session, focus: focus, key: key, base: base) { return ready }
        // Decision 1759: another game, and so maybe another map: the last
        // one's model buffers go, and the next frames make only what the
        // new map draws.
        if let previous = game, previous !== session {
            Map3DTrainModels.shared.uploaded?.buffers.releaseAllBuffers()
        }
        let partOf = incrementalSource(for: session, focus: focus, key: key, base: base)
        return startTask(for: session, focus: focus, palette: palette, prebuildBuffers: prebuildBuffers, base: base, key: key, partOf: partOf)
    }

    /// The build under way or done that `session`'s scene of `key` is, or
    /// is to wait for; `nil` when one is to be started.
    @inline(never)
    private func readyTask(for session: GameSession, focus: (x: Double, y: Double)?, key: Map3DSceneKey,
                           base: Map3DBuiltScene?) -> Task<Map3DBuiltScene?, Never>? {
        let world = session.map3DWorld
        // Decision 1863: the 3D map opened again, or about to be: the scene
        // kept from last time has no meshes left to show, so it is not
        // kept nor built on, but built whole.
        if base == nil, buildingDone, isSpent { drop() }
        if key == self.key, game === session, let building, let region, Map3DScene.holds(focus, in: region, world: world) {
            hold.reuse()
            return building
        }
        // Decision 1232: if `base` already matches `key` (e.g. entering 3D
        // quick-build pinned `week` back to `base.key.week` while a background
        // weekly skyline rebuild was in flight), cancel the superseded weekly
        // rebuild and reuse `base` immediately with zero work.
        if let base, base.key == key, Map3DScene.holds(focus, in: base.scene.region, world: world) {
            let reused = Task<Map3DBuiltScene?, Never> { base }
            if !buildingDone, let previous = self.key, key.differsOnlyInWeek(from: previous) {
                building?.cancel()
                self.key = key
                game = session
                building = reused
                buildingDone = true
                finishedScene = base
                buildingWhole = OSAllocatedUnfairLock(initialState: false)
                buildingWeeklyOnly = false
                region = base.scene.region
                builtFocus = base.focus
                let number = hold.start()
                finished(number)
            }
            return reused
        }
        // Decision 1232: at 6000× speed a game week passes every ~100 s. Never
        // stack a second concurrent 600-chunk weekly rebuild on top of one
        // still in flight (which would livelock `.task(id:)` forever).
        if !buildingDone, buildingIsFull, let previous = self.key, game === session,
           previous.differsOnlyInWeek(from: key), let building, let region,
           Map3DScene.holds(focus, in: region, world: world) {
            hold.reuse()
            return building
        }
        return nil
    }

    /// Decision 517 續 (PR 3b), Decision 1183, & Decision 1232: on a
    /// streaming real-world map, every track, guideway, platform, or
    /// building edit rebuilds incrementally from an already-completed scene
    /// (`self.building` if done and newer, otherwise `base` currently shown
    /// on screen) — keeping `old.scene.region` fixed while
    /// `Map3DChunkStreamer` streams any chunks beyond it, never serializing
    /// behind discarded in-flight edits or a 600-chunk weekly rollover, and
    /// recovering cleanly after memory warnings or with `focus == nil`.
    @inline(never)
    private func incrementalSource(for session: GameSession, focus: (x: Double, y: Double)?, key: Map3DSceneKey,
                                   base: Map3DBuiltScene?) -> IncrementalSource? {
        let world = session.map3DWorld
        func canBranch(from candidate: Map3DBuiltScene) -> Bool {
            guard Map3DSceneRebuild.fits(candidate.scene, world: world, focus: focus),
                  let candidateKey = candidate.key else {
                return false
            }
            return candidateKey.differsOnlyInTrackOrWeek(from: key)
                && candidateKey.hasIncrementalChange(comparedTo: key)
        }
        if let base, canBranch(from: base) {
            if buildingDone, let previous = self.key, game === session,
               previous.differsOnlyInTrack(from: key), let building, let region,
               Map3DStreaming.streams(world), Map3DScene.holds(focus, in: region, world: world) {
                return .task(building, focus: builtFocus)
            }
            return .ready(base, focus: base.focus)
        }
        if let previous = self.key, game === session, previous.differsOnlyInTrack(from: key),
           let building, let region, Map3DStreaming.streams(world),
           Map3DScene.holds(focus, in: region, world: world) {
            return .task(building, focus: builtFocus)
        }
        // Decision 1678: a week went by and nothing else changed: from
        // the scene shown (or the one kept built, when no 3D map shows
        // one), with only the chunks round the lots the city changed
        // built again (``Map3DWeeklyRebuild``), not the whole scene.
        if let base, let baseKey = base.key, baseKey.differsOnlyInWeek(from: key),
           Map3DSceneRebuild.fits(base.scene, world: world, focus: focus) {
            return .ready(base, focus: base.focus)
        }
        if base == nil, buildingDone, let previous = self.key, game === session, previous.differsOnlyInWeek(from: key),
           let building, let region, Map3DStreaming.streams(world),
           Map3DScene.holds(focus, in: region, world: world) {
            return .task(building, focus: builtFocus)
        }
        return nil
    }

    /// Starts building the scene of `key`, from `partOf` where it may.
    @inline(never)
    private func startTask(for session: GameSession, focus: (x: Double, y: Double)?, palette: LinePalette, prebuildBuffers: Bool,
                           base: Map3DBuiltScene?, key: Map3DSceneKey, partOf: IncrementalSource?) -> Task<Map3DBuiltScene?, Never> {
        let world = session.map3DWorld
        let vintageLines = session.vintageLineIDs
        // Decision 517 續 (PR 3b's measurement): why this one is built.
        let why: Map3DSceneBuildTime.Why = if let previous = self.key, game === session {
            previous.edges != key.edges || previous.lastEdge != key.lastEdge ? .track : .other
        } else {
            .first
        }
        let centre: (x: Double, y: Double)? = switch partOf {
        case .task(_, let f), .ready(_, let f): f ?? focus
        case nil: focus
        }
        // The ground the world has not read yet, from the heights file,
        // so the blocks it has read do not stand up as cliffs.
        let heights = session.heights
        // Decision 1057: the whole map's water, for its level.
        let water = session.water
        let isBlankMap = world.geoAnchor == nil
        // Decision 811: the land cover, for the countryside and its forests.
        let landCover = isBlankMap ? nil : session.landCover
        // Decision 326: the real railways, for where the real track has no
        // overhead line.
        let railways = isBlankMap ? nil : session.railways
        // Decision 234: on a real-world map, the base map's roads, rivers
        // and cover, read from the file the 2D map draws.
        let tiles = isBlankMap ? nil : BaseMapFiles.tiles
        // Decision 239: and the real buildings round Kaohsiung and
        // Taichung Stations.
        let city = isBlankMap ? nil : BaseMapFiles.city
        // Decision 331: and Taiwan's temples.
        let temples = isBlankMap ? nil : BaseMapFiles.temples
        // Decision 389: and Taiwan's buildings.
        let footprints = isBlankMap ? nil : BaseMapFiles.footprints
        // Snapshot the installed packs with this build's mapPackChanges.
        let packs = isBlankMap ? [] : BaseMapFiles.cityPacks
        // Decision 385: and the land with no town on it.
        let noBuild = isBlankMap ? nil : BaseMapFiles.noBuild
        // Decision 699: and its airports' airfields.
        let airfields = BaseMapFiles.airfields
        let facades = key.facades
        // Decision 1232: incremental player edits run at `.userInitiated` (with
        // off-main-thread Metal buffer uploads) so newly laid tracks, stations,
        // and buildings never starve behind `6000×` simulation ticks, while
        // automatic background weekly skyline rollovers run at `.utility`.
        // Decision 1678: weekly-only whether it is built whole or in part,
        // and from the scene kept built when no 3D map shows one.
        let weeklyFrom = base?.key ?? (game === session ? self.key : nil)
        let isWeeklyOnly = weeklyFrom?.differsOnlyInWeek(from: key) ?? false
        let priority: TaskPriority = isWeeklyOnly ? .utility : .userInitiated
        let maker = prebuildBuffers ? MTLCreateSystemDefaultDevice().map(Map3DChunkMaker.init(device:)) : nil
        let cancelledFallback = base
        // Decision 1678: what decides whether the buffers are made ahead.
        let memoryTier = FrameTimeRecorder.memoryTier
        let chainsPrevious: Bool
        if case .task = partOf { chainsPrevious = true } else { chainsPrevious = false }
        // Decision 2454: lines bought one after another each build the whole
        // scene again; one cancelled goes on until its layer is done, some
        // seconds with its meshes beside the next one's, so the next waits.
        let superseded = !chainsPrevious && !buildingDone && buildingIsFull ? building : nil
        if !chainsPrevious, !buildingDone {
            building?.cancel()
        }
        // Decision 2608: where the camera builds ahead, the first scene only
        // near, the same for the region told here as for the scene built.
        let reach = Map3DScene.initialReach(of: world, tier: memoryTier)
        let nextRegion: WorldRegion = switch partOf {
        case .ready(let baseScene, _): baseScene.scene.region
        case .task: self.region ?? Map3DScene.region(world: world, focus: centre, reach: reach)
        case nil: Map3DScene.region(world: world, focus: centre, reach: reach)
        }
        // Decision 1597 (REVIEW-L55 P3-2): whether this build builds the
        // whole scene, which it says itself when it was to follow another.
        let whole = OSAllocatedUnfairLock(initialState: partOf == nil)
        let task = Task.detached(priority: priority) { () async -> Map3DBuiltScene? in
            let seconds = { (duration: Duration) in Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18 }
            let vintageEdges = Map3DVintageLineAccessories.vintageEdges(in: world, lines: vintageLines)
            // Decision 517 續 (PR 3b): the scene before, once built, with
            // its chunks round the change built again from its files.
            // Decision 1451: a scene before it that was cancelled unbuilt
            // leaves nothing to build from: this one is built whole.
            if let partOf, let old = await partOf.scene {
                if Task.isCancelled { return old }
                let clock = ContinuousClock()
                let started = clock.now
                let source = old.source.with(world, lineBands: Map3DLineBands(world: world, palette: palette), vintageEdges: vintageEdges)
                inPart: if Map3DSceneRebuild.fits(old.scene, world: world, focus: centre) {
                    let read = clock.now
                    var changedPoints = Map3DSceneRebuild.changes(from: old.source.snapshot, old.source.world,
                                                                  to: source.snapshot, world)
                    // Decision 1678: and, when a week went by since `old`,
                    // the lots the city changed.
                    let weekRolled = old.key.map { $0.week != key.week } ?? false
                    if weekRolled {
                        changedPoints += Map3DWeeklyRebuild.changedPoints(from: old.source.skyline, to: source.skyline)
                    }
                    let keys = Map3DSceneRebuild.keys(round: changedPoints,
                                                      in: old.scene, map: WorldRegion(bounds: world.bounds))
                    // Decision 1678 & 2582: a week that turned the far trees'
                    // baked colour, changed seasonal farmland colours, or
                    // changed most of the scene, builds it whole, below.
                    if isWeeklyOnly, weekRolled,
                       !Map3DWeeklyRebuild.keepsCanopy(from: old.source.world, to: world)
                        || !Map3DWeeklyRebuild.keepsFields(from: old.source.world, to: world)
                        || Map3DWeeklyRebuild.rebuildsWhole(keys.count, of: old.scene.chunks.count) {
                        break inPart
                    }
                    // Decision 1183: when a company building is placed or
                    // removed in streamed chunks outside `old.scene.region`
                    // (e.g. Kumamoto while `old.scene` is centred on Fukuoka)
                    // and track/platforms/stations are unchanged, nothing inside
                    // `old.scene` changed — reuse it directly in < 1 ms and let
                    // `Map3DChunkStreamer` rebuild only the 1–4 dirty chunks.
                    let onlyStreamedBuildings = keys.isEmpty
                        && old.source.snapshot.edges == source.snapshot.edges
                        && old.source.snapshot.nodes == source.snapshot.nodes
                        && old.source.snapshot.platforms == source.snapshot.platforms
                        && old.source.world.stations == world.stations
                    var scene = onlyStreamedBuildings ? old.scene : source.scene(rebuilding: keys, of: old.scene)
                    if Task.isCancelled { return old }
                    // Decision 1863: and whether the scene lets go of its meshes.
                    let letsGoOfMeshes = old.scene.hasMeshesAside
                        || Map3DWeeklyRebuild.letsGoOfMeshes(tier: memoryTier, meshBytes: scene.meshBytes)
                    if letsGoOfMeshes { scene.setMeshesAside() }
                    var history = old.rebuiltFrom.mapValues { $0.union(keys) }
                    if let oldNumber = old.buildNumber {
                        history[oldNumber] = keys
                    }
                    if history.count > 16 {
                        let recent = history.keys.sorted(by: >).prefix(16)
                        history = Dictionary(uniqueKeysWithValues: recent.compactMap { id in history[id].map { (id, $0) } })
                    }
                    var pointsHistory = old.rebuiltPointsFrom.mapValues { $0 + changedPoints }
                    if let oldNumber = old.buildNumber {
                        pointsHistory[oldNumber] = changedPoints
                    }
                    if pointsHistory.count > 16 {
                        let recent = pointsHistory.keys.sorted(by: >).prefix(16)
                        pointsHistory = Dictionary(uniqueKeysWithValues: recent.compactMap { id in pointsHistory[id].map { (id, $0) } })
                    }
                    let shownBuild = await MainActor.run { Map3DSceneCache.shared.lastShownBuild } ?? old.buildNumber
                    if Task.isCancelled { return old }
                    let uploadKeys = (shownBuild.flatMap { history[$0] } ?? keys).union(keys)
                    // Decision 1678: many chunks at once with memory short
                    // are not made ahead beside those they replace.
                    let ahead = Map3DWeeklyRebuild.uploadsAhead(
                        chunks: uploadKeys.count, replacing: true, tier: memoryTier,
                        pressure: Map3DStreaming.MemoryPressure(available: UInt64(os_proc_available_memory()),
                                                    limit: FrameTimeRecorder.memoryLimit))
                    let upload: Map3DBuiltScene.Upload? = !ahead ? nil : maker.map { maker in
                        let matching = uploadKeys.isEmpty ? [] : scene.chunksWithMeshes(at: uploadKeys)
                        return Map3DBuiltScene.Upload(maker.make(matching), of: scene, keys: uploadKeys)
                    }
                    let number = Map3DSceneBuildLog.shared.add(Map3DSceneBuildTime(
                        why: why, realWorld: world.geoAnchor != nil, edges: world.network.edges.count, chunks: scene.chunks.count,
                        triangles: scene.triangleCount, readSeconds: seconds(read - started), buildSeconds: seconds(clock.now - read),
                        wall: Date().timeIntervalSince1970, rebuiltChunks: keys.count))
                    return Map3DBuiltScene(scene: scene, source: source, buildNumber: number,
                                           rebuilt: old.buildNumber.map { (from: $0, keys: keys) },
                                           rebuiltFrom: history,
                                           rebuiltPoints: changedPoints,
                                           rebuiltPointsFrom: pointsHistory,
                                           upload: upload,
                                           stagedUpload: !ahead,
                                           key: key,
                                           focus: centre)
                }
            }
            // Decision 1597 (REVIEW-L55 P3-2): from here it builds the
            // whole scene, also when it was to follow a build before it
            // (cancelled with nothing to show, or one it does not fit), so
            // decision 1232's guard stacks no second whole build on it.
            whole.withLock { $0 = true }
            if let superseded { _ = await superseded.value }
            // Decision 1451: cancelled, it stops here even with no scene
            // before it to fall back to (a first build), and at each step
            // below, before the chunks' buffers are made and the build is
            // logged: 0.7.0 (172) built the whole scene and its buffers for
            // nothing each time a first build was replaced.
            if Task.isCancelled { return cancelledFallback }
            let clock = ContinuousClock()
            let started = clock.now
            // Select whole packs before mapping the roads or buildings.
            let selected = BaseMapTiles.cityPacks(for: world, from: packs)
            let cityTiles = selected.flatMap(\.baseMapFiles)
            let cityFootprints = selected.flatMap(\.buildingsFiles)
            let baseMap = tiles.flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }.flatMap {
                try? BaseMapTiles(data: $0, cities: cityTiles.compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
            }
            let source = Map3DChunkSource(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), baseMap: baseMap,
                                          cityTiles: city.map(CityTileArea.areas(in:)) ?? [],
                                          footprints: footprints.flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
                                              .flatMap {
                                                  try? FootprintTiles(data: $0, cities: cityFootprints.compactMap {
                                                      try? Data(contentsOf: $0, options: .alwaysMapped)
                                                  })
                                              },
                                          heights: heights, landCover: landCover,
                                          lineBands: Map3DLineBands(world: world, palette: palette), railways: railways,
                                          temples: BaseMapFiles.temples(temples),
                                          noBuild: BaseMapFiles.noBuildLand(noBuild, airfields: airfields), water: water,
                                          facades: facades, vintageEdges: vintageEdges)
            if Task.isCancelled { return cancelledFallback }
            let read = clock.now
            // Decision 1597 (REVIEW-L55 P2-4, decision 1451's H2c): the
            // build looks at its cancel between the scene's layers too, so
            // one replaced while it runs stops there rather than build the
            // whole scene beside the one replacing it.
            guard var scene = source.scene(focus: centre, reach: reach, isCancelled: { Task.isCancelled }), !Task.isCancelled else {
                return cancelledFallback
            }
            // Decision 1863: its meshes in one place, that the view empties
            // once it has them on the GPU, the ferries' and coach stops'
            // water worked out first.
            let letsGoOfMeshes = Map3DWeeklyRebuild.letsGoOfMeshes(tier: memoryTier, meshBytes: scene.meshBytes)
            if letsGoOfMeshes { scene.setMeshesAside() }
            // Decision 2454: and what the player changed since the scene shown.
            let edited: Map3DBuiltScene.Edited? = cancelledFallback.map { shown in
                let points = Map3DSceneRebuild.edits(from: shown.source.world, to: world, snapshot: source.snapshot)
                return .init(from: shown.buildNumber, keys: Map3DSceneRebuild.streamedKeys(round: points, of: scene, in: world))
            }
            // Decision 1678: a scene that takes the place of one on screen
            // on a device of little memory, or with memory short, does not
            // have all its buffers made here beside the ones drawn: the
            // view takes its chunks a few a frame, each in place of the
            // old one (``Map3DMetalView/showStaged(_:keeping:)``).
            let ahead = Map3DWeeklyRebuild.uploadsAhead(
                chunks: scene.chunks.count, replacing: cancelledFallback != nil, tier: memoryTier,
                pressure: Map3DStreaming.MemoryPressure(available: UInt64(os_proc_available_memory()),
                                                    limit: FrameTimeRecorder.memoryLimit))
            let upload: Map3DBuiltScene.Upload? = !ahead ? nil : maker.map { Map3DBuiltScene.Upload($0.make(scene.chunksWithMeshes()), of: scene) }
            if Task.isCancelled { return cancelledFallback }
            let number = Map3DSceneBuildLog.shared.add(Map3DSceneBuildTime(
                why: why, realWorld: world.geoAnchor != nil, edges: world.network.edges.count, chunks: scene.chunks.count,
                triangles: scene.triangleCount, readSeconds: seconds(read - started), buildSeconds: seconds(clock.now - read),
                wall: Date().timeIntervalSince1970, slowest: scene.slowestSteps(3)))
            return Map3DBuiltScene(scene: scene, source: source, buildNumber: number, edited: edited, upload: upload, stagedUpload: !ahead,
                                   key: key, focus: centre)
        }
        self.key = key
        game = session
        building = task
        buildingDone = false
        finishedScene = nil
        buildingWhole = whole
        buildingWeeklyOnly = isWeeklyOnly
        region = nextRegion
        builtFocus = centre
        let number = hold.start()
        Task {
            let made = await task.value
            if self.building == task {
                self.buildingDone = true
                self.finishedScene = made
            }
            finished(number)
        }
        return task
    }
}

/// Decision 358: a scene built, and what it was built from, from which
/// the chunks ahead of the camera are built as it moves.
///
/// CRASH-182: the screen keeps it (`@State`), SwiftUI and the cache hand it
/// on by value, on the main thread's stack: so its two large parts are
/// references, the scene in a box and ``Map3DChunkSource`` a class.
struct Map3DBuiltScene: Sendable {
    private let held: Held
    var scene: Map3DScene { held.scene }
    let source: Map3DChunkSource
    /// Decision 517 續: its number in ``Map3DSceneBuildLog``, for the time
    /// it takes to show.
    var buildNumber: Int?
    /// Decision 517 續 (PR 3b): built from the scene of build `from` with
    /// only its chunks at `keys` built again; `nil` when built whole.
    var rebuilt: (from: Int, keys: Set<Map3DStreaming.Key>)?
    /// Playable 3D (Step 2): cumulative chunk diff from recent ancestor builds
    /// in this incremental chain so rapid multi-segment track builds still
    /// swap incrementally instead of falling back to full scene upload.
    var rebuiltFrom: [Int: Set<Map3DStreaming.Key>] = [:]
    /// World points (world units) edited in this incremental build so streamed
    /// chunks outside the initial `scene.region` (e.g. building in Taichung
    /// after riding HSR from Taipei) are immediately prioritized for rebuild.
    var rebuiltPoints: [(x: Double, y: Double)] = []
    /// Cumulative world points edited since each earlier `buildNumber` in this
    /// incremental chain so rapid multi-tap builds never drop streamed dirty chunks.
    var rebuiltPointsFrom: [Int: [(x: Double, y: Double)]] = [:]
    /// Decision 1359: the cache task and the screen copy this value. Both
    /// share one upload, consumed only on the main actor. A new view or a
    /// mismatched incremental chain can still upload from the CPU scene.
    var upload: Upload? = nil
    /// Decision 1678: built with memory short, its buffers not made ahead
    /// (``Map3DWeeklyRebuild/uploadsAhead(chunks:replacing:tier:pressure:)``):
    /// the view takes its chunks a few a frame in place of those it draws.
    var stagedUpload = false
    /// Decision 1892: when it was built (`CACurrentMediaTime`).
    var builtAt: CFTimeInterval = CACurrentMediaTime()

    /// Decision 2454: for a scene built whole in place of build `from`, the
    /// chunks round what the player changed since; `nil` for a first scene.
    let edited: Edited?

    struct Edited: Sendable {
        let from: Int?
        let keys: Set<Map3DStreaming.Key>
    }

    private final class Held: Sendable {
        let scene: Map3DScene
        init(_ scene: Map3DScene) { self.scene = scene }
    }

    init(scene: Map3DScene, source: Map3DChunkSource, buildNumber: Int?, rebuilt: (from: Int, keys: Set<Map3DStreaming.Key>)? = nil,
         rebuiltFrom: [Int: Set<Map3DStreaming.Key>] = [:], rebuiltPoints: [(x: Double, y: Double)] = [],
         rebuiltPointsFrom: [Int: [(x: Double, y: Double)]] = [:], edited: Edited? = nil, upload: Upload?, stagedUpload: Bool, key: Map3DSceneKey?,
         focus: (x: Double, y: Double)?) {
        held = Held(scene)
        self.source = source
        self.buildNumber = buildNumber
        self.rebuilt = rebuilt
        self.rebuiltFrom = rebuiltFrom
        self.rebuiltPoints = rebuiltPoints
        self.rebuiltPointsFrom = rebuiltPointsFrom
        self.edited = edited
        self.upload = upload
        self.stagedUpload = stagedUpload
        self.key = key
        self.focus = focus
    }

    @MainActor
    final class Upload {
        private var ready: Map3DReadyChunks?
        private let keys: Set<Map3DStreaming.Key>?
        private let scene: Map3DScene

        nonisolated init(_ ready: Map3DReadyChunks, of scene: Map3DScene, keys: Set<Map3DStreaming.Key>? = nil) {
            self.ready = ready
            self.scene = scene
            self.keys = keys
        }

        /// The buffers, for a view that needs the chunks at `needed` (all
        /// of them with `nil`): it then draws the whole scene, so its
        /// meshes go (decision 1863). `nil` when they are not the ones it
        /// needs, or were taken: the meshes stay, for the view to make them.
        func take(for needed: Set<Map3DStreaming.Key>? = nil) -> Map3DReadyChunks? {
            defer { ready = nil }
            let taken: Map3DReadyChunks?
            if let needed {
                guard let keys, needed.isSubset(of: keys) else { return nil }
                taken = needed == keys ? ready : ready?.only(needed)
            } else {
                taken = keys == nil ? ready : nil
            }
            if taken != nil { scene.letGoOfMeshesOnTheGPU() }
            return taken
        }
    }

    /// Decision 1183: the scene key and focus this build was created for, so
    /// incremental edits can recover from the screen's live scene after a
    /// memory warning or while a slow weekly rebuild is in flight.
    var key: Map3DSceneKey? = nil
    var focus: (x: Double, y: Double)? = nil
}

/// Decision 358: what a scene is built from, read once (the files) and
/// worked out once (the snapshot, the skyline), so the chunks built later
/// are the scene's own. CRASH-182: a class of constants, not a struct: it
/// holds a whole ``GameWorld`` and is handed on by value.
final class Map3DChunkSource: Sendable {
    let world: GameWorld
    let snapshot: RailwaySnapshot
    let skyline: CitySkyline
    let baseMap: BaseMapTiles?
    let cityTiles: [CityTileArea]
    let footprints: FootprintTiles?
    let heights: HeightGrid?
    /// Decision 811: the land cover.
    let landCover: LandCoverGrid?
    let lineBands: Map3DLineBands
    let railways: RealRailways?
    let temples: RealTemples?
    let noBuild: RealNoBuildLand?
    /// Decision 1057: the whole map's water, for its level.
    let water: WaterGrid?
    /// Decision 610 續 (review L12-1): whether the real buildings' street
    /// fronts are built (``Map3DQuality/scenesKeepFacades``).
    let facades: Bool
    /// Decision 1095 (FUSE-LINE-ERA): track edges rendered in vintage era style.
    let vintageEdges: Set<TrackEdgeID>

    init(world: GameWorld, snapshot: RailwaySnapshot, skyline: CitySkyline, baseMap: BaseMapTiles?, cityTiles: [CityTileArea],
         footprints: FootprintTiles?, heights: HeightGrid?, landCover: LandCoverGrid?, lineBands: Map3DLineBands, railways: RealRailways?,
         temples: RealTemples?, noBuild: RealNoBuildLand?, water: WaterGrid?, facades: Bool, vintageEdges: Set<TrackEdgeID>) {
        self.world = world
        self.snapshot = snapshot
        self.skyline = skyline
        self.baseMap = baseMap
        self.cityTiles = cityTiles
        self.footprints = footprints
        self.heights = heights
        self.landCover = landCover
        self.lineBands = lineBands
        self.railways = railways
        self.temples = temples
        self.noBuild = noBuild
        self.water = water
        self.facades = facades
        self.vintageEdges = vintageEdges
    }

    /// Decision 1597 (REVIEW-L55 P2-4): `nil` when `isCancelled` said so
    /// between the scene's layers (``Map3DSceneCancelled``).
    /// Decision 2608: to `reach` metres (``Map3DScene/initialReach(of:tier:)``).
    func scene(focus: (x: Double, y: Double)?, reach: Double? = nil, isCancelled: () -> Bool = { false }) -> Map3DScene? {
        try? Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: focus, reach: reach, baseMap: baseMap, cityTiles: cityTiles,
                        footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways, temples: temples,
                        noBuild: noBuild, water: water, facades: facades, vintageEdges: vintageEdges, isCancelled: isCancelled)
    }

    /// Decision 517 續 (PR 3b): the same files for `world`, its track,
    /// city and the lines' bands (`lineBands`) worked out again.
    func with(_ world: GameWorld, lineBands: Map3DLineBands, vintageEdges: Set<TrackEdgeID>) -> Map3DChunkSource {
        Map3DChunkSource(world: world, snapshot: world.railwaySnapshot(), skyline: CitySkyline(world: world), baseMap: baseMap,
                         cityTiles: cityTiles, footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways,
                         temples: temples, noBuild: noBuild, water: water, facades: facades, vintageEdges: vintageEdges)
    }

    /// Decision 517 續 (PR 3b): `old` with its chunks at `keys` built
    /// again from this, as ``scene(focus:reach:isCancelled:)`` builds the whole (the city in
    /// full round the middle on a map that builds ahead, decision 368).
    func scene(rebuilding keys: Set<Map3DStreaming.Key>, of old: Map3DScene) -> Map3DScene {
        Map3DScene(rebuilding: keys, of: old, world: world, snapshot: snapshot, skyline: skyline, baseMap: baseMap, cityTiles: cityTiles,
                   footprints: footprints, heights: heights, landCover: landCover, lineBands: lineBands, railways: railways, temples: temples, noBuild: noBuild,
                   water: water, detail: Map3DStreaming.streams(world) ? Map3DPoint(0, 0, 0) : nil, facades: facades, vintageEdges: vintageEdges)
    }

    /// Decision 359 (續): with the scene's `trackCover`, which lays the
    /// tunnels as the scene did. Decision 368: the city in full only round
    /// `detail`; HSRPACE (decision 861): and the way from it to `detailAhead`.
    func chunks(_ keys: [Map3DStreaming.Key], of grid: Map3DStreaming, trackCover: Map3DTrackCover, detail: Map3DPoint,
                detailAhead: Map3DPoint? = nil, facadesOverride: Bool? = nil, skeletonOnly: Bool = false) -> [Map3DScene.Chunk] {
        Map3DScene.chunks(keys, of: grid, world: world, snapshot: snapshot, skyline: skyline,
                          baseMap: skeletonOnly ? nil : baseMap,
                          cityTiles: skeletonOnly ? [] : cityTiles,
                          footprints: footprints,
                          heights: heights, landCover: landCover, lineBands: lineBands,
                          railways: skeletonOnly ? nil : railways,
                          temples: skeletonOnly ? nil : temples,
                          noBuild: skeletonOnly ? nil : noBuild,
                          water: water, trackCover: trackCover, detail: detail, detailAhead: detailAhead,
                          facades: (facadesOverride ?? facades) && !skeletonOnly, vintageEdges: vintageEdges,
                          farBuildingsOnly: skeletonOnly)
    }
}

/// Decision 358: builds the chunks ahead of the camera as it moves, a
/// block at a time in the background (``Map3DStreaming/Window``), and lets
/// those far behind go; only on a real-world map
/// (``Map3DStreaming/streams(_:)``).
@MainActor
final class Map3DChunkStreamer {
    weak var view: Map3DMetalView?
    private var window: Map3DStreaming.Window?
    /// Decision 578: the platform of the stop the followed train runs to,
    /// whose surroundings are built before it gets there.
    var stops: [Map3DPoint] = []
    /// Decision 583: the way the followed cabin runs, the strip ahead's
    /// (``Map3DStreaming/Window/step(target:at:stops:ahead:)``).
    var ahead: (@MainActor () -> SIMD2<Float>?)?
    private var source: Map3DChunkSource?
    private var trackCover = Map3DTrackCover()
    private var generation = 0
    /// Decision 1863: a scene being built whole again (``buildWhole(_:)``),
    /// given up on once another is shown.
    private var wholeBuild: Task<Void, Never>?
    /// Number of active `.userInitiated` (P-core) chunk builds so sustained
    /// full-block streaming never takes more than 1 P-core (leaving the other
    /// P-core free for 60 fps main-thread rendering & avoiding thermal spikes).
    private var highPriorityInFlight = 0
    // A new Window has no record of a previous generation still building.
    private var activeBuilders = 0
    /// Decision 1183: streamed chunks invalidated by a player edit
    /// (`rebuiltPoints`), rebuilt at `.userInitiated` priority so newly placed
    /// buildings/tracks/stations outside `scene.region` appear immediately.
    private var editedDirty: Set<Map3DStreaming.Key> = []
    /// MEM3D (decision 749 續): when the chunks off the screen were last
    /// let go for the budget, so it is tried at most four times a second.
    private var shedAt: CFTimeInterval = -.infinity
    /// Decision 1408: the memory level of the last frame, which is left
    /// only with headroom to spare (``Map3DStreaming/MemoryPressure/recoveryDivisor``).
    private var pressure = Map3DStreaming.MemoryPressure.normal

    /// The chunks built since that `scene` (built anew round the same
    /// place) does not hold whole: kept until built again.
    func kept(for scene: Map3DScene) -> Set<Map3DStreaming.Key> {
        guard let window, window.grid.originX == scene.originX, window.grid.originY == scene.originY else { return [] }
        return window.built.subtracting(window.grid.keys(within: scene.region))
    }

    /// `built` is shown, with the view keeping `kept` from before; `inPart`
    /// when only some of its chunks were handed to the view (decision 517
    /// 續, PR 3b), which then still lacks those let go.
    func start(_ built: Map3DBuiltScene?, kept: Set<Map3DStreaming.Key>, inPart: Bool = false,
               rebuiltPoints: [(x: Double, y: Double)] = [], dirtyKeys: Set<Map3DStreaming.Key>? = nil) {
        generation += 1
        wholeBuild?.cancel()
        wholeBuild = nil
        // Decision 711: the scene's chunks let go (``shed()``), which the
        // view still lacks.
        let previousWindow = window
        let gone = inPart ? previousWindow?.gone ?? [] : []
        // Decision 1232: preserve unfinished dirty streamed chunks across
        // rapid multi-tap edits so earlier edits keep priority until built.
        let carriedDirty: Set<Map3DStreaming.Key> = if inPart, let previousWindow {
            editedDirty.subtracting(previousWindow.built)
        } else {
            []
        }
        editedDirty = carriedDirty
        // Decision 1863: what the view was to draw and had no meshes of.
        let withoutMeshes = view?.takeWithoutMeshes() ?? []
        guard let built, Map3DStreaming.streams(built.source.world) else {
            if let built, !withoutMeshes.isEmpty { buildWhole(built) }
            editedDirty.removeAll()
            window = nil
            source = nil
            return
        }
        // Streamed chunks outside `built.scene.region` that overlap newly
        // placed track, stations, or city buildings are excluded from `kept`
        // so the streaming window rebuilds them immediately at top priority
        // (while the view keeps showing the old mesh until the new chunk swaps
        // in, avoiding any flash or 90 s stale wait).
        var cleanKept = kept
        let pointsToRebuild = rebuiltPoints.isEmpty ? built.rebuiltPoints : rebuiltPoints
        let dirty = dirtyKeys ?? Map3DSceneRebuild.streamedKeys(round: pointsToRebuild, of: built.scene, in: built.source.world)
        if !dirty.isEmpty {
            cleanKept.subtract(dirty)
            editedDirty.formUnion(dirty)
        }
        // Decision 1183: on incremental edits (`inPart`), untouched streamed
        // chunks outside `dirty` did not change — keep them fresh instead of
        // marking 100+ streamed city chunks stale and rebuilding the whole city.
        let freshKept: Set<Map3DStreaming.Key>
        let keptCoarse: Set<Map3DStreaming.Key>
        if inPart, let previousWindow {
            freshKept = cleanKept.subtracting(previousWindow.stale)
            keptCoarse = previousWindow.coarse.intersection(freshKept)
        } else {
            freshKept = []
            keptCoarse = []
        }
        let newWindow = Map3DStreaming.Window(scene: built.scene, map: WorldRegion(bounds: built.source.world.bounds), generation: generation,
                                              kept: cleanKept, freshKept: freshKept, keptCoarse: keptCoarse)
        editedDirty.subtract(newWindow.scene)
        window = newWindow
        if !gone.isEmpty {
            window?.letGo(gone)
            view?.remove(Array(gone))
        }
        // Decision 1863: built again as the chunks let go for memory are,
        // the nearest to the camera first; until then the view keeps what
        // it draws there.
        if !withoutMeshes.isEmpty { window?.letGo(withoutMeshes) }
        source = built.source
        trackCover = built.scene.trackCover
    }

    /// Decision 1863: `built`'s scene built whole again off the main thread
    /// and shown, on a map that does not build ahead, for a view made anew
    /// of a scene whose meshes went to the one before it.
    private func buildWhole(_ built: Map3DBuiltScene) {
        guard let maker = view?.chunkMaker else { return }
        let generation = generation, source = built.source, focus = built.focus
        // Decision 2608: as the scene before it was built.
        let reach = Map3DScene.initialReach(of: source.world, tier: FrameTimeRecorder.memoryTier)
        wholeBuild = Task.detached(priority: .userInitiated) { [weak self] in
            guard var scene = source.scene(focus: focus, reach: reach, isCancelled: { Task.isCancelled }), !Task.isCancelled else { return }
            // Decision 2311: each chunk's vertices let go as its buffers
            // are made, as a streamed block's are (decision 1408): only a
            // device of little memory builds here, and the whole scene
            // stood twice over until the main thread took it.
            scene.setMeshesAside()
            var chunks = scene.chunksWithMeshes()
            scene.letGoOfMeshesOnTheGPU()
            let ready = maker.make(consuming: &chunks)
            await self?.showWhole(scene, ready: ready, generation: generation)
        }
    }

    private func showWhole(_ scene: Map3DScene, ready: Map3DReadyChunks, generation: Int) {
        // A scene shown since has its own.
        guard self.generation == generation else { return }
        view?.show(scene, ready: ready)
    }

    /// Decision 578: whether the chunks round `point` are all built (with
    /// no window, the scene is whole).
    func isBuilt(round point: Map3DPoint) -> Bool {
        window?.isBuilt(round: point) ?? true
    }

    /// Decision 606 (續): the same, with the city in full there.
    func isBuiltInFull(round point: Map3DPoint) -> Bool {
        window?.isBuiltInFull(round: point) ?? true
    }

    /// The camera this frame, at `time`.
    func step(_ camera: Map3DCamera, at time: CFTimeInterval) {
        guard window != nil, let source else {
            // Decision 1892: nothing is built ahead here; the city's
            // growth waits for the camera to rest.
            Map3DSceneCache.shared.cameraRest.saw(camera, at: time)
            return
        }
        // Decision 1690: the limit read once a frame, for both.
        let limit = FrameTimeRecorder.memoryLimit
        let memory = Map3DStreaming.MemoryPressure(available: UInt64(os_proc_available_memory()), at: time,
                                                   lastWarning: Map3DSceneCache.shared.lastMemoryWarning, was: pressure,
                                                   limit: limit)
        pressure = memory
        let budget = Map3DSceneBudget.bytes(memory: DeviceMemoryTier.of(physical: FrameTimeRecorder.physicalMemory, limit: limit))
        // MEM3D (decision 749 續): over the budget, what the camera has
        // turned from goes, so what it now sees can be built.
        if memory == .normal, (view?.heldBytes ?? 0) > budget, time - shedAt >= Map3DStreaming.interval {
            shedAt = time
            shed(overBudget: true)
        }
        guard var window else { return }
        // Decision 714: what the camera sees is built too, while the
        // scene's buffers are within what this device holds.
        let room = (view?.heldBytes ?? 0) <= budget
        let (drop, build) = window.step(target: camera.target, at: time, stops: stops, ahead: ahead?(), sight: camera.distance,
                                        seeing: camera, room: room, priority: editedDirty, memory: memory)
        self.window = window
        if !drop.isEmpty { view?.remove(drop) }
        guard !build.isEmpty else { return }
        let grid = window.grid, generation = window.generation, trackCover = trackCover
        let coarseOnly = window.buildingCoarseOnly
        if memory != .normal, activeBuilders > 0 {
            self.window?.abandon(build, generation: generation, coarseOnly: coarseOnly)
            return
        }
        activeBuilders += 1
        // Zero-void rescue: when missing ground is < 2 km ahead at high speed,
        // skip baseMap and railways, retain far footprints, and shift
        // `detail` away so `Map3DScene.chunks` delivers 3D terrain + viaducts +
        // full tunnel bores + tracks + catenary + stations in ~30–80 ms instead
        // of 2–4 s, completely preventing blank fog; upgraded in full later.
        let detail = coarseOnly
            ? Map3DPoint(window.buildingAround.x + 1_000_000, window.buildingAround.y, window.buildingAround.z)
            : window.buildingAround
        let detailAhead = coarseOnly ? nil : window.buildingAhead
        // Skip close-up street facades (only visible < 350 m) while racing past
        // dense cities at >= 150 m/s; restores full facades as soon as speed drops.
        let useFacades = source.facades && !window.isUrgent && !coarseOnly
        // WURI-FPS (decision 1027): the block made ready to draw (its
        // props sorted, its floats, its buffers) where it was built, not on
        // the main thread, which only swaps it in.
        let maker = view?.chunkMaker
        // HSR 10× fix: keep at most 1 sustained `.userInitiated` builder on
        // P-core #2 (leaving P-core #1 free for the 60 fps main thread and
        // preventing thermal throttling); any 2nd concurrent builder runs on
        // the cool E-cores (`.utility`). Tiny `coarseOnly` rescue blocks (~50 ms)
        // may always use `.userInitiated` to prevent blank fog.
        let touchesEdited = !editedDirty.isEmpty && build.contains(where: editedDirty.contains)
        let useHighPriority = touchesEdited || coarseOnly || (window.isUrgent && highPriorityInFlight == 0)
        if useHighPriority { highPriorityInFlight += 1 }
        let priority: TaskPriority = useHighPriority ? .userInitiated : .utility
        Task.detached(priority: priority) { [weak self] in
            // A queued task can start after headroom has fallen. Replan
            // instead of building a block sized for the previous level.
            let current = Map3DStreaming.MemoryPressure(available: UInt64(os_proc_available_memory()),
                                                    limit: FrameTimeRecorder.memoryLimit)
            if current == .critical || (current == .warning && memory == .normal) {
                await self?.finished(nil, keys: build, generation: generation, coarseOnly: coarseOnly, usedHighPriority: useHighPriority)
                return
            }
            // Decision 1408: each chunk's vertices let go as its buffers are
            // made, so the block is not held twice over on the way.
            var chunks = source.chunks(build, of: grid, trackCover: trackCover, detail: detail, detailAhead: detailAhead, facadesOverride: useFacades, skeletonOnly: coarseOnly)
            let ready = maker?.make(consuming: &chunks) ?? Map3DReadyChunks(chunks: [])
            chunks = []
            await self?.finished(ready, keys: build, generation: generation, coarseOnly: coarseOnly, usedHighPriority: useHighPriority)
        }
    }

    private func finished(_ ready: Map3DReadyChunks?, keys: [Map3DStreaming.Key], generation: Int, coarseOnly: Bool, usedHighPriority: Bool) {
        activeBuilders -= 1
        if usedHighPriority { highPriorityInFlight = max(0, highPriorityInFlight - 1) }
        guard let ready else {
            window?.abandon(keys, generation: generation, coarseOnly: coarseOnly)
            return
        }
        let alreadyFull: Set<Map3DStreaming.Key> = coarseOnly
            ? Set(keys.filter { window?.built.contains($0) == true && window?.coarse.contains($0) == false })
            : []
        guard window?.finished(keys, generation: generation, coarseOnly: coarseOnly) == true else { return }
        if !coarseOnly { editedDirty.subtract(keys) }
        if coarseOnly, !alreadyFull.isEmpty {
            let filteredKeys = keys.filter { !alreadyFull.contains($0) }
            guard !filteredKeys.isEmpty else { return }
            let filteredReady = ready.only(Set(filteredKeys))
            view?.place(filteredReady, at: filteredKeys)
        } else {
            view?.place(ready, at: keys)
        }
        // Decision 711: the scene's buffers within what this device holds.
        if let view, view.heldBytes > Map3DSceneBudget.bytes(memory: FrameTimeRecorder.memoryTier) { shed(overBudget: true) }
    }

    /// Decision 711: memory runs short, or the buffers are over their
    /// budget: lets go of the chunks farther from what the camera looks
    /// at than it sees (its distance), the scene's own too.
    /// MEM3D (decision 749 續): over the budget (`overBudget`), the chunks
    /// off the screen go and those on it stay, so a view pulled out has
    /// no empty edge; memory short, as far as the camera sees.
    func shed(overBudget: Bool = false) {
        guard var window, let view else { return }
        // Decision 714: as far as the window builds for the camera, so
        // what is let go is not built again at once.
        let drop = window.shed(farFrom: view.camera.target, radius: Map3DStreaming.sight(of: view.camera),
                               seeing: overBudget ? view.camera : nil, ahead: ahead?())
        self.window = window
        if !drop.isEmpty { view.remove(drop) }
    }
}
