import Foundation
import GameCore

// ARCHITECTURE decision 352: where the signs hang. The row houses' blade signs, the real signs of Kaohsiung's and
// Taichung's city tiles (where `Web/CityView`'s pipeline hung them, from
// OpenStreetMap's named places, ODbL), and billboards, LED screens and
// banners on tall commercial buildings by `tools/pipeline/signs.mjs`'s
// `placeAds` (MIT). Near only, like the street furniture.
//
// Decision 1392: a shop's projecting sign a lightbox upright, square or
// round on a bracket, and its fascia over the shopfront the same shop's:
// one invented everyday shop (``Map3DShopNames``) gives both their word and
// their colours, so a street never pairs one shop's board with another's.
// The names are this project's own, never a real shop's or chain's
// (art-style §7); the boards say the atlas's word for the kind of shop.

/// Decision 1392: an everyday Taiwanese shop of the streets' signs: its
/// invented name, the atlas's word for what it sells
/// (``Map3DSignAtlas/shopWords``) and its board's colour (0xRRGGBB).
struct Map3DShopName: Sendable, Equatable {
    let name: String
    let word: String
    let board: UInt32
    /// Decision 2388: whose streets it stands on.
    var sheet: Map3DSignSheet = .taiwan

    /// The word's place in the atlas.
    var picture: Int { sheet.word(word) ?? 0 }
    /// Its letters' colour on its board.
    var letters: UInt32 { Map3DScene.Builder.letters(on: board) }
}

/// Decision 1392: the shops the streets' signs belong to: invented, everyday
/// names of a Taiwanese street (a family name, a place's or a wish's word
/// before what it sells), none a real shop's or chain's, each in a colour of
/// its trade.
enum Map3DShopNames {
    static let all: [Map3DShopName] = [
        Map3DShopName(name: "晨光早餐店", word: "早餐店", board: 0xF6C400),
        Map3DShopName(name: "老街豆漿", word: "早餐店", board: 0xF4F1EA),
        Map3DShopName(name: "老張牛肉麵", word: "牛肉麵", board: 0xC8102E),
        Map3DShopName(name: "巷口麵店", word: "麵店", board: 0x7A1F2B),
        Map3DShopName(name: "福記水餃", word: "水餃", board: 0xE8650A),
        Map3DShopName(name: "好味便當", word: "便當", board: 0xC8102E),
        Map3DShopName(name: "阿嬤滷肉飯", word: "滷肉飯", board: 0x3A2414),
        Map3DShopName(name: "小巷咖啡", word: "咖啡", board: 0x3A2414),
        Map3DShopName(name: "禾豐麵包坊", word: "麵包", board: 0xF4F1EA),
        Map3DShopName(name: "青山茶飲", word: "手搖飲", board: 0x16794C),
        Map3DShopName(name: "古早味豆花", word: "豆花", board: 0xF6C400),
        Map3DShopName(name: "南門冰菓室", word: "冰店", board: 0x0F6FC6),
        Map3DShopName(name: "夜香鹹酥雞", word: "鹹酥雞", board: 0xE8650A),
        Map3DShopName(name: "阿玉肉圓", word: "肉圓", board: 0x7A1F2B),
        Map3DShopName(name: "金城燒臘", word: "燒臘", board: 0xC8102E),
        Map3DShopName(name: "清粥小菜", word: "粥", board: 0xF4F1EA),
        Map3DShopName(name: "家常自助餐", word: "自助餐", board: 0x1757A6),
        Map3DShopName(name: "大明眼鏡", word: "眼鏡行", board: 0x14213D),
        Map3DShopName(name: "仁愛藥局", word: "藥局", board: 0x16794C),
        Map3DShopName(name: "文昌文具行", word: "文具行", board: 0x1757A6),
        Map3DShopName(name: "新生書店", word: "書店", board: 0x1F7A7A),
        Map3DShopName(name: "春花花店", word: "花店", board: 0xD93B7E),
        Map3DShopName(name: "潔白洗衣店", word: "洗衣店", board: 0x0F6FC6),
        Map3DShopName(name: "金興五金行", word: "五金行", board: 0xF6C400),
        Map3DShopName(name: "建成水電行", word: "五金行", board: 0x1757A6),
        Map3DShopName(name: "鮮果水果行", word: "水果行", board: 0x16794C),
        Map3DShopName(name: "光華照相館", word: "照相館", board: 0x151515),
        Map3DShopName(name: "時光鐘錶行", word: "鐘錶行", board: 0x14213D),
        Map3DShopName(name: "永興電器行", word: "電器行", board: 0x1757A6),
        Map3DShopName(name: "順風機車行", word: "機車行", board: 0xC8102E),
        Map3DShopName(name: "萬能鎖匙刻印", word: "刻印", board: 0x5A5D61),
        Map3DShopName(name: "小雅髮廊", word: "美髮", board: 0xD93B7E),
        Map3DShopName(name: "仁心牙醫診所", word: "牙醫", board: 0x0F6FC6),
        Map3DShopName(name: "安康診所", word: "診所", board: 0x16794C),
        Map3DShopName(name: "保安中藥行", word: "中藥行", board: 0x3A2414),
        Map3DShopName(name: "飛輪腳踏車", word: "腳踏車", board: 0xE8650A),
        Map3DShopName(name: "山韻茶行", word: "茶行", board: 0x1F7A7A),
        Map3DShopName(name: "豐年米店", word: "米店", board: 0xF4F1EA),
        Map3DShopName(name: "步步鞋店", word: "鞋店", board: 0x151515),
        Map3DShopName(name: "錦繡布行", word: "布行", board: 0x7A1F2B),
        Map3DShopName(name: "毛孩寵物", word: "寵物", board: 0xE8650A),
        Map3DShopName(name: "花漾服飾", word: "服飾", board: 0xD93B7E),
        Map3DShopName(name: "明德補習班", word: "補習班", board: 0x1757A6),
        Map3DShopName(name: "全涼冷氣", word: "冷氣", board: 0x0F6FC6),
        Map3DShopName(name: "快印影印", word: "影印", board: 0x5A5D61),
        Map3DShopName(name: "阿福雜貨店", word: "雜貨店", board: 0xF6C400),
        Map3DShopName(name: "好運彩券行", word: "彩券行", board: 0xC8102E),
    ]
}

/// Decision 1392: what a shop's projecting sign is: an upright lightbox
/// (直式招牌, decision 267's blade), a square box or a round one on a
/// bracket out from the wall.
enum Map3DShopSignForm: Int, Sendable, CaseIterable {
    case vertical
    case square
    case round

    /// The form a share from 0 to 1 picks: most upright, a quarter square,
    /// a fifth round.
    static func pick(_ share: Float) -> Map3DShopSignForm {
        share < 0.55 ? .vertical : share < 0.8 ? .square : .round
    }

    /// A square box's side and depth, a round one's radius and depth, and
    /// how far out from the wall either's middle stands, metres.
    static let squareSide: Float = 1.0
    static let squareDepth: Float = 0.22
    static let roundRadius: Float = 0.5
    static let roundDepth: Float = 0.18
    static let reach: Float = 0.8
    /// The sides a round box is cut with.
    static let roundSides = 12
    /// The bracket's dark metal (``Map3DPalette/signBracket``).
    static let bracket = Map3DPalette.signBracket
}

extension Map3DScene.Builder {
    /// Decision 1392: the body of a square or round projecting sign of
    /// `form` on `mesh`: its box `reach` out from the wall at `wall` (the
    /// wall's face under the box's foot) along `facing`, and the bracket
    /// over it from the wall, the box in `board` (a vertex colour). An
    /// upright one is ``addFrontDetail``'s box or ``addStub``'s. Returns
    /// the box's middle.
    @discardableResult
    static func addShopSignBody(_ mesh: inout Map3DMesh, form: Map3DShopSignForm, wall: Map3DPoint, facing: Map3DPoint, board: UInt32) -> Map3DPoint {
        let reach = Map3DShopSignForm.reach
        switch form {
        case .vertical, .square:
            let side = Map3DShopSignForm.squareSide
            mesh.addBox(base: wall + facing * reach, forward: facing, length: side, width: Map3DShopSignForm.squareDepth, height: side,
                        top: Map3DColor.shaded(board, 1.05), side: board)
            mesh.addBox(base: wall + facing * (reach / 2) + Map3DPoint(0, side, 0), forward: facing, length: reach, width: 0.06, height: 0.06,
                        top: Map3DShopSignForm.bracket, side: Map3DShopSignForm.bracket)
            return wall + facing * reach + Map3DPoint(0, side / 2, 0)
        case .round:
            let radius = Map3DShopSignForm.roundRadius
            let middle = wall + facing * reach + Map3DPoint(0, radius, 0)
            addDisc(&mesh, centre: middle, facing: facing, radius: radius, depth: Map3DShopSignForm.roundDepth,
                    sides: Map3DShopSignForm.roundSides, color: board)
            mesh.addBox(base: wall + facing * (reach / 2) + Map3DPoint(0, 2 * radius - 0.05, 0), forward: facing, length: reach, width: 0.06,
                        height: 0.06, top: Map3DShopSignForm.bracket, side: Map3DShopSignForm.bracket)
            return middle
        }
    }

    /// Decision 1392: a round box standing upright on `centre`, its two
    /// faces looking along the wall (across `facing`), `depth` thick:
    /// both faces and the rim, each turned out.
    static func addDisc(_ mesh: inout Map3DMesh, centre: Map3DPoint, facing: Map3DPoint, radius: Float, depth: Float, sides: Int, color: UInt32) {
        guard sides >= 3, let out = Map3DPoint(facing.x, 0, facing.z).normalized else { return }
        let across = Map3DPoint(-out.z, 0, out.x)
        func rim(_ index: Int) -> Map3DPoint {
            let angle = Float(index) * 2 * Float.pi / Float(sides)
            return out * (radius * cosf(angle)) + Map3DPoint(0, radius * sinf(angle), 0)
        }
        for side: Float in [1, -1] {
            let face = centre + across * (side * depth / 2)
            var ring = (0..<sides).map { face + rim($0) }
            if let normal = (ring[1] - ring[0]).cross(ring[2] - ring[0]).normalized, normal.dot(across * side) < 0 { ring.reverse() }
            mesh.addFacet(ring, color: Map3DColor.shaded(color, 0.95))
        }
        for index in 0..<sides {
            let a = rim(index), b = rim((index + 1) % sides)
            let half = across * (depth / 2)
            var quad = [centre + a + half, centre + b + half, centre + b - half, centre + a - half]
            let outward = (a + b) * 0.5
            if let normal = Map3DMesh.normal(of: quad), normal.dot(outward) < 0 { quad.reverse() }
            mesh.addQuad(quad[0], quad[1], quad[2], quad[3], color: Map3DColor.shaded(color, 0.82))
        }
    }

    /// Decision 1392: the words on both faces of a square or round
    /// projecting sign whose box's middle is `middle`, read from either
    /// way along the street, its shop's `word` in its colours.
    static func shopSignFaces(form: Map3DShopSignForm, middle: Map3DPoint, facing: Map3DPoint, shop: Map3DShopName, closes: Float) -> [Map3DSign] {
        let across = Map3DPoint(-facing.z, 0, facing.x)
        let (half, width, height): (Float, Float, Float) = form == .round
            ? (Map3DShopSignForm.roundDepth / 2, Map3DShopSignForm.roundRadius * 1.52, Map3DShopSignForm.roundRadius * 0.56)
            : (Map3DShopSignForm.squareDepth / 2, Map3DShopSignForm.squareSide * 0.86, Map3DShopSignForm.squareSide * 0.36)
        return [Float(1), -1].map { side in
            Map3DSign(kind: .across, centre: middle + across * (side * (half + 0.012)), facing: across * side, width: width, height: height,
                      picture: shop.picture, seed: 0, board: shop.board, letters: shop.letters, closes: closes)
        }
    }

    /// Decision 1392: a shop's fascia (門楣招牌) over its front on a row
    /// house: a board of its shop's colour across `width` of the front at
    /// `front`, between the awning (at most 2.95 m up) and the ground
    /// floor's top `groundFloor`, its word across it. None where they
    /// leave less than ``fasciaLeast``.
    static func addFascia(_ mesh: inout Map3DMesh, front: Map3DPoint, facing: Map3DPoint, width: Float, groundFloor: Float, shop: Map3DShopName,
                          closes: Float) -> [Map3DSign] {
        let bottom = min(2.95, groundFloor - 0.35) + 0.1, top = groundFloor - 0.08
        let height = min(fasciaTallest, top - bottom)
        guard height >= fasciaLeast, width > 1.5 else { return [] }
        let wide = width * 0.78, board = Map3DColor.rgb(shop.board)
        mesh.addBox(base: front + facing * 0.06 + Map3DPoint(0, bottom, 0), forward: facing, length: 0.12, width: wide, height: height,
                    top: Map3DColor.shaded(board, 1.05), side: board)
        return [Map3DSign(kind: .across, centre: front + facing * (0.12 + 0.02) + Map3DPoint(0, bottom + height / 2, 0), facing: facing,
                          width: wide * 0.94, height: height * 0.8, picture: shop.picture, seed: 0, board: shop.board, letters: shop.letters,
                          closes: closes)]
    }

    /// Decision 1392: a fascia's tallest and least height, metres.
    static let fasciaTallest: Float = 0.9
    static let fasciaLeast: Float = 0.45
}

extension Map3DScene.Builder {
    /// Decision 352: `sign` in its chunk, when the city is built in full.
    mutating func addSign(_ sign: Map3DSign) {
        guard !isFar else { return }
        signs[key(of: sign.centre), default: []].append(sign)
    }

    /// What a row house's blade sign may say: any shop's word but a
    /// building's, a mall's or a night market's.
    static let streetWords = Map3DSignAtlas.shopWords.indices.filter { !["大樓", "商場", "夜市", "飯店"].contains(Map3DSignAtlas.shopWords[$0]) }

    /// The colour of letters on a board of `board` (0xRRGGBB): navy on a
    /// light board, warm yellow on navy, white on the rest.
    static func letters(on board: UInt32) -> UInt32 {
        if board == 0x262C57 { return 0xFFC86B }
        let r = Float((board >> 16) & 0xFF), g = Float((board >> 8) & 0xFF), b = Float(board & 0xFF)
        return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 > 0.62 ? 0x262C57 : 0xFFFFFF
    }

    /// A row house's blade sign's two faces: the box `addFrontDetail`
    /// stands `depth` out from `front` (0.25 m thick, `height` tall from
    /// `bottom`), its word on each side.
    static func bladeSigns(middle: Map3DPoint, facing: Map3DPoint, depth: Float = 0.7, height: Float, board: UInt32, word: Int, closes: Float) -> [Map3DSign] {
        let across = Map3DPoint(-facing.z, 0, facing.x)
        return [Float(1), -1].map { side in
            Map3DSign(kind: .down, centre: middle + across * (side * (0.125 + 0.012)), facing: across * side, width: depth * 0.86,
                      height: height * 0.9, picture: word, seed: 0, board: board, letters: letters(on: board), closes: closes)
        }
    }

    /// A billboard's dark casing and, on a roof, its legs down to `roof`
    /// (`ads.js`'s `frame`).
    mutating func addAdFrame(_ sign: Map3DSign, roof: Float?) {
        let facing = sign.facing, width = sign.right.length * 2, height = sign.up.length * 2
        let casing = Map3DColor.rgb(0x2A2C2F)
        let back = sign.centre - facing * 0.12 - Map3DPoint(0, height * 0.515, 0)
        mesh(at: sign.centre) { mesh in
            mesh.addBox(base: back, forward: facing, length: 0.16, width: width * 1.03, height: height * 1.03, top: casing, side: casing)
            if let roof {
                let bottom = sign.centre.y - height / 2
                for side: Float in [-0.8, 0, 0.8] {
                    let foot = sign.centre - facing * 0.22 + sign.right * side
                    mesh.addBox(base: Map3DPoint(foot.x, roof, foot.z), forward: facing, length: 0.12, width: 0.12, height: bottom - roof,
                                top: casing, side: casing)
                }
            }
        }
    }

    /// One wall of a building, for `placeAds`: where it starts, its
    /// direction and outward normal (level), its length, and whether it
    /// looks onto a street.
    struct AdWall {
        let start: Map3DPoint
        let direction: Map3DPoint
        let normal: Map3DPoint
        let length: Float
        let street: Bool
    }

    /// How likely each of `placeAds`' signs is on a building's wall.
    struct AdChances {
        var wall: Float
        var screen: Float
        var banner: Float
        var roof: Float

        /// `placeAds`' chances at `distance` metres from the area's
        /// middle (its station): thick round it, thinning out; a station
        /// front in Taiwan ``taiwan`` times as thick as the Scramble
        /// Crossing `placeAds` was made for (Kaohsiung's square hung 779
        /// at full chance, a billboard on nearly every tall wall).
        static func real(distance d: Float) -> AdChances {
            AdChances(wall: (d < 220 ? 0.9 : d < 500 ? 0.5 : d < 900 ? 0.2 : 0.07) * taiwan,
                      screen: d < 260 ? 0.45 : d < 600 ? 0.12 : 0.03,
                      banner: (d < 260 ? 0.7 : d < 600 ? 0.4 : d < 1_100 ? 0.2 : 0.08) * taiwan,
                      roof: (d < 450 ? 0.38 : d < 900 ? 0.12 : 0.03) * taiwan)
        }

        static let taiwan: Float = 0.45
    }

    /// `placeAds` (`signs.mjs`) on one building standing on `foot`,
    /// `height` tall: on its two longest walls onto a street, a billboard
    /// or a screen, a banner down one end, and on the roof a board on a
    /// frame, of `sheet`'s pictures. Returns the signs and, for each, the
    /// roof under its legs.
    static func ads(walls: [AdWall], foot: Float, height: Float, chances: AdChances, sheet: Map3DSignSheet = .taiwan,
                    r: (Int32) -> Float) -> [(sign: Map3DSign, roof: Float?)] {
        guard height >= 12 else { return [] }
        var placed: [(sign: Map3DSign, roof: Float?)] = []
        let chosen = walls.filter { $0.street && $0.length >= 4.5 }.sorted { $0.length > $1.length }.prefix(2)
        for (index, wall) in chosen.enumerated() {
            let salt = Int32(200 + index * 10)
            let h1 = r(salt), h2 = r(salt + 1), h3 = r(salt + 2), h4 = r(salt + 3), h5 = r(salt + 4), h6 = r(salt + 5)
            let middle = wall.start + wall.direction * (wall.length / 2)
            if h1 < chances.wall {
                // On the wall: wide on a long wall, tall on a narrow one.
                let tall = wall.length < 8, width = tall ? wall.length * 0.8 : min(wall.length * 0.72, 15)
                let h = tall ? min(height * 0.5, width * 2.2, 14) : min(height * 0.34, width * 0.62, 9)
                let y = foot + max(6.5 + h / 2, height * 0.62)
                if h > 2.5, y + h / 2 < foot + height - 0.8 {
                    let screen = sheet.hasScreens && h2 < chances.screen
                    let kind: Map3DSign.Kind = screen ? .screen : .poster
                    placed.append((Map3DSign(kind: kind, centre: Map3DPoint(middle.x, y, middle.z) + wall.normal * 0.3, facing: wall.normal,
                                             width: width, height: h, picture: sheet.poster(Int(h5 * 997)), seed: h6,
                                             closes: Map3DSignAtlas.adCloses(kind, rooftop: false, share: h3)), nil))
                }
            }
            // Down the side of the building: a banner near one end.
            if wall.length >= 6, height >= 15, h4 < chances.banner {
                let width = 1.6 + 1.2 * h5, h = min(height * 0.55, width * 6.5, 18)
                let end = h6 < 0.5 ? 0.9 + width / 2 : wall.length - 0.9 - width / 2
                let at = wall.start + wall.direction * end
                placed.append((Map3DSign(kind: .banner, centre: Map3DPoint(at.x, foot + max(4.5 + h / 2, height * 0.5), at.z) + wall.normal * 0.3,
                                         facing: wall.normal, width: width, height: h, picture: sheet.banner(Int(h4 * 9_973)),
                                         seed: h6, closes: Map3DSignAtlas.adCloses(.banner, rooftop: false, share: h2)), nil))
            }
            // On the roof, on a frame.
            if index == 0, height < 60, r(salt + 6) < chances.roof {
                let width = min(wall.length * 0.8, 12), h = min(width * 0.45, 5)
                if width > 4 {
                    let centre = Map3DPoint(middle.x, foot + height + 1.6 + h / 2, middle.z) - wall.normal * 0.6
                    placed.append((Map3DSign(kind: .poster, centre: centre, facing: wall.normal, width: width, height: h,
                                             picture: sheet.poster(Int(r(salt + 7) * 991)), seed: h6,
                                             closes: Map3DSignAtlas.adCloses(.poster, rooftop: true, share: h1)), foot + height))
                }
            }
        }
        return placed
    }

    /// The walls of `outline` (scene points, level), every edge at least
    /// 2.2 m long, each facing out of it, `street` telling whether it
    /// looks onto one (`placeSigns`' walls).
    static func adWalls(_ outline: [Map3DPoint], street: (Map3DPoint, Map3DPoint) -> Bool) -> [AdWall] {
        let polygon = [outline]
        var walls: [AdWall] = []
        for (index, a) in outline.enumerated() {
            let b = outline[(index + 1) % outline.count]
            let edge = Map3DPoint(b.x - a.x, 0, b.z - a.z)
            guard edge.length >= 2.2, let direction = edge.normalized else { continue }
            var normal = Map3DPoint(-direction.z, 0, direction.x)
            let middle = Map3DPoint((a.x + b.x) / 2, 0, (a.z + b.z) / 2)
            if inside(middle + normal * 0.5, polygon) { normal = -normal }
            walls.append(AdWall(start: Map3DPoint(a.x, 0, a.z), direction: direction, normal: normal, length: edge.length,
                                street: street(middle, normal)))
        }
        return walls
    }

    /// The side of ``streetCells(within:)``'s cells, metres.
    static let streetCell: Float = 4

    /// Decision 352: the 4 m cells within reach of a road's carriageway or
    /// pavement round `areas` (scene points), for a wall to tell whether
    /// it looks onto a street (`placeSigns`' `facesStreet`).
    /// Decision 2000: or, `main`, of the main streets alone.
    func streetCells(within boxes: [(min: Map3DPoint, max: Map3DPoint)], main: Bool = false) -> Set<Map3DScene.ChunkKey> {
        var cells = Set<Map3DScene.ChunkKey>()
        guard !boxes.isEmpty else { return cells }
        func near(_ p: Map3DPoint) -> Bool {
            boxes.contains { p.x >= $0.min.x - 40 && p.x <= $0.max.x + 40 && p.z >= $0.min.z - 40 && p.z <= $0.max.z + 40 }
        }
        for (index, road) in state.baseMap.roadLines.enumerated() {
            if main, !(state.baseMap.roadKinds.indices.contains(index) && Self.isMainStreet(state.baseMap.roadKinds[index])) { continue }
            for (a, b) in zip(road.points, road.points.dropFirst()) where near(a) || near(b) {
                let span = Map3DPoint(b.x - a.x, 0, b.z - a.z), steps = max(1, Int((span.length / 2).rounded(.up)))
                let cell = Self.streetCell, reach = Int((road.half / cell).rounded(.down))
                for step in 0...steps {
                    let p = a + span * (Float(step) / Float(steps))
                    let column = Int((p.x / cell).rounded(.down)), row = Int((p.z / cell).rounded(.down))
                    for dr in -reach...reach {
                        for dc in -reach...reach where Float(dr * dr + dc * dc) * cell * cell <= road.half * road.half {
                            cells.insert(Map3DScene.ChunkKey(column: column + dc, row: row + dr))
                        }
                    }
                }
            }
        }
        return cells
    }

    /// Whether a wall whose middle is `middle` looks onto a street in
    /// `cells`: a road within 2, 4.5 or 8 m out of it (`placeSigns`).
    static func facesStreet(_ cells: Set<Map3DScene.ChunkKey>, middle: Map3DPoint, normal: Map3DPoint) -> Bool {
        [Float(2), 4.5, 8].contains { distance in
            let p = middle + normal * distance
            return cells.contains(Map3DScene.ChunkKey(column: Int((p.x / streetCell).rounded(.down)), row: Int((p.z / streetCell).rounded(.down))))
        }
    }

    /// Decision 352: the signs `area`'s pipeline hung, laid on the world by
    /// `world` (the tiles' projection): each says the word its place's
    /// name tells (never the name), in the pipeline's colours.
    /// Decision 2499: signs standing on a landmark's ground, a replaced plot,
    /// or a city-tile building suppressed for a landmark are left out so
    /// none floats inside a 3D landmark; signs on buildings explicitly kept
    /// by a landmark (`kept`) stay.
    mutating func addTileSigns(_ area: CityTileArea, world: (CityTileArea.Point) -> (x: Double, y: Double),
                               suppressed: [[Map3DPoint]] = [], kept: [[Map3DPoint]] = []) {
        guard !isFar, let sheet = look.buildings.signs else { return }
        struct BoxedOutline {
            let outline: [Map3DPoint]
            let minX: Float, maxX: Float, minZ: Float, maxZ: Float
            init?(_ outline: [Map3DPoint]) {
                guard let first = outline.first, outline.count >= 3 else { return nil }
                var loX = first.x, hiX = first.x, loZ = first.z, hiZ = first.z
                for p in outline.dropFirst() {
                    loX = min(loX, p.x); hiX = max(hiX, p.x)
                    loZ = min(loZ, p.z); hiZ = max(hiZ, p.z)
                }
                self.outline = outline
                (minX, maxX, minZ, maxZ) = (loX, hiX, loZ, hiZ)
            }
            func matches(_ p: Map3DPoint, margin: Float) -> Bool {
                p.x >= minX - margin && p.x <= maxX + margin && p.z >= minZ - margin && p.z <= maxZ + margin
                    && Map3DScene.Builder.comes(p, within: margin, of: outline)
            }
        }
        let suppressedBoxes = suppressed.compactMap(BoxedOutline.init)
        let keptBoxes = kept.compactMap(BoxedOutline.init)
        let attachMargin: Float = 0.25
        for tile in area.signs where tile.style <= 2 && tile.height >= 0.5 && tile.width > 0 {
            let spot = world(CityTileArea.Point(x: tile.x, z: tile.z))
            guard contains(x: spot.x, y: spot.y) else { continue }
            let out = world(CityTileArea.Point(x: tile.x + tile.nx, z: tile.z + tile.nz))
            let foot = point(x: spot.x, y: spot.y, height: 0), ahead = point(x: out.x, y: out.y, height: 0)
            guard let normal = Map3DPoint(ahead.x - foot.x, 0, ahead.z - foot.z).normalized else { continue }
            let behind = foot - normal * 0.3
            let onKept = !keptBoxes.isEmpty && keptBoxes.contains { $0.matches(behind, margin: attachMargin) }
            if !onKept {
                let face = foot + normal * (tile.style == 1 ? 0.15 + tile.width / 2 : 0.03)
                if underLandmark(foot) || underLandmark(behind) || underLandmark(face)
                    || inReplacedPlot(foot) || inReplacedPlot(behind) || inReplacedPlot(face) {
                    continue
                }
                if !suppressedBoxes.isEmpty, suppressedBoxes.contains(where: { $0.matches(behind, margin: attachMargin) }) {
                    continue
                }
            }
            let ground = self.ground(x: spot.x, y: spot.y)
            let centre = Map3DPoint(foot.x, ground + tile.y, foot.z)
            let colours = Map3DSignAtlas.tileColours[Map3DSignAtlas.plainColour(tile.colour)]
            let word = sheet.word(forName: tile.text, title: tile.style == 2)
            let hash = Map3DSignAtlas.stableHash(tile.text + "\(Int(tile.x)),\(Int(tile.z))")
            let closes = sheet.closes(word, share: Float(hash % 1_000) / 1_000)
            if tile.style == 1 {
                // A blade: out from the wall, read from both ways along
                // the street (`signs.js`).
                let along = Map3DPoint.up.cross(normal)
                for side: Float in [1, -1] {
                    addSign(Map3DSign(kind: .down, centre: centre + normal * (0.15 + tile.width / 2) + along * (side * 0.04), facing: along * side,
                                      width: tile.width, height: tile.height, picture: word, seed: 0, board: colours.board,
                                      letters: colours.letters, closes: closes))
                }
            } else {
                addSign(Map3DSign(kind: .across, centre: centre + normal * 0.03, facing: normal, width: tile.width, height: tile.height,
                                  picture: word, seed: 0, board: colours.board, letters: colours.letters, closes: closes))
            }
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 352: `placeAds` on a city block of `addBlock` (density 3
    /// a slab, 4 a podium under a tower), commercial or offices: on a
    /// tower its lowest 30 m above the podium, where the street sees them;
    /// on a slab its roof too. The game's city has no street names to
    /// thin them out by, so the chance goes by what the block is.
    mutating func addBlockAds(base: Map3DPoint, side: Float, density: Int, office: Bool, commercial: Bool, r: (Int32) -> Float) {
        guard density >= 3, office || commercial, let sheet = look.buildings.signs else { return }
        let chances = density >= 4
            ? (commercial ? AdChances(wall: 0.7, screen: 0.35, banner: 0.5, roof: 0) : AdChances(wall: 0.3, screen: 0.15, banner: 0.2, roof: 0))
            : (commercial ? AdChances(wall: 0.4, screen: 0.12, banner: 0.3, roof: 0.25) : AdChances(wall: 0.3, screen: 0.15, banner: 0.2, roof: 0.15))
        let footprint = max(side - 4, 8)
        let along: Map3DPoint, length: Float, width: Float, foot: Float, height: Float
        if density >= 4 {
            (along, length, width) = (Map3DPoint(0, 0, -1), footprint * 0.55, footprint * 0.55)
            foot = base.y + 9
            height = min(3.3 * Float(18 + Int(r(1) * 23)), 30)
        } else {
            along = r(2) < 0.5 ? Map3DPoint(1, 0, 0) : Map3DPoint(0, 0, -1)
            (length, width) = (footprint * 0.9, footprint * 0.45)
            foot = base.y
            height = 4.6 + 3.2 * Float(7 + Int(r(1) * 10) - 1)
        }
        let across = Map3DPoint(-along.z, 0, along.x)
        let outline = [(Float(1), Float(1)), (1, -1), (-1, -1), (-1, 1)].map { base + along * ($0.0 * length / 2) + across * ($0.1 * width / 2) }
        // Lots stand between streets on every side.
        let walls = Self.adWalls(outline) { _, _ in true }
        for ad in Self.ads(walls: walls, foot: foot, height: height, chances: chances, sheet: sheet, r: r) {
            addSign(ad.sign)
            addAdFrame(ad.sign, roof: ad.roof)
        }
    }
}
