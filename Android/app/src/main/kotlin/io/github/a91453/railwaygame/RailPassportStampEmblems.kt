package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailPassportStampEmblem.Tone

/**
 * Decision 2329: the emblem in the middle of a city's stamp ([RailPassportStampCatalogue]), the thing its
 * `rewardText` names, drawn from paths alone. The same table as iOS's
 * `Sources/GamePresentation/RailPassportStampEmblems.swift`, character by character: the tests read that file.
 */
internal class RailPassportStampEmblem(
    /** The stamp's own ID. */
    val id: String,
    /** What it shows, in a few words. */
    val label: RailPassportText,
    /** From the back to the front. */
    val layers: List<Layer>,
) {
    /** A colour of the theme: the frame's ink, or the emblem's one accent. */
    enum class Tone(val rawValue: String) {
        PRIMARY("primary"),

        /** Too pale for a light card by itself: a fill in it has an edge in the ink. */
        GOLD_FILL("goldFill"),

        /** Gold for a line, which darkens on a light card. */
        GOLD_LINE("goldLine"),
        RED("red"),
        GREEN("green"),
        TEAL("teal"),
        ORANGE("orange"),
    }

    /** [width] is the line's, as a share of the emblem's side; `null` for a fill. */
    class Layer(val tone: Tone, val width: Float?, val path: String) {
        val commands: List<Command> = commands(path).orEmpty()
    }

    data class Point(val x: Float, val y: Float)

    /** A step of a path in the unit square, y downwards. Degrees are 0 to the right and grow clockwise on the screen. */
    sealed interface Command {
        data class Move(val to: Point) : Command
        data class Line(val to: Point) : Command
        data class Quad(val control: Point, val to: Point) : Command
        data class Cubic(val first: Point, val second: Point, val to: Point) : Command
        data object Close : Command

        /** Always a stretch of its own, not joined to what is before it. */
        data class Arc(val center: Point, val radius: Float, val start: Float, val end: Float) : Command

        /** `O` and `E`: a whole ellipse, turned about its middle. */
        data class Oval(val center: Point, val radiusX: Float, val radiusY: Float, val degrees: Float) : Command
    }

    /** One fill or line to draw. [width] is a share of the emblem's side, with round ends and corners; `null` for a fill. */
    data class Mark(val tone: Tone, val width: Float?, val isDashed: Boolean, val commands: List<Command>)

    /** What to draw, from the back to the front: its layers in colour, or for a locked stamp their outlines, all in its one ink. */
    fun marks(isUnlocked: Boolean): List<Mark> {
        if (!isUnlocked) return layers.map { Mark(Tone.PRIMARY, LOCKED_WIDTH, true, it.commands) }
        return layers.flatMap { layer ->
            val hasEdge = layer.tone == Tone.GOLD_FILL && layer.width == null
            listOfNotNull(
                Mark(layer.tone, layer.width, false, layer.commands),
                if (hasEdge) Mark(Tone.PRIMARY, GOLD_EDGE, false, layer.commands) else null,
            )
        }
    }

    companion object {
        /** The edge of a fill in [Tone.GOLD_FILL]. */
        const val GOLD_EDGE = 0.02f
        const val LOCKED_WIDTH = 0.04f

        /** A dash and the gap after it, each. */
        const val LOCKED_DASH = 0.06f
        const val LOCKED_OPACITY = 0.35f

        /** Its side, and how much lower it is in the gate, under the lintel: shares of the stamp's side. */
        const val SIDE = 0.56f
        const val GATE_DROP = 0.10f

        private val counts = mapOf('M' to 2, 'L' to 2, 'Q' to 4, 'C' to 6, 'Z' to 0, 'A' to 5, 'O' to 3, 'E' to 5)

        /**
         * `M x y`, `L x y`, `Q cx cy x y`, `C c1x c1y c2x c2y x y`, `Z`, `A cx cy r start end`, `O cx cy r` and
         * `E cx cy rx ry degrees`, each with its letter; `null` for anything else, and for a line from nowhere.
         */
        fun commands(path: String): List<Command>? {
            val words = path.split(" ")
            val found = mutableListOf<Command>()
            var hasPoint = false
            var at = 0
            while (at < words.size) {
                val letter = words[at].firstOrNull() ?: return null
                val count = counts[letter] ?: return null
                val texts = if (count == 0) emptyList() else listOf(words[at].drop(1)) + words.drop(at + 1).take(count - 1)
                if (texts.size != count || (count == 0 && words[at].length > 1)) return null
                val n = texts.map { text -> text.takeIf { it.all("-.0123456789"::contains) }?.toFloatOrNull() ?: return null }
                if (letter in "LQCZ" && !hasPoint) return null
                hasPoint = letter in "MLQCA"
                fun point(index: Int) = Point(n[index], n[index + 1])
                found += when (letter) {
                    'M' -> Command.Move(point(0))
                    'L' -> Command.Line(point(0))
                    'Q' -> Command.Quad(point(0), point(2))
                    'C' -> Command.Cubic(point(0), point(2), point(4))
                    'A' -> Command.Arc(point(0), n[2], n[3], n[4])
                    'O' -> Command.Oval(point(0), n[2], n[2], 0f)
                    'E' -> Command.Oval(point(0), n[2], n[3], n[4])
                    else -> Command.Close
                }
                at += maxOf(count, 1)
            }
            return found
        }
    }
}

internal object RailPassportStampEmblems {
    fun emblem(stampID: String): RailPassportStampEmblem? = byID[stampID]

    private fun fill(tone: Tone, path: String) = RailPassportStampEmblem.Layer(tone, null, path)

    private fun stroke(tone: Tone, width: Float, path: String) = RailPassportStampEmblem.Layer(tone, width, path)

    /** In the stamps' order. */
    val emblems: List<RailPassportStampEmblem> = listOf(
        RailPassportStampEmblem(
            "tw:city:north", RailPassportText("Gold River Line", "河口金線", "河口の金の線"),
            listOf(
                stroke(Tone.PRIMARY, 0.07f, "M0.08 0.58 L0.28 0.36 L0.42 0.50 L0.60 0.28 L0.92 0.58"),
                stroke(Tone.PRIMARY, 0.05f, "M0.06 0.70 L0.94 0.70"),
                stroke(Tone.GOLD_LINE, 0.1f, "M0.50 0.96 C0.30 0.86 0.70 0.80 0.50 0.70"),
            ),
        ),
        RailPassportStampEmblem(
            "tw:city:central", RailPassportText("Rice Ear Border", "稻穗花邊", "稲穂の縁飾り"),
            listOf(
                stroke(Tone.PRIMARY, 0.06f, "M0.30 0.92 Q0.42 0.55 0.70 0.18"),
                fill(Tone.GOLD_FILL, "E0.34 0.64 0.075 0.04 -55 E0.42 0.48 0.075 0.04 -55 E0.52 0.34 0.075 0.04 -55 E0.50 0.70 0.075 0.04 -55 E0.58 0.54 0.075 0.04 -55 E0.66 0.40 0.075 0.04 -55"),
                stroke(Tone.PRIMARY, 0.05f, "M0.10 0.86 Q0.30 0.80 0.50 0.86 Q0.70 0.92 0.90 0.86"),
            ),
        ),
        RailPassportStampEmblem(
            "tw:city:south", RailPassportText("Flame-Tree Sprig", "鳳凰花枝", "鳳凰木の花"),
            listOf(
                fill(Tone.RED, "O0.500 0.270 0.10 O0.643 0.374 0.10 O0.588 0.541 0.10 O0.412 0.541 0.10 O0.357 0.374 0.10"),
                fill(Tone.PRIMARY, "O0.50 0.42 0.05"),
                stroke(Tone.PRIMARY, 0.05f, "M0.50 0.52 Q0.46 0.66 0.56 0.74"),
                stroke(Tone.PRIMARY, 0.06f, "M0.08 0.84 Q0.22 0.76 0.36 0.84 Q0.50 0.92 0.64 0.84 Q0.78 0.76 0.92 0.84"),
            ),
        ),
        RailPassportStampEmblem(
            "tw:city:east", RailPassportText("Breaking Wave", "浪花一道", "波しぶき"),
            listOf(
                stroke(Tone.PRIMARY, 0.07f, "M0.08 0.30 L0.34 0.62 L0.50 0.48 L0.66 0.62 L0.92 0.30"),
                stroke(Tone.TEAL, 0.08f, "M0.08 0.84 Q0.30 0.70 0.52 0.84 Q0.62 0.90 0.70 0.80 Q0.76 0.70 0.66 0.66"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kansai:city:osaka", RailPassportText("River Lights", "河面燈影", "川面の灯り"),
            listOf(
                fill(Tone.PRIMARY, "M0.42 0.36 L0.58 0.36 L0.50 0.24 Z M0.36 0.46 L0.64 0.46 L0.60 0.36 L0.40 0.36 Z M0.30 0.56 L0.70 0.56 L0.64 0.46 L0.36 0.46 Z M0.34 0.56 L0.66 0.56 L0.66 0.66 L0.34 0.66 Z"),
                stroke(Tone.PRIMARY, 0.05f, "M0.06 0.76 L0.94 0.76"),
                stroke(Tone.GOLD_LINE, 0.05f, "M0.18 0.82 L0.18 0.90 M0.34 0.82 L0.34 0.92 M0.50 0.82 L0.50 0.90 M0.66 0.82 L0.66 0.92 M0.82 0.82 L0.82 0.90"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kansai:city:kyoto", RailPassportText("Red Maple Leaf", "紅楓一片", "紅葉ひとひら"),
            listOf(
                fill(Tone.RED, "M0.50 0.20 L0.56 0.38 L0.74 0.30 L0.66 0.48 L0.84 0.54 L0.64 0.60 L0.68 0.74 L0.52 0.66 L0.50 0.80 L0.48 0.66 L0.32 0.74 L0.36 0.60 L0.16 0.54 L0.34 0.48 L0.26 0.30 L0.44 0.38 Z"),
                stroke(Tone.PRIMARY, 0.05f, "M0.50 0.80 L0.50 0.92"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kansai:city:kobe", RailPassportText("Little Anchor", "港口小錨", "港の小さな錨"),
            listOf(
                fill(Tone.GOLD_FILL, "O0.50 0.22 0.07 M0.22 0.62 L0.14 0.72 L0.28 0.70 Z M0.78 0.62 L0.86 0.72 L0.72 0.70 Z"),
                stroke(Tone.PRIMARY, 0.07f, "O0.50 0.22 0.07 M0.50 0.29 L0.50 0.84 M0.34 0.38 L0.66 0.38 M0.22 0.62 Q0.26 0.84 0.50 0.84 Q0.74 0.84 0.78 0.62"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kyushu:city:fukuoka", RailPassportText("Paper Lantern", "紙燈籠", "紙の提灯"),
            listOf(
                fill(Tone.RED, "E0.50 0.52 0.20 0.24 0"),
                stroke(Tone.PRIMARY, 0.04f, "M0.32 0.42 Q0.50 0.46 0.68 0.42 M0.30 0.52 Q0.50 0.56 0.70 0.52 M0.32 0.62 Q0.50 0.66 0.68 0.62 M0.50 0.10 L0.50 0.24"),
                fill(Tone.PRIMARY, "M0.40 0.24 L0.60 0.24 L0.60 0.30 L0.40 0.30 Z M0.40 0.74 L0.60 0.74 L0.60 0.80 L0.40 0.80 Z"),
                stroke(Tone.PRIMARY, 0.05f, "M0.08 0.90 Q0.30 0.84 0.50 0.90 Q0.70 0.96 0.92 0.90"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kyushu:city:nagasaki", RailPassportText("Twin-Arch Bridge", "雙拱石橋", "二連アーチ石橋"),
            listOf(
                stroke(Tone.PRIMARY, 0.07f, "M0.08 0.44 L0.92 0.44 A0.32 0.62 0.16 180 360 A0.68 0.62 0.16 180 360"),
                stroke(Tone.PRIMARY, 0.05f, "M0.08 0.44 L0.08 0.62 L0.16 0.62 M0.48 0.62 L0.52 0.62 M0.84 0.62 L0.92 0.62 L0.92 0.44"),
                stroke(Tone.TEAL, 0.04f, "A0.32 0.62 0.16 0 180 A0.68 0.62 0.16 0 180"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kyushu:city:kagoshima", RailPassportText("Volcano Smoke", "火山噴煙", "噴煙ひとすじ"),
            listOf(
                fill(Tone.PRIMARY, "M0.12 0.86 L0.40 0.46 L0.60 0.46 L0.88 0.86 Z"),
                stroke(Tone.PRIMARY, 0.05f, "M0.06 0.92 L0.94 0.92"),
                stroke(Tone.ORANGE, 0.08f, "M0.50 0.44 C0.40 0.34 0.62 0.28 0.52 0.18 C0.46 0.12 0.58 0.08 0.64 0.10"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kyushu:city:beppu-oita", RailPassportText("Three Steam Plumes", "三道湯煙", "湯けむり三本"),
            listOf(
                stroke(Tone.PRIMARY, 0.07f, "E0.50 0.76 0.30 0.10 0"),
                stroke(Tone.RED, 0.07f, "M0.32 0.60 C0.24 0.50 0.40 0.42 0.32 0.30 M0.50 0.58 C0.42 0.46 0.58 0.38 0.50 0.24 M0.68 0.60 C0.60 0.50 0.76 0.42 0.68 0.30"),
            ),
        ),
        RailPassportStampEmblem(
            "jp-kyushu:city:kumamoto", RailPassportText("Curved Stone Wall", "弧形石垣", "反りの石垣"),
            listOf(
                fill(Tone.PRIMARY, "M0.12 0.90 Q0.34 0.84 0.38 0.40 L0.62 0.40 Q0.66 0.84 0.88 0.90 Z"),
                stroke(Tone.GOLD_FILL, 0.03f, "M0.24 0.80 L0.76 0.80 M0.32 0.68 L0.68 0.68 M0.36 0.56 L0.64 0.56"),
                fill(Tone.PRIMARY, "M0.40 0.40 L0.60 0.40 L0.56 0.30 L0.44 0.30 Z"),
            ),
        ),
        RailPassportStampEmblem(
            "hk:city:island-kowloon", RailPassportText("Red Sail", "一面紅帆", "赤い帆"),
            listOf(
                fill(Tone.RED, "M0.30 0.18 Q0.66 0.20 0.78 0.30 L0.70 0.78 L0.30 0.78 Z"),
                stroke(Tone.PRIMARY, 0.04f, "M0.30 0.32 L0.76 0.36 M0.30 0.46 L0.74 0.50 M0.30 0.60 L0.72 0.64"),
                stroke(Tone.PRIMARY, 0.06f, "M0.30 0.12 L0.30 0.84"),
                fill(Tone.PRIMARY, "M0.14 0.84 L0.86 0.84 L0.78 0.92 L0.22 0.92 Z"),
            ),
        ),
        RailPassportStampEmblem(
            "hk:city:nt-lantau", RailPassportText("Lotus Flower", "一朵蓮花", "蓮の花"),
            listOf(
                fill(Tone.RED, "M0.50 0.20 Q0.62 0.44 0.50 0.70 Q0.38 0.44 0.50 0.20 Z M0.50 0.70 Q0.22 0.62 0.20 0.36 Q0.42 0.42 0.50 0.70 Z M0.50 0.70 Q0.58 0.42 0.80 0.36 Q0.78 0.62 0.50 0.70 Z"),
                stroke(Tone.PRIMARY, 0.05f, "M0.12 0.80 Q0.50 0.70 0.88 0.80 M0.08 0.88 L0.92 0.88"),
            ),
        ),
        RailPassportStampEmblem(
            "fi-rovaniemi:city:rovaniemi", RailPassportText("Aurora Band", "北極光帶", "オーロラの帯"),
            listOf(
                stroke(Tone.GREEN, 0.08f, "M0.12 0.40 Q0.30 0.22 0.50 0.36 Q0.70 0.50 0.88 0.30"),
                stroke(Tone.GREEN, 0.05f, "M0.16 0.54 Q0.34 0.38 0.52 0.50 Q0.70 0.62 0.84 0.46"),
                fill(Tone.PRIMARY, "M0.30 0.86 L0.38 0.66 L0.46 0.86 Z M0.54 0.86 L0.64 0.60 L0.74 0.86 Z"),
                stroke(Tone.PRIMARY, 0.03f, "M0.10 0.90 L0.90 0.90"),
            ),
        ),
    )

    private val byID = emblems.associateBy { it.id }
}
