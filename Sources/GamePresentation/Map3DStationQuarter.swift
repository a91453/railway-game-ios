import Foundation
import GameCore

// Decision 2388: what a station's commerce (convenience store, shopping
// arcade, mall; decision 222) looks like in the 3D map. No shop street or
// mall of the game's own is stood before the station any more (decisions
// 322 and 331): the real buildings already there come alive instead. The
// higher the level, the farther it reaches and the more of their ground
// floors are shops, open late and lit, with their words on their fronts,
// blade signs, billboards and rooftop boards, in the words of the map's
// own country (``Map3DSignSheet``). For the look only: the money is
// GameCore's, unchanged.

extension Map3DScene.Builder {
    /// Decision 2388: the stations with commerce, kept while the scene is
    /// built (``LayerStates/quarters``). Asked of the whole network, not of
    /// what one block drew, so a block of chunks built alone agrees.
    struct StationQuarterState {
        var places: [(centre: Map3DPoint, level: StationCommerceLevel)] = []
    }

    /// How far from the middle of a station's longest platform its
    /// commerce shows, metres: all within ``Map3DSceneRebuild/reach``.
    static func quarterReach(_ level: StationCommerceLevel) -> Float {
        switch level {
        case .convenienceStore: 150
        case .arcade: 200
        case .mall: 250
        }
    }

    /// How much it changes the buildings by the station, from 0 to 1.
    static func quarterStrength(_ level: StationCommerceLevel) -> Float {
        switch level {
        case .convenienceStore: 0.35
        case .arcade: 0.65
        case .mall: 1
        }
    }

    /// The lift of a building `distance` metres from a station of `level`:
    /// whole over the first three fifths of its reach, then falling to
    /// nothing at its end.
    static func quarterLift(_ level: StationCommerceLevel, distance: Float) -> Float {
        let reach = quarterReach(level)
        return quarterStrength(level) * min(1, max(0, reach - distance) / (0.4 * reach))
    }

    /// Finds the stations with commerce, before the real buildings are
    /// laid. None on a map whose streets hang no signs.
    mutating func planStationQuarters(_ snapshot: RailwaySnapshot) {
        state.quarters.places = []
        guard look.buildings.signs != nil else { return }
        let trading = world.stations.filter { $0.commerce != nil && !$0.isDepot }
        guard !trading.isEmpty else { return }
        let middles = stationPlatformAnchors(of: snapshot).longest
        state.quarters.places = trading.compactMap { station in
            station.commerce.map { level in
                let middle = middles[station.id] ?? point(x: Double(station.point.x), y: Double(station.point.y), height: 0)
                return (Map3DPoint(middle.x, 0, middle.z), level)
            }
        }
    }

    /// The most any station's commerce lifts a building standing at
    /// `centre`; 0 for none, which draws it as it always was.
    func quarterLift(at centre: Map3DPoint) -> Float {
        state.quarters.places.reduce(0) { most, place in
            max(most, Self.quarterLift(place.level, distance: Map3DPoint(centre.x - place.centre.x, 0, centre.z - place.centre.z).length))
        }
    }

    /// The words on a shop's front in the quarter: on its fascia, and on
    /// its projecting sign when it has one; dark behind a shutter.
    static func quarterFascia(foot: Map3DPoint, out: Map3DPoint, bay: Float, street: FrontStreetLevel, shop: Map3DShopName, closes: Float) -> [Map3DSign] {
        let fascia = Map3DRealFacade.fasciaHeight
        // As ``addShopfront(_:foot:along:out:bay:street:board:shutter:look:)``,
        // which lays no fascia where these do not hold.
        guard street.height - fascia - 0.12 >= 1.9, bay >= 2 else { return [] }
        let frame = street.arcade ? Map3DRealFacade.arcadeFrame : Map3DRealFacade.fasciaFrame, wide = street.arcade ? bay - 0.5 : bay - 0.3
        return [Map3DSign(kind: .across, centre: foot + out * (frame + 0.02) + Map3DPoint(0, street.height - fascia / 2, 0), facing: out,
                          width: wide * 0.94, height: fascia * 0.86, picture: shop.picture, seed: 0, board: shop.board, letters: shop.letters,
                          closes: closes)]
    }

    /// The billboards, screens, banners and rooftop boards of a building of
    /// `outline` in the quarter, `height` metres on `ground`: `placeAds`'
    /// on a tall one, and on a low one's flat roof (`flat`) a small board of
    /// a shop's word over its street.
    mutating func addQuarterAds(_ outline: [Map3DPoint], ground: Float, height: Float, lift: Float, flat: Bool, r: (Int32) -> Float) {
        guard lift > 0, let sheet = look.buildings.signs, let streets = state.facades.facadeStreets else { return }
        let walls = Self.adWalls(outline) { Self.facesStreet(streets, middle: $0, normal: $1) }
        for ad in Self.ads(walls: walls, foot: ground, height: height, chances: .quarter(lift), sheet: sheet, r: r) {
            addSign(ad.sign)
            addAdFrame(ad.sign, roof: ad.roof)
        }
        guard flat, height >= 5, height < 12, r(230) < Self.lowBoardShare * lift,
              let wall = walls.filter({ $0.street && $0.length >= 4 }).max(by: { $0.length < $1.length }) else { return }
        let shop = sheet.shop(r(231)), width = min(wall.length * 0.7, 6), tall = width / 4
        let middle = wall.start + wall.direction * (wall.length / 2) - wall.normal * 0.6
        let sign = Map3DSign(kind: .across, centre: Map3DPoint(middle.x, ground + height + 0.9 + tall / 2, middle.z), facing: wall.normal,
                             width: width, height: tall, picture: shop.picture, seed: 0, board: shop.board, letters: shop.letters,
                             closes: sheet.closes(shop.picture, share: r(232)))
        addSign(sign)
        addAdFrame(sign, roof: ground + height)
    }

    /// How many low buildings by a mall's station have a rooftop board.
    static let lowBoardShare: Float = 0.3
}

extension Map3DScene.Builder.AdChances {
    /// Decision 2388: `placeAds`' chances on a building a station's commerce
    /// lifts by `lift`; by a mall's, as thick as ``real(distance:)``'s round
    /// Kaohsiung Station.
    static func quarter(_ lift: Float) -> Self {
        Self(wall: 0.4 * lift, screen: 0.3 * lift, banner: 0.4 * lift, roof: 0.25 * lift)
    }

    /// The likelier of the two, sign by sign.
    func raised(to other: Self) -> Self {
        Self(wall: max(wall, other.wall), screen: max(screen, other.screen), banner: max(banner, other.banner), roof: max(roof, other.roof))
    }
}
