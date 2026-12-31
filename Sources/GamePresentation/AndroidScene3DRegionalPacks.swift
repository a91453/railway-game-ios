import Foundation
import GameCore

/// Decision 1716 (ANDROID-P20-REGIONAL-M3DA-PACK-ENCODERS): the 3D packs
/// Android's Play Asset Delivery packs carry, one for each live map (Taiwan
/// has two besides the bundled one, decision 1983): the real landmarks of
/// the region and a few of its representative trains,
/// in the same `M3DA` v2 binary and `SURF_*` codes as the bundled Taipei
/// pack (``AndroidScene3DPack``, decisions 1184 and 1702).
///
/// Taipei's pack is the bundled one, byte for byte, laid out in its
/// world's scene. Every other region's pack is laid out by itself: each
/// landmark is a mesh of its own, its middle on the origin and its floor
/// at 0 (Filament axes: x east, y up, z south), and stood where it is at
/// run time from ``PackManifest/anchors``; each train car is the far model
/// the Taipei pack uses too, its nose along x.
///
/// Only the four live map regions (Taiwan, Hong Kong, Kansai, Kyushu) and
/// the free Rovaniemi map have a pack; no other map is listed here.
public enum AndroidScene3DRegionPack: String, CaseIterable, Sendable {
    /// The bundled Taipei pack (``AndroidScene3DPack/encodeTaipeiPack(for:)``).
    case taipei
    /// Decision 1983: northern Taiwan's landmarks (from Hsinchu north) that
    /// the bundled Taipei pack does not carry, a download beside it.
    case taipeiNorth
    /// Taiwan south of Hsinchu: Taichung, Changhua, Nantou, Chiayi,
    /// Tainan, Kaohsiung, Pingtung and Taitung.
    case taiwanSouth
    case kansai
    /// The Fukuoka map (Kyushu).
    case kyushu
    case hongKong
    case rovaniemi

    /// The pack's file name in its asset pack.
    public var fileName: String { "\(rawValue)_pack.m3da" }

    /// Whether its meshes are laid out in a world's scene (Taipei's) and
    /// so need that world to be made.
    public var needsWorld: Bool { self == .taipei }
}

public enum AndroidScene3DRegionalPacks {
    /// Where a landmark mesh of a pack stands on its map.
    public struct Anchor: Equatable, Sendable {
        public let name: String
        public let latitude: Double
        public let longitude: Double
        /// How high its floor stands over the map's datum (metres); 0 to
        /// stand on the drawn ground.
        public let baseHeight: Float
        /// Decision 2289: for a station's landmark (``Map3DStationLandmark``),
        /// what it leaves of the generic stations under it; `nil` for any other.
        public var stationSuppression: StationSuppression?
    }

    /// Decision 2289: a station landmark as `_anchors.json` tells Android of
    /// it (`stationSuppression`): what of ``Map3DStationLandmark`` its drawing
    /// goes by. An anchors file from before it has none, and an app from
    /// before it passes it over.
    public struct StationSuppression: Codable, Equatable, Sendable {
        /// ``Map3DStationLandmark/suppressesPlatforms``: `none`, `elevated` or `all`.
        public let suppressesPlatforms: String
        /// ``Map3DStationLandmark/railHeight``: over its foot, which is ``sink`` under its floor.
        public let railHeight: Float?
        public let keepsBelow: Float
        public let maxRailAboveGround: Float?
        public let platformReach: Float
        public let sink: Float
        /// The convex outline of its far model, the one iOS tells its stations
        /// by (``Map3DScene/Builder/StationLandmarkPlace/plan``): metres east
        /// and south of its place, to 10 cm.
        public let footprint: [[Float]]

        init?(_ registration: Map3DLandmarkRegistration) {
            guard let station = registration.station else { return nil }
            suppressesPlatforms = switch station.suppressesPlatforms {
            case .none: "none"
            case .elevated: "elevated"
            case .all: "all"
            }
            railHeight = station.railHeight
            keepsBelow = station.keepsBelow
            maxRailAboveGround = station.maxRailAboveGround
            platformReach = station.platformReach
            sink = registration.sink
            func tenths(_ metres: Float) -> Float { (metres * 10).rounded() / 10 }
            footprint = LandmarkMesh.convexHull(registration.model(full: false).vertices.map { (tenths($0.x), tenths(-$0.y)) }).map { [$0.x, $0.y] }
        }
    }

    public struct PackManifest: Equatable, Sendable {
        public let region: AndroidScene3DRegionPack
        public let fileName: String
        public let landmarkMeshNames: [String]
        public let trainMeshNames: [String]
        /// Decision 2357: the far models the skyline draws past the built
        /// land (``skylinePrefix``), each of a landmark of this pack.
        public let skylineMeshNames: [String]
        /// Where each landmark mesh stands; empty for Taipei's, whose
        /// landmarks are laid out in its world's scene.
        public let anchors: [Anchor]
        public let totalVertices: Int
        public let totalTriangles: Int
        public let byteCount: Int
    }

    /// The latitude from which a Taiwan landmark is northern Taiwan's
    /// (``AndroidScene3DRegionPack/taipeiNorth``, unless the bundled pack has
    /// it), not ``AndroidScene3DRegionPack/taiwanSouth``'s (Hsinchu's south edge).
    static let taiwanSouthNorthEdge = 24.5

    /// The `defaultSurface` of a train car's mesh (`SURF_TRAIN_BODY`),
    /// which tells a pack's train meshes from its landmarks'.
    static let trainSurface: UInt8 = 13

    /// Decision 2357: before a landmark's name, its far model's: only those
    /// of ``Map3DSkylineBeacons/catalog`` have one in a pack, and it has no
    /// anchor of its own, so an app from before it passes it over.
    static let skylinePrefix = "skyline-"

    /// Decision 2227: automatically derives each region's train set keys
    /// (``Map3DTrainSet/byKey``) from its live real lines
    /// (``RealBranchLine/urbanLines``, ``RealBranchLine/names``,
    /// ``RealBranchLine/overseasLines``, ``TrainAppearanceOverrideRegistry``)
    /// and their stock, run and variant rules (``RealLineStock/allSetKeys(ofRealLine:)``,
    /// ``Map3DRealTrains``, ``Map3DTrainSet/variant(of:number:locked:)``),
    /// deduplicated and sorted for deterministic encoding. Each set is drawn
    /// by its far model where it has one (``trainSet(_:)``). Taipei's bundled
    /// pack carries its own APK train meshes and returns `[]`.
    static func trainKeys(of region: AndroidScene3DRegionPack) -> [String] {
        guard region != .taipei else { return [] }
        var rawKeys = Set<String>()
        for realLineID in realLineIDs(of: region) {
            rawKeys.formUnion(setKeys(ofRealLine: realLineID))
        }
        switch region {
        case .hongKong:
            rawKeys.formUnion(Map3DShowcase.catalog.filter { $0.category == .hongKong }.map(\.key))
        case .rovaniemi:
            rawKeys.formUnion(Map3DShowcase.catalog.filter { $0.category == .finland }.map(\.key))
        case .kyushu:
            // Preserved from decision 1716: Nishitetsu Kaizuka Line has a
            // registered Kyushu train model before its line goes on sale.
            rawKeys.insert(Map3DFukuokaKaizukaLine.key)
        case .taipei, .taipeiNorth, .taiwanSouth, .kansai:
            break
        }
        var expanded = Set<String>()
        for key in rawKeys {
            expanded.formUnion(expandedVariantKeys(of: key))
        }
        return expanded.filter { $0 != "metroGeneric" && trainSet($0) != nil }.sorted()
    }

    /// Northern-only Taiwan urban/metro systems (at or north of ``taiwanSouthNorthEdge``).
    private static let taiwanNorthOnlySystems: Set<String> = ["trtc", "mrt", "tymc", "sanying", "ntdlrt", "ntalrt"]

    /// Southern-only Taiwan urban/metro/mountain systems (south of ``taiwanSouthNorthEdge``).
    private static let taiwanSouthOnlySystems: Set<String> = ["tmrt", "krtc", "afr", RealBranchLine.afr]

    /// TRA lines that lie strictly north of ``taiwanSouthNorthEdge``.
    private static let taiwanNorthOnlyTRANetworks: Set<String> = ["PINGXI", "NEIWAN", "SHENAO", "LIUJIA", RealBranchLine.yilanNetwork]

    /// TRA lines that lie strictly south of ``taiwanSouthNorthEdge``.
    private static let taiwanSouthOnlyTRANetworks: Set<String> = [
        "JIJI", "SHALUN", RealBranchLine.taitungNetwork, RealBranchLine.southLinkNetwork, RealBranchLine.pingtungNetwork,
    ]

    /// Real line IDs (`"system:network"`, as ``RealLineStock`` expects)
    /// belonging to `region`.
    private static func realLineIDs(of region: AndroidScene3DRegionPack) -> [String] {
        switch region {
        case .taipei:
            return []
        case .taipeiNorth, .taiwanSouth:
            var ids: [String] = []
            for rail in RealBranchLine.urbanLines {
                let id = "\(RealBranchLine.dataSystem(of: rail.system)):\(rail.network)"
                if belongsToTaiwanRegion(realLineID: id, region: region) {
                    ids.append(id)
                }
            }
            for network in RealBranchLine.names.keys.sorted() {
                let id = "tra:\(network)"
                if belongsToTaiwanRegion(realLineID: id, region: region) {
                    ids.append(id)
                }
            }
            for option in TrainAppearanceOverrideRegistry.options(in: .taiwan) {
                for id in option.allSourceRealLineIDs where belongsToTaiwanRegion(realLineID: id, region: region) {
                    ids.append(id)
                }
            }
            return ids
        case .kansai:
            return overseasRealLineIDs(of: .kansai, iapRegion: .kansai)
        case .kyushu:
            return overseasRealLineIDs(of: .fukuoka, iapRegion: .kyushuYamaguchi)
        case .hongKong:
            return overseasRealLineIDs(of: .hongKong, iapRegion: .hongKong)
        case .rovaniemi:
            return overseasRealLineIDs(of: .rovaniemi, iapRegion: nil)
        }
    }

    private static func belongsToTaiwanRegion(realLineID: String, region: AndroidScene3DRegionPack) -> Bool {
        guard let colon = realLineID.firstIndex(of: ":") else { return false }
        let system = String(realLineID[..<colon])
        let network = String(realLineID[realLineID.index(after: colon)...])
        switch region {
        case .taipeiNorth:
            if taiwanSouthOnlySystems.contains(system) { return false }
            if system == "tra" && taiwanSouthOnlyTRANetworks.contains(network) { return false }
            return true
        case .taiwanSouth:
            if taiwanNorthOnlySystems.contains(system) { return false }
            if system == "tra" && taiwanNorthOnlyTRANetworks.contains(network) { return false }
            return true
        case .taipei, .kansai, .kyushu, .hongKong, .rovaniemi:
            return false
        }
    }

    private static func overseasRealLineIDs(of map: OverseasMap, iapRegion: IAPRegion?) -> [String] {
        var ids: [String] = []
        for rail in RealBranchLine.overseasLines {
            guard map.systems.contains(rail.system) else { continue }
            // Sanyo Shinkansen is split across Fukuoka (`SY`, Hakata–Shin-Iwakuni)
            // and Kansai (`SYK`, Shin-Kobe–Shin-Osaka).
            if rail.system == "sanyoshinkansen" {
                let isKansaiSection = RealLineBundle.crossSystemGroup["\(rail.system):\(rail.network)"] == "kansaiShinkansen"
                if (map == .kansai) != isKansaiSection { continue }
            }
            ids.append("\(RealBranchLine.dataSystem(of: rail.system)):\(rail.network)")
        }
        if let iapRegion {
            for option in TrainAppearanceOverrideRegistry.options(in: iapRegion) {
                ids.append(contentsOf: option.allSourceRealLineIDs)
            }
        }
        return ids
    }

    /// Every train set key drawn on `realLineID`: its static formation
    /// (primary, alternate and per-run sets) plus dynamic run dispatchers
    /// (Taoyuan Airport MRT express, TRA eastern/southern express runs,
    /// Finland VR Sr2/Sr3 intercity and sleeper compositions).
    private static func setKeys(ofRealLine id: String) -> Set<String> {
        var keys = RealLineStock.allSetKeys(ofRealLine: id)
        let system = id.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
        if system == "tymc" {
            keys.insert(Map3DTrainSet.taoyuanAirport2000Key)
        } else if system == "vr" {
            for prefix in ["IC", "PYO"] {
                for number in 0..<8 {
                    keys.insert(Map3DRealTrains.finland(train: "\(prefix) \(number)").key)
                }
            }
        }
        if id == RealBranchLine.yilanLine {
            for run in YilanLineExpressRuns.runs {
                if let key = Map3DRealTrains.traFormation(model: run.model)?.key {
                    keys.insert(key)
                }
            }
        }
        if id == RealBranchLine.southLinkLine,
           let blueKey = Map3DRealTrains.traFormation(model: Map3DRealTrains.blueTrainModel)?.key {
            keys.insert(blueKey)
        }
        if let trunkRuns = TaiwanTrunkExpressRuns.byLine[id] {
            for runs in trunkRuns.values {
                for run in runs {
                    if let key = Map3DRealTrains.traFormation(model: run.model)?.key {
                        keys.insert(key)
                    }
                }
            }
        }
        return keys
    }

    /// Expands a train set key across its runtime fleet splits
    /// (``Map3DTrainSet/variant(of:number:locked:)``), keeping the key itself.
    private static func expandedVariantKeys(of key: String) -> Set<String> {
        var keys: Set<String> = [key]
        // 0..<20 covers every modulus used by `Map3DTrainSet.variant(of:number:locked:)`
        // (2, 3, 4, 8 and 20).
        for number in 0..<20 {
            keys.insert(Map3DTrainSet.variant(of: key, number: number))
        }
        return keys
    }

    /// A landmark of a region pack: its mesh in its own metres and where it stands.
    private struct Landmark {
        let anchor: Anchor
        let mesh: Map3DMesh
    }

    /// What the bundled Taipei pack carries: the registered landmarks' ids
    /// and the older enum's cases.
    private static var bundledTaipei: (ids: Set<String>, older: Set<Map3DTaipeiLandmark>) {
        var ids = Set<String>(), older = Set<Map3DTaipeiLandmark>()
        for landmark in AndroidScene3DPack.bundledTaipeiLandmarks {
            switch landmark {
            case .older(let landmark, _): older.insert(landmark)
            case .registered(let registration): ids.insert(registration.id)
            }
        }
        return (ids, older)
    }

    /// Whether a landmark at `latitude` is on `region`'s side of
    /// ``taiwanSouthNorthEdge``; always, for a region that is no part of Taiwan.
    private static func stands(latitude: Double, in region: AndroidScene3DRegionPack) -> Bool {
        switch region {
        case .taipeiNorth: latitude >= taiwanSouthNorthEdge
        case .taiwanSouth: latitude < taiwanSouthNorthEdge
        case .taipei, .kansai, .kyushu, .hongKong, .rovaniemi: true
        }
    }

    /// The region's landmarks, in the registry's order
    /// (``Map3DLandmarkRegistry/landmarks``) and then the older enums'.
    private static func landmarks(of region: AndroidScene3DRegionPack) -> [Landmark] {
        let map: String
        switch region {
        case .taipei: return []
        case .taipeiNorth, .taiwanSouth: map = "taiwan"
        case .kansai: map = OverseasMap.kansai.packFolder
        case .kyushu: map = OverseasMap.fukuoka.packFolder
        case .hongKong: map = OverseasMap.hongKong.packFolder
        case .rovaniemi: map = OverseasMap.rovaniemi.packFolder
        }
        let bundled = bundledTaipei
        let origin = Map3DPoint(0, 0, 0)
        var out: [Landmark] = Map3DLandmarkRegistry.landmarks
            .filter { $0.map == map && stands(latitude: $0.latitude, in: region) && !(region == .taipeiNorth && bundled.ids.contains($0.id)) }
            .map { registration in
                // Its foot `sink` below its floor, so its floor is at 0.
                Landmark(
                    anchor: Anchor(name: registration.id, latitude: registration.latitude, longitude: registration.longitude,
                                   baseHeight: registration.baseHeight, stationSuppression: StationSuppression(registration)),
                    mesh: registration.model(full: true).placed(origin: origin, ground: -registration.sink, rotation: 0))
            }
        switch region {
        case .hongKong:
            out += Map3DHongKongLandmark.allCases.map { landmark in
                Landmark(
                    anchor: Anchor(name: landmark.rawValue, latitude: landmark.latitude, longitude: landmark.longitude,
                                   baseHeight: landmark.baseHeight),
                    mesh: landmark.model(full: true).placed(origin: origin, ground: 0, rotation: 0))
            }
        case .taipeiNorth, .taiwanSouth:
            out += Map3DTaipeiLandmark.allCases.filter {
                stands(latitude: $0.latitude, in: region) && !(region == .taipeiNorth && bundled.older.contains($0))
            }.map { landmark in
                Landmark(
                    anchor: Anchor(name: "\(landmark)", latitude: landmark.latitude, longitude: landmark.longitude, baseHeight: 0),
                    mesh: landmark.model(full: true).placed(origin: origin, ground: 0, rotation: landmark.rotation))
            }
        case .taipei, .kansai, .kyushu, .rovaniemi:
            break
        }
        return out
    }

    /// The far set of the train `key`, or its own set when it has none.
    private static func trainSet(_ key: String) -> Map3DTrainSet? {
        Map3DTrainSet.byKey[key + "Far"] ?? Map3DTrainSet.byKey[key]
    }

    /// The pack's meshes, in the order they are encoded: landmarks first,
    /// the skyline's far models, then the trains' cars, each set's in its pack order. Taipei's are
    /// ``AndroidScene3DPack``'s own, laid out in `world`'s scene, and none
    /// without a world.
    public static func entries(for region: AndroidScene3DRegionPack, world: GameWorld? = nil) -> [AndroidScene3DPack.Entry] {
        contents(of: region, world: world).entries
    }

    /// The pack's meshes and its landmarks' anchors.
    private static func contents(of region: AndroidScene3DRegionPack, world: GameWorld?)
        -> (entries: [AndroidScene3DPack.Entry], anchors: [Anchor]) {
        if region == .taipei {
            return (world.flatMap(AndroidScene3DPack.taipeiEntries(for:)) ?? [], [])
        }
        let landmarks = landmarks(of: region)
        var entries = landmarks.map { landmark in
            AndroidScene3DPack.Entry(name: landmark.anchor.name, vertices: landmark.mesh.vertices, indices: landmark.mesh.indices)
        }
        entries += Map3DSkylineBeacons.catalog.compactMap { beacon in
            guard landmarks.contains(where: { $0.anchor.name == beacon.id }), let mesh = Map3DSkylineBeacons.farMesh(beacon.id) else { return nil }
            return AndroidScene3DPack.Entry(name: skylinePrefix + beacon.id, vertices: mesh.vertices, indices: mesh.indices)
        }
        let cars = trainKeys(of: region).flatMap { trainSet($0)?.models() ?? [] }.filter { !$0.vertices.isEmpty }
        // Decision 2481: each car's shade worked out on whichever core is free.
        entries += Map3DParallel.map(cars.count) { AndroidScene3DPack.trainEntry(named: cars[$0].name, model: cars[$0]) }
        return (entries, landmarks.map(\.anchor))
    }

    /// The region's pack; Taipei's is ``AndroidScene3DPack/encodeTaipeiPack(for:)``'s,
    /// and empty without a world.
    public static func encode(_ region: AndroidScene3DRegionPack, world: GameWorld? = nil) -> Data {
        if region == .taipei {
            return world.map(AndroidScene3DPack.encodeTaipeiPack(for:)) ?? Data()
        }
        return AndroidScene3DPack.encode(entries(for: region))
    }

    /// What the region's pack holds.
    public static func manifest(for region: AndroidScene3DRegionPack, world: GameWorld? = nil) -> PackManifest {
        let (entries, anchors) = contents(of: region, world: world)
        let meshes = AndroidScene3DPack.packed(entries)
        return PackManifest(
            region: region,
            fileName: region.fileName,
            landmarkMeshNames: entries.filter { $0.defaultSurface != trainSurface && !$0.name.hasPrefix(skylinePrefix) }.map(\.name),
            trainMeshNames: entries.filter { $0.defaultSurface == trainSurface }.map(\.name),
            skylineMeshNames: entries.map(\.name).filter { $0.hasPrefix(skylinePrefix) },
            anchors: anchors,
            totalVertices: meshes.reduce(0) { $0 + $1.vertices.count },
            totalTriangles: meshes.reduce(0) { $0 + $1.indices.count / 3 },
            byteCount: AndroidScene3DPack.encode(meshes: meshes).count)
    }
}
