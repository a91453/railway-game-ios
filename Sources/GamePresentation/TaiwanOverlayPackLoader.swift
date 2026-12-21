// Decision 1785: the Taiwan extra-layers pack (`mappack-taiwan-plus`) at
// run time. A pack is a folder: `pack.json` (its id, format version, and
// each file's size and SHA-256), the detached Ed25519 signature of that
// `pack.json` (`pack.sig`), and up to four `TWX1` containers of decision
// 1573, one a layer. ``PrivateMapPack/load(from:signature:trustedKeys:expectedFormatVersion:)``
// takes it whole or not at all: any check that fails leaves every layer
// empty with a short clue, and nothing throws. ``TaiwanOverlayPackStore``
// keeps what was loaded and whether the player turned it on (off by
// default); every reader answers empty while it is off, so the map is
// drawn bit for bit as without a pack.

import Foundation

/// Decision 1785: an optional pack of extra layers for a map, apart from
/// ``OverseasMap`` (no save, map picker or flight reads it).
public enum ExtraMapPack: String, CaseIterable, Hashable, Sendable {
    case taiwanPlus = "taiwan-plus"

    /// Its asset pack ID on App Store Connect (`mappack-<folder>`).
    public var assetPackID: String { "mappack-" + folder }

    /// The folder its files are downloaded to.
    public var folder: String { rawValue }

    /// The map it adds to (``Map3DLandmarkRegistration/map``).
    public var map: String { "taiwan" }
}

/// Decision 1785: an extra pack's `pack.json`.
public struct PrivateMapPackManifest: Codable, Equatable, Sendable {
    /// ``ExtraMapPack``'s raw value.
    public var id: String
    public var formatVersion: Int
    /// When it was built (shown in a clue only).
    public var built: String
    /// Each file's size in bytes, by name.
    public var bytes: [String: Int64]
    /// Each file's SHA-256, 64 lowercase hexadecimal digits, by name.
    public var sha256: [String: String]
    /// How many records each layer holds, by file name (for a clue only).
    public var records: [String: Int]

    public init(id: String, formatVersion: Int, built: String, bytes: [String: Int64], sha256: [String: String],
                records: [String: Int] = [:]) {
        self.id = id
        self.formatVersion = formatVersion
        self.built = built
        self.bytes = bytes
        self.sha256 = sha256
        self.records = records
    }
}

/// Decision 1785: an extra pack read from its folder and checked.
public struct PrivateMapPack: Equatable, Sendable {
    /// The file of each layer in the pack's folder.
    public static let layerFiles: [(name: String, layer: TaiwanOverlayLayer)] = [
        ("heights.twx", .heights),
        ("meshes-rail-corridor.twx", .railCorridor),
        ("meshes-city.twx", .cityLandmarks),
        ("names.twx", .placeNames),
    ]
    public static let manifestFile = "pack.json"
    public static let signatureFile = "pack.sig"
    /// A `pack.json` larger than this is refused unread.
    public static let maximumManifestBytes = 1024 * 1024
    /// A `pack.sig` larger than this is refused unread (Ed25519 is 64 B).
    public static let maximumSignatureBytes = 1024

    /// The checked `pack.json`, `nil` when refused.
    public let manifest: PrivateMapPackManifest?
    /// The layers read; all empty, with a clue, when refused.
    public let overlay: TaiwanOverlayPackStore.LoadedOverlay

    /// Why it was refused, or `nil` when it loaded.
    public var clue: String? { overlay.clue }

    static func refused(_ clue: String) -> PrivateMapPack {
        PrivateMapPack(manifest: nil, overlay: TaiwanOverlayPackStore.LoadedOverlay(clue: clue))
    }

    /// Reads the pack at `root`: `pack.json` signed by one of
    /// `trustedKeys` (with `signature`, or `pack.sig` beside it when
    /// `nil`), of ``ExtraMapPack/taiwanPlus`` and `expectedFormatVersion`;
    /// every file it lists at exactly its size and SHA-256; then each
    /// layer's container (one with a `<name>.sig` of its own checked
    /// against `trustedKeys` too). A layer the pack does not have is empty.
    /// Any failure gives the empty pack and its clue.
    public static func load(from root: URL, signature: Data? = nil,
                            trustedKeys: [[UInt8]] = TaiwanOverlayReader.trustedKeys,
                            expectedFormatVersion: Int = 1) -> PrivateMapPack {
        let manifestURL = root.appendingPathComponent(manifestFile)
        guard let manifestSize = size(of: manifestURL) else { return refused("pack.json: missing") }
        guard manifestSize <= Int64(maximumManifestBytes) else { return refused("pack.json: too large") }
        guard let manifestData = try? Data(contentsOf: manifestURL) else { return refused("pack.json: unreadable") }
        let signatureData: Data
        if let signature {
            signatureData = signature
        } else {
            let signatureURL = root.appendingPathComponent(signatureFile)
            guard let signatureSize = size(of: signatureURL) else { return refused("pack.sig: missing") }
            guard signatureSize <= Int64(maximumSignatureBytes) else { return refused("pack.json: bad signature") }
            guard let data = try? Data(contentsOf: signatureURL) else { return refused("pack.sig: unreadable") }
            signatureData = data
        }
        guard !trustedKeys.isEmpty else { return refused("pack.json: no trusted key") }
        let signatureBytes = [UInt8](signatureData), manifestBytes = [UInt8](manifestData)
        guard trustedKeys.contains(where: { key in
            TaiwanOverlayCrypto.ed25519Verify(signature: signatureBytes, message: manifestBytes, publicKey: key)
        }) else { return refused("pack.json: bad signature") }

        guard let manifest = try? JSONDecoder().decode(PrivateMapPackManifest.self, from: manifestData) else {
            return refused("pack.json: not a pack manifest")
        }
        guard manifest.id == ExtraMapPack.taiwanPlus.rawValue else { return refused("pack.json: id \(manifest.id)") }
        guard manifest.formatVersion == expectedFormatVersion else {
            return refused("pack.json: format \(manifest.formatVersion), not \(expectedFormatVersion)")
        }
        guard Set(manifest.bytes.keys) == Set(manifest.sha256.keys) else {
            return refused("pack.json: sizes and hashes list different files")
        }

        var verified: [String: [UInt8]] = [:]
        for name in manifest.bytes.keys.sorted() {
            guard isPlainName(name), name != manifestFile, name != signatureFile else { return refused("\(name): not a pack file name") }
            let listed = manifest.bytes[name] ?? -1
            guard let hash = manifest.sha256[name], isHash(hash) else { return refused("\(name): bad hash in pack.json") }
            guard (0...Int64(TaiwanOverlaySpec.maximumBytes)).contains(listed) else { return refused("\(name): too large") }
            let url = root.appendingPathComponent(name)
            guard let found = size(of: url) else { return refused("\(name): missing") }
            guard found == listed else { return refused("\(name): \(found) bytes, not \(listed)") }
            guard let data = try? Data(contentsOf: url), Int64(data.count) == listed else { return refused("\(name): unreadable") }
            let bytes = [UInt8](data)
            guard hex(TaiwanOverlayCrypto.sha256(bytes)) == hash else { return refused("\(name): bad sha256") }
            verified[name] = bytes
        }

        var overlay = TaiwanOverlayPackStore.LoadedOverlay()
        for (name, layer) in layerFiles {
            let url = root.appendingPathComponent(name)
            let signatureURL = root.appendingPathComponent(name + ".sig")
            let read: TaiwanOverlayPack
            do {
                if let ownSignature = verified[name + ".sig"] ?? contents(of: signatureURL) {
                    // Signed on its own: its signature decides.
                    guard let bytes = verified[name] ?? contents(of: url) else { return refused("\(name): missing") }
                    read = try TaiwanOverlayReader.read(bytes, signature: ownSignature, trustedKeys: trustedKeys, expecting: layer)
                } else if let bytes = verified[name] {
                    // Vouched for by the signed pack.json's hash, checked above
                    // (internal reader per decision 1596, reached only post-verify).
                    read = try TaiwanOverlayReader.read(bytes, expecting: layer)
                } else {
                    // Not in the pack: the layer is empty. A file pack.json
                    // does not list and no signature covers is not read.
                    continue
                }
            } catch let error as TaiwanOverlayError {
                return refused("\(name): \(error)")
            } catch {
                return refused("\(name): unreadable")
            }
            switch read {
            case .heights(let heights): overlay.heights = heights
            case .railCorridor(let meshes): overlay.railCorridor = meshes
            case .cityLandmarks(let meshes): overlay.cityLandmarks = meshes
            case .placeNames(let places): overlay.placeNames = places
            }
        }
        return PrivateMapPack(manifest: manifest, overlay: overlay)
    }

    private static func size(of url: URL) -> Int64? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attributes[.size] as? NSNumber)?.int64Value
    }

    private static func contents(of url: URL) -> [UInt8]? {
        guard let found = size(of: url), found <= Int64(TaiwanOverlaySpec.maximumBytes),
              let data = try? Data(contentsOf: url) else { return nil }
        return [UInt8](data)
    }

    /// A name in the pack's own folder: no folder, no parent, nothing hidden.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 128 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && !name.unicodeScalars.contains { scalar in scalar.value < 0x20 || scalar.value == 0x7F }
    }

    static func isHash(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { byte in (0x30...0x39).contains(byte) || (0x61...0x66).contains(byte) }
    }

    static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0xF)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// Decision 1785: the loaded Taiwan pack and the player's switch for it,
/// shared by the scene builder and the place names. Off by default, and
/// every reader answers empty while off.
public enum TaiwanOverlayPackStore {
    /// The four layers of a loaded pack.
    public struct LoadedOverlay: Equatable, Sendable {
        public var heights: TaiwanOverlayHeights?
        public var railCorridor: [TaiwanOverlayMesh]
        public var cityLandmarks: [TaiwanOverlayMesh]
        public var placeNames: [TaiwanOverlayPlace]
        /// Why the pack was refused, `nil` when it loaded.
        public var clue: String?

        public init(heights: TaiwanOverlayHeights? = nil, railCorridor: [TaiwanOverlayMesh] = [],
                    cityLandmarks: [TaiwanOverlayMesh] = [], placeNames: [TaiwanOverlayPlace] = [], clue: String? = nil) {
            self.heights = heights
            self.railCorridor = railCorridor
            self.cityLandmarks = cityLandmarks
            self.placeNames = placeNames
            self.clue = clue
        }

        public var isEmpty: Bool {
            (heights?.keys.isEmpty ?? true) && railCorridor.isEmpty && cityLandmarks.isEmpty && placeNames.isEmpty
        }
    }

    /// The most pack landmarks a map takes, and the most near triangles
    /// all of them and any one of them hold: meshes past these are left
    /// out, in record order (L2 before L3), so a pack never takes the
    /// scene past the landmarks' budget (decision 1018's continuation).
    public static let maximumLandmarks = 2_048
    public static let maximumTrianglesPerLandmark = 12_000
    public static let maximumNearTriangles = 400_000

    private struct Snapshot {
        var isEnabled = false
        var pack: LoadedOverlay?
        var registrations: [Map3DLandmarkRegistration] = []
        var changes = 0
    }

    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var snapshot = Snapshot()
    }

    private static let box = Box()

    private static func read<T>(_ body: (Snapshot) -> T) -> T {
        box.lock.lock()
        defer { box.lock.unlock() }
        return body(box.snapshot)
    }

    /// Whether the player turned the pack on (``LauncherPreferences/isTaiwanPlusEnabled``).
    public static var isEnabled: Bool { read { snapshot in snapshot.isEnabled } }

    /// The pack loaded, on or off.
    public static var loadedPack: LoadedOverlay? { read { snapshot in snapshot.pack } }

    /// Counts each change of what the readers answer, for a scene's key.
    public static var changes: Int { read { snapshot in snapshot.changes } }

    /// Sets the switch and the pack (`nil` for none). The landmarks are
    /// made here, once, outside the lock.
    public static func configure(enabled: Bool, pack: LoadedOverlay?) {
        let registrations = enabled ? pack.map(Self.registrations) ?? [] : []
        box.lock.lock()
        defer { box.lock.unlock() }
        let wasActive = box.snapshot.isEnabled && box.snapshot.pack != nil
        let isActive = enabled && pack != nil
        if wasActive != isActive || (isActive && box.snapshot.pack != pack) { box.snapshot.changes += 1 }
        box.snapshot.isEnabled = enabled
        box.snapshot.pack = pack
        box.snapshot.registrations = registrations
    }

    /// L1 while on, else `nil`.
    public static var activeHeights: TaiwanOverlayHeights? {
        read { snapshot in snapshot.isEnabled ? snapshot.pack?.heights : nil }
    }

    /// L4 while on, else empty.
    public static var activePlaces: [TaiwanOverlayPlace] {
        read { snapshot in snapshot.isEnabled ? snapshot.pack?.placeNames ?? [] : [] }
    }

    /// L2's drawable buildings and L3 while on, else empty.
    public static var activeLandmarks: [TaiwanOverlayMesh] {
        read { snapshot in
            guard snapshot.isEnabled, let pack = snapshot.pack else { return [] }
            return TaiwanOverlayRailCorridor.drawable(pack.railCorridor, studioStations: TaiwanOverlayRailCorridor.studioStationKeys)
                + pack.cityLandmarks
        }
    }

    /// The pack's landmarks as the scene places them, while on; else
    /// empty, at no cost.
    public static func activeLandmarkRegistrations() -> [Map3DLandmarkRegistration] {
        read { snapshot in snapshot.isEnabled ? snapshot.registrations : [] }
    }

    /// L2 (less the stations the studio has built) and L3 as landmarks of
    /// Taiwan's map, within the budget.
    static func registrations(_ pack: LoadedOverlay) -> [Map3DLandmarkRegistration] {
        let rail = TaiwanOverlayRailCorridor.drawable(pack.railCorridor, studioStations: TaiwanOverlayRailCorridor.studioStationKeys)
        let sources = rail.map { mesh in (prefix: "taiwan-plus-rail-", mesh: mesh) }
            + pack.cityLandmarks.map { mesh in (prefix: "taiwan-plus-city-", mesh: mesh) }
        var out: [Map3DLandmarkRegistration] = []
        var triangles = 0
        for source in sources {
            guard out.count < maximumLandmarks else { break }
            guard let registration = registration(source.mesh, id: source.prefix + String(source.mesh.recordID)) else { continue }
            let near = Self.shape(source.mesh.near)?.triangles ?? 0
            guard near <= maximumTrianglesPerLandmark, triangles + near <= maximumNearTriangles else { continue }
            triangles += near
            out.append(registration)
        }
        return out
    }

    /// One mesh as a landmark: its own palette (building colours only),
    /// glass and models, read straight from its bytes.
    static func registration(_ mesh: TaiwanOverlayMesh, id: String) -> Map3DLandmarkRegistration? {
        guard (1...TaiwanOverlaySpec.maximumMaterials).contains(mesh.palette.count),
              mesh.palette.allSatisfy({ colour in TaiwanOverlaySpec.allowedColours.contains(colour) }),
              mesh.glass.allSatisfy({ index in mesh.palette.indices.contains(index) }),
              let shape = shape(mesh.near), shape.triangles > 0 else { return nil }
        return Map3DLandmarkRegistration(
            id: id, map: ExtraMapPack.taiwanPlus.map,
            latitude: Double(mesh.latitudeE6) / 1e6, longitude: Double(mesh.longitudeE6) / 1e6,
            palette: mesh.palette, glass: mesh.glass,
            source: .bytes(near: Data(mesh.near), far: mesh.far.map { far in Data(far) }),
            size: shape.size)
    }

    /// A mesh's triangle count and size (metres east, north, up) from its
    /// landmark encoding, or `nil` when it is cut short.
    static func shape(_ bytes: [UInt8]) -> (triangles: Int, size: (x: Float, y: Float, z: Float))? {
        func u16(_ at: Int) -> Int? {
            guard at >= 0, at + 2 <= bytes.count else { return nil }
            return Int(UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8)
        }
        guard let vertices = u16(0), vertices > 0 else { return nil }
        var low: (x: Float, y: Float, z: Float) = (.infinity, .infinity, .infinity)
        var high: (x: Float, y: Float, z: Float) = (-.infinity, -.infinity, -.infinity)
        for vertex in 0..<vertices {
            let at = 2 + vertex * 6
            guard let x = u16(at), let y = u16(at + 2), let z = u16(at + 4) else { return nil }
            let point = (x: Float(Int16(truncatingIfNeeded: x)) / 100, y: Float(Int16(truncatingIfNeeded: y)) / 100, z: Float(z) / 100)
            low = (min(low.x, point.x), min(low.y, point.y), min(low.z, point.z))
            high = (max(high.x, point.x), max(high.y, point.y), max(high.z, point.z))
        }
        guard let triangles = u16(2 + vertices * 6) else { return nil }
        return (triangles, (high.x - low.x, high.y - low.y, high.z))
    }
}
