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
    }

    public struct PackManifest: Equatable, Sendable {
        public let region: AndroidScene3DRegionPack
        public let fileName: String
        public let landmarkMeshNames: [String]
        public let trainMeshNames: [String]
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

    /// The keys of each region's representative trains
    /// (``Map3DTrainSet/byKey``), each drawn by its far set where it has one.
    static func trainKeys(of region: AndroidScene3DRegionPack) -> [String] {
        switch region {
        case .taipei: []
        case .taipeiNorth: [Map3DTHSR700T.key, "puyuma", "emu3000", "emu900"]
        case .taiwanSouth: [Map3DTHSR700T.key, "puyuma", "emu900", "kaohsiung", "taichungGreen", Map3DKaohsiungCAF.key]
        case .kansai: [Map3DJRWest323.key, Map3DOsakaMetro30000.key, Map3DN700S.key, Map3DHankyu2300.key]
        case .kyushu: [Map3DN700SKamome.key, Map3DKyushu883.key, Map3DKyushu885.key, Map3DKyushu787.key,
                       Map3DFukuokaKaizukaLine.key]
        case .hongKong: [Map3DMTRUrbanLine.key, Map3DMTRAirportLine.expressKey, Map3DMTREastRailLine.key, Map3DMTRTuenMaLine.key]
        case .rovaniemi: [Map3DFinlandSr2.key, Map3DFinlandSr3.key, Map3DFinlandSleeper.key]
        }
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
                                   baseHeight: registration.baseHeight),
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
    /// then the trains' cars, each set's in its pack order. Taipei's are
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
        for key in trainKeys(of: region) {
            guard let set = trainSet(key) else { continue }
            for model in set.models() where !model.vertices.isEmpty {
                entries.append(AndroidScene3DPack.trainEntry(named: model.name, model: model))
            }
        }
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
        let data = region == .taipei ? encode(region, world: world) : AndroidScene3DPack.encode(entries)
        return PackManifest(
            region: region,
            fileName: region.fileName,
            landmarkMeshNames: entries.filter { $0.defaultSurface != trainSurface }.map(\.name),
            trainMeshNames: entries.filter { $0.defaultSurface == trainSurface }.map(\.name),
            anchors: anchors,
            totalVertices: entries.reduce(0) { $0 + $1.vertices.count },
            totalTriangles: entries.reduce(0) { $0 + $1.indices.count / 3 },
            byteCount: data.count)
    }
}
