// Decision 2336: what drives on each place's streets, in one table. Until
// then every region had its own chain of draws (decisions 743, 838, 1037,
// 1203 and 2313), none with a lorry, and the buses were one place in
// twenty everywhere.

import GameCore

/// Decision 2336: a kind of street vehicle, as the table counts it.
enum Map3DTrafficKind: CaseIterable, Sendable {
    case scooter, taxi, saloon
    /// Japan's tall-box kei wagon, one of its cars.
    case keiWagon
    case suv
    case van
    /// Japan's kei truck, one of its light goods vehicles.
    case keiTruck
    /// Hong Kong's minibus.
    case minibus
    /// A lorry (大型貨車).
    case heavyTruck
    case bus
}

/// Decision 2336: whose traffic a street has.
enum Map3DTrafficArea: CaseIterable, Sendable {
    /// Taipei City, and the rest of Taiwan.
    case taipei, taiwan
    /// Osaka, Kyoto and Kobe, and Kyushu.
    case kansai, kyushu
    case hongKong
    /// Rovaniemi, and its months without snow on the roads
    /// (``isFinnishSummer(month:)``).
    case finland, finlandSummer

    /// The area of `lane` on `region`'s streets.
    init(_ region: Map3DStreetRegion, lane: Map3DStreetLife.Lane) {
        switch region {
        case .taiwan: self = lane.taipei ? .taipei : .taiwan
        case .japan: self = lane.kyushu ? .kyushu : .kansai
        case .hongKong: self = .hongKong
        case .finland: self = lane.summer ? .finlandSummer : .finland
        }
    }

    /// Whether a map of `region` round `anchor` is Kyushu's, told from the
    /// Kansai one as ``RailDiscoveryRegion`` does.
    static func isKyushu(_ anchor: GeoAnchor, region: Map3DStreetRegion) -> Bool {
        region == .japan && anchor.longitudeDegrees < RailDiscoveryRegion.japanEastOfKyushu
    }

    /// May to September: the months motorcycles are out in Lapland.
    static func isFinnishSummer(month: Int) -> Bool { (5...9).contains(month) }

    var mix: Map3DTrafficMix {
        switch self {
        case .taipei: .taipei
        case .taiwan: .taiwan
        case .kansai: .kansai
        case .kyushu: .kyushu
        case .hongKong: .hongKong
        case .finland: .finland
        case .finlandSummer: .finlandSummer
        }
    }

    /// Whether a second scooter rides beside a lone one (decision 446),
    /// and some carry two: Taiwan's.
    var ridesBeside: Bool { self == .taipei || self == .taiwan }

    /// The place's lorry.
    var heavyTruck: Map3DStreetVehiclesWaveB1.Kind {
        switch self {
        case .taipei, .taiwan: .heavyTruckTaiwan
        case .kansai, .kyushu: .heavyTruckJapan
        case .hongKong: .heavyTruckHongKong
        case .finland, .finlandSummer: .heavyTruckFinland
        }
    }
}

/// Decision 2336: the drawn vehicles of a main street by kind, in hundredths
/// of them all, the buses and the scooters riding beside another counted.
/// A road no bus or no scooter uses has the others in the same proportions.
struct Map3DTrafficMix: Sendable {
    let shares: [(kind: Map3DTrafficKind, percent: Float)]

    static let taipei = Map3DTrafficMix(shares: [(.scooter, 46), (.taxi, 7), (.saloon, 21), (.suv, 14), (.van, 7), (.heavyTruck, 2), (.bus, 3)])
    static let taiwan = Map3DTrafficMix(shares: [(.scooter, 57), (.taxi, 2), (.saloon, 17), (.suv, 13), (.van, 7), (.heavyTruck, 2), (.bus, 2)])
    /// Cars 44, the kei wagons 15 of them; vans and light trucks 18, the
    /// kei trucks 10 of them.
    static let kansai = Map3DTrafficMix(shares: [(.scooter, 3), (.taxi, 6), (.saloon, 29), (.keiWagon, 15), (.suv, 14), (.van, 8), (.keiTruck, 10),
                                                 (.heavyTruck, 12), (.bus, 3)])
    /// Cars 46, the kei wagons 22 of them; vans and light trucks 19, the
    /// kei trucks 12 of them.
    static let kyushu = Map3DTrafficMix(shares: [(.scooter, 3), (.taxi, 3), (.saloon, 24), (.keiWagon, 22), (.suv, 14), (.van, 7), (.keiTruck, 12),
                                                 (.heavyTruck, 13), (.bus, 2)])
    /// Vans, light trucks and minibuses 17, the minibuses 1.5 of them.
    static let hongKong = Map3DTrafficMix(shares: [(.scooter, 4), (.taxi, 17), (.saloon, 38), (.suv, 15), (.van, 15.5), (.minibus, 1.5), (.heavyTruck, 3), (.bus, 6)])
    static let finland = Map3DTrafficMix(shares: [(.taxi, 3), (.saloon, 48), (.suv, 30), (.van, 11), (.heavyTruck, 6), (.bus, 2)])
    static let finlandSummer = Map3DTrafficMix(shares: [(.scooter, 2), (.taxi, 3), (.saloon, 46), (.suv, 30), (.van, 11), (.heavyTruck, 6), (.bus, 2)])

    func percent(_ kind: Map3DTrafficKind) -> Float { shares.first { $0.kind == kind }?.percent ?? 0 }

    /// What a place that is no bus's holds, by a draw `pick` from 0 to 1,
    /// and how far into its kind's share the draw lies, 0 to 1. A scooter's
    /// place draws `beside` more on average, so it is given that many fewer.
    func vehicle(_ pick: Float, scooters: Bool, beside: Float) -> (kind: Map3DTrafficKind, within: Float) {
        func weight(_ share: (kind: Map3DTrafficKind, percent: Float)) -> Float {
            switch share.kind {
            case .bus: 0
            case .scooter: scooters ? share.percent / (1 + beside) : 0
            default: share.percent
            }
        }
        var left = pick * shares.reduce(0) { $0 + weight($1) }
        for share in shares {
            let weight = weight(share)
            if left < weight { return (share.kind, left / weight) }
            left -= weight
        }
        return (.saloon, 0)
    }

    /// How low a place's bus draw must be for a bus on a road buses run on,
    /// so that, with none right behind another, the buses are their share
    /// of the drawn vehicles.
    func busDraw(scooters: Bool, beside: Float) -> Float {
        let riders = scooters ? percent(.scooter) : 0, all = scooters ? 100 : 100 - percent(.scooter)
        // The places for every hundred vehicles drawn.
        let places = all - riders * beside / (1 + beside)
        let share = percent(.bus) / places
        return (1 - (1 - 4 * share).squareRoot()) / 2
    }
}
