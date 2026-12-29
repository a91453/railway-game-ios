import Foundation
import GameCore

// Decision 331 stood four made-up commercial scenes (a transit hub, an
// avenue, a retail corner, a night market) before the big city stations,
// whatever the player had built there. Decision 2388 took them down: a
// station's commerce shows on the real buildings round it instead
// (``Map3DScene/Builder/planStationQuarters(_:)``). Which stations are big,
// and whether two pieces of ground overlap, other layers still ask.

extension Map3DScene.Builder {
    /// Whether `station` is a big city station: one of the station kit's
    /// city or high-speed rail buildings.
    static func isBig(_ station: Map3DStationKit.Station) -> Bool {
        switch station.profile {
        case .taipei, .taichung, .kaohsiung, .hsinchu, .tainan, .chiayi, .keelung, .nangang, .banqiao, .hualien, .taitung, .zuoying,
             .hsrTaichung, .hsrTaoyuan, .hsrHsinchu, .hsrTainan:
            true
        default:
            false
        }
    }

    /// Whether `footprint` and any of `others` overlap: a corner of either
    /// inside the other.
    static func overlaps(_ footprint: [Map3DPoint], _ others: [[Map3DPoint]]) -> Bool {
        others.contains { other in
            footprint.contains { inside($0, [other]) } || other.contains { inside($0, [footprint]) }
        }
    }
}
