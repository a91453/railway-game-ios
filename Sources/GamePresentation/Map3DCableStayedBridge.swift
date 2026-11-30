import Foundation
import GameCore

// Decision 873 / 1069: real cable-stayed bridges' masts and stays.
//
// 淡江大橋 (decision 873) crosses the mouth of 淡水河 on one twin-leg mast.
// Decision 1069 (TW-CABLE-STAYED-MORE) adds three more Taiwanese landmark
// cable-stayed bridges using the same mechanism and each bridge's own mast
// silhouette:
// - 高屏溪斜張橋 (國道三號): 183.5 m asymmetrical A-frame / inverted-Y mast
//   straddling the carriageways, 330 m main span ESE and 180 m back span WNW,
//   14 pairs of red stays each way.
// - 新北大橋 (新北環河快速道路): 135.75 m symmetrical inverted-Y mast
//   straddling the carriageways, 200 m + 200 m spans, 13 pairs of white stays
//   each way.
// - 大直橋 (基隆河): 60 m white inclined fishing-rod mast in the median
//   leaning south away from the 172 m main span north, with red stays.
//
// As 青馬大橋's towers (decision 869), heights are kept over the road as the
// game draws it, each piece is measured from the deck under it (so a chunk
// built apart draws what the whole scene does), and the spans the stays
// carry stand on no pier.

/// Decision 873 / 1069: the mast and stays of a cable-stayed bridge: its mast
/// at the bridge's first tower, its main span towards the second.
struct Map3DCableStays: Sendable {
    /// Decision 1069: the silhouette of a cable-stayed bridge's single mast.
    enum MastStyle: Sendable, Equatable {
        /// 淡江大橋: two legs standing apart along the bridge in the median,
        /// leaning together along the bridge to meet at the crown.
        case twinAlong
        /// 高屏溪斜張橋、新北大橋: two legs straddling the carriageways
        /// across the bridge (`footAcross` at the ground, `roadAcross` at the
        /// road), leaning inward to meet at `crotch` metres over the road,
        /// with a crossbeam under the deck and an optional horizontal tie
        /// strut at `strut` metres over the road, then a single upper shaft
        /// up to `top`.
        case invertedY(footAcross: Float, roadAcross: Float, crotch: Float, strut: Float?)
        /// 大直橋: a single slender mast in the median leaning backward along
        /// `-along` by `lean` metres at `top` (curved by `curve`), like a
        /// fishing rod.
        case fishingRod(lean: Float, curve: Float)
    }

    /// One stay: where it is anchored on the deck, metres from the mast
    /// (towards the main span's end, or behind the mast when negative),
    /// where it is held on the mast, metres over the road, and where along
    /// its own span direction (`+1` main, `-1` back) it leaves the mast's
    /// face (may be negative on an inclined mast leaning behind station 0).
    struct Stay: Sendable, Equatable {
        let anchor: Float
        let hold: Float
        let start: Float
    }

    /// The road's top over the river/ground where the stays carry it.
    let road: Float
    /// The mast's top over the road.
    let top: Float
    /// Each leg's middle from the mast's at the water (`twinAlong`), and how
    /// fast the legs close.
    let legApart: Float
    let legCurve: Float
    /// A leg's length along the bridge and width across it, at the water
    /// and at the top.
    let legAlong: (foot: Float, top: Float)
    let legAcross: (foot: Float, top: Float)
    /// The legs no wider than this across the bridge up to this height
    /// over the road, their own width from the second height on
    /// (`roadClearance`: the carriageways pass either side).
    let waist: (across: Float, to: Float, free: Float)
    /// Where the legs are one: its height down from the top, its width
    /// across the bridge.
    let crown: (height: Float, across: Float)
    /// The pairs of stays to the main span and to the back span.
    let count: (main: Int, back: Int)
    /// The lowest and the highest stay's hold on the mast, over the road.
    let holds: ClosedRange<Float>
    /// The farthest stay's anchorage from the mast, each way.
    let reach: (main: Float, back: Float)
    /// Each plane of stays from the bridge's middle: at the deck, and at
    /// the mast.
    let plane: (deck: Float, mast: Float)
    /// How thick a stay is drawn.
    let cable: Float
    /// Decision 1069: the mast's silhouette and palette colours (all from
    /// ``Map3DPalette``).
    let style: MastStyle
    let mastColor: UInt32
    let stayColor: UInt32

    /// 淡江大橋: a 200 m mast, the road 20 m over the river at it; 450 m
    /// and 175 m its spans.
    static let danjiang = Map3DCableStays(
        road: 20, top: 180, legApart: 13, legCurve: 1.55, legAlong: (7.5, 4.1), legAcross: (11, 5.8),
        waist: (4.8, 7, 60), crown: (16, 6.2), count: (27, 20), holds: 75...162, reach: (432, 168), plane: (4, 1.2), cable: 0.8,
        style: .twinAlong, mastColor: Map3DPalette.concrete, stayColor: Map3DPalette.sidewalk)

    /// Decision 1069: 高屏溪斜張橋 (國道三號): a 183.5 m asymmetrical A-frame /
    /// inverted-Y concrete mast (road 30 m over the river, mast 153.5 m over
    /// the road), 330 m main span ESE and 180 m back span WNW, 14 pairs of
    /// red stays each way in the median.
    static let gaoping = Map3DCableStays(
        road: 30, top: 153.5, legApart: 0, legCurve: 1, legAlong: (7.6, 4.6), legAcross: (5.2, 3.6),
        waist: (5.2, 0, 1), crown: (61.5, 4.4), count: (14, 14), holds: 96...149, reach: (315, 170), plane: (1.0, 0.6), cable: 0.85,
        style: .invertedY(footAcross: 22, roadAcross: 20, crotch: 92, strut: 48),
        mastColor: Map3DPalette.concrete, stayColor: Map3DPalette.mtrRed)

    /// Decision 1069: 新北大橋 (新北環河快速道路): a 135.75 m symmetrical
    /// inverted-Y concrete mast (road 15 m over the floodway, mast 120.75 m
    /// over the road), 200 m + 200 m spans, 13 pairs of white stays each way
    /// in two outer planes.
    static let newTaipei = Map3DCableStays(
        road: 15, top: 120.75, legApart: 0, legCurve: 1, legAlong: (6.4, 4.0), legAcross: (4.6, 3.4),
        waist: (4.6, 0, 1), crown: (56.75, 4.0), count: (13, 13), holds: 68...116, reach: (192, 192), plane: (13, 1.4), cable: 0.75,
        style: .invertedY(footAcross: 25, roadAcross: 23, crotch: 64, strut: 34),
        mastColor: Map3DPalette.concrete, stayColor: Map3DPalette.sidewalk)

    /// Decision 1069: 大直橋 (基隆河): a 60 m white inclined fishing-rod mast
    /// in the median leaning south away from the 172 m main span north (road
    /// 10 m over the river), with red stays.
    static let dazhi = Map3DCableStays(
        road: 10, top: 60, legApart: 0, legCurve: 1, legAlong: (4.4, 2.2), legAcross: (3.2, 1.8),
        waist: (2.2, 8, 24), crown: (0, 1.8), count: (13, 5), holds: 22...57, reach: (162, 58), plane: (0.9, 0.4), cable: 0.65,
        style: .fishingRod(lean: 18, curve: 1.15),
        mastColor: Map3DPalette.sidewalk, stayColor: Map3DPalette.mtrRed)

    /// The deck between the carriageways is drawn in pieces this long.
    static let piece: Float = 25
    /// A stay is drawn in pieces this long, each from the deck under it.
    static let stayPiece: Float = 50
    /// A stay's anchorage over the road.
    static let anchorRise: Float = 1
    /// How far round the mast's middle no surveyed building is drawn.
    static let plot: Float = 25
    /// The deck between the carriageways, this far under the road's top.
    static let medianDrop: Float = 0.15
    /// The nearest stay's anchorage, as a share of the farthest's, and
    /// how the rest are spread (the earlier version's fan).
    static let fan: (first: Float, curve: Float) = (0.10, 0.94)

    /// How far up the mast `height` over the road is: 0 at the water, 1
    /// at the top.
    func share(at height: Float) -> Float { min(max((height + road) / (top + road), 0), 1) }

    /// For a fishing-rod mast, the signed offset along the bridge at `height`
    /// over the road (0 at and below the road, `-lean` at `top`).
    func mastAlongOffset(at height: Float) -> Float {
        guard case let .fishingRod(lean, curve) = style, height > 0, top > 0 else { return 0 }
        let u = min(max(height / top, 0), 1)
        return -lean * Float(pow(Double(u), Double(curve)))
    }

    /// For an inverted-Y mast, each leg's lateral distance from the bridge's
    /// middle at `height` over the road (0 at and above `crotch`).
    func legAcrossOffset(at height: Float) -> Float {
        guard case let .invertedY(footAcross, roadAcross, crotch, _) = style else { return 0 }
        if height <= 0 {
            let t = road > 0 ? min(max(-height / road, 0), 1) : 0
            return roadAcross + (footAcross - roadAcross) * t
        }
        guard crotch > 0 else { return 0 }
        let u = min(max(height / crotch, 0), 1)
        return roadAcross * (1 - u)
    }

    /// A leg at `height` over the road: its middle from the mast's along
    /// the bridge, and its half length along and half width across.
    func leg(at height: Float) -> (offset: Float, along: Float, across: Float) {
        let t = share(at: height)
        var across = legAcross.foot + (legAcross.top - legAcross.foot) * t
        if height <= waist.to {
            across = min(across, waist.across)
        } else if height < waist.free {
            across = min(across, waist.across + (across - waist.across) * (height - waist.to) / (waist.free - waist.to))
        }
        let alongOffset: Float
        switch style {
        case .twinAlong:
            alongOffset = legApart * (1 - Float(pow(Double(t), Double(legCurve))))
        case .invertedY:
            alongOffset = 0
        case .fishingRod:
            alongOffset = mastAlongOffset(at: height)
        }
        return (alongOffset, (legAlong.foot + (legAlong.top - legAlong.foot) * t) / 2, across / 2)
    }

    /// The stays of one plane: the main span's, the nearest first, then
    /// the back span's. The farther a stay is anchored, the higher it is
    /// held (the earlier version held the farthest lowest, so its stays
    /// crossed; the bridge's do not).
    var stays: [Stay] {
        [(reach.main, count.main, Float(1)), (reach.back, count.back, -1)].flatMap { reach, count, way in
            (1...max(count, 1)).map { index in
                let share = Float(index) / Float(max(count, 1))
                let hold = holds.lowerBound + (holds.upperBound - holds.lowerBound) * share
                let leg = leg(at: hold)
                let start: Float
                switch style {
                case .twinAlong, .invertedY:
                    start = leg.offset + leg.along
                case .fishingRod:
                    // `leg.offset` is signed along `+along` (negative for a
                    // backward-leaning mast); convert to `way`-coordinates.
                    start = way * leg.offset + leg.along
                }
                return Stay(anchor: way * reach * (Self.fan.first + (1 - Self.fan.first) * Float(pow(Double(share), Double(Self.fan.curve)))),
                            hold: hold, start: start)
            }
        }
    }

    /// How far along `stay` `distance` metres from the mast's middle is.
    private func along(_ stay: Stay, _ distance: Float) -> Float {
        min(max((distance - stay.start) / (abs(stay.anchor) - stay.start), 0), 1)
    }

    /// `stay`'s middle over the road, `distance` metres from the mast: a
    /// straight line from its hold down to its anchorage.
    func height(of stay: Stay, at distance: Float) -> Float {
        stay.hold + (Self.anchorRise - stay.hold) * along(stay, distance)
    }

    /// How far from the bridge's middle `stay` runs, `distance` metres
    /// from the mast.
    func across(of stay: Stay, at distance: Float) -> Float {
        plane.mast + (plane.deck - plane.mast) * along(stay, distance)
    }

    /// The lengths `stay` is drawn in, metres from the mast: the same
    /// whichever chunk draws them.
    func pieces(of stay: Stay) -> [(from: Float, to: Float)] {
        let reach = abs(stay.anchor)
        var pieces: [(from: Float, to: Float)] = [], from = stay.start
        while from < reach - 0.5 {
            // The last piece takes what is left of a short one.
            let to = reach - (from + Self.stayPiece) < Self.stayPiece / 3 ? reach : from + Self.stayPiece
            pieces.append((from, to))
            from = to
        }
        return pieces
    }
}

extension Map3DSuspensionBridge {
    /// Decision 873: 淡江大橋, its mast where its carriageways run widest
    /// apart, its main span 450 m towards 八里, its back span 175 m
    /// towards 淡水; both hang from the stays.
    static let danjiang = Map3DSuspensionBridge(towers: [(25.175_40, 121.417_81), (25.171_452, 121.416_752)],
                                                sideSpans: [175, 0], hungSides: [true, false], stays: .danjiang)

    /// Decision 1069: 高屏溪斜張橋 (國道三號), its A-frame / inverted-Y mast
    /// on the Kaohsiung (west) bank centred between the two motorway
    /// carriageways, its 330 m main span ESE across 高屏溪 towards 屏東 and
    /// 180 m back span WNW towards 高雄; both hang from the stays.
    static let gaoping = Map3DSuspensionBridge(towers: [(22.765_79, 120.449_97), (22.764_55, 120.452_89)],
                                               sideSpans: [180, 0], hungSides: [true, false], stays: .gaoping)

    /// Decision 1069: 新北大橋 (新北環河快速道路), its symmetrical inverted-Y
    /// mast over 二重疏洪道, 200 m main span ESE and 200 m back span WNW;
    /// both hang from the stays.
    static let newTaipei = Map3DSuspensionBridge(towers: [(25.047_247, 121.482_94), (25.047_107, 121.484_92)],
                                                 sideSpans: [200, 0], hungSides: [true, false], stays: .newTaipei)

    /// Decision 1069: 大直橋 (基隆河), its white fishing-rod mast on the south
    /// bank leaning south away from the 172 m main span north towards 大直,
    /// with a 60 m back span south; both hang from the stays.
    static let dazhi = Map3DSuspensionBridge(towers: [(25.075_85, 121.544_365), (25.077_40, 121.544_392)],
                                             sideSpans: [60, 0], hungSides: [true, false], stays: .dazhi)
}

extension Map3DScene.Builder {
    /// Decision 873: the deck across `bridge` at `station`, read once.
    private mutating func stayedDeck(_ bridge: Map3DSuspensionBridge.Placed, at station: Float,
                                     known: inout [Int: Map3DSuspensionBridge.Deck?]) -> Map3DSuspensionBridge.Deck? {
        let key = Int((station * 100).rounded())
        if let deck = known[key] { return deck }
        let deck = suspendedDeck(bridge, at: station)
        known[key] = deck
        return deck
    }

    /// Decision 873 / 1069: a cable-stayed bridge's mast, its stays and the
    /// deck between its carriageways, each piece in the chunk its middle is in
    /// and measured from the deck under it. All of it from any distance:
    /// the stays are what the bridge is known by. Where no road bridge
    /// crosses (the base map not read), nothing.
    mutating func addCableStayedBridge(_ bridge: Map3DSuspensionBridge.Placed, stays: Map3DCableStays) {
        let concrete = Map3DPalette.concrete, mastColor = stays.mastColor, stayColor = stays.stayColor
        let saved = target
        defer { target = saved }
        target = .base
        var known: [Int: Map3DSuspensionBridge.Deck?] = [:]

        // The mast, from its footing up through or astride the deck.
        let foot = bridge.point(along: 0, across: 0)
        // The base map's own building of the mast (a surveyed outline, drawn
        // as a block of flats in the river) is not drawn again.
        if stayedDeck(bridge, at: 0, known: &known) != nil {
            let plot = Map3DCableStays.plot
            state.landmarks.landmarkPlots.append(PlacedSquare(minX: foot.x - plot, minZ: foot.z - plot, maxX: foot.x + plot, maxZ: foot.z + plot))
        }
        if covers(foot), let deck = stayedDeck(bridge, at: 0, known: &known) {
            var built = Map3DMesh()
            let ground = drawnGround(x: foot.x, z: foot.z), road = deck.road
            func at(_ height: Float) -> Map3DPoint { Map3DPoint(foot.x, height, foot.z) }
            let cap = min(ground + 3, road - 1)

            switch stays.style {
            case .twinAlong:
                let base = stays.leg(at: cap - road)
                built.addShaft(low: at(ground - 1), lowHalf: (base.offset + base.along + 1.5, stays.legAcross.foot / 2 + 2.5), high: at(cap),
                               highHalf: (base.offset + base.along + 1.5, stays.legAcross.foot / 2 + 2.5), along: bridge.along, across: bridge.across,
                               color: mastColor, capped: true)
                // Two legs apart along the bridge, leaning together; one
                // where they meet.
                let crown = stays.top - stays.crown.height
                var heights: [Float] = [cap - road, 0, stays.waist.to]
                var height = stays.waist.to
                while height < crown - 1 {
                    height = min(height + 12, crown)
                    heights.append(height)
                }
                for (lower, upper) in zip(heights, heights.dropFirst()) where upper > lower {
                    let low = stays.leg(at: lower), high = stays.leg(at: upper)
                    for side in [Float(-1), 1] {
                        built.addShaft(low: at(road + lower) + bridge.along * (side * low.offset), lowHalf: (low.along, low.across),
                                       high: at(road + upper) + bridge.along * (side * high.offset), highHalf: (high.along, high.across),
                                       along: bridge.along, across: bridge.across, color: mastColor)
                    }
                }
                let meet = stays.leg(at: crown), peak = stays.leg(at: stays.top)
                built.addShaft(low: at(road + crown), lowHalf: (meet.offset + meet.along, stays.crown.across / 2), high: at(road + stays.top),
                               highHalf: (peak.offset + peak.along, stays.crown.across / 2), along: bridge.along, across: bridge.across,
                               color: mastColor, capped: true)

            case let .invertedY(_, _, crotch, strut):
                // Two legs straddling the carriageways across the bridge,
                // leaning inward to merge at `crotch`, then a single upper
                // shaft up to `top`.
                let baseAcross = stays.legAcrossOffset(at: cap - road)
                let baseLeg = stays.leg(at: cap - road)
                for side in [Float(-1), 1] {
                    let legFoot = at(0) + bridge.across * (side * baseAcross)
                    let legGround = drawnGround(x: legFoot.x, z: legFoot.z)
                    let legCap = min(legGround + 3, road - 1)
                    built.addShaft(low: Map3DPoint(legFoot.x, legGround - 1, legFoot.z),
                                   lowHalf: (baseLeg.along + 1.8, baseLeg.across + 1.8),
                                   high: Map3DPoint(legFoot.x, legCap, legFoot.z),
                                   highHalf: (baseLeg.along + 1.8, baseLeg.across + 1.8),
                                   along: bridge.along, across: bridge.across, color: mastColor, capped: true)
                    var heights: [Float] = [legCap - road, 0]
                    var height: Float = 0
                    while height < crotch - 1 {
                        height = min(height + 12, crotch)
                        heights.append(height)
                    }
                    for (lower, upper) in zip(heights, heights.dropFirst()) where upper > lower {
                        let low = stays.leg(at: lower), high = stays.leg(at: upper)
                        let lowOff = stays.legAcrossOffset(at: lower), highOff = stays.legAcrossOffset(at: upper)
                        built.addShaft(low: at(road + lower) + bridge.across * (side * lowOff), lowHalf: (low.along, low.across),
                                       high: at(road + upper) + bridge.across * (side * highOff), highHalf: (high.along, high.across),
                                       along: bridge.along, across: bridge.across, color: mastColor)
                    }
                }
                // Crossbeam under the deck carrying it between the legs.
                let under = deck.soffit - 0.1
                let beamBottom = max(under - 4.5, ground + 2)
                if under - beamBottom >= 1.5 {
                    let spanHalf = max(stays.legAcrossOffset(at: under - road) - 1, 1)
                    let low = at(beamBottom), high = at(under)
                    built.addShaft(low: low, lowHalf: (baseLeg.along * 0.65, spanHalf),
                                   high: high, highHalf: (baseLeg.along * 0.65, spanHalf),
                                   along: bridge.along, across: bridge.across, color: mastColor, capped: true)
                }
                // Optional horizontal tie strut between the legs below the crotch.
                if let strut, strut > 8, strut < crotch - 4 {
                    let spanHalf = stays.legAcrossOffset(at: strut)
                    let legAtStrut = stays.leg(at: strut)
                    built.addShaft(low: at(road + strut - 2), lowHalf: (legAtStrut.along * 0.65, spanHalf),
                                   high: at(road + strut + 2), highHalf: (legAtStrut.along * 0.65, spanHalf),
                                   along: bridge.along, across: bridge.across, color: mastColor, capped: true)
                }
                // Single upper pylon from `crotch` to `top`.
                var upperHeights: [Float] = [crotch]
                var height = crotch
                while height < stays.top - 0.01 {
                    height = min(height + 14, stays.top)
                    upperHeights.append(height)
                }
                for (index, (lower, upper)) in zip(upperHeights, upperHeights.dropFirst()).enumerated() where upper > lower {
                    let low = stays.leg(at: lower), high = stays.leg(at: upper)
                    let isTop = index == upperHeights.count - 2
                    built.addShaft(low: at(road + lower), lowHalf: (low.along, low.across),
                                   high: at(road + upper), highHalf: (high.along, high.across),
                                   along: bridge.along, across: bridge.across, color: mastColor, capped: isTop)
                }

            case .fishingRod:
                // Single slender mast in the median leaning backward along
                // `-along` like a fishing rod.
                let base = stays.leg(at: cap - road)
                built.addShaft(low: at(ground - 1), lowHalf: (base.along + 1.5, base.across + 1.2),
                               high: at(cap), highHalf: (base.along + 1.5, base.across + 1.2),
                               along: bridge.along, across: bridge.across, color: concrete, capped: true)
                var heights: [Float] = [cap - road, 0]
                var height: Float = 0
                while height < stays.top - 0.5 {
                    height = min(height + 6, stays.top)
                    heights.append(height)
                }
                for (index, (lower, upper)) in zip(heights, heights.dropFirst()).enumerated() where upper > lower {
                    let low = stays.leg(at: lower), high = stays.leg(at: upper)
                    let isTop = index == heights.count - 2
                    built.addShaft(low: at(road + lower) + bridge.along * low.offset, lowHalf: (low.along, low.across),
                                   high: at(road + upper) + bridge.along * high.offset, highHalf: (high.along, high.across),
                                   along: bridge.along, across: bridge.across, color: mastColor, capped: isTop)
                }
            }
            mesh(at: foot) { $0.append(built) }
        }

        // The deck between the carriageways, where the stays carry it:
        // one deck from edge to edge, the stays anchored along its middle.
        let hung = bridge.hung, step = Map3DCableStays.piece
        var from = (hung.lowerBound / step).rounded(.down) * step
        while from < hung.upperBound - 0.5 {
            let a = max(from, hung.lowerBound), b = min(from + step, hung.upperBound)
            from += step
            let middle = bridge.point(along: (a + b) / 2, across: 0)
            guard b - a > 0.5, covers(middle), let deckA = stayedDeck(bridge, at: a, known: &known),
                  let deckB = stayedDeck(bridge, at: b, known: &known) else { continue }
            let drop = Map3DCableStays.medianDrop, depth = Map3DElevatedLook.roadBridge.girderDepth - drop
            // Within the carriageways' outer edges, under their girders.
            let inset: Float = 0.3
            let corners = [(a, deckA.left + inset, deckA.road), (a, deckA.right - inset, deckA.road),
                           (b, deckB.right - inset, deckB.road), (b, deckB.left + inset, deckB.road)]
            let top = corners.map { bridge.point(along: $0.0, across: $0.1, height: $0.2 - drop) }
            let under = top.map { $0 - Map3DPoint(0, depth, 0) }
            let inside = (top[0] + under[2]) * 0.5
            var slab = Map3DMesh()
            slab.addFace(top, awayFrom: inside, color: concrete)
            slab.addFace(under, awayFrom: inside, color: Map3DColor.shaded(concrete, 0.7))
            mesh(at: middle) { $0.append(slab) }
        }

        // The stays, both planes, in pieces.
        for stay in stays.stays {
            let way: Float = stay.anchor < 0 ? -1 : 1
            for piece in stays.pieces(of: stay) {
                let middle = bridge.point(along: way * (piece.from + piece.to) / 2, across: 0)
                guard covers(middle), let deckFrom = stayedDeck(bridge, at: way * piece.from, known: &known),
                      let deckTo = stayedDeck(bridge, at: way * piece.to, known: &known) else { continue }
                var cables = Map3DMesh()
                for side in [Float(-1), 1] {
                    let a = bridge.point(along: way * piece.from, across: side * stays.across(of: stay, at: piece.from),
                                         height: deckFrom.road + stays.height(of: stay, at: piece.from))
                    let b = bridge.point(along: way * piece.to, across: side * stays.across(of: stay, at: piece.to),
                                         height: deckTo.road + stays.height(of: stay, at: piece.to))
                    cables.addBar(from: a, to: b, thick: stays.cable, color: stayColor)
                }
                mesh(at: middle) { $0.append(cables) }
            }
        }
    }
}
