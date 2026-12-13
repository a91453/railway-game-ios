import GameCore

/// What "Report a Problem" in the settings and the game menu shares
/// (ARCHITECTURE decision 127): a note for the player to fill in, with what a fix needs to know
/// already written under it: the app's version and build, the system and
/// the device, and, from a game, what is in it. The player chooses where it
/// goes (Mail, Messages, Notes …) in the share sheet; the app names no
/// recipient and adds nothing personal.
///
/// The references have none to port (gap): `Ci/` is a website.
public struct ProblemReport: Hashable, Sendable {
    /// The app's version (`CFBundleShortVersionString`) and build
    /// (`CFBundleVersion`).
    public let version: String
    public let build: String
    /// "iOS 26.0", and the device's model identifier ("iPhone17,1").
    public let system: String
    public let device: String
    /// What is in the game it was sent from (``GameSession/problemReportGame``),
    /// or `nil` from the start screen.
    public let game: String?
    /// Decision 266, later: the lessons played on this device, their
    /// minutes and where they were left (``GameLauncher/lessonReport(in:)``),
    /// or `nil`.
    public let lessons: String?
    /// Decision 417: the 3D map's look and the rung it climbed to on this
    /// device (``Map3DLoadGovernor/report(_:)``), or `nil`.
    public let map3D: String?
    /// Decision 776, later: how the cities' map pack downloads stand
    /// (``MapPackDownloads/report(of:)``), or `nil`.
    public let mapPacks: String?

    /// Decision 573 (player report 111.1, "it put no address in: where do
    /// I send it?"): where a note goes. The app names no address of its own
    /// (the code is public). A tester (`testing`, the app's
    /// `TestBuild.isTest`) has the feedback address on the app's page in
    /// TestFlight; a player of the App Store's build (REVIEW-L37, 0.7.0)
    /// has the support link on the game's App Store page, and no TestFlight.
    /// Decision 1423: `testing` is decided when the app is compiled (a
    /// build with `DEBUG` or `TEST_SWITCHES`), so the build sent for
    /// review and sold in the App Store always passes `false` and never
    /// names TestFlight, however it was installed.
    public static func whereToSend(in language: DisplayLanguage, testing: Bool) -> String {
        guard testing else {
            return language.text(
                "Where to send it: the game's page in the App Store has an App Support link; send it there.",
                "寄到哪裡：App Store 這個遊戲的頁面上有「App 支援」連結，照那裡的方式寄出即可。"
            )
        }
        return language.text(
            "Where to send it: testing in TestFlight? Take a screenshot and send it as feedback from TestFlight. To attach the save, choose Mail in the share menu and send it to the feedback address on this app's page in the TestFlight app.",
            "寄到哪裡：用 TestFlight 測試的話，截圖後在 TestFlight 送出回饋即可。要附上存檔時，在分享選單選「郵件」，寄到 TestFlight App 裡這個 App 頁面上的回饋信箱。"
        )
    }

    public init(
        version: String, build: String, system: String, device: String, game: String? = nil, lessons: String? = nil, map3D: String? = nil,
        mapPacks: String? = nil
    ) {
        self.version = version
        self.build = build
        self.system = system
        self.device = device
        self.game = game
        self.lessons = lessons
        self.map3D = map3D
        self.mapPacks = mapPacks
    }

    /// "0.4.0 (12)": the version and, in brackets, the build.
    public var versionText: String {
        "\(version) (\(build))"
    }

    /// The subject of the note: the app's name and version.
    public func subject(in language: DisplayLanguage) -> String {
        language.text("\(GameBrand.current.english) \(versionText): a problem", "\(GameBrand.current.chinese) \(versionText)：問題回報")
    }

    /// The note: three questions for the player, then the details.
    public func text(in language: DisplayLanguage) -> String {
        var lines = [
            language.text("What happened?", "發生了什麼事？"),
            "",
            "",
            language.text("What did you expect?", "原本預期會怎樣？"),
            "",
            "",
            language.text("How can it be made to happen again?", "怎麼做可以再發生一次？"),
            "",
            "",
            "—",
            language.text("Version: \(versionText)", "版本：\(versionText)"),
            language.text("System: \(system), \(device)", "系統：\(system)，\(device)"),
        ]
        if let game {
            lines.append(language.text("Game: \(game)", "遊戲：\(game)"))
        }
        if let lessons {
            lines.append(language.text("Lessons: \(lessons)", "入門：\(lessons)"))
        }
        if let map3D {
            lines.append(language.text("3D map: \(map3D)", "3D 地圖：\(map3D)"))
        }
        if let mapPacks {
            lines.append(language.text("Map packs: \(mapPacks)", "地圖包：\(mapPacks)"))
        }
        return lines.joined(separator: "\n")
    }
}

extension GameSession {
    /// What the game holds, in one line for a problem report (decision
    /// 127): the map, the scenario's id if one is played, the time, the
    /// money and how much is built, and the save version it would be
    /// written in.
    public var problemReportGame: String {
        let map: String
        if world.geoAnchor == nil {
            map = language.text("blank map", "空白地圖")
        } else {
            map = language.text("real-world map", "實景地圖")
        }
        let mode = world.accounts.mode == .free ? language.text("free", "自由") : language.text("managed", "經營")
        var parts = [
            "\(map) · \(mode)",
            world.clock.displayText(in: language),
            world.economy.balance.moneyText,
            language.text(
                "\(world.stations.count) stations, \(world.lines.count) lines, \(world.trains.count) trains",
                "\(world.stations.count) 站、\(world.lines.count) 條路線、\(world.trains.count) 列車"
            ),
            language.text("save version \(SavedGame.currentVersion)", "存檔版本 \(SavedGame.currentVersion)"),
        ]
        if let scenario = world.scenario {
            parts.insert(scenario.scenario.id, at: 1)
        }
        return parts.joined(separator: " · ")
    }
}
