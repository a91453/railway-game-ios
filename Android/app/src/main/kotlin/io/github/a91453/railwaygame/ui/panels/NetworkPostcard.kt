package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.NetworkExtremes
import io.github.a91453.railwaygame.NetworkExtremesEngine
import io.github.a91453.railwaygame.PostcardGeographicPoster
import io.github.a91453.railwaygame.PostcardMapStyle
import io.github.a91453.railwaygame.PostcardNetwork
import io.github.a91453.railwaygame.PostcardPosterLayout
import io.github.a91453.railwaygame.PostcardPosterMap
import io.github.a91453.railwaygame.PostcardSchematicEngine
import io.github.a91453.railwaygame.PostcardSchematicPoster
import io.github.a91453.railwaygame.PostcardSchematicResult
import io.github.a91453.railwaygame.PostcardStrokeOutline
import io.github.a91453.railwaygame.ScreenFrame
import io.github.a91453.railwaygame.ScreenPoint
import io.github.a91453.railwaygame.clockwiseDegrees
import io.github.a91453.railwaygame.outline
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.contrastRatio
import java.text.BreakIterator
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Decision 2030: the network postcard, after iOS decision 215
// (`NetworkPostcard`, `PostcardView`): what it says is pure Kotlin,
// JVM-testable; the card only lays it out.
// `NetworkRecordsPanels.kt` shows it and shares its picture (decision 2034).
// Decision 2353: the card is iOS's 4:5 poster, with the network's route map
// (`PostcardSchematicPoster`) on it.
// Decision 2413: or, as on iOS, the lines where they really run
// (`PostcardGeographicPoster`, drawn by `PostcardGeographicMap.kt`).

/** What a postcard is written from. A figure that is none, or cannot be one, is left off the card. */
data class NetworkPostcardInput(
    /** As the player wrote it; the game's default where blank. */
    val companyName: String = "",
    /** The map's name in the player's language; none on the postmark where blank. */
    val mapName: String = "",
    /** The game's day as its clock shows it, the first being 1. */
    val day: Long = 0,
    val yesterdayRiders: Long = 0,
    val totalRiders: Long = 0,
    val trackMetres: Double = 0.0,
    /** Without the depots, as iOS counts them. */
    val stations: Long = 0,
    val trains: Long = 0,
    /** The lines to name, the first ones first. */
    val lines: List<Line> = emptyList(),
    /** Every line there is, where [lines] is only some of them. */
    val lineCount: Long = lines.size.toLong(),
    val extremes: NetworkExtremes? = null,
    /** The game's name in the player's language, which signs the card. */
    val gameName: String = "",
    /** The credit the names or a map on it need, or blank. */
    val credit: String = "",
) {
    /** [colorRgb] as `LineSummary` has it: below 0 for a line with none. */
    data class Line(val id: Long, val name: String, val code: String = "", val colorRgb: Int = -1)
}

/** What a postcard says, ready to lay out. */
data class NetworkPostcardModel(
    val language: AdvisorLanguage,
    /** The company's name. */
    val title: String,
    /** "Network Postcard". */
    val subtitle: String,
    /** `null` with neither a map nor a day to mark. */
    val postmark: Postmark?,
    /** In iOS's order, none of them 0. */
    val figures: List<Figure>,
    /** What to do first, on a network with nothing to show. */
    val emptyNote: String?,
    val badges: List<Badge>,
    /** How many lines there are, those with no badge too. */
    val lineTotal: Long,
    /** "Diagram" or "Map", the one on the card, for who cannot see it; `null` with no line to draw. */
    val mapLabel: String?,
    /** What the map says where there is no station to draw. */
    val emptyMapNote: String,
    /** "+4" for the lines without a badge; `null` when all have one. */
    val moreLines: String?,
    val highlightsTitle: String,
    /** The records worth a line here; empty with none. */
    val highlights: List<Highlight>,
    val credit: String,
    /** The game's name, small in the corner. */
    val signature: String,
    val shareLabel: String,
) {
    data class Postmark(val place: String?, val day: String?)

    /** [value] over [label] on the card, and both as one [sentence] where they are read or sent. */
    data class Figure(val value: String, val label: String, val sentence: String)

    /** One of [code] and [name] may be blank, never both; [colorRgb] is `null` for a line with none. */
    data class Badge(val code: String, val name: String, val colorRgb: Int?)

    data class Highlight(val title: String, val holder: String, val detail: String)

    /** One place in the poster's key: a line, or "+4" for those with none. */
    sealed interface LegendEntry {
        data class Line(val badge: Badge) : LegendEntry
        data class More(val text: String) : LegendEntry
    }

    /** How many places the key would take with room for all of it. */
    val legendCount: Int get() = badges.size + if (moreLines == null) 0 else 1

    /** The key in [slots] places: every line where they fit, else the first ones and how many more. */
    fun legendEntries(slots: Int): List<LegendEntry> {
        if (slots <= 0) return emptyList()
        if (lineTotal <= slots && badges.size.toLong() == lineTotal) return badges.map(LegendEntry::Line)
        val shown = badges.take(slots - 1)
        return shown.map(LegendEntry::Line) + LegendEntry.More("+${countText(lineTotal - shown.size)}")
    }

    /** The card in words for a screen reader. */
    val spokenText: String
        get() = (
            listOfNotNull(title, subtitle, postmark?.place, postmark?.day, mapLabel) + figures.map { it.sentence } +
                listOfNotNull(emptyNote) + badges.map { "${it.code} ${it.name}".trim() } + listOfNotNull(moreLines) +
                highlights.map(::sentence) + listOf(credit, signature).filter { it.isNotEmpty() }
            ).joinToString(language.pick(", ", "，", "、"))

    /** The card as plain text to send along with it: a few short lines, none of them blank. */
    fun shareCaption(): String = (
        listOf(
            "$title · $subtitle",
            listOfNotNull(postmark?.place, postmark?.day).joinToString(" · "),
            figures.joinToString(" · ") { it.sentence },
        ) + highlights.map(::sentence) + listOf(credit, signature)
        ).filter { it.isNotEmpty() }.joinToString("\n")

    private fun sentence(highlight: Highlight): String = language.pick(
        "${highlight.title}: ${highlight.holder} (${highlight.detail})",
        "${highlight.title}：${highlight.holder}（${highlight.detail}）",
        "${highlight.title}：${highlight.holder}（${highlight.detail}）",
    )

    companion object {
        /** iOS `NetworkPostcard.nameLimit`, in characters. */
        const val COMPANY_NAME_LIMIT = 16
        const val NAME_LIMIT = 24
        const val CODE_LIMIT = 6

        /** The badges on a card, "+N" being the last of them where not every line has one. */
        const val BADGE_LIMIT = 6
        const val HIGHLIGHT_LIMIT = 3

        /** A count past this is told as this and "+", so no figure outgrows its place. */
        const val COUNT_LIMIT = 999_999_999_999L

        /** Two and a half thousand years: a day past it is not one. */
        const val DAY_LIMIT = 999_999L

        /** What reads as 0.0 km is no length, nor is a million kilometres. */
        val LENGTH_METRES = 50.0..<1_000_000_000.0
    }
}

/** What the postcard of [input] with [mapStyle]'s map says in [language]. */
fun buildNetworkPostcardModel(
    input: NetworkPostcardInput,
    language: AdvisorLanguage,
    mapStyle: PostcardMapStyle = PostcardMapStyle.STANDARD,
): NetworkPostcardModel {
    val place = cleanName(input.mapName).ifEmpty { null }
    val day = input.day.takeIf { it in 1..NetworkPostcardModel.DAY_LIMIT }?.let { language.pick("Day $it", "第 $it 天", "${it}日目") }
    val badges = input.lines.mapNotNull(::badge)
    // At least the lines named, whatever the count says.
    val lineCount = maxOf(input.lineCount, badges.size.toLong())
    val shown = if (lineCount > NetworkPostcardModel.BADGE_LIMIT) badges.take(NetworkPostcardModel.BADGE_LIMIT - 1) else badges
    val figures = figures(input, lineCount, language)
    return NetworkPostcardModel(
        language = language,
        title = cleanName(input.companyName, NetworkPostcardModel.COMPANY_NAME_LIMIT, cutMark = "")
            .ifEmpty { language.pick("My Railway", "我的鐵道", "マイ鉄道") },
        subtitle = language.pick("Network Postcard", "路網明信片", "路線網ポストカード"),
        postmark = if (place == null && day == null) null else NetworkPostcardModel.Postmark(place, day),
        figures = figures,
        emptyNote = if (figures.isNotEmpty()) {
            null
        } else {
            language.pick(
                "Run your first passenger line to set your network's records.",
                "開通第一條載客路線，就會有路網紀錄。",
                "最初の旅客路線を開業すると、路線網の記録が表示されます。",
            )
        },
        badges = shown,
        lineTotal = lineCount,
        mapLabel = if (badges.isEmpty()) null else mapStyle.title(language),
        emptyMapNote = language.pick("Build a station and it appears here.", "蓋好車站，就會畫在這裡。", "駅を建てると、ここに描かれます。"),
        moreLines = (lineCount - shown.size).takeIf { it > 0 && shown.isNotEmpty() }?.let { "+${countText(it)}" },
        highlightsTitle = language.pick("Network Records", "路網之最", "路線網の記録"),
        highlights = input.extremes?.let { highlights(it, language) }.orEmpty(),
        credit = cleanName(input.credit, limit = Int.MAX_VALUE),
        // iOS `GameBrand.neutral`, the name of a build no other was put into.
        signature = cleanName(input.gameName).ifEmpty { language.pick("Railway Game", "鐵道遊戲", "鉄道ゲーム") },
        shareLabel = language.pick("Share Postcard", "分享明信片", "ポストカードを共有"),
    )
}

/** iOS's figures in its order, and the two it has not: every rider so far, after yesterday's, and the trains, last. */
private fun figures(input: NetworkPostcardInput, lineCount: Long, language: AdvisorLanguage): List<NetworkPostcardModel.Figure> {
    fun count(number: Long, say: (String) -> Pair<String, String>): NetworkPostcardModel.Figure? {
        if (number <= 0) return null
        val value = countText(number)
        val (label, sentence) = say(value)
        return NetworkPostcardModel.Figure(value, label, sentence)
    }
    return listOfNotNull(
        count(input.yesterdayRiders) {
            language.pick("riders yesterday", "昨日旅客", "昨日の利用者") to
                language.pick(if (input.yesterdayRiders == 1L) "1 rider yesterday" else "$it riders yesterday", "昨日旅客 $it 人次", "昨日の利用者 ${it}人")
        },
        count(input.totalRiders) {
            language.pick("riders in total", "累計旅客", "累計の利用者") to
                language.pick(if (input.totalRiders == 1L) "1 rider in total" else "$it riders in total", "累計旅客 $it 人次", "累計の利用者 ${it}人")
        },
        // NaN and the infinities are in no range. iOS writes "km" on the card in every language.
        input.trackMetres.takeIf { it in NetworkPostcardModel.LENGTH_METRES }?.let { metres ->
            val value = NetworkExtremesEngine.distanceText(metres.toLong(), AdvisorLanguage.ENGLISH)
            NetworkPostcardModel.Figure(
                value,
                language.pick("of track", "路網長度", "線路延長"),
                language.pick("$value of track", "路網長度 $value", "線路延長 $value"),
            )
        },
        count(input.stations) {
            val english = if (input.stations == 1L) "station" else "stations"
            language.pick(english, "座車站", "駅") to language.pick("$it $english", "$it 座車站", "${it}駅")
        },
        count(lineCount) {
            val english = if (lineCount == 1L) "line" else "lines"
            language.pick(english, "條路線", "路線") to language.pick("$it $english", "$it 條路線", "${it}路線")
        },
        count(input.trains) {
            val english = if (input.trains == 1L) "train" else "trains"
            language.pick(english, "列車", "列車") to language.pick("$it $english", "$it 列車", "列車${it}本")
        },
    )
}

/** A line's code (its number where it has none, as on the app's other badges) and name; `null` where neither can be read. */
private fun badge(line: NetworkPostcardInput.Line): NetworkPostcardModel.Badge? {
    val code = postcardLineCode(line.id, line.code)
    val name = cleanName(line.name)
    if (code.isEmpty() && name.isEmpty()) return null
    return NetworkPostcardModel.Badge(code, name, line.colorRgb.takeIf { it in 0..0xFFFFFF })
}

/** The code on a line's badge, in the key and on the map alike; blank for a line that can have none. */
internal fun postcardLineCode(id: Long, code: String): String = cleanName(code, NetworkPostcardModel.CODE_LIMIT, cutMark = "")
    .ifEmpty { "L$id".takeIf { id > 0 && it.length <= NetworkPostcardModel.CODE_LIMIT }.orEmpty() }

/** The records that make one line each, the first [NetworkPostcardModel.HIGHLIGHT_LIMIT] there are, in iOS decision 2011's words. */
private fun highlights(extremes: NetworkExtremes, language: AdvisorLanguage): List<NetworkPostcardModel.Highlight> {
    fun length(metres: Long) =
        metres.takeIf { it.toDouble() in NetworkPostcardModel.LENGTH_METRES }?.let { NetworkExtremesEngine.distanceText(it, language) }

    fun highlight(title: String, holders: List<String>, detail: String?): NetworkPostcardModel.Highlight? {
        val names = holders.map { cleanName(it) }
        if (detail == null || names.any { it.isEmpty() }) return null
        return NetworkPostcardModel.Highlight(title, names.joinToString(" ↔ "), detail)
    }
    return listOfNotNull(
        extremes.longestLine?.let {
            highlight(language.pick("Longest line", "最長的路線", "最長の路線"), listOf(it.name), length(it.figure))
        },
        extremes.span?.let { span ->
            highlight(
                language.pick("Farthest apart", "相距最遠的兩站", "最も離れた2駅"),
                listOf(span.from.name, span.to.name),
                length(span.metres)?.let { language.pick("$it in a straight line", "直線距離 $it", "直線距離 $it") },
            )
        },
        extremes.hub?.let { hub ->
            highlight(
                language.pick("Busiest interchange", "最多路線交會的車站", "最も多くの路線が集まる駅"),
                listOf(hub.station.name),
                hub.lines.takeIf { it >= 2 }?.let { language.pick("Change between $it lines", "可轉乘 $it 條路線", "${it}路線を乗り換え可能") },
            )
        },
        extremes.mostStations?.let { line ->
            highlight(
                language.pick("Line with the most stations", "車站最多的路線", "駅が最も多い路線"),
                listOf(line.name),
                line.figure.takeIf { it >= 2 }?.let(::countText)?.let { language.pick("$it stations", "$it 座車站", "${it}駅") },
            )
        },
    ).take(NetworkPostcardModel.HIGHLIGHT_LIMIT)
}

private fun countText(count: Long): String =
    if (count > NetworkPostcardModel.COUNT_LIMIT) AdvisorText.grouped(NetworkPostcardModel.COUNT_LIMIT) + "+" else AdvisorText.grouped(count)

/**
 * [name] on one line, without what does not show, no longer than [limit]
 * characters as a reader counts them; empty where nothing is left to read.
 */
private fun cleanName(name: String, limit: Int = NetworkPostcardModel.NAME_LIMIT, cutMark: String = "…"): String {
    val line = buildString {
        for (char in name) {
            when {
                char.isISOControl() || char.isWhitespace() -> if (isNotEmpty() && last() != ' ') append(' ')
                char != '\u200B' && char != '\uFEFF' -> append(char)
            }
        }
    }.trimEnd()
    if (line.length <= limit) return line
    val characters = BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(line) }
    val end = characters.next(limit)
    return if (end == BreakIterator.DONE || end == line.length) line else line.substring(0, end).trimEnd() + cutMark
}

/** The card's own paper and inks, a light card and a dark one as on iOS; every ink reads on both of its papers. */
@Immutable
internal data class PostcardPaper(
    val paper: Color,
    val inset: Color,
    val edge: Color,
    val ink: Color,
    val inkSoft: Color,
    val stamp: Color,
    /** Inside a station's mark on the map, edged in [ink]. */
    val marker: Color,
) {
    companion object {
        val Light = PostcardPaper(
            paper = Color(0xFFFAF2E0),
            inset = Color(0xFFF1E5CB),
            edge = Color(0xFFCDB88F),
            ink = Color(0xFF262C57),
            inkSoft = Color(0xFF5B4B3A),
            stamp = Color(0xFF9E2F24),
            marker = Color.White,
        )
        val Dark = PostcardPaper(
            paper = Color(0xFF2C261E),
            inset = Color(0xFF3A3227),
            edge = Color(0xFF7A684E),
            ink = Color(0xFFF7EBD3),
            inkSoft = Color(0xFFD6C4A4),
            stamp = Color(0xFFFFA08B),
            marker = Color(0xFF3A3227),
        )
    }
}

/**
 * The postcard, and under it the buttons it was given something to do for;
 * with neither, only the card, as a picture of it needs.
 *
 * Decision 2034: the card is light or [dark] whatever the panel round it is;
 * [face] is the card's alone, for its picture, and [controls] stand between it
 * and the buttons, as on iOS.
 *
 * Decision 2353: [poster] is the network's map, `null` while it is worked
 * out. What the 4:5 card has no room for stands under it.
 */
@Composable
fun NetworkPostcardCard(
    model: NetworkPostcardModel,
    modifier: Modifier = Modifier,
    onOpenExtremes: (() -> Unit)? = null,
    onShare: (() -> Unit)? = null,
    canShare: Boolean = true,
    dark: Boolean = AlongTheme.colors.isDark,
    face: Modifier = Modifier,
    poster: PostcardPosterMap? = null,
    controls: @Composable () -> Unit = {},
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        PostcardFace(model, poster, if (dark) PostcardPaper.Dark else PostcardPaper.Light, face)
        PostcardDetails(model, isMapEmpty = poster?.isEmpty == true)
        controls()
        if (onShare != null) {
            AlongActionButton(text = model.shareLabel, modifier = Modifier.fillMaxWidth(), enabled = canShare, onClick = onShare)
        }
        if (onOpenExtremes != null) {
            AlongActionButton(
                text = model.highlightsTitle,
                modifier = Modifier.fillMaxWidth(),
                style = CtaStyle.SECONDARY,
                onClick = onOpenExtremes,
            )
        }
    }
}

/** The 4:5 card, one drawing in points of [PostcardPosterLayout]: the same picture on every device and at every text size. */
@Composable
private fun PostcardFace(model: NetworkPostcardModel, poster: PostcardPosterMap?, paper: PostcardPaper, modifier: Modifier) {
    val measurer = rememberTextMeasurer(cacheSize = TEXTS_MEASURED)
    Canvas(
        // Read out as one, as on iOS: it is a picture of the network.
        modifier = modifier
            .widthIn(max = 480.dp)
            .fillMaxWidth()
            .aspectRatio((PostcardPosterLayout.WIDTH / PostcardPosterLayout.HEIGHT).toFloat())
            .clearAndSetSemantics {
                contentDescription = model.spokenText
                heading()
            },
    ) {
        PosterPen(this, measurer, paper).card(model, poster)
    }
}

/** The names of a large network, and the card's own words. */
private const val TEXTS_MEASURED = 160

/** The navy a code is written in on a pale line, as iOS. */
private val BadgeNavy = Color(0xFF262C57)

private fun rgbColor(rgb: Int) = Color(0xFF000000.toInt() or rgb)

/** Draws the poster: every measure is in its points, [unit] pixels each. */
private class PosterPen(private val scope: DrawScope, private val measurer: TextMeasurer, private val paper: PostcardPaper) {
    private val unit = scope.size.width / PostcardPosterLayout.WIDTH.toFloat()

    fun card(model: NetworkPostcardModel, poster: PostcardPosterMap?) {
        val layout = PostcardPosterLayout
        val parts = layout.parts(poster?.shape ?: PostcardSchematicResult.Shape.WIDE, model.legendCount, model.figures.size, poster?.aspect ?: 1.0)
        val whole = ScreenFrame(0.0, 0.0, layout.WIDTH, layout.HEIGHT)
        box(whole, layout.CORNER_RADIUS, paper.paper)
        box(whole, layout.CORNER_RADIUS, paper.edge, edge = 2.0)
        text(model.title, layout.title, 30.0, paper.ink, FontWeight.ExtraBold, least = 0.4f)
        text(model.subtitle, layout.subtitle, 10.0, paper.inkSoft, FontWeight.Medium)
        model.postmark?.let(::postmark)

        box(parts.map, layout.MAP_CORNER_RADIUS, paper.paper)
        when {
            poster == null -> Unit
            poster.isEmpty -> note(model.emptyNote ?: model.emptyMapNote, parts.map)
            poster is PostcardSchematicPoster -> map(poster.drawing, parts.map)
            poster is PostcardGeographicPoster -> scope.drawPostcardGeography(poster, parts.map, unit, dark = paper == PostcardPaper.Dark) { label, frame, ink ->
                val size = poster.network?.density?.labelSize ?: PostcardNetwork.LABEL_SIZE
                text(label.name, frame, size, ink, if (label.isHub) FontWeight.Bold else FontWeight.SemiBold, side = 0.5f, least = 0f)
            }
        }
        box(parts.map, layout.MAP_CORNER_RADIUS, paper.edge, edge = 1.7)

        for ((frame, entry) in parts.legend.zip(model.legendEntries(parts.legend.size))) legend(entry, frame)
        for ((frame, figure) in parts.figures.zip(model.figures)) {
            box(frame, 8.0, paper.inset)
            val middle = frame.y + frame.height / 2
            // A figure is made smaller to fit, never cut short: with its end missing it is another figure.
            text(figure.value, ScreenFrame(frame.x + 10, middle - 18, frame.width - 20, 23.0), 19.0, paper.ink, FontWeight.ExtraBold, least = 0f)
            text(figure.label, ScreenFrame(frame.x + 10, middle + 6, frame.width - 20, 11.0), 8.0, paper.inkSoft, FontWeight.Medium)
        }
        // A credit is owed whole.
        text(model.credit, layout.credit, 6.5, paper.inkSoft, least = 0f)
        text(model.signature, layout.signature, 10.0, paper.stamp, FontWeight.ExtraBold, side = 1f)
    }

    /** Two rings round the map's name and the day. */
    private fun postmark(postmark: NetworkPostcardModel.Postmark) {
        val frame = PostcardPosterLayout.postmark
        box(frame, frame.height / 2, paper.stamp, edge = 2.0)
        val inner = ScreenFrame(frame.x + 4, frame.y + 4, frame.width - 8, frame.height - 8)
        box(inner, inner.height / 2, paper.stamp, edge = 1.0)
        val rows = listOfNotNull(postmark.place?.let { it to 13.0 }, postmark.day?.let { it to 9.0 })
        val height = rows.sumOf { it.second + 4 }
        var y = frame.y + (frame.height - height) / 2
        for ((words, size) in rows) {
            text(words, ScreenFrame(frame.x + 14, y, frame.width - 28, size + 4), size, paper.stamp, FontWeight.Bold, side = 0.5f)
            y += size + 4
        }
    }

    private fun legend(entry: NetworkPostcardModel.LegendEntry, frame: ScreenFrame) {
        val left = frame.x + 4
        val right = frame.x + frame.width - 4
        when (entry) {
            is NetworkPostcardModel.LegendEntry.More -> {
                // Decision 2610: a chip, as the figures stand on.
                val width = min(PostcardSchematicEngine.plateSize(entry.text, 9.0).first + 6, right - left)
                val chip = ScreenFrame(left, frame.y + (frame.height - 14) / 2, width, 14.0)
                box(chip, 7.0, paper.inset)
                box(chip, 7.0, paper.edge, edge = 0.5)
                text(entry.text, ScreenFrame(left + 2, chip.y, width - 4, chip.height), 9.0, paper.ink, FontWeight.Bold, side = 0.5f, least = 0f)
            }
            is NetworkPostcardModel.LegendEntry.Line -> {
                var start = left
                if (entry.badge.code.isNotEmpty()) {
                    val fill = entry.badge.colorRgb
                    val width = max(14.0, PostcardSchematicEngine.plateSize(entry.badge.code, 9.0).first + 2)
                    lineBadge(entry.badge.code, ScreenFrame(left, frame.y + (frame.height - 14) / 2, width, 14.0), 9.0, fill)
                    start += width + 5
                }
                if (right > start) text(entry.badge.name, ScreenFrame(start, frame.y, right - start, frame.height), 9.5, paper.ink, FontWeight.SemiBold)
            }
        }
    }

    private fun lineBadge(code: String, frame: ScreenFrame, size: Double, rgb: Int?) {
        val fill = rgb?.let(::rgbColor) ?: paper.inkSoft
        box(frame, 2.5, fill)
        if (isFaint(fill)) box(frame, 2.5, paper.ink, edge = 2 * PostcardSchematicPoster.FAINT_EDGE)
        val ink = if (rgb == null) paper.paper else if (PostcardSchematicEngine.wantsDarkMark(rgb)) BadgeNavy else Color.White
        text(code, ScreenFrame(frame.x + 1, frame.y, frame.width - 2, frame.height), size, ink, FontWeight.ExtraBold, side = 0.5f, least = 0f)
    }

    /** Under 3:1 on the paper (WCAG 1.4.11): it is given an edge in ink. */
    private fun isFaint(line: Color) = contrastRatio(line, paper.paper) < 3

    /** What a map with nothing on it says, over as many rows as it takes. */
    private fun note(words: String, frame: ScreenFrame) = with(scope) {
        val room = ((frame.width - 40) * unit).roundToInt().coerceAtLeast(1)
        val measured = measurer.measure(
            words,
            TextStyle(color = paper.inkSoft, fontSize = (12f * unit).toSp(), fontWeight = FontWeight.Medium, textAlign = TextAlign.Center),
            constraints = Constraints(maxWidth = room),
        )
        val middle = Offset(((frame.x + frame.width / 2) * unit).toFloat(), ((frame.y + frame.height / 2) * unit).toFloat())
        drawText(measured, topLeft = middle - Offset(measured.size.width / 2f, measured.size.height / 2f))
    }

    /** The network as an official route map, its place's corner at [frame]'s. */
    private fun map(drawing: PostcardSchematicResult, frame: ScreenFrame) {
        with(scope) {
            withTransform({
                scale(unit, unit, pivot = Offset.Zero)
                translate(frame.x.toFloat(), frame.y.toFloat())
            }) {
                val strokes = drawing.strokes.map { Triple(it.outline().toPath(it.isClosed), it.width.toFloat(), rgbColor(it.rgb)) }
                // Every edge under every line, so no edge crosses a line beside it.
                for ((path, width, color) in strokes) {
                    if (isFaint(color)) drawPath(path, paper.ink, style = round(width + 2 * PostcardSchematicPoster.FAINT_EDGE.toFloat()))
                }
                for ((path, width, color) in strokes) drawPath(path, color, style = round(width))
                for (label in drawing.labels) {
                    val leader = label.leader ?: continue
                    drawLine(paper.ink, leader.first().offset(), leader.last().offset(), strokeWidth = 0.8f)
                }
                // Decision 2610: the interchanges and ends over all the others.
                for (dot in drawing.dots.sortedBy { it.isHub }) {
                    val radius = if (dot.isHub) drawing.density.hubDotRadius else drawing.density.plainDotRadius
                    val edge = if (dot.isHub) drawing.density.hubDotEdge else drawing.density.plainDotEdge
                    // The edge half inside and half outside the radius: the room the names were kept out of.
                    for ((color, width) in listOf(paper.ink to 2 * radius + edge, paper.marker to 2 * radius - edge)) {
                        if (dot.from == dot.to) {
                            drawCircle(color, (width / 2).toFloat(), dot.center.offset())
                        } else {
                            drawLine(color, dot.from.offset(), dot.to.offset(), strokeWidth = width.toFloat(), cap = StrokeCap.Round)
                        }
                    }
                }
            }
        }
        for (badge in drawing.badges) lineBadge(badge.code, badge.frame.within(frame), drawing.density.badgeSize, badge.rgb)
        for (label in drawing.labels) {
            halo(label, frame)
            val weight = if (label.isHub) FontWeight.Bold else FontWeight.SemiBold
            text(label.name, label.frame.within(frame), drawing.labelSize, paper.ink, weight, side = 0.5f, least = 0f, clockwise = label.clockwiseDegrees)
        }
    }

    /** The paper under a name, so no leader or dot beside it runs into its letters. */
    private fun halo(label: PostcardSchematicResult.Label, frame: ScreenFrame) {
        val inset = PostcardSchematicPoster.HALO_INSET
        val place = label.frame.within(frame)
        val plate = ScreenFrame(place.x + inset, place.y + inset, place.width - 2 * inset, place.height - 2 * inset)
        val middle = Offset(((place.x + place.width / 2) * unit).toFloat(), ((place.y + place.height / 2) * unit).toFloat())
        scope.withTransform({ rotate(label.clockwiseDegrees, middle) }) {
            drawRoundRect(
                color = paper.paper.copy(alpha = PostcardSchematicPoster.HALO_OPACITY.toFloat()),
                topLeft = Offset((plate.x * unit).toFloat(), (plate.y * unit).toFloat()),
                size = Size((plate.width * unit).toFloat(), (plate.height * unit).toFloat()),
                cornerRadius = CornerRadius(3 * unit),
            )
        }
    }

    private fun round(width: Float) = Stroke(width = width, cap = StrokeCap.Round, join = StrokeJoin.Round)

    private fun ScreenPoint.offset() = Offset(x.toFloat(), y.toFloat())

    private fun ScreenFrame.within(place: ScreenFrame) = copy(x = place.x + x, y = place.y + y)

    private fun PostcardStrokeOutline.toPath(isClosed: Boolean) = Path().also { path ->
        path.moveTo(start.x.toFloat(), start.y.toFloat())
        for (step in steps) {
            when (step) {
                is PostcardStrokeOutline.Step.Line -> path.lineTo(step.end.x.toFloat(), step.end.y.toFloat())
                is PostcardStrokeOutline.Step.Curve -> path.cubicTo(
                    step.control.x.toFloat(), step.control.y.toFloat(), step.otherControl.x.toFloat(), step.otherControl.y.toFloat(),
                    step.end.x.toFloat(), step.end.y.toFloat(),
                )
            }
        }
        if (isClosed) path.close()
    }

    /** A box filled with [color], or with [edge] points of it just inside. */
    private fun box(frame: ScreenFrame, corner: Double, color: Color, edge: Double? = null) = with(scope) {
        val inset = (edge ?: 0.0) / 2
        val radius = ((corner - inset) * unit).toFloat()
        drawRoundRect(
            color = color,
            topLeft = Offset(((frame.x + inset) * unit).toFloat(), ((frame.y + inset) * unit).toFloat()),
            size = Size(((frame.width - 2 * inset) * unit).toFloat(), ((frame.height - 2 * inset) * unit).toFloat()),
            cornerRadius = CornerRadius(radius, radius),
            style = if (edge == null) Fill else Stroke((edge * unit).toFloat()),
        )
    }

    /**
     * One row of [words] in [frame], [side] of the way across it (0 at its
     * start, 1 at its end), turned [clockwise] about that place. Too wide, it is
     * made smaller, down to [least] of its size, and only then cut.
     */
    private fun text(
        words: String, frame: ScreenFrame, size: Double, color: Color, weight: FontWeight = FontWeight.Normal,
        side: Float = 0f, least: Float = 0.6f, clockwise: Float = 0f,
    ) {
        if (words.isBlank() || frame.width <= 0) return
        with(scope) {
            val style = TextStyle(color = color, fontSize = (size.toFloat() * unit).toSp(), fontWeight = weight)
            val room = (frame.width * unit).toFloat()
            var measured = measurer.measure(words, style, softWrap = false, maxLines = 1)
            if (measured.size.width * least > room) {
                measured = measurer.measure(
                    words, style, overflow = TextOverflow.Ellipsis, softWrap = false, maxLines = 1,
                    constraints = Constraints(maxWidth = (room / least).toInt().coerceAtLeast(1)),
                )
            }
            val smaller = if (measured.size.width > room) room / measured.size.width else 1f
            withTransform({
                translate(((frame.x + frame.width * side) * unit).toFloat(), ((frame.y + frame.height / 2) * unit).toFloat())
                rotate(clockwise, pivot = Offset.Zero)
                scale(smaller, smaller, pivot = Offset.Zero)
            }) {
                drawText(measured, topLeft = Offset(-measured.size.width * side, -measured.size.height / 2f))
            }
        }
    }
}

/** What the card has no room for, in the panel's own look; the card's words read it out already. */
@Composable
private fun PostcardDetails(model: NetworkPostcardModel, isMapEmpty: Boolean) {
    val c = AlongTheme.colors
    val type = AlongTheme.typography
    val figures = model.figures.drop(PostcardPosterLayout.FIGURE_LIMIT)
    val note = model.emptyNote.takeUnless { isMapEmpty }
    if (note == null && figures.isEmpty() && model.highlights.isEmpty()) return
    Column(modifier = Modifier.fillMaxWidth().clearAndSetSemantics {}, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        note?.let { Text(text = it, color = c.textSecondary, style = type.bodyCompact) }
        if (figures.isNotEmpty()) Text(text = figures.joinToString(" · ") { it.sentence }, color = c.textSecondary, style = type.bodyCompact)
        if (model.highlights.isNotEmpty()) Text(text = model.highlightsTitle, color = c.textPrimary, style = type.cardTitle)
        for (highlight in model.highlights) {
            Column {
                Text(text = highlight.title, color = c.textSecondary, style = type.chipLabel)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(text = highlight.holder, color = c.textPrimary, style = type.metricValue)
                    Text(text = highlight.detail, color = c.textSecondary, style = type.bodyCompact)
                }
            }
        }
    }
}
