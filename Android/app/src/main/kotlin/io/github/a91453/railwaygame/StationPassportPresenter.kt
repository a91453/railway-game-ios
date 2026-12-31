package io.github.a91453.railwaygame

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Decision 2507: what the station stamps' page says, in the three languages: the rank, each region's
 * share and badge, the stamps with their levels, and the stations nearest their next one. All the
 * arithmetic is [StationPassportJournalEngine]'s (iOS's decision 2066); here it is only worded.
 * [stations] are the real stations of the map in play, empty while they are not known.
 */
internal class StationPassportPresenter(
    records: StationStampRecords,
    stations: List<StationStampRecord>,
    private val home: StationPassportRegion?,
    private val language: AdvisorLanguage,
) {
    data class Rank(
        val title: String,
        val points: String,
        /** How far from this rank to the next, 0 to 1. */
        val share: Float,
        val next: String,
        /** `車站紀念章 12 / 1,104`. */
        val stamps: String,
    )

    data class Region(
        val id: StationPassportRegion,
        val title: String,
        val collected: Int,
        val total: Int,
        /** `12 / 499 · 2%`. */
        val figure: String,
        val share: Float,
        /** The badge it has; `null` before the first. */
        val badge: String?,
        val next: String,
        val isComplete: Boolean,
    )

    data class Stamp(
        val id: String,
        val region: StationPassportRegion,
        val name: String,
        val frame: StationPassportFrame,
        val level: StationPassportLevel,
        val levelTitle: String,
        /** `No. 0123 · 2026.12.31`. */
        val detail: String,
        /** `停靠 12 次 · 旅客 3,456 人`; `null` before any is counted. */
        val counts: String?,
        val share: Float,
        val next: String,
        /** The row in one reading for TalkBack. */
        val read: String,
    )

    /** A station not at gold yet, and what is still to do there. */
    data class Suggestion(val id: String, val name: String, val state: String, val next: String, val share: Float)

    private val journal: StationPassportJournal
    val rank: Rank
    val regions: List<Region>

    /** The newest first. */
    val stamps: List<Stamp>

    /** Those of the map in play nearest their next level; empty on a made-up map. */
    val suggestions: List<Suggestion>

    init {
        val held = records.stamps.groupBy { it.region }
        val inputs = ArrayList<StationPassportInput>()
        for (region in StationPassportRegion.entries) {
            val collected = held[region].orEmpty()
            collected.mapTo(inputs) { StationPassportInput(it.key, region, it.kind, it.stops, it.passengers, isStamped = true) }
            val keys = collected.mapTo(HashSet()) { it.key }
            // The stations still to collect: the real ones where they are known, else only as many as there are.
            val known = stations.filter { it.region == region && it.key !in keys }.take(maxOf(0, total(region) - keys.size))
            known.mapTo(inputs) { StationPassportInput(it.key, region, it.kind) }
            repeat(total(region) - keys.size - known.size) { inputs += StationPassportInput("$UNKNOWN$it", region) }
        }
        journal = StationPassportJournalEngine.journal(inputs)
        val byPlace = (stations + records.stamps).associateBy { it.place }
        val drawn = journal.stamps.associateBy { it.region to it.id }
        rank = rank()
        regions = journal.regions.map(::region)
        stamps = records.stamps.asReversed().sortedByDescending { it.earnedAtEpochSec }.mapNotNull { record -> drawn[record.place]?.let { stamp(record, it) } }
        // A page of those no name is known of would say nothing: they are left out by their place.
        suggestions = if (home == null) emptyList() else {
            StationPassportJournalEngine.recommendations(journal, home, Int.MAX_VALUE)
                .mapNotNull { next -> byPlace[next.region to next.id]?.let { suggestion(it, next) } }
                .take(StationPassportJournalSpec.DEFAULT_RECOMMENDATIONS)
        }
    }

    private fun rank(): Rank {
        val rank = journal.rank
        val next = rank.next
        val top = StationPassportRank.LEGEND.requiredPoints
        return Rank(
            title = title(rank, language),
            points = language.pick("${journal.points}/$top badge points", "徽章點數 ${journal.points}/$top", "バッジポイント ${journal.points}/$top"),
            share = if (next == null) 1f else (journal.points - rank.requiredPoints).toFloat() / (next.requiredPoints - rank.requiredPoints),
            next = if (next == null) {
                language.pick("The highest rank", "已是最高頭銜", "最高の称号です")
            } else {
                val left = journal.pointsToNextRank
                val name = title(next, language)
                language.pick("$left more for $name", "再 $left 點升上「$name」", "あと${left}ポイントで「$name」")
            },
            stamps = language.pick("Station stamps", "車站紀念章", "駅スタンプ") + " ${number(journal.counts.collected)} / ${number(journal.counts.total)}",
        )
    }

    private fun region(progress: StationPassportRegionProgress): Region {
        val percent = progress.collectedPermille / 10
        val left = progress.stationsToNextBadge
        val next = progress.badge.next
        return Region(
            id = progress.region,
            title = RailPassportPresenter.title(progress.region, language),
            collected = progress.counts.collected,
            total = progress.counts.total,
            figure = "${number(progress.counts.collected)} / ${number(progress.counts.total)} · $percent%",
            share = progress.collectedPermille / 1_000f,
            badge = badge(progress.badge, language),
            next = if (next == null) {
                language.pick("Every station collected", "全部集滿", "すべて収集しました")
            } else {
                val name = badge(next, language)
                language.pick("${english(left.toLong(), "more station")} for the $name", "再 $left 站拿到 $name", "あと${left}駅で$name")
            },
            isComplete = next == null,
        )
    }

    private fun stamp(record: StationStampRecord, stamp: StationPassportStamp): Stamp {
        val name = record.name(language)
        val level = title(stamp.level, language)
        val detail = "No. ${stamp.design.serialText} · ${date(record.earnedAtEpochSec)}"
        val counts = if (stamp.stops == 0L && stamp.passengers == 0L) null else language.pick(
            "${english(stamp.stops, "stop")} · ${english(stamp.passengers, "passenger")}",
            "停靠 ${number(stamp.stops)} 次 · 旅客 ${number(stamp.passengers)} 人",
            "停車 ${number(stamp.stops)}回 · 乗客 ${number(stamp.passengers)}人",
        )
        val next = next(stamp)
        val region = RailPassportPresenter.title(record.region, language)
        return Stamp(
            id = "${record.region.rawValue}/${record.key}", region = record.region, name = name, frame = stamp.design.frame,
            level = stamp.level, levelTitle = level, detail = detail, counts = counts, share = stamp.progressPermille / 1_000f, next = next,
            read = listOfNotNull(name, region, level, detail, counts, next).joinToString("\n"),
        )
    }

    private fun suggestion(record: StationStampRecord, stamp: StationPassportStamp) = Suggestion(
        id = "${record.region.rawValue}/${record.key}", name = record.name(language), state = title(stamp.level, language), next = next(stamp),
        share = stamp.progressPermille / 1_000f,
    )

    /** What the next level takes. */
    private fun next(stamp: StationPassportStamp): String {
        val level = stamp.level.next ?: return language.pick("The highest level", "已是最高等級", "最高ランクです")
        if (level == StationPassportLevel.INK) {
            return language.pick("Stop a train with passengers here", "讓列車載客停靠這一站", "乗客を運ぶ列車をこの駅に停めよう")
        }
        val name = title(level, language)
        val stops = number(stamp.stopsToNext)
        val people = stamp.passengersToNext?.let(::number)
        val more = english(stamp.stopsToNext, "more stop")
        return if (people != null) language.pick(
            "$more or ${english(stamp.passengersToNext, "more passenger")} for $name",
            "再停靠 $stops 次或載客 $people 人升上$name",
            "あと停車${stops}回か乗客${people}人で$name",
        ) else language.pick("$more for $name", "再停靠 $stops 次升上$name", "あと停車${stops}回で$name")
    }

    private fun number(value: Int) = number(value.toLong())
    private fun number(value: Long) = String.format(Locale.ROOT, "%,d", value)
    private fun english(count: Long, thing: String) = "${number(count)} $thing${if (count == 1L) "" else "s"}"

    companion object {
        /** No station's key begins with it. */
        private const val UNKNOWN = "\u0000"
        private val dates = DateTimeFormatter.ofPattern("yyyy.MM.dd", Locale.ROOT).withZone(ZoneId.of("Asia/Taipei"))

        /** How many stations with a stamp each region has: what its railways' files list, a name once. The tests count them. */
        fun total(region: StationPassportRegion): Int = when (region) {
            StationPassportRegion.TAIWAN -> 499
            StationPassportRegion.HONG_KONG -> 97
            StationPassportRegion.KYUSHU_YAMAGUCHI -> 232
            StationPassportRegion.KANSAI -> 272
            StationPassportRegion.ROVANIEMI -> 4
        }

        /** The region of a map GameCore calls [regionId]; `null` for a made-up one. */
        fun home(regionId: String?): StationPassportRegion? =
            if (DistrictJournalPresenter.homeRegion(regionId) == null) null else RailPassportPresenter.homeRegion(regionId)

        fun title(rank: StationPassportRank, language: AdvisorLanguage): String = language.pick(rank.titleEN, rank.titleZH, rank.titleJA)

        fun title(level: StationPassportLevel, language: AdvisorLanguage): String = when (level) {
            StationPassportLevel.UNCOLLECTED -> language.pick("Not collected", "未收集", "未獲得")
            StationPassportLevel.INK -> language.pick("Ink", "墨印", "インク")
            StationPassportLevel.BRONZE -> language.pick("Bronze", "銅章", "ブロンズ")
            StationPassportLevel.SILVER -> language.pick("Silver", "銀章", "シルバー")
            StationPassportLevel.GOLD -> language.pick("Gold", "金章", "ゴールド")
        }

        /** `null` for [StationPassportBadge.LOCKED]. */
        fun badge(badge: StationPassportBadge, language: AdvisorLanguage): String? {
            if (badge == StationPassportBadge.LOCKED) return null
            val percent = badge.requiredPermille / 10
            return language.pick("$percent% badge", "$percent% 徽章", "$percent%バッジ")
        }

        private fun date(epochSec: Long): String = dates.format(Instant.ofEpochSecond(epochSec))

        /** What was collected last; `null` for nothing. */
        fun news(stamps: List<StationStampRecord>, language: AdvisorLanguage): String? {
            val name = stamps.firstOrNull()?.name(language) ?: return null
            val more = stamps.size - 1
            return if (more == 0) language.pick("Station stamp collected: $name", "收集到紀念章：$name", "駅スタンプを獲得：$name")
            else language.pick("Station stamps collected: $name and $more more", "收集到紀念章：${name}等 ${more + 1} 站", "駅スタンプを獲得：${name}ほか${more}駅")
        }
    }
}

/** Decision 2507: the exploration missions as their page says them ([StationMissions]). */
internal class StationMissionPresenter(
    world: ExplorationBountyWorldSnapshot?,
    records: StationStampRecords,
    language: AdvisorLanguage,
) {
    data class Stop(val name: String, val isReached: Boolean)

    data class Mission(
        val id: String,
        val region: String,
        val title: String,
        val description: String,
        val isCompleted: Boolean,
        /** `3/4`. */
        val figure: String,
        val share: Float,
        val hint: String,
        val stops: List<Stop>,
        /** The card in one reading for TalkBack. */
        val read: String,
    )

    /** Those of the map in play and of every map; then the other regions'. */
    val featured: List<Mission>
    val others: List<Mission>
    val completed: Int
    val total: Int

    init {
        val progress = StationMissions.progress(world, records)
        val stamps = records.stamps.map { ExplorationBountyStamp(it.key, it.chinese, it.english, it.system) }
        val parts = ExplorationBounty.partition(progress, world, stamps)
        fun mission(each: ExplorationBountyProgress): Mission {
            val stops = (each.mission.requirement as? ExplorationBountyRequirement.Stations)?.stops.orEmpty()
                .map { Stop(it.name(language), it.key in each.matchedStopKeys) }
            val hint = each.nextHint(language)
            val region = each.mission.region.title(language)
            val state = if (each.isCompleted) ExplorationBounty.completedLabel(language) else each.counterText
            return Mission(
                each.id, region, each.mission.title(language), each.mission.description(language), each.isCompleted,
                each.counterText, each.fraction.toFloat(), hint, stops,
                listOf(each.mission.title(language), region, state, each.mission.description(language), hint).joinToString("\n"),
            )
        }
        featured = parts.featured.map(::mission)
        others = parts.otherRegions.map(::mission)
        completed = progress.count { it.isCompleted }
        total = progress.size
    }
}
