package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.RailPassportPhotoEvaluator.Step
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight

/**
 * Decision 2323: what the railway passport's page says, in the three languages, word for word as iOS's
 * decision 2322 (`Sources/GamePresentation/RailPassportPresenter.swift`), and what the 3D map's photo
 * mode says of the postcard near the camera (decision 2325).
 */
internal class RailPassportPresenter(progress: RailPassportProgress, private val language: AdvisorLanguage) {
    /** The whole passport, from 0 to 1, and the big figure at the top. */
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
        val all = RailPassportEngine.completion(progress)
        share = (all.unlockedStamps + all.postcards).toDouble() / maxOf(all.totalStamps + all.totalPostcards, 1)
        percent = "${all.percent}%"
        postcards = Count(language.pick("Postcards", "明信片", "絵はがき"), all.postcards, all.totalPostcards)
        stamps = Count(language.pick("City stamps", "城市印章", "都市スタンプ"), all.unlockedStamps, all.totalStamps)
        regions = StationPassportRegion.entries.map { region ->
            val done = RailPassportEngine.completion(progress, region)
            Region(
                region, title(region, language), "${done.unlockedStamps + done.postcards}/${done.totalStamps + done.totalPostcards}",
                RailPassportStampCatalogue.stamps(region).map { stamp(it, progress) },
                PostcardCatalogue.spots(region).map { postcard(it, it.id in progress.postcards) },
            )
        }
    }

    private fun stamp(stamp: RailPassportStamp, progress: RailPassportProgress): Stamp {
        val status = RailPassportEngine.status(stamp, progress)
        val stations = minOf(status.stationStops, status.requiredStationStops)
        val photos = minOf(status.postcards, status.requiredPostcards)
        val emblem = RailPassportStampEmblems.emblem(stamp.id)
        return Stamp(
            id = stamp.id,
            name = stamp.name.text(language),
            frame = stamp.frameShape,
            emblem = emblem,
            emblemLabel = emblem?.label?.text(language),
            isUnlocked = status.isUnlocked,
            counts = listOfNotNull(
                language.pick("Stations", "車站", "駅") + " $stations/${status.requiredStationStops}",
                (language.pick("Postcards", "明信片", "絵はがき") + " $photos/${status.requiredPostcards}").takeIf { status.requiredPostcards > 0 },
            ),
            share = (stations + photos).toDouble() / maxOf(status.requiredStationStops + status.requiredPostcards, 1),
            detail = (if (status.isUnlocked) stamp.rewardText else stamp.unlockHint).text(language),
            state = if (status.isUnlocked) language.pick("Unlocked", "已解鎖", "解放済み") else language.pick("Locked", "未解鎖", "未解放"),
        )
    }

    private fun postcard(spot: PostcardSpot, isCollected: Boolean): Postcard {
        val isFromTheTrain = spot.vantage == Sight.Mode.TRAIN_WINDOW
        return Postcard(
            id = spot.id,
            title = spot.title.text(language),
            isCollected = isCollected,
            state = collected(isCollected, language),
            isFromTheTrain = isFromTheTrain,
            vantage = if (isFromTheTrain) language.pick("From a train window", "車窗可拍", "車窓から") else language.pick("Free camera", "自由鏡頭", "自由カメラ"),
            settings = settings(spot, language),
            tip = spot.tip.text(language),
        )
    }

    companion object {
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
