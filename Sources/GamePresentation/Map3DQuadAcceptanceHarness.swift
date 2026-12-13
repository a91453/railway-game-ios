// Decision 1375. Compare captures off the render path. No fault injection
// or device sampling lives here.

/// Byte-wise FNV-1a. Encode integers low byte first and prefix UTF-8 fields
/// with their byte counts so two adjacent fields cannot run together.
struct QuadFNV1a64: Sendable {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func add(bytes: some Sequence<UInt8>) {
        for byte in bytes {
            value = (value ^ UInt64(byte)) &* 0x100_0000_01b3
        }
    }

    mutating func add(_ number: UInt64) {
        withUnsafeBytes(of: number.littleEndian) { add(bytes: $0) }
    }

    mutating func add(_ text: String) {
        add(UInt64(text.utf8.count))
        add(bytes: text.utf8)
    }
}

/// One pass of the unchanged scene (or its isolated old lines). Include
/// the camera script in the scene ID and give repeated passes distinct IDs.
struct QuadPassDrawLedger: Equatable, Sendable {
    struct Key: Hashable, Comparable, Sendable {
        let device: String
        let scene: String
        let frameIndex: Int
        let pass: String

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.device, lhs.scene, lhs.frameIndex, lhs.pass) < (rhs.device, rhs.scene, rhs.frameIndex, rhs.pass)
        }
    }

    /// One entry per actual draw. Classify once, in decreasing priority
    /// indirect, instanced, indexed, non-indexed. Keep both counts even
    /// for a draw that is both indexed and instanced.
    struct Command: Equatable, Sendable {
        enum Kind: UInt8, Sendable {
            case indexed = 1, nonIndexed, instanced, indirect
        }

        var batch: String
        var kind: Kind
        var oldLineIndices: UInt32
        var oldLineInstances: UInt32
    }

    let key: Key
    var commands: [Command]
    var triangles: UInt64
    var uploadedBytes: UInt64
    var visible: [String]
    /// Additional empty encoders recorded under this pass ID.
    var extraEmptyPasses: UInt32 = 0

    var draws: Int { commands.count }
    var indexed: Int { commands.count { $0.kind == .indexed } }
    var nonIndexed: Int { commands.count { $0.kind == .nonIndexed } }
    var instanced: Int { commands.count { $0.kind == .instanced } }
    var indirect: Int { commands.count { $0.kind == .indirect } }
    var oldLineIndices: UInt64 { commands.reduce(0) { $0 + UInt64($1.oldLineIndices) } }
    var oldLineInstances: UInt64 { commands.reduce(0) { $0 + UInt64($1.oldLineInstances) } }

    /// For recording the capture. Acceptance always checks the fields.
    var signature: UInt64 {
        var hash = QuadFNV1a64()
        hash.add(key.device)
        hash.add(key.scene)
        hash.add(UInt64(bitPattern: Int64(key.frameIndex)))
        hash.add(key.pass)
        hash.add(UInt64(draws))
        for command in commands {
            hash.add(command.batch)
            hash.add(UInt64(command.kind.rawValue))
            hash.add(UInt64(command.oldLineIndices))
            hash.add(UInt64(command.oldLineInstances))
        }
        hash.add(triangles)
        hash.add(uploadedBytes)
        hash.add(UInt64(extraEmptyPasses))
        hash.add(UInt64(visible.count))
        for item in visible { hash.add(item) }
        return hash.value
    }

    enum Difference: Equatable, Sendable {
        case noCapture
        case duplicate(Key)
        case missingPass(Key, first: Command?)
        case addedPass(Key, first: Command?)
        case command(Key, index: Int, before: Command?, after: Command?, drawDelta: Int)
        case emptyPasses(Key)
        case triangles(Key)
        case uploadedBytes(Key)
        case visible(Key)
    }

    /// First discrepancy per key, in reproducible order. Both sides of
    /// the first divergent command identify the batch even for deletions.
    static func compare(before: [Self], after: [Self]) -> [Difference] {
        let old = Dictionary(grouping: before, by: \.key)
        let new = Dictionary(grouping: after, by: \.key)
        let keys = Set(old.keys).union(new.keys)
        guard !keys.isEmpty else { return [.noCapture] }
        return keys.sorted().compactMap { key in
            let lhs = old[key] ?? [], rhs = new[key] ?? []
            guard lhs.count <= 1, rhs.count <= 1 else { return .duplicate(key) }
            guard let baseline = lhs.first else { return .addedPass(key, first: rhs.first?.commands.first) }
            guard let candidate = rhs.first else { return .missingPass(key, first: baseline.commands.first) }
            return baseline.firstDifference(from: candidate)
        }
    }

    private func firstDifference(from candidate: Self) -> Difference? {
        let delta = candidate.draws - draws
        for index in 0..<max(draws, candidate.draws) {
            let old = index < draws ? commands[index] : nil
            let new = index < candidate.draws ? candidate.commands[index] : nil
            guard let old, let new, old.batch == new.batch, old.kind == new.kind,
                  new.oldLineIndices >= old.oldLineIndices, new.oldLineInstances >= old.oldLineInstances else {
                return .command(key, index: index, before: old, after: new, drawDelta: delta)
            }
        }
        if candidate.extraEmptyPasses > extraEmptyPasses { return .emptyPasses(key) }
        if candidate.triangles != triangles { return .triangles(key) }
        if candidate.uploadedBytes != uploadedBytes { return .uploadedBytes(key) }
        if candidate.visible != visible { return .visible(key) }
        return nil
    }
}

enum QuadFrameImageComparator: Sendable {
    struct Frame: Sendable {
        let width: Int
        let height: Int
        var rgba8: [UInt8]

        var signature: UInt64 {
            var hash = QuadFNV1a64()
            hash.add(bytes: rgba8)
            return hash.value
        }
    }

    enum Region: Sendable {
        case protected, projection, shadow, occlusion
    }

    enum InvalidCapture: Error {
        case dimensions, bufferSize, maskSize
    }

    struct Difference: Equatable, Sendable {
        let changedPixels: Int
        let maxChannelDelta: Int
        let allowedChangedPixels: Int
        var passed: Bool { changedPixels == 0 && maxChannelDelta == 0 }
    }

    /// Tightly packed RGBA8 in the same colour space. Only mixed composites
    /// take a predeclared region per pixel. Compare isolated old lines unmasked.
    static func compare(before: Frame, after: Frame, mask: [Region]? = nil) throws -> Difference {
        let (pixels, overflow) = before.width.multipliedReportingOverflow(by: before.height)
        guard before.width > 0, before.height > 0, !overflow, pixels <= Int.max / 4,
              before.width == after.width, before.height == after.height else { throw InvalidCapture.dimensions }
        guard before.rgba8.count == pixels * 4, after.rgba8.count == pixels * 4 else { throw InvalidCapture.bufferSize }
        if let mask, mask.count != pixels { throw InvalidCapture.maskSize }

        var changed = 0, largest = 0, allowed = 0
        for pixel in 0..<pixels {
            var delta = 0
            for channel in 0..<4 {
                let index = pixel * 4 + channel
                delta = max(delta, abs(Int(before.rgba8[index]) - Int(after.rgba8[index])))
            }
            guard delta > 0 else { continue }
            if let mask, mask[pixel] != .protected {
                allowed += 1
            } else {
                changed += 1
                largest = max(largest, delta)
            }
        }
        return Difference(changedPixels: changed, maxChannelDelta: largest, allowedChangedPixels: allowed)
    }
}

/// Evidence from four deliberately faulty captures. The structural
/// checks also catch errors when the affected geometry is hidden.
struct QuadNegativeControlChecks: Sendable {
    let pixel: QuadFrameImageComparator.Difference
    let draws: [QuadPassDrawLedger.Difference]
    let foreignFace: FaceBinding?
    let duplicateSupport: Support?

    var allDetected: Bool {
        let extraDraw = draws.contains { difference in
            if case .command(_, _, _, _, 1) = difference { return true }
            return false
        }
        return pixel.changedPixels == 1 && pixel.maxChannelDelta == 1
            && extraDraw && foreignFace != nil && duplicateSupport != nil
    }

    struct FaceBinding: Equatable, Sendable {
        let faceID: String
        let lineID: String
        var groupID: String
    }

    /// Look up the permitted line independently of the captured bindings.
    static func firstForeignFace(_ bindings: [FaceBinding], lineByGroup: [String: String]) -> FaceBinding? {
        bindings.first { lineByGroup[$0.groupID] != $0.lineID }
    }

    struct Support: Equatable, Sendable {
        var id: String
        let x: Int
        let y: Int
        let level: Int
    }

    /// Each physical support is emitted once, including at a stacked crossing.
    static func firstDuplicateSupport(_ supports: [Support]) -> Support? {
        var seen = Set<String>()
        return supports.first { !seen.insert($0.id).inserted }
    }
}

/// Seven checkpoints in route order. The laid line retains intervening stops.
struct QuadSliceAcceptanceReport: Sendable {
    enum Station: String, CaseIterable, Sendable {
        case takatsuki = "高槻", ibaraki = "茨木", higashiYodogawa = "東淀川"
        case shinOsaka = "新大阪", osaka = "大阪", tsukamoto = "塚本", amagasaki = "尼崎"
    }

    enum Dimension: CaseIterable, Hashable, Sendable {
        case canLay, canRun, platformsAndTransfersCorrect, canSaveLoad, canRender
        /// Requires independent iOS Metal and Android Filament device evidence.
        case bothPlatformsVerified
    }

    enum Status: Sendable {
        case unverified, failed, verified
    }

    struct Blocker: Equatable, Sendable {
        let station: Station
        let dimension: Dimension
        let status: Status
    }

    var results: [Station: [Dimension: Status]] = [:]

    var blockers: [Blocker] {
        Station.allCases.flatMap { station in
            Dimension.allCases.compactMap { dimension -> Blocker? in
                let status = results[station]?[dimension] ?? .unverified
                return status == .verified ? nil : Blocker(station: station, dimension: dimension, status: status)
            }
        }
    }

    var canShip: Bool { blockers.isEmpty }
}
