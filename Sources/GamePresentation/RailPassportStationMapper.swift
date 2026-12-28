import Foundation
import GameCore

/// Decision 2322: which city stamp (``RailPassportStampCatalogue``) a real
/// station counts for. By where the station stands, never by its name, so two
/// stations of one name in two cities are two stations.
///
/// A stamp reaches as far as the place its name says: a prefecture's its whole
/// prefecture, Kobe's Kobe City, Taiwan's four its counties, all of the
/// island. A real station outside them all (Nara's, Wakayama's, Saga's) counts
/// for no stamp.
public enum RailPassportStationMapper {
    typealias Point = (latitude: Double, longitude: Double)

    // MARK: - One station

    /// The stamp `station` counts for.
    public static func stampID(of station: RealRailways.Station) -> String? {
        region(ofSystem: station.system.id, station: station.chinese).flatMap { stampID(at: station.coordinate, in: $0) }
    }

    /// The stamp of the city round `coordinate`, on the map of `region`.
    public static func stampID(at coordinate: RealRailways.Coordinate, in region: StationPassportRegion) -> String? {
        switch region {
        case .rovaniemi:
            // One stamp for the whole map.
            return "fi-rovaniemi:city:rovaniemi"
        case .hongKong:
            return holds(islandAndKowloon, coordinate) ? "hk:city:island-kowloon" : "hk:city:nt-lantau"
        case .taiwan, .kansai, .kyushuYamaguchi:
            return areas[region]?.first { holds($0.outline, coordinate) }?.stampID
        }
    }

    /// The region the station `name` of the railway `system` is in; `nil`
    /// for one the passport does not cover.
    public static func region(ofSystem system: String, station name: String) -> StationPassportRegion? {
        switch OverseasMap.map(ofSystem: system, station: name) {
        case nil: .taiwan
        case .hongKong: .hongKong
        case .fukuoka: .kyushuYamaguchi
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        case .tokyo: nil
        }
    }

    // MARK: - What the player's trains did

    /// The passport's part of the calls passenger trains made at `stations`
    /// of `world` (``StationStamps/served(in:)``).
    public static func progress(callingAt stations: [Station], in world: GameWorld, railways: RealRailways) -> RailPassportProgress {
        guard let frame = RealWorldFrame(world: world) else { return RailPassportProgress() }
        // Each on its own: a station of the same name elsewhere is another.
        return progress(of: stations.lazy.filter { !$0.isDepot }.compactMap { station in
            let at = frame.coordinate(worldX: Double(station.point.x), worldY: Double(station.point.y))
            return railways.stations(named: station.name, near: RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude)).first
        })
    }

    /// The same of the station stamps collected before there was a railway
    /// passport (decision 348), each at the station of the railway it was
    /// first collected on.
    public static func progress(of stamps: [StationStamp], railways: RealRailways) -> RailPassportProgress {
        progress(of: stamps.compactMap { stamp in
            railways.stations(named: stamp.chinese, near: nil).first { $0.system.id == stamp.system }
        })
    }

    static func progress(of stations: some Sequence<RealRailways.Station>) -> RailPassportProgress {
        var calls: [String: Set<String>] = [:]
        for station in stations {
            guard let stampID = stampID(of: station) else { continue }
            calls[stampID, default: []].insert(RealRailways.stationKey(station.chinese))
        }
        return RailPassportProgress(stations: calls)
    }

    // MARK: - The cities' outlines

    /// The outlines of the regions with several cities; no two overlap.
    static let areas: [StationPassportRegion: [(stampID: String, outline: [Point])]] = [
        .taiwan: [("tw:city:north", northTaiwan), ("tw:city:central", centralTaiwan), ("tw:city:south", southTaiwan), ("tw:city:east", eastTaiwan)],
        .kansai: [("jp-kansai:city:osaka", osaka), ("jp-kansai:city:kyoto", kyoto), ("jp-kansai:city:kobe", kobe)],
        .kyushuYamaguchi: [
            ("jp-kyushu:city:fukuoka", fukuoka), ("jp-kyushu:city:nagasaki", nagasaki), ("jp-kyushu:city:kagoshima", kagoshima),
            ("jp-kyushu:city:beppu-oita", oita), ("jp-kyushu:city:kumamoto", kumamoto),
        ],
        .hongKong: [("hk:city:island-kowloon", islandAndKowloon)],
    ]

    static func holds(_ outline: [Point], _ point: RealRailways.Coordinate) -> Bool {
        var inside = false
        var j = outline.count - 1
        for i in outline.indices {
            let a = outline[i], b = outline[j]
            if (a.latitude > point.latitude) != (b.latitude > point.latitude),
               point.longitude < (b.longitude - a.longitude) * (point.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    // Drawn by hand to a kilometre or so along the counties' and
    // prefectures' borders, closer where a station stands near one;
    // `RailPassportStationMapperTests` holds every real station against the
    // map packs' own outlines (OpenStreetMap's). Where two cities meet, both
    // use one line.

    /// East Taiwan's side of the mountains, from the north coast to where the north and the centre meet.
    private static let eastAndNorth: [Point] = [
        (25.03, 122.05), (25.003, 122), (24.985, 121.96), (24.975, 121.91), (24.925, 121.85), (24.87, 121.79), (24.82, 121.72),
        (24.81, 121.63), (24.74, 121.6), (24.67, 121.465), (24.59, 121.47), (24.5, 121.38), (24.43, 121.33),
    ]
    /// On from there, to where the centre and the south meet.
    private static let eastAndCentral: [Point] = [
        (24.43, 121.33), (24.38, 121.36), (24.31, 121.46), (24.18, 121.3), (24.12, 121.28), (23.98, 121.28), (23.8, 121.26),
        (23.62, 121.17), (23.48, 121.05),
    ]
    /// On from there, to the south-east coast.
    private static let eastAndSouth: [Point] = [
        (23.48, 121.05), (23.3, 121.01), (23.23, 120.97), (23.05, 120.95), (22.9, 120.86), (22.72, 120.84), (22.55, 120.76),
        (22.4, 120.78), (22.27, 120.83), (22.23, 120.86), (22.2, 120.93),
    ]
    /// Hsinchu's side and Miaoli's, from the west coast.
    private static let northAndCentral: [Point] = [
        (24.76, 120.8), (24.742, 120.89), (24.68, 120.975), (24.62, 121.045), (24.53, 121.09), (24.47, 121.18), (24.43, 121.33),
    ]
    /// Yunlin's and Nantou's side and Chiayi's, from the west coast.
    private static let centralAndSouth: [Point] = [
        (23.48, 120.05), (23.5, 120.13), (23.515, 120.17), (23.505, 120.22), (23.54, 120.265), (23.565, 120.29), (23.58, 120.33),
        (23.625, 120.375), (23.622, 120.42), (23.63, 120.44), (23.628, 120.48), (23.64, 120.5), (23.6, 120.535), (23.588, 120.55),
        (23.582, 120.6), (23.572, 120.65), (23.573, 120.7), (23.6, 120.725), (23.6, 120.79), (23.535, 120.805), (23.521, 120.812),
        (23.5145, 120.818), (23.512, 120.83), (23.475, 120.87), (23.47, 120.95), (23.48, 121.05),
    ]
    /// Fukuoka's side and Oita's, from the Inland Sea.
    private static let fukuokaAndOita: [Point] = [
        (33.75, 131.16), (33.615, 131.175), (33.595, 131.18), (33.54, 131.16), (33.48, 131.03), (33.42, 130.92), (33.32, 130.9),
        (33.25, 130.86), (33.1, 130.87),
    ]
    /// Fukuoka's side and Kumamoto's, on from there to the Ariake Sea.
    private static let fukuokaAndKumamoto: [Point] = [
        (33.1, 130.87), (33.14, 130.75), (33.14, 130.65), (33.09, 130.575), (33.03, 130.555), (33, 130.52), (32.97, 130.4),
    ]
    /// Oita's side and Kumamoto's, from where Fukuoka meets them.
    private static let oitaAndKumamoto: [Point] = [
        (33.1, 130.87), (33.08, 131.05), (33, 131.18), (32.9, 131.22), (32.83, 131.33),
    ]
    /// The sea between Nagasaki and Kumamoto.
    private static let nagasakiAndKumamoto: [Point] = [
        (32.8, 130.42), (32.62, 130.38), (32.58, 130.3), (32.56, 130),
    ]
    /// Kagoshima's side and Kumamoto's, from the sea.
    private static let kagoshimaAndKumamoto: [Point] = [
        (32.2, 129.95), (32.2, 130.2), (32.16, 130.34), (32.15, 130.42), (32.08, 130.6), (32.05, 130.75),
    ]
    /// Osaka's side and Kyoto's, from the north.
    private static let osakaAndKyoto: [Point] = [
        (34.955, 135.5), (34.93, 135.56), (34.92, 135.6), (34.895, 135.665), (34.88, 135.676), (34.868, 135.684), (34.845, 135.7),
        (34.82, 135.735), (34.79, 135.745), (34.765, 135.72), (34.72, 135.705),
    ]
    /// Taipei, New Taipei, Keelung, Taoyuan and Hsinchu.
    private static let northTaiwan: [Point] = [(25.4, 121.3), (25.4, 122.2), (25.03, 122.2)] + eastAndNorth + northAndCentral.reversed() + [(24.76, 120.6)]
    /// Miaoli, Taichung, Changhua, Nantou and Yunlin.
    private static let centralTaiwan: [Point] = northAndCentral + eastAndCentral + centralAndSouth.reversed() + [(23.48, 119.9), (24.76, 120.6)]
    /// Chiayi, Tainan, Kaohsiung and Pingtung.
    private static let southTaiwan: [Point] = centralAndSouth + eastAndSouth + [(21.8, 120.95), (21.8, 120.2), (23, 119.9), (23.48, 119.9)]
    /// Yilan, Hualien and Taitung.
    private static let eastTaiwan: [Point] = eastAndNorth + eastAndCentral + eastAndSouth + [(22, 121), (21.9, 121.7), (24, 121.9), (25, 122.3)]
    /// Hong Kong Island, and Kowloon to the hills behind it, without Lamma.
    private static let islandAndKowloon: [Point] = [
        (22.335, 114.118), (22.343, 114.13), (22.345, 114.15), (22.352, 114.17), (22.355, 114.2), (22.345, 114.222),
        (22.315, 114.235), (22.295, 114.248), (22.27, 114.27), (22.19, 114.27), (22.19, 114.16), (22.235, 114.135),
        (22.26, 114.11),
    ]
    /// Fukuoka Prefecture, with Shimonoseki across the strait.
    private static let fukuoka: [Point] = [(34.35, 130.75), (34.38, 131.1), (34.12, 131.12), (34.02, 131.08), (33.93, 131.02)] + fukuokaAndOita + fukuokaAndKumamoto + [
        (33.1, 130.38), (33.16, 130.35), (33.21, 130.36), (33.25, 130.42), (33.31, 130.48), (33.355, 130.535), (33.4, 130.55),
        (33.435, 130.53), (33.44, 130.42), (33.46, 130.28), (33.48, 130.08), (33.6, 129.95),
    ]
    /// Nagasaki Prefecture, with its islands.
    private static let nagasaki: [Point] = [
        (33.36, 129.72), (33.24, 129.79), (33.17, 129.84), (33.1, 129.93), (33.05, 129.98), (32.98, 130.1), (32.92, 130.22),
    ] + nagasakiAndKumamoto + [(32.5, 128.5), (33.5, 128.9), (34.8, 129.1), (34.8, 129.6), (33.9, 129.9)]
    /// Kagoshima Prefecture's mainland.
    private static let kagoshima: [Point] = kagoshimaAndKumamoto + [
        (31.92, 130.85), (31.75, 130.98), (31.65, 131.05), (31.58, 131.08), (31.52, 131.15), (31.43, 131.2), (30.9, 131.2),
        (30.9, 130), (31.6, 129.5),
    ]
    /// Oita Prefecture.
    private static let oita: [Point] = fukuokaAndOita + oitaAndKumamoto + [(32.73, 131.6), (32.75, 131.85), (32.8, 132.15), (33.75, 131.8)]
    /// Kumamoto Prefecture.
    private static let kumamoto: [Point] = fukuokaAndKumamoto + nagasakiAndKumamoto + kagoshimaAndKumamoto
        + [(32.15, 130.97), (32.35, 131.05), (32.7, 131.18)] + oitaAndKumamoto.reversed()
    /// Osaka Prefecture.
    private static let osaka: [Point] = [(35.05, 135.38), (35.05, 135.45)] + osakaAndKyoto + [
        (34.69, 135.67), (34.6, 135.655), (34.45, 135.67), (34.37, 135.6), (34.34, 135.5), (34.315, 135.35), (34.28, 135.25),
        (34.284, 135.2), (34.283, 135.07), (34.65, 135.38), (34.7125, 135.432), (34.7125, 135.445), (34.73, 135.452),
        (34.755, 135.465), (34.785, 135.452), (34.8, 135.435), (34.83, 135.415), (34.87, 135.43), (34.93, 135.42), (34.96, 135.37),
    ]
    /// Kyoto Prefecture.
    private static let kyoto: [Point] = [(35.05, 135.45)] + osakaAndKyoto + [
        (34.72, 135.82), (34.75, 135.95), (34.72, 136.05), (34.8, 136.05), (34.95, 135.82), (35.05, 135.8), (35.2, 135.85),
        (35.8, 135.3), (35.65, 134.9), (35.45, 135.04), (35.27, 135.1), (35.2, 135.26), (35.12, 135.36), (35.05, 135.38),
    ]
    /// Kobe City, without the cities east and west of it.
    private static let kobe: [Point] = [
        (34.625, 135.035), (34.675, 135.035), (34.69, 134.96), (34.74, 134.95), (34.76, 135.03), (34.81, 135.06), (34.83, 135.15),
        (34.89, 135.17), (34.87, 135.24), (34.8, 135.27), (34.74, 135.3), (34.6, 135.3),
    ]
}
