package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2323: what the railway passport's page says, in the three languages, word for word as iOS's
 * decision 2322 (`Sources/GamePresentation/RailPassportPresenter.swift`), and what the 3D map's photo
 * mode says of the postcard near the camera (decision 2325). Decision 2339: and a stamp's and a
 * postcard's own page.
 */
internal class RailPassportPresenter private constructor(
    /** Decision 2586: which passport volume this page shows (defaults to Vol. 1). */
    val volume: Int,
    progress: RailPassportProgress,
    language: AdvisorLanguage,
    catalogueStamps: List<RailPassportStamp>,
    cataloguePostcards: List<PostcardSpot>,
) {
    constructor(
        progress: RailPassportProgress,
        language: AdvisorLanguage,
        volume: Int = RailPassportStampCatalogue.DEFAULT_VOLUME,
    ) : this(volume, progress, language, RailPassportStampCatalogue.stamps, PostcardCatalogue.spots)

    /** The volume's completion, from 0 to 1, and the big figure at the top. */
    val share: Double
    val percent: String

    /** `明信片 3 / 49` and `城市印章 1 / 15`. */
    val postcards: Count
    val stamps: Count
    val regions: List<Region>

    data class Count(val title: String, val done: Int, val total: Int) {
        val figure: String get() = "$done / $total"
    }

    data class Region(
        val id: StationPassportRegion,
        val title: String,
        /** How many of its stamps and postcards, together. */
        val figure: String,
        val stamps: List<Stamp>,
        val postcards: List<Postcard>,
    )

    data class Stamp(
        val id: String,
        val name: String,
        val frame: StationPassportFrame,
        /** What is drawn in the frame, and what that is in a few words. */
        val emblem: RailPassportStampEmblem?,
        val emblemLabel: String?,
        val isUnlocked: Boolean,
        /** `車站 2/3`, and `明信片 0/1` where it asks for any. */
        val counts: List<String>,
        /** How far it is, from 0 to 1. */
        val share: Double,
        /** What to do for it, or what it gave. */
        val detail: String,
        val state: String,
    )

    data class Postcard(
        val id: String,
        val title: String,
        val isCollected: Boolean,
        val state: String,
        val isFromTheTrain: Boolean,
        val vantage: String,
        /** `50 mm · 黃昏 · -1.0 EV`. */
        val settings: String,
        val tip: String,
    )

    init {
        val all = RailPassportEngine.completion(progress, volume = volume, stamps = catalogueStamps, postcards = cataloguePostcards)
        share = all.share
        percent = "${all.percent}%"
        postcards = Count(language.pick("Postcards", "明信片", "絵はがき"), all.postcards, all.totalPostcards)
        stamps = Count(language.pick("City stamps", "城市印章", "都市スタンプ"), all.unlockedStamps, all.totalStamps)
        regions = StationPassportRegion.entries.map { region ->
            val done = RailPassportEngine.completion(progress, region, volume, catalogueStamps, cataloguePostcards)
            val regionStamps = catalogueStamps.filter { it.region == region && it.volume == volume }
            val regionSpots = cataloguePostcards.filter { it.region == region && it.volume == volume }
            Region(
                region, title(region, language), "${done.unlockedStamps + done.postcards}/${done.totalStamps + done.totalPostcards}",
                regionStamps.map { stamp(it, progress, language, cataloguePostcards) },
                regionSpots.map { postcard(it, progress, language) },
            )
        }
    }

    /** Decision 2339: a city's stamp, opened from its row. */
    data class StampDetail(
        /** As its row has it: the name, the frame, the emblem and how far it is. */
        val stamp: Stamp,
        val region: String,
        /** `75%`, rounded down: 100% only when it is unlocked. */
        val percent: String,
        /** What it asks for, each with how much of that is done. */
        val goals: List<Goal>,
        val hintTitle: String,
        val hint: String,
        val rewardTitle: String,
        val reward: String,
        val stationsTitle: String,
        /** How many stations of the city have been called at, and how many more it takes. */
        val stationsLine: String,
        /** Their names, the first [MOST_STATIONS] of them, as the passport keeps them; `null` for none yet. */
        val stations: String?,
        /** All of the city's postcards, not only as many as the stamp asks for. */
        val postcards: Count,
        val spots: List<Postcard>,
    ) {
        val id: String get() = stamp.id

        enum class Kind(val rawValue: String) { STATIONS("stations"), POSTCARDS("postcards") }

        data class Goal(val id: Kind, val title: String, val done: Int, val total: Int) {
            val isDone: Boolean get() = done >= total
            val figure: String get() = "$done / $total"
        }
    }

    /** Decision 2339: a landmark's postcard, opened from its row. */
    data class PostcardDetail(
        /** As its row has it: the landmark, where from, the settings and the tip. */
        val postcard: Postcard,
        val region: String,
        /** The city stamp it counts for, for the postmark. */
        val stamp: Stamp,
        /** `已收集` or `待拍攝`. */
        val badge: String,
        val guideTitle: String,
        /** The lens, where from, the hour and the exposure. */
        val guide: List<Advice>,
        val tipTitle: String,
        val shareLabel: String,
        /** The card in a few lines of text, to send. */
        val shareText: String,
    ) {
        val id: String get() = postcard.id

        enum class Kind(val rawValue: String) { LENS("lens"), VANTAGE("vantage"), HOUR("hour"), EXPOSURE("exposure") }

        data class Advice(val id: Kind, val title: String, val value: String)
    }

    companion object {
        /** How many stations a stamp's page names before it only counts them. */
        const val MOST_STATIONS = 12

        internal fun forCatalogue(
            progress: RailPassportProgress,
            language: AdvisorLanguage,
            volume: Int = RailPassportStampCatalogue.DEFAULT_VOLUME,
            stamps: List<RailPassportStamp> = RailPassportStampCatalogue.stamps,
            postcards: List<PostcardSpot> = PostcardCatalogue.spots,
        ): RailPassportPresenter = RailPassportPresenter(volume, progress, language, stamps, postcards)

        private fun stamp(
            stamp: RailPassportStamp,
            progress: RailPassportProgress,
            language: AdvisorLanguage,
            postcards: List<PostcardSpot>? = null,
        ): Stamp {
            val status = if (postcards == null) {
                RailPassportEngine.status(stamp, progress)
            } else {
                RailPassportEngine.status(stamp, progress, postcards)
            }
            val emblem = RailPassportStampEmblems.emblem(stamp.id)
            return Stamp(
                id = stamp.id,
                name = stamp.name.text(language),
                frame = stamp.frameShape,
                emblem = emblem,
                emblemLabel = emblem?.label?.text(language),
                isUnlocked = status.isUnlocked,
                counts = listOfNotNull(
                    language.pick("Stations", "車站", "駅") + " ${status.doneStations}/${status.requiredStationStops}",
                    (language.pick("Postcards", "明信片", "絵はがき") + " ${status.donePostcards}/${status.requiredPostcards}").takeIf { status.requiredPostcards > 0 },
                ),
                share = (status.doneStations + status.donePostcards).toDouble() / maxOf(status.requiredStationStops + status.requiredPostcards, 1),
                detail = (if (status.isUnlocked) stamp.rewardText else stamp.unlockHint).text(language),
                state = if (status.isUnlocked) language.pick("Unlocked", "已解鎖", "解放済み") else language.pick("Locked", "未解鎖", "未解放"),
            )
        }

        /** What counts towards the stamp: no more than it asks for. */
        private val RailPassportStampStatus.doneStations: Int get() = minOf(stationStops, requiredStationStops)
        private val RailPassportStampStatus.donePostcards: Int get() = minOf(postcards, requiredPostcards)

        private fun postcard(spot: PostcardSpot, progress: RailPassportProgress, language: AdvisorLanguage): Postcard {
            val isCollected = spot.id in progress.postcards
            return Postcard(
                id = spot.id,
                title = spot.title.text(language),
                isCollected = isCollected,
                state = collected(isCollected, language),
                isFromTheTrain = spot.vantage == Sight.Mode.TRAIN_WINDOW,
                vantage = vantage(spot, language),
                settings = settings(spot, language),
                tip = spot.tip.text(language),
            )
        }

        /** The page of [stampID]; `null` for no such stamp. */
        fun stampDetail(stampID: String, progress: RailPassportProgress, language: AdvisorLanguage): StampDetail? {
            val entry = RailPassportStampCatalogue.stamp(stampID) ?: return null
            val status = RailPassportEngine.status(entry, progress)
            val visited = status.stationStops
            val missing = status.requiredStationStops - status.doneStations
            val names = progress.stations[stampID].orEmpty().sortedWith(Sight.nameOrder).take(MOST_STATIONS).joinToString(language.pick(", ", "、", "、"))
            val rest = visited - MOST_STATIONS
            val spots = PostcardCatalogue.spots(stampID, entry.volume).map { postcard(it, progress, language) }
            return StampDetail(
                stamp = stamp(entry, progress, language),
                region = title(entry.region, language),
                percent = "${(status.doneStations + status.donePostcards) * 100 / maxOf(status.requiredStationStops + status.requiredPostcards, 1)}%",
                goals = listOfNotNull(
                    StampDetail.Goal(
                        StampDetail.Kind.STATIONS, language.pick("Stations called at", "停靠車站", "停車した駅"), status.doneStations, status.requiredStationStops,
                    ),
                    StampDetail.Goal(
                        StampDetail.Kind.POSTCARDS, language.pick("Postcards taken", "拍下明信片", "撮影した絵はがき"), status.donePostcards, status.requiredPostcards,
                    ).takeIf { status.requiredPostcards > 0 },
                ),
                hintTitle = language.pick("How to unlock it", "解鎖條件", "解放の条件"),
                hint = entry.unlockHint.text(language),
                rewardTitle = language.pick("When unlocked", "解鎖後", "解放すると"),
                reward = entry.rewardText.text(language),
                stationsTitle = language.pick("Stations", "車站", "駅"),
                stationsLine = when {
                    visited == 0 -> language.pick(
                        "None yet: $missing to go. Any real station in this area counts.",
                        "還沒有，需要停靠 $missing 座。這一帶的實際車站都算。",
                        "まだありません。あと${missing}駅。この一帯の実在の駅ならどれでも数えます。",
                    )
                    missing == 0 -> language.pick(
                        "$visited called at: enough for this stamp.", "已停靠 $visited 座，車站達標了。", "${visited}駅に停車済み。駅の条件は達成です。",
                    )
                    else -> language.pick(
                        "$visited called at, $missing to go. Any real station in this area counts.",
                        "已停靠 $visited 座，還差 $missing 座。這一帶的實際車站都算。",
                        "${visited}駅に停車済み、あと${missing}駅。この一帯の実在の駅ならどれでも数えます。",
                    )
                },
                stations = when {
                    visited == 0 -> null
                    rest > 0 -> language.pick("$names and $rest more", "$names，還有 $rest 座", "$names、ほか${rest}駅")
                    else -> names
                },
                postcards = Count(language.pick("Postcards here", "這一帶的明信片", "この一帯の絵はがき"), spots.count { it.isCollected }, spots.size),
                spots = spots,
            )
        }

        /** The card of [landmarkID]'s postcard; `null` for a landmark with none. */
        fun postcardDetail(landmarkID: String, progress: RailPassportProgress, language: AdvisorLanguage): PostcardDetail? {
            val spot = PostcardCatalogue.spot(landmarkID) ?: return null
            val entry = RailPassportStampCatalogue.stamp(spot.stampID)?.takeIf { it.volume == spot.volume } ?: return null
            val stamp = stamp(entry, progress, language)
            val card = postcard(spot, progress, language)
            val region = title(spot.region, language)
            fun advice(kind: PostcardDetail.Kind, title: String, value: String) = PostcardDetail.Advice(kind, title, value)
            return PostcardDetail(
                postcard = card,
                region = region,
                stamp = stamp,
                badge = if (card.isCollected) card.state else language.pick("To take", "待拍攝", "未撮影"),
                guideTitle = language.pick("How to frame it", "取景建議", "撮り方のおすすめ"),
                guide = listOf(
                    advice(PostcardDetail.Kind.LENS, language.pick("Lens", "建議焦段", "おすすめレンズ"), lens(spot)),
                    advice(PostcardDetail.Kind.VANTAGE, language.pick("Where from", "取景位置", "撮る場所"), card.vantage),
                    advice(PostcardDetail.Kind.HOUR, language.pick("Time of day", "時段", "時間帯"), hour(spot.recommendedTimeOfDay, language)),
                    advice(PostcardDetail.Kind.EXPOSURE, language.pick("Exposure", "曝光", "露出"), spot.recommendedEV.text),
                ),
                tipTitle = language.pick("Tip", "拍攝要點", "撮影のポイント"),
                shareLabel = language.pick("Share Postcard", "分享明信片", "絵はがきを共有"),
                shareText = listOf(
                    if (card.isCollected) language.pick("Postcard collected: ${card.title}", "收集到明信片：${card.title}", "絵はがきを獲得：${card.title}")
                    else language.pick("Next postcard to take: ${card.title}", "下一張想拍的明信片：${card.title}", "次に撮りたい絵はがき：${card.title}"),
                    "$region · ${stamp.name}", card.settings, card.tip,
                ).joinToString("\n"),
            )
        }

        /** The pages' own titles. */
        fun stampPageTitle(language: AdvisorLanguage): String = language.pick("City stamp", "城市印章", "都市スタンプ")

        fun postcardPageTitle(language: AdvisorLanguage): String = language.pick("Landmark postcard", "地標明信片", "名所の絵はがき")

        /** For TalkBack, what a tap on a stamp's or a postcard's row does. */
        fun stampHint(language: AdvisorLanguage): String = language.pick("Opens the stamp's page.", "打開印章詳情。", "スタンプの詳細を開きます。")

        fun postcardHint(language: AdvisorLanguage): String = language.pick("Opens the postcard.", "打開明信片。", "絵はがきを開きます。")

        private fun RailPassportText.text(language: AdvisorLanguage): String = text(DisplayLanguage.fromAdvisorLanguage(language))

        /** The region shown open: the one of the map GameCore calls [regionId]; Taiwan for any other. */
        fun homeRegion(regionId: String?): StationPassportRegion = when (DistrictJournalPresenter.homeRegion(regionId)) {
            PassportRegionCode.HONG_KONG -> StationPassportRegion.HONG_KONG
            PassportRegionCode.KYUSHU -> StationPassportRegion.KYUSHU_YAMAGUCHI
            PassportRegionCode.KANSAI -> StationPassportRegion.KANSAI
            PassportRegionCode.ROVANIEMI -> StationPassportRegion.ROVANIEMI
            else -> StationPassportRegion.TAIWAN
        }

        fun title(region: StationPassportRegion, language: AdvisorLanguage): String = when (region) {
            StationPassportRegion.TAIWAN -> ExplorationBountyRegion.TAIWAN
            StationPassportRegion.HONG_KONG -> ExplorationBountyRegion.HONG_KONG
            StationPassportRegion.KYUSHU_YAMAGUCHI -> ExplorationBountyRegion.KYUSHU
            StationPassportRegion.KANSAI -> ExplorationBountyRegion.KANSAI
            StationPassportRegion.ROVANIEMI -> ExplorationBountyRegion.ROVANIEMI
        }.title(language)

        fun collected(isCollected: Boolean, language: AdvisorLanguage): String =
            if (isCollected) language.pick("Collected", "已收集", "獲得済み") else language.pick("Not collected", "未收集", "未獲得")

        /** Where a postcard is best taken from. */
        private fun vantage(spot: PostcardSpot, language: AdvisorLanguage): String =
            if (spot.vantage == Sight.Mode.TRAIN_WINDOW) language.pick("From a train window", "車窗可拍", "車窓から")
            else language.pick("Free camera", "自由鏡頭", "自由カメラ")

        /** The lens, the hour and the exposure that suit a postcard. */
        fun settings(spot: PostcardSpot, language: AdvisorLanguage): String =
            listOf(lens(spot), hour(spot.recommendedTimeOfDay, language), spot.recommendedEV.text).joinToString(" · ")

        /** For TalkBack, what a tap on the postcard does. */
        fun tipHint(isOpen: Boolean, language: AdvisorLanguage): String =
            if (isOpen) language.pick("Closes the tip.", "收起貼士。", "ヒントを閉じます。")
            else language.pick("Shows how to take it.", "看怎麼拍。", "撮り方を表示します。")

        private fun lens(spot: PostcardSpot) = "${spot.recommendedLens.focalLength} mm"

        private fun hour(time: PostcardTimeOfDay, language: AdvisorLanguage): String = when (time) {
            PostcardTimeOfDay.MORNING -> language.pick("Morning", "清晨", "朝")
            PostcardTimeOfDay.DAY -> language.pick("Daytime", "白天", "昼")
            PostcardTimeOfDay.DUSK -> language.pick("Dusk", "黃昏", "夕暮れ")
            PostcardTimeOfDay.NIGHT -> language.pick("Night", "夜晚", "夜")
            PostcardTimeOfDay.RAINY_NIGHT -> language.pick("Rainy night", "雨夜", "雨の夜")
        }

        /** The photo mode's button for a postcard: what it sets. */
        fun apply(spot: PostcardSpot, language: AdvisorLanguage): String {
            val lens = lens(spot)
            val exposure = spot.recommendedEV.text
            return language.pick("Use $lens, $exposure", "套用 $lens、$exposure", "$lens・$exposure にする")
        }

        /** What the photo mode says to do next. */
        fun text(guidance: RailPassportPhotoEvaluator.Guidance, language: AdvisorLanguage): String = when (val step = guidance.step) {
            Step.Ready -> language.pick("In frame", "可入鏡", "撮影できます")
            Step.Underground -> language.pick("Underground here", "地下段拍不到", "地下区間では撮れません")
            is Step.TooFar ->
                if (guidance.isOnTrain) language.pick("Too far away for now", "還太遠", "まだ遠すぎます")
                else language.pick("Too far: go about ${step.metres} m nearer", "太遠，再靠近約 ${step.metres} m", "遠すぎます。あと約${step.metres}m近くへ")
            Step.TooSmall -> language.pick("Too small: use a longer lens", "太小，換長一點的焦段", "小さめ。長いレンズで")
            Step.CutOff -> language.pick("Cut off: use a wider lens", "超出畫面，換廣一點的焦段", "はみ出しています。広いレンズで")
            is Step.Turn ->
                if (step.side == Sight.Side.RIGHT) language.pick("Turn right ${step.degrees}°", "往右轉 ${step.degrees}°", "右へ${step.degrees}°")
                else language.pick("Turn left ${step.degrees}°", "往左轉 ${step.degrees}°", "左へ${step.degrees}°")
            Step.TiltUp -> language.pick("Tilt up", "鏡頭往上抬", "カメラを上へ")
            Step.TiltDown -> language.pick("Tilt down", "鏡頭往下壓", "カメラを下へ")
            Step.LookFromLower -> language.pick("Look from lower down", "鏡頭放低一點", "もっと低い位置から")
            is Step.Blocked -> when (step.side) {
                Sight.Side.RIGHT -> language.pick(
                    "Blocked: go about ${step.degrees}° round to the right", "被擋住，往右繞約 ${step.degrees}°", "隠れています。右へ約${step.degrees}°回って",
                )
                Sight.Side.LEFT -> language.pick(
                    "Blocked: go about ${step.degrees}° round to the left", "被擋住，往左繞約 ${step.degrees}°", "隠れています。左へ約${step.degrees}°回って",
                )
                null ->
                    if (guidance.isOnTrain) language.pick("Blocked for now", "暫時被擋住", "いまは隠れています")
                    else language.pick("Blocked from here", "這裡被擋住了", "ここからは隠れています")
            }
        }

        fun text(event: RailPassportEvent, language: AdvisorLanguage): String = when (event) {
            is RailPassportEvent.StationVisited ->
                language.pick("Station visited: ${event.station}", "停靠車站：${event.station}", "停車した駅：${event.station}")
            is RailPassportEvent.PostcardTaken -> {
                val title = PostcardCatalogue.spot(event.landmarkID)?.title?.text(language) ?: event.landmarkID
                language.pick("Postcard collected: $title", "收集到明信片：$title", "絵はがきを獲得：$title")
            }
            is RailPassportEvent.StampUnlocked -> {
                val name = RailPassportStampCatalogue.stamp(event.stampID)?.name?.text(language) ?: event.stampID
                language.pick("City stamp unlocked: $name", "城市印章解鎖：$name", "都市スタンプを解放：$name")
            }
            is RailPassportEvent.RegionCompleted -> {
                val title = title(event.region, language)
                language.pick("Railway passport: $title complete", "鐵道護照：${title}全部完成", "鉄道パスポート：${title}をすべて達成")
            }
            RailPassportEvent.PassportCompleted -> language.pick("Railway passport complete!", "整本鐵道護照完成！", "鉄道パスポートをすべて達成！")
        }

        /**
         * What the photo mode says of a picture that added something: its postcards, and the rarest
         * thing they completed; or that it could not be kept. `null` for nothing to say.
         */
        fun text(saved: RailPassportStore.SaveResult, language: AdvisorLanguage): String? {
            when (val status = saved.status) {
                is RailPassportStore.SaveStatus.ReadOnly -> return text(
                    if (status.reason is RailPassportStore.LoadStatus.NewerVersion) RailPassportStore.Notice.NEWER_VERSION
                    else RailPassportStore.Notice.UNREADABLE,
                    language,
                )
                RailPassportStore.SaveStatus.Failed -> return text(RailPassportStore.Notice.NOT_SAVED, language)
                RailPassportStore.SaveStatus.Written, RailPassportStore.SaveStatus.Unchanged -> Unit
            }
            val taken = saved.events.filterIsInstance<RailPassportEvent.PostcardTaken>()
            val lines = if (taken.size > 1) {
                listOf(language.pick("${taken.size} postcards collected", "收集到 ${taken.size} 張明信片", "絵はがきを${taken.size}枚獲得"))
            } else {
                taken.map { text(it, language) }
            }
            val rarest = saved.events.lastOrNull { it.isMilestone }?.let { text(it, language) }
            return (lines + listOfNotNull(rarest)).joinToString("\n").ifEmpty { null }
        }

        /** What is said of the passport's file. */
        fun text(notice: RailPassportStore.Notice, language: AdvisorLanguage): String = when (notice) {
            RailPassportStore.Notice.NEWER_VERSION -> language.pick(
                "A newer version of the game keeps this passport. Update the game to add to it.",
                "這本鐵道護照是較新版本的遊戲記錄的。更新遊戲，就能繼續收集。",
                "この鉄道パスポートは新しいバージョンのゲームで記録されています。ゲームを更新すると続けられます。",
            )
            RailPassportStore.Notice.UNREADABLE -> language.pick(
                "The railway passport cannot be read right now. Open it again later.",
                "現在讀不到鐵道護照的紀錄，請稍後再打開一次。",
                "いまは鉄道パスポートの記録を読み込めません。後でもう一度開いてください。",
            )
            RailPassportStore.Notice.STARTED_AGAIN -> language.pick(
                "The railway passport was damaged, so it begins again from the stations your trains served.",
                "鐵道護照的紀錄損壞了，已從列車停靠過的車站重新開始。",
                "鉄道パスポートの記録が壊れていたため、列車が停車した駅から新しく始めました。",
            )
            RailPassportStore.Notice.NOT_SAVED -> language.pick(
                "The railway passport could not be saved. Check that the device has free space.",
                "鐵道護照沒有存起來，請確認裝置還有空間。",
                "鉄道パスポートを保存できませんでした。端末の空き容量を確かめてください。",
            )
        }
    }
}
