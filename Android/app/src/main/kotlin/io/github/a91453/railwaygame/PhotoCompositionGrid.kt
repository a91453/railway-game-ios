package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage

/**
 * Decision 2333: the photo mode's composition lines, over the 3D map and never in a picture: none, the
 * thirds, or the thirds with a cross at the centre. iOS's `Sources/GamePresentation/PhotoCompositionGrid.swift`,
 * figure for figure; `PhotoCompositionGridTest` reads that file.
 */
internal enum class PhotoCompositionGrid(val rawValue: String) {
    OFF("off"),
    THIRDS("thirds"),
    THIRDS_AND_CROSS("thirdsAndCross"),
    ;

    /** What a tap on the button gives: each in turn, then none again. */
    val next: PhotoCompositionGrid
        get() = when (this) {
            OFF -> THIRDS
            THIRDS -> THIRDS_AND_CROSS
            THIRDS_AND_CROSS -> OFF
        }

    /** What is shown now. */
    fun title(language: DisplayLanguage): String = when (this) {
        OFF -> language.pick("Off", "關閉", "オフ")
        THIRDS -> language.pick("Thirds", "九宮格", "三分割")
        THIRDS_AND_CROSS -> language.pick("Thirds and Center Cross", "九宮格與中心十字", "三分割と中央の十字")
    }

    /** A straight line, as shares of the picture's width and height from its upper left corner. */
    data class Line(val x1: Double, val y1: Double, val x2: Double, val y2: Double)

    /**
     * The lines over a picture [width] by [height] (dp or pixels: only their proportion counts); none
     * where there is no picture.
     */
    fun lines(width: Double, height: Double): List<Line> {
        if (this == OFF || !(width > 0 && height > 0 && width.isFinite() && height.isFinite())) return emptyList()
        if (this == THIRDS) return THIRD_LINES
        val reach = CROSS_REACH * minOf(width, height)
        val x = reach / width
        val y = reach / height
        return THIRD_LINES + listOf(Line(0.5 - x, 0.5, 0.5 + x, 0.5), Line(0.5, 0.5 - y, 0.5, 0.5 + y))
    }

    /**
     * One pass over all the lines, as one path, so nothing doubles where they cross. [rgb] (`0xRRGGBB`)
     * is the same in the light and the dark theme: it lies on the picture, not on a panel. [width] in dp.
     */
    data class Stroke(val rgb: Int, val opacity: Double, val width: Double)

    companion object {
        /** The button's name. */
        fun name(language: DisplayLanguage): String = language.pick("Composition Grid", "構圖格線", "構図グリッド")

        /** What the button does, for TalkBack. */
        fun hint(language: DisplayLanguage): String = language.pick(
            "Changes the lines that help you frame the picture. They are never in the photo.",
            "切換幫你構圖的線條。線條不會出現在照片裡。",
            "構図を決めるための線を切り替えます。線は写真に写りません。",
        )

        /** The upright thirds, then the level ones, from edge to edge. */
        val THIRD_LINES = listOf(
            Line(1.0 / 3, 0.0, 1.0 / 3, 1.0),
            Line(2.0 / 3, 0.0, 2.0 / 3, 1.0),
            Line(0.0, 1.0 / 3, 1.0, 1.0 / 3),
            Line(0.0, 2.0 / 3, 1.0, 2.0 / 3),
        )

        /** How far the cross reaches from the centre, as a share of the picture's shorter side: its arms are as long either way. */
        const val CROSS_REACH = 0.035

        /** In the order drawn: a soft navy edge, then a white hairline. The one or the other stands out from any sky. */
        val STROKES = listOf(
            Stroke(rgb = 0x262C57, opacity = 0.2, width = 4.5),
            Stroke(rgb = 0x262C57, opacity = 0.45, width = 2.5),
            Stroke(rgb = 0xFFFFFF, opacity = 0.75, width = 1.0),
        )
    }
}
