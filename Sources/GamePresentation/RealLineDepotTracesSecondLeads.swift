// The tracks are OpenStreetMap's (© OpenStreetMap contributors, ODbL 1.0),
// read by `tools/rail-depots/extract_real_depot_tracks.py` from the extracts
// named below: each node and how it stands as the tool's `reach` runs over
// the service tracks from the switch the lead leaves the line at.

/// Decision 1824: the second real leads of depots laid on their real tracks,
/// each to the first node a train from the first lead runs over too (or a
/// train's length on, where that is nearer than the check reads).
extension RealLineDepotTrace.SecondaryLead {
    typealias Node = RealLineDepotTrace.Node

    /// Kaohsiung's light rail depot's south lead, off the ring's west track: from node 2331624455 over ways 501281475, 1153379546 (110 m).
    /// taiwan.pbf (360747780 bytes, sha256
    /// 5b7de8ba980cc4ad6b30c69cea8b44738ceff0c812f70ff4ffee7fd11561421c).
    static let klrtSouth = RealLineDepotTrace.SecondaryLead(
        root: 2331624455,
        nodes: [
            Node(22.6059609, 120.3250885, .surface),
            Node(22.6061933, 120.3251645, .surface),
            Node(22.6062835, 120.3251875, .surface),
            Node(22.6067126, 120.3253265, .surface),
            Node(22.6069050, 120.3253936, .surface),
        ],
        joinsWay: 1153379546
    )

    /// Shisizhang Depot's second lead, off the viaduct's other track, round the depot's south and east sides and down to the ground: from node 4911598147 over ways 615801666, 500792130, 663357073, 663357072 (834 m).
    /// taiwan.pbf (360747780 bytes, sha256
    /// 5b7de8ba980cc4ad6b30c69cea8b44738ceff0c812f70ff4ffee7fd11561421c).
    static let shisizhangSecond = RealLineDepotTrace.SecondaryLead(
        root: 4911598147,
        nodes: [
            Node(24.9838276, 121.5284474, .elevated),
            Node(24.9832704, 121.5292530, .elevated),
            Node(24.9829574, 121.5297409, .elevated),
            Node(24.9829153, 121.5298530, .elevated),
            Node(24.9828786, 121.5299674, .elevated),
            Node(24.9828472, 121.5300837, .elevated),
            Node(24.9828214, 121.5302017, .elevated),
            Node(24.9827988, 121.5303372, .elevated),
            Node(24.9827835, 121.5304740, .elevated),
            Node(24.9827755, 121.5306115, .elevated),
            Node(24.9827776, 121.5310280, .elevated),
            Node(24.9828073, 121.5314572, .elevated),
            Node(24.9828724, 121.5316517, .elevated),
            Node(24.9829651, 121.5318191, .elevated),
            Node(24.9831984, 121.5320290, .elevated),
            Node(24.9833505, 121.5320978, .elevated),
            Node(24.9835489, 121.5321426, .elevated),
            Node(24.9836603, 121.5321424, .elevated),
            Node(24.9838114, 121.5321314, .elevated),
            Node(24.9838516, 121.5321287, .surface),
            Node(24.9838918, 121.5321259, .surface),
            Node(24.9839714, 121.5320975, .surface),
            Node(24.9840231, 121.5320699, .surface),
            Node(24.9840860, 121.5320079, .surface),
            Node(24.9842486, 121.5318096, .surface),
            Node(24.9843927, 121.5316046, .surface),
            Node(24.9857023, 121.5299544, .surface),
            Node(24.9859525, 121.5296344, .surface),
        ],
        joinsWay: 663357072
    )

    /// Luzhu Depot's other lead, off the viaduct's other track, down to the ground and under the viaduct into the yard: from node 4450092188 over ways 447950987, 603083920, 497336750, 499772974, 447950985 (819 m).
    /// taiwan.pbf (360747780 bytes, sha256
    /// 5b7de8ba980cc4ad6b30c69cea8b44738ceff0c812f70ff4ffee7fd11561421c).
    static let luzhuEast = RealLineDepotTrace.SecondaryLead(
        root: 4450092188,
        nodes: [
            Node(25.0872384, 121.2648211, .elevated),
            Node(25.0868915, 121.2653617, .elevated),
            Node(25.0866411, 121.2657786, .elevated),
            Node(25.0863342, 121.2664088, .elevated),
            Node(25.0858282, 121.2673749, .elevated),
            Node(25.0845418, 121.2699043, .elevated),
            Node(25.0842081, 121.2705806, .surface),
            Node(25.0839705, 121.2711048, .surface),
            Node(25.0839211, 121.2712776, .surface),
            Node(25.0839119, 121.2714211, .surface),
            Node(25.0839271, 121.2715815, .surface),
            Node(25.0839486, 121.2719701, .surface),
        ],
        joinsWay: 447950985
    )

    /// Hineno Depot's station lead, from the throat of Hineno station down the line's side to the yard's own lead: from node 1521904519 over ways 394997433, 394997434, 394997432, 157339255, 394997412 (632 m).
    /// kansai.pbf (398855018 bytes, sha256
    /// 6312be41d24d5ba24b15db03f7942984cf7da623edd474dd209511af6995087c).
    static let hinenoStation = RealLineDepotTrace.SecondaryLead(
        root: 1521904519,
        nodes: [
            Node(34.3931522, 135.3325587, .surface),
            Node(34.3929698, 135.3324921, .surface),
            Node(34.3928095, 135.3324153, .surface),
            Node(34.3921560, 135.3321288, .surface),
            Node(34.3916148, 135.3318915, .surface),
            Node(34.3908151, 135.3314536, .surface),
            Node(34.3906149, 135.3313440, .surface),
            Node(34.3903575, 135.3311659, .surface),
            Node(34.3902828, 135.3311064, .surface),
            Node(34.3900900, 135.3309428, .surface),
            Node(34.3899642, 135.3308309, .surface),
            Node(34.3898374, 135.3307220, .surface),
            Node(34.3896367, 135.3305462, .surface),
            Node(34.3893779, 135.3303423, .surface),
            Node(34.3890330, 135.3300464, .surface),
            Node(34.3887649, 135.3298562, .surface),
            Node(34.3885898, 135.3297265, .surface),
            Node(34.3883345, 135.3295321, .surface),
            Node(34.3882653, 135.3294656, .surface),
            Node(34.3881670, 135.3293711, .surface),
        ],
        joinsWay: 394997412
    )
}
