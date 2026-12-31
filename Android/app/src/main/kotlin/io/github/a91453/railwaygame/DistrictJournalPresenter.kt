package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DistrictStationPassportJournalSpec as Spec

/**
 * Decision 2314: the districts along the lines and their local food as a screen shows them, iOS's
 * `StationDistrictJournalPresenter` (decision 2261), one region at a time.
 */
internal class DistrictJournalPresenter(payload: PassportJournalSavePayload, val region: PassportRegionCode, private val language: AdvisorLanguage) {
    data class Card(
        val id: String, val name: String, val stage: PassportUnlockStage, val isComplete: Boolean, val stateTitle: String,
        val doneSteps: Int, val totalSteps: Int, val place: String, val food: String,
        /** What the food is, once it is unlocked. */
        val foodStory: String?,
        /** How the next step is done; `null` once all are. */
        val clue: String?,
        /** Every step there is to this page, and whether it is done. */
        val steps: List<Pair<String, Boolean>>,
        /** The card in one reading for TalkBack. */
        val read: String,
    )

    /** [fraction] is the steps done of all the line's: a station served moves it, though the badge waits for whole stations. */
    data class Line(
        val id: String, val name: String, val isEarned: Boolean, val fraction: Float, val progress: String,
        /** The furthest open first, each stage in the catalogue's order. */
        val cards: List<Card>,
    )

    /** "Served 3/20 · Food 1/20 · Complete 1/20". */
    val summary: String
    val lines: List<Line>

    init {
        val journal = DistrictStationPassportJournalEngine.journal(payload, PassportRegionCode.activeLaunchRegions.intersect(setOf(region)))
        val served = journal.stations.count(::isServed)
        summary = language.pick(
            "Served $served/${journal.totalStations} · Food ${journal.completedFoods}/${journal.totalFoods} · Complete ${journal.completedStations}/${journal.totalStations}",
            "開通 $served/${journal.totalStations} · 美食 ${journal.completedFoods}/${journal.totalFoods} · 集滿 ${journal.completedStations}/${journal.totalStations}",
            "開通 $served/${journal.totalStations} · グルメ ${journal.completedFoods}/${journal.totalFoods} · 達成 ${journal.completedStations}/${journal.totalStations}",
        )
        // The badges' lines, then those only a retired page is left of.
        val ids = (journal.lineBadges.map { it.lineGroupID } + journal.stations.map { it.entry.lineGroupID }).distinct()
        lines = ids.map { id ->
            line(id, journal.lineBadges.firstOrNull { it.lineGroupID == id }, journal.stations.filter { it.entry.lineGroupID == id })
        }
    }

    private fun line(id: String, badge: PassportLineBadge?, stations: List<PassportStationState>): Line {
        val name = lineName(id)
        val active = stations.filter { it.entry.lifecycle == PassportEntryLifecycle.ACTIVE }
        val steps = active.sumOf { it.totalSteps }
        val (served, completed) = active.count(::isServed) to (badge?.completed ?: 0)
        return Line(
            id = id, name = name, isEarned = badge?.isEarned == true,
            fraction = if (steps == 0) 0f else active.sumOf { it.doneSteps }.toFloat() / steps,
            progress = if (badge?.isEarned == true) {
                language.pick("Line badge earned", "已獲得路線徽章", "路線バッジ獲得")
            } else {
                language.pick(
                    "Served $served/${active.size} · Complete $completed/${active.size}",
                    "開通 $served/${active.size} · 集滿 $completed/${active.size}",
                    "開通 $served/${active.size} · 達成 $completed/${active.size}",
                )
            },
            cards = stations.sortedByDescending { it.stage }.map { card(it, name) },
        )
    }

    private fun card(state: PassportStationState, lineName: String): Card {
        val entry = state.entry
        val name = language.pick(entry.titleEN, entry.titleZH, entry.titleJA)
        val place = language.pick(entry.hintEN, entry.hintZH, entry.hintJA)
        val dish = Spec.foods.firstOrNull { it.id == entry.foodItemID }
        val dishName = dish?.let { language.pick(it.titleEN, it.titleZH, it.titleJA) }.orEmpty()
        val food = language.pick("Local food: $dishName", "在地美食：$dishName", "ご当地グルメ：$dishName")
        val story = dish?.takeIf { state.stage >= PassportUnlockStage.FOOD_BY_RIDE }?.let { language.pick(it.textEN, it.textZH, it.textJA) }
        val clue = clue(state)
        val title = if (state.isComplete) language.pick("Complete", "集滿", "達成") else stepTitle(state.stage)
        val (done, total) = state.doneSteps to state.totalSteps
        val read = listOfNotNull(
            language.pick(
                "$name, $lineName. $title, $done of $total.",
                "$name，$lineName。$title，$total 步完成 $done 步。",
                "$name、$lineName。$title、${total}段階中${done}段階。",
            ),
            place, food + language.pick(".", "。", "。"), story, clue,
        ).joinToString(language.pick(" ", "", ""))
        val steps = PassportUnlockStage.entries.filter { it.rawValue in 1..total }.map { stepTitle(it) to (it <= state.stage) }
        return Card(entry.id, name, state.stage, state.isComplete, title, done, total, place, food, story, clue, steps, read)
    }

    private fun stepTitle(stage: PassportUnlockStage): String = when (stage) {
        PassportUnlockStage.LOCKED -> language.pick("Not yet", "未解鎖", "未解放")
        PassportUnlockStage.OPENED_BY_SERVICE -> language.pick("Served", "開通", "開通")
        PassportUnlockStage.FOOD_BY_RIDE -> language.pick("Food", "美食解鎖", "グルメ解放")
        PassportUnlockStage.COLOR_BY_WALK -> language.pick("Colour stamp", "彩色章", "カラースタンプ")
    }

    private fun clue(state: PassportStationState): String? {
        if (state.isComplete || state.entry.lifecycle != PassportEntryLifecycle.ACTIVE) return null
        return when (state.stage) {
            PassportUnlockStage.LOCKED -> language.pick(
                "Run a train that carries passengers here, and the page opens the next day.",
                "讓列車載客停靠這一站，第二天就開通。",
                "この駅に列車を停めて乗客を運ぶと、翌日に開通します。",
            )
            // iOS names its window and cab views here; this is Android's own view from a train.
            PassportUnlockStage.OPENED_BY_SERVICE -> language.pick(
                "Follow a train on the 3D map in the Rail-Level view, from the stop before to here, to unlock the food.",
                "在 3D 地圖跟車，用「貼軌」視角從前一站搭到這裡，就解鎖美食。",
                "3Dマップで列車を追い、「レール目線」の視点で前の駅からここまで乗ると、グルメが解放されます。",
            )
            PassportUnlockStage.FOOD_BY_RIDE, PassportUnlockStage.COLOR_BY_WALK -> language.pick(
                "When the stamp desk inside the station opens, walk there to turn the stamp to colour.",
                "站內的集章檯開放後，走過去就能把印章換成彩色。",
                "駅の中のスタンプ台が開いたら、歩いて行くとスタンプがカラーになります。",
            )
        }
    }

    private fun lineName(id: String): String = (lineNames[id] ?: Triple("Other stations", "其他車站", "その他の駅"))
        .let { (english, chinese, japanese) -> language.pick(english, chinese, japanese) }

    companion object {
        /** The lines' names, by [PassportStationEntrySpec.lineGroupID]: English, Chinese, Japanese. */
        val lineNames: Map<String, Triple<String, String, String>> = mapOf(
            "tw:line:west-coast" to Triple("West Coast line", "縱貫線", "縦貫線"),
            "tw:line:tamsui" to Triple("Taipei Metro Red Line", "台北捷運紅線", "台北MRTレッドライン"),
            "tw:line:east-coast" to Triple("East Coast line", "東部幹線", "東部幹線"),
            "tw:line:high-speed" to Triple("High-speed line", "高鐵", "高鉄"),
            "tw:line:alishan-forest" to Triple("Alishan Forest Railway", "阿里山林鐵", "阿里山森林鉄道"),
            "tw:line:kaohsiung-metro" to Triple("Kaohsiung Metro", "高雄捷運", "高雄MRT"),
            "hk:line:tsuen-wan" to Triple("Tsuen Wan line", "荃灣線", "荃湾線"),
            "hk:line:east-rail" to Triple("East Rail line", "東鐵線", "東鉄線"),
        )

        private fun isServed(state: PassportStationState) =
            state.entry.lifecycle == PassportEntryLifecycle.ACTIVE && state.stage > PassportUnlockStage.LOCKED

        /** The open regions with a page to collect, in the passport's order. */
        val regions: List<PassportRegionCode> = PassportRegionCode.entries.filter { region ->
            region in PassportRegionCode.activeLaunchRegions &&
                Spec.stations.any { it.region == region && it.lifecycle == PassportEntryLifecycle.ACTIVE }
        }

        /** The stations with a page that are open, of how many, in every region the passport lists. */
        fun opened(payload: PassportJournalSavePayload): SightProgress {
            val journal = DistrictStationPassportJournalEngine.journal(payload, regions.toSet())
            return SightProgress(journal.stations.count(::isServed), journal.totalStations)
        }

        /** The passport's region of a map GameCore calls [regionId]; `null` for a made-up map. */
        fun homeRegion(regionId: String?): PassportRegionCode? = when (regionId) {
            "taiwan" -> PassportRegionCode.TAIWAN
            "hongKong" -> PassportRegionCode.HONG_KONG
            "fukuoka" -> PassportRegionCode.KYUSHU
            SightsPassportEngine.KANSAI_REGION_ID -> PassportRegionCode.KANSAI
            "rovaniemi" -> PassportRegionCode.ROVANIEMI
            else -> null
        }

        /** The region shown first: the player's, or the first there is while that one has no page. */
        fun firstRegion(home: PassportRegionCode?): PassportRegionCode = home?.takeIf { it in regions } ?: regions.first()

        fun title(region: PassportRegionCode, language: AdvisorLanguage): String = when (region) {
            PassportRegionCode.TAIWAN -> language.pick("Taiwan", "台灣", "台湾")
            PassportRegionCode.HONG_KONG -> language.pick("Hong Kong", "香港", "香港")
            else -> region.rawValue
        }

        /** Said above the list where the player's own map has no page. */
        fun elsewhereNote(home: PassportRegionCode?, language: AdvisorLanguage): String? {
            if (home == null || home in regions) return null
            return language.pick(
                "The stations on your map have no district pages yet. Here are those of other places.",
                "你這張地圖的車站還沒有街區頁，先看看其他地方的。",
                "今の地図の駅には、まだ沿線グルメのページがありません。ほかの地域のページを紹介します。",
            )
        }

        fun text(notice: StationPassportJournalStore.Notice, language: AdvisorLanguage): String = when (notice) {
            StationPassportJournalStore.Notice.NEWER_VERSION -> language.pick(
                "A newer version of the game keeps this passport. Update the game to see and add to all of it.",
                "這本護照是較新版本的遊戲記錄的。更新遊戲，就能看到全部並繼續收集。",
                "このパスポートは新しいバージョンのゲームで記録されています。ゲームを更新すると、すべて表示して続けられます。",
            )
            StationPassportJournalStore.Notice.UNREADABLE -> language.pick(
                "The passport cannot be read right now. The stations your trains served are shown; open it again later for the rest.",
                "現在讀不到護照的紀錄，先顯示列車停靠過的車站。請稍後再打開一次。",
                "いまはパスポートの記録を読み込めません。列車が停車した駅だけを表示しています。後でもう一度開いてください。",
            )
            StationPassportJournalStore.Notice.STARTED_AGAIN -> language.pick(
                "The passport was damaged, so it begins again from the stations your trains served.",
                "護照的紀錄損壞了，已從列車停靠過的車站重新開始。",
                "パスポートの記録が壊れていたため、列車が停車した駅から新しく始めました。",
            )
            StationPassportJournalStore.Notice.NOT_SAVED -> language.pick(
                "This progress could not be saved. Check that the device has free space, then open the passport again.",
                "這次的進度沒有存起來。請確認裝置還有空間，再打開一次護照。",
                "今回の進み具合を保存できませんでした。端末の空き容量を確かめて、もう一度開いてください。",
            )
        }
    }
}
