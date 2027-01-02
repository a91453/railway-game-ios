package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotTracesEngine.Level
import io.github.a91453.railwaygame.RealLineDepotTracesEngine.Node
import io.github.a91453.railwaygame.RealLineDepotTracesEngine.SecondaryLead

// Decision 2603. © OpenStreetMap contributors, ODbL 1.0.
// Ported 1:1 from Sources/GamePresentation/RealLineDepotTracesSecondLeads.swift (Decision 1824).
internal object RealLineDepotTracesSecondLeadsEngine {
    val klrtSouth by lazy { SecondaryLead(
        root = 2331624455L,
        nodes = listOf(
            Node(22.6059609, 120.3250885, Level.surface),
            Node(22.6061933, 120.3251645, Level.surface),
            Node(22.6062835, 120.3251875, Level.surface),
            Node(22.6067126, 120.3253265, Level.surface),
            Node(22.6069050, 120.3253936, Level.surface),
        ),
        joinsWay = 1153379546L,
    ) }

    val shisizhangSecond by lazy { SecondaryLead(
        root = 4911598147L,
        nodes = listOf(
            Node(24.9838276, 121.5284474, Level.elevated),
            Node(24.9832704, 121.5292530, Level.elevated),
            Node(24.9829574, 121.5297409, Level.elevated),
            Node(24.9829153, 121.5298530, Level.elevated),
            Node(24.9828786, 121.5299674, Level.elevated),
            Node(24.9828472, 121.5300837, Level.elevated),
            Node(24.9828214, 121.5302017, Level.elevated),
            Node(24.9827988, 121.5303372, Level.elevated),
            Node(24.9827835, 121.5304740, Level.elevated),
            Node(24.9827755, 121.5306115, Level.elevated),
            Node(24.9827776, 121.5310280, Level.elevated),
            Node(24.9828073, 121.5314572, Level.elevated),
            Node(24.9828724, 121.5316517, Level.elevated),
            Node(24.9829651, 121.5318191, Level.elevated),
            Node(24.9831984, 121.5320290, Level.elevated),
            Node(24.9833505, 121.5320978, Level.elevated),
            Node(24.9835489, 121.5321426, Level.elevated),
            Node(24.9836603, 121.5321424, Level.elevated),
            Node(24.9838114, 121.5321314, Level.elevated),
            Node(24.9838516, 121.5321287, Level.surface),
            Node(24.9838918, 121.5321259, Level.surface),
            Node(24.9839714, 121.5320975, Level.surface),
            Node(24.9840231, 121.5320699, Level.surface),
            Node(24.9840860, 121.5320079, Level.surface),
            Node(24.9842486, 121.5318096, Level.surface),
            Node(24.9843927, 121.5316046, Level.surface),
            Node(24.9857023, 121.5299544, Level.surface),
            Node(24.9859525, 121.5296344, Level.surface),
        ),
        joinsWay = 663357072L,
    ) }

    val luzhuEast by lazy { SecondaryLead(
        root = 4450092188L,
        nodes = listOf(
            Node(25.0872384, 121.2648211, Level.elevated),
            Node(25.0868915, 121.2653617, Level.elevated),
            Node(25.0866411, 121.2657786, Level.elevated),
            Node(25.0863342, 121.2664088, Level.elevated),
            Node(25.0858282, 121.2673749, Level.elevated),
            Node(25.0845418, 121.2699043, Level.elevated),
            Node(25.0842081, 121.2705806, Level.surface),
            Node(25.0839705, 121.2711048, Level.surface),
            Node(25.0839211, 121.2712776, Level.surface),
            Node(25.0839119, 121.2714211, Level.surface),
            Node(25.0839271, 121.2715815, Level.surface),
            Node(25.0839486, 121.2719701, Level.surface),
        ),
        joinsWay = 447950985L,
    ) }

    val hinenoStation by lazy { SecondaryLead(
        root = 1521904519L,
        nodes = listOf(
            Node(34.3931522, 135.3325587, Level.surface),
            Node(34.3929698, 135.3324921, Level.surface),
            Node(34.3928095, 135.3324153, Level.surface),
            Node(34.3921560, 135.3321288, Level.surface),
            Node(34.3916148, 135.3318915, Level.surface),
            Node(34.3908151, 135.3314536, Level.surface),
            Node(34.3906149, 135.3313440, Level.surface),
            Node(34.3903575, 135.3311659, Level.surface),
            Node(34.3902828, 135.3311064, Level.surface),
            Node(34.3900900, 135.3309428, Level.surface),
            Node(34.3899642, 135.3308309, Level.surface),
            Node(34.3898374, 135.3307220, Level.surface),
            Node(34.3896367, 135.3305462, Level.surface),
            Node(34.3893779, 135.3303423, Level.surface),
            Node(34.3890330, 135.3300464, Level.surface),
            Node(34.3887649, 135.3298562, Level.surface),
            Node(34.3885898, 135.3297265, Level.surface),
            Node(34.3883345, 135.3295321, Level.surface),
            Node(34.3882653, 135.3294656, Level.surface),
            Node(34.3881670, 135.3293711, Level.surface),
        ),
        joinsWay = 394997412L,
    ) }

    val all: Map<String, SecondaryLead> by lazy {
        linkedMapOf(
            "klrtSouth" to klrtSouth,
            "shisizhangSecond" to shisizhangSecond,
            "luzhuEast" to luzhuEast,
            "hinenoStation" to hinenoStation,
        )
    }
}
