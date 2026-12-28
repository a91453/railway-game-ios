import Foundation
import GameCore

/// Decision 2322: what the railway passport's page and the photo mode's
/// postcard capsule say, in the three languages.
public struct RailPassportPresenter: Hashable, Sendable {
    // MARK: - The page

    /// The whole passport, from 0 to 1, and the big figure at the top.
    public let share: Double
    public let percent: String
    /// `明信片 3 / 49` and `城市印章 1 / 15`.
    public let postcards: Count
    public let stamps: Count
    public let regions: [Region]

    public struct Count: Hashable, Sendable {
        public let title: String
        public let done: Int
        public let total: Int
        public var figure: String { "\(done) / \(total)" }
    }

    public struct Region: Hashable, Sendable, Identifiable {
        public let id: StationPassportRegion
        public let title: String
        /// How many of its stamps and postcards, together.
        public let figure: String
        public let stamps: [Stamp]
        public let postcards: [Postcard]
    }

    public struct Stamp: Hashable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let frame: StationPassportFrame
        /// What is drawn in the frame, and what that is in a few words.
        public let emblem: RailPassportStampEmblem?
        public let emblemLabel: String?
        public let isUnlocked: Bool
        /// `車站 2/3`, and `明信片 0/1` where it asks for any.
        public let counts: [String]
        /// How far it is, from 0 to 1.
        public let share: Double
        /// What to do for it, or what it gave.
        public let detail: String
        public let state: String
    }

    public struct Postcard: Hashable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let isCollected: Bool
        public let state: String
        public let isFromTheTrain: Bool
        public let vantage: String
        /// `50 mm · 黃昏 · -1.0 EV`.
        public let settings: String
        public let tip: String
    }

    public init(progress: RailPassportProgress, language: DisplayLanguage) {
        func say(_ english: String, _ chinese: String, _ japanese: String) -> String { RailPassportText(english, chinese, japanese).text(in: language) }
        let all = RailPassportEngine.completion(in: progress)
        share = Double(all.unlockedStamps + all.postcards) / Double(max(all.totalStamps + all.totalPostcards, 1))
        percent = "\(all.percent)%"
        postcards = Count(title: say("Postcards", "明信片", "絵はがき"), done: all.postcards, total: all.totalPostcards)
        stamps = Count(title: say("City stamps", "城市印章", "都市スタンプ"), done: all.unlockedStamps, total: all.totalStamps)
        regions = StationPassportRegion.allCases.map { region in
            let done = RailPassportEngine.completion(of: region, in: progress)
            return Region(
                id: region, title: Self.title(of: region, in: language),
                figure: "\(done.unlockedStamps + done.postcards)/\(done.totalStamps + done.totalPostcards)",
                stamps: RailPassportStampCatalogue.stamps(in: region).map { stamp in
                    let status = RailPassportEngine.status(of: stamp, in: progress)
                    let stations = min(status.stationStops, status.requiredStationStops), photos = min(status.postcards, status.requiredPostcards)
                    var counts = [say("Stations", "車站", "駅") + " \(stations)/\(status.requiredStationStops)"]
                    if status.requiredPostcards > 0 { counts.append(say("Postcards", "明信片", "絵はがき") + " \(photos)/\(status.requiredPostcards)") }
                    let emblem = RailPassportStampEmblems.emblem(stampID: stamp.id)
                    return Stamp(id: stamp.id, name: stamp.name.text(in: language), frame: stamp.frameShape,
                                 emblem: emblem, emblemLabel: emblem?.label.text(in: language), isUnlocked: status.isUnlocked, counts: counts,
                                 share: Double(stations + photos) / Double(max(status.requiredStationStops + status.requiredPostcards, 1)),
                                 detail: (status.isUnlocked ? stamp.rewardText : stamp.unlockHint).text(in: language),
                                 state: status.isUnlocked ? say("Unlocked", "已解鎖", "解放済み") : say("Locked", "未解鎖", "未解放"))
                },
                postcards: PostcardCatalogue.spots(in: region).map { spot in
                    let isCollected = progress.postcards.contains(spot.id), isFromTheTrain = spot.vantage == .trainWindow
                    return Postcard(id: spot.id, title: spot.title.text(in: language), isCollected: isCollected,
                                    state: Self.collected(isCollected, in: language), isFromTheTrain: isFromTheTrain,
                                    vantage: isFromTheTrain ? say("From a train window", "車窗可拍", "車窓から") : say("Free camera", "自由鏡頭", "自由カメラ"),
                                    settings: Self.settings(of: spot, in: language), tip: spot.tip.text(in: language))
                }
            )
        }
    }

    public static func title(of region: StationPassportRegion, in language: DisplayLanguage) -> String {
        explorationRegion(region).title(in: language)
    }

    /// A region's symbol (SF Symbols).
    public static func symbol(of region: StationPassportRegion) -> String { explorationRegion(region).symbolName }

    /// The region shown open: the one of the game being played, or of the
    /// stamps collected; Taiwan for a new player.
    public static func homeRegion(world: GameWorld?, stamps: [StationStamp]) -> StationPassportRegion {
        let home = ExplorationBountyRegion.detect(for: world) ?? ExplorationBountyRegion.inferFromStamps(stamps)
        return StationPassportRegion.allCases.first { explorationRegion($0) == home } ?? .taiwan
    }

    private static func explorationRegion(_ region: StationPassportRegion) -> ExplorationBountyRegion {
        switch region {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .kyushuYamaguchi: .kyushu
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        }
    }

    public static func collected(_ isCollected: Bool, in language: DisplayLanguage) -> String {
        (isCollected ? RailPassportText("Collected", "已收集", "獲得済み") : RailPassportText("Not collected", "未收集", "未獲得")).text(in: language)
    }

    /// The lens, the hour and the exposure that suit a postcard.
    public static func settings(of spot: PostcardSpot, in language: DisplayLanguage) -> String {
        [lens(of: spot), hour(spot.recommendedTimeOfDay, in: language), spot.recommendedEV.text].joined(separator: " · ")
    }

    public static func lens(of spot: PostcardSpot) -> String { "\(spot.recommendedLens.focalLength) mm" }

    public static func hour(_ time: PostcardTimeOfDay, in language: DisplayLanguage) -> String {
        let hour = switch time {
        case .morning: RailPassportText("Morning", "清晨", "朝")
        case .day: RailPassportText("Daytime", "白天", "昼")
        case .dusk: RailPassportText("Dusk", "黃昏", "夕暮れ")
        case .night: RailPassportText("Night", "夜晚", "夜")
        case .rainyNight: RailPassportText("Rainy night", "雨夜", "雨の夜")
        }
        return hour.text(in: language)
    }

    /// The card's button: what it sets.
    public static func apply(_ spot: PostcardSpot, in language: DisplayLanguage) -> String {
        let lens = lens(of: spot), exposure = spot.recommendedEV.text
        return RailPassportText("Use \(lens), \(exposure)", "套用 \(lens)、\(exposure)", "\(lens)・\(exposure) にする").text(in: language)
    }

    // MARK: - While framing

    /// What the capsule says to do next.
    public static func text(of guidance: RailPassportPhotoEvaluator.Guidance, in language: DisplayLanguage) -> String {
        func right(_ side: RailPassportPhotoEvaluator.Step.Side) -> Bool { side == .right }
        let line = switch guidance.step {
        case .ready: RailPassportText("In frame", "可入鏡", "撮影できます")
        case .underground: RailPassportText("Underground here", "地下段拍不到", "地下区間では撮れません")
        case .tooFar(let metres):
            guidance.isOnTrain
                ? RailPassportText("Too far away for now", "還太遠", "まだ遠すぎます")
                : RailPassportText("Too far: go about \(Int(metres)) m nearer", "太遠，再靠近約 \(Int(metres)) m", "遠すぎます。あと約\(Int(metres))m近くへ")
        case .tooSmall: RailPassportText("Too small: use a longer lens", "太小，換長一點的焦段", "小さめ。長いレンズで")
        case .cutOff: RailPassportText("Cut off: use a wider lens", "超出畫面，換廣一點的焦段", "はみ出しています。広いレンズで")
        case .turn(let side, let degrees):
            right(side) ? RailPassportText("Turn right \(degrees)°", "往右轉 \(degrees)°", "右へ\(degrees)°")
                : RailPassportText("Turn left \(degrees)°", "往左轉 \(degrees)°", "左へ\(degrees)°")
        case .tiltUp: RailPassportText("Tilt up", "鏡頭往上抬", "カメラを上へ")
        case .tiltDown: RailPassportText("Tilt down", "鏡頭往下壓", "カメラを下へ")
        case .lookFromLower: RailPassportText("Look from lower down", "鏡頭放低一點", "もっと低い位置から")
        case .blocked(let side?, let degrees):
            right(side) ? RailPassportText("Blocked: go about \(degrees)° round to the right", "被擋住，往右繞約 \(degrees)°", "隠れています。右へ約\(degrees)°回って")
                : RailPassportText("Blocked: go about \(degrees)° round to the left", "被擋住，往左繞約 \(degrees)°", "隠れています。左へ約\(degrees)°回って")
        case .blocked(nil, _):
            guidance.isOnTrain ? RailPassportText("Blocked for now", "暫時被擋住", "いまは隠れています")
                : RailPassportText("Blocked from here", "這裡被擋住了", "ここからは隠れています")
        }
        return line.text(in: language)
    }

    /// What a tap on the capsule does, for VoiceOver.
    public static func tipHint(isOpen: Bool, in language: DisplayLanguage) -> String {
        (isOpen ? RailPassportText("Closes the tip.", "收起貼士。", "ヒントを閉じます。")
            : RailPassportText("Shows how to take it.", "看怎麼拍。", "撮り方を表示します。")).text(in: language)
    }

    /// The symbol before it (SF Symbols).
    public static func symbol(of step: RailPassportPhotoEvaluator.Step) -> String {
        switch step {
        case .ready: "viewfinder"
        case .underground: "tram.fill.tunnel"
        case .tooFar: "arrow.up.forward"
        case .tooSmall: "plus.magnifyingglass"
        case .cutOff: "minus.magnifyingglass"
        case .turn(.right, _): "arrow.turn.up.right"
        case .turn(.left, _): "arrow.turn.up.left"
        case .tiltUp: "arrow.up"
        case .tiltDown, .lookFromLower: "arrow.down"
        case .blocked: "building.2.fill"
        }
    }

    // MARK: - What is new

    public static func text(of event: RailPassportEvent, in language: DisplayLanguage) -> String {
        switch event {
        case .stationVisited(_, let station): return RailPassportText("Station visited: \(station)", "停靠車站：\(station)", "停車した駅：\(station)").text(in: language)
        case .postcardTaken(let id):
            let title = PostcardCatalogue.spot(landmarkID: id)?.title.text(in: language) ?? id
            return RailPassportText("Postcard collected: \(title)", "收集到明信片：\(title)", "絵はがきを獲得：\(title)").text(in: language)
        case .stampUnlocked(let id):
            let name = RailPassportStampCatalogue.stamp(id: id)?.name.text(in: language) ?? id
            return RailPassportText("City stamp unlocked: \(name)", "城市印章解鎖：\(name)", "都市スタンプを解放：\(name)").text(in: language)
        case .regionCompleted(let region):
            let title = title(of: region, in: language)
            return RailPassportText("Railway passport: \(title) complete", "鐵道護照：\(title)全部完成", "鉄道パスポート：\(title)をすべて達成").text(in: language)
        case .passportCompleted:
            return RailPassportText("Railway passport complete!", "整本鐵道護照完成！", "鉄道パスポートをすべて達成！").text(in: language)
        }
    }

    /// What the photo mode says of a picture that added something: its
    /// postcards, and the rarest thing they completed; or that it could
    /// not be kept. `nil` for nothing to say.
    public static func text(of saved: RailPassportStore.SaveResult, in language: DisplayLanguage) -> String? {
        switch saved.status {
        case .readOnly(.newerVersion): return text(of: RailPassportStore.Notice.newerVersion, in: language)
        case .readOnly: return text(of: RailPassportStore.Notice.unreadable, in: language)
        case .failed: return text(of: RailPassportStore.Notice.notSaved, in: language)
        case .written, .unchanged: break
        }
        let taken = saved.events.filter { if case .postcardTaken = $0 { true } else { false } }
        var lines = taken.count > 1
            ? [RailPassportText("\(taken.count) postcards collected", "收集到 \(taken.count) 張明信片", "絵はがきを\(taken.count)枚獲得").text(in: language)]
            : taken.map { text(of: $0, in: language) }
        if let rarest = saved.events.last(where: \.isMilestone) { lines.append(text(of: rarest, in: language)) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What is said of the passport's file.
    public static func text(of notice: RailPassportStore.Notice, in language: DisplayLanguage) -> String {
        let line = switch notice {
        case .newerVersion:
            RailPassportText("A newer version of the game keeps this passport. Update the game to add to it.",
                             "這本鐵道護照是較新版本的遊戲記錄的。更新遊戲，就能繼續收集。",
                             "この鉄道パスポートは新しいバージョンのゲームで記録されています。ゲームを更新すると続けられます。")
        case .unreadable:
            RailPassportText("The railway passport cannot be read right now. Open it again later.",
                             "現在讀不到鐵道護照的紀錄，請稍後再打開一次。",
                             "いまは鉄道パスポートの記録を読み込めません。後でもう一度開いてください。")
        case .startedAgain:
            RailPassportText("The railway passport was damaged, so it begins again from the stations your trains served.",
                             "鐵道護照的紀錄損壞了，已從列車停靠過的車站重新開始。",
                             "鉄道パスポートの記録が壊れていたため、列車が停車した駅から新しく始めました。")
        case .notSaved:
            RailPassportText("The railway passport could not be saved. Check that the device has free space.",
                             "鐵道護照沒有存起來，請確認裝置還有空間。",
                             "鉄道パスポートを保存できませんでした。端末の空き容量を確かめてください。")
        }
        return line.text(in: language)
    }
}
