import GameCore

// Presentation of the optional long-term career goal and its one-time
// completion moment (decision 1072): new-game choice, progress display in the
// goals panel, and the celebration/credits summary when reached.

extension NewGameOptions {
    /// The long-term career goal chosen on the new-game options screen
    /// (decision 1072). Default is ``none`` (open play); none of the choices
    /// has a deadline or can be failed.
    public enum CareerGoalChoice: String, CaseIterable, Codable, Sendable {
        case none
        case population
        case equity
        case fullMuseum
        case allLinesProfitable
        case acquireAllRealLines

        /// The ``CareerGoal`` this choice sets on a new world, or `nil` for
        /// open play without a career goal.
        public var careerGoal: CareerGoal? {
            switch self {
            case .none: nil
            case .population: .population(CareerGoal.defaultPopulationTarget)
            case .equity: .equity(CareerGoal.defaultEquityTarget)
            case .fullMuseum: .fullMuseum
            case .allLinesProfitable: .allLinesProfitable(minimumLines: CareerGoal.defaultProfitableLineCount)
            case .acquireAllRealLines: .acquireAllRealLines
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .none:
                return language.text("None (Open Play)", "無（自由經營）")
            case .population:
                let count = CareerGoal.defaultPopulationTarget.groupedText
                return language.text("Population \(count)", "城市人口達 \(count) 人")
            case .equity:
                let amount = CareerGoal.defaultEquityTarget.compactText(in: language)
                return language.text("Company equity \(amount)", "公司淨值達 \(amount)")
            case .fullMuseum:
                return language.text("Full railway museum", "鐵道博物館展滿")
            case .allLinesProfitable:
                let count = CareerGoal.defaultProfitableLineCount
                return language.text("All lines profitable (\(count)+ lines)", "全線黑字（至少 \(count) 條營運路線）")
            case .acquireAllRealLines:
                return language.text("Acquire all real lines", "收購整張地圖的真實路線")
            }
        }

        public func detail(in language: DisplayLanguage) -> String {
            switch self {
            case .none:
                return language.text(
                    "Play at your own pace with no long-term milestone.",
                    "不設長期里程碑，照自己的步調自由經營。"
                )
            case .population:
                let count = CareerGoal.defaultPopulationTarget.groupedText
                return language.text(
                    "Grow the map's towns to \(count) residents.",
                    "帶動沿線城鎮發展，讓地圖總人口達到 \(count) 人。"
                )
            case .equity:
                let amount = CareerGoal.defaultEquityTarget.compactText(in: language)
                return language.text(
                    "Build a company with net worth of at least \(amount).",
                    "穩健累積資產，讓公司淨值達到 \(amount)。"
                )
            case .fullMuseum:
                let count = Tourism.exhibitsCounted
                return language.text(
                    "Build a railway museum and exhibit \(count) different train types.",
                    "興建鐵道博物館，並收滿 \(count) 種不同車型展示。"
                )
            case .allLinesProfitable:
                let count = CareerGoal.defaultProfitableLineCount
                return language.text(
                    "Run at least \(count) passenger lines with every operating line turning a profit.",
                    "同時營運至少 \(count) 條客運路線，且所有營運中路線全數獲利。"
                )
            case .acquireAllRealLines:
                return language.text(
                    "On a real-world map, acquire every real railway line available for sale.",
                    "在實景地圖上，收購地圖內所有可收購的真實鐵道路線。"
                )
            }
        }
    }
}

extension CareerGoal {
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .population(let count):
            return language.text("Population \(count.groupedText)", "城市人口達 \(count.groupedText) 人")
        case .equity(let amount):
            let text = amount.compactText(in: language)
            return language.text("Company equity \(text)", "公司淨值達 \(text)")
        case .fullMuseum:
            return language.text("Full railway museum", "鐵道博物館展滿")
        case .allLinesProfitable(let minimumLines):
            return language.text("All lines profitable (\(minimumLines)+ lines)", "全線黑字（至少 \(minimumLines) 條營運路線）")
        case .acquireAllRealLines:
            return language.text("Acquire all real lines", "收購整張地圖的真實路線")
        }
    }

    public func detail(in language: DisplayLanguage) -> String {
        switch self {
        case .population(let count):
            return language.text(
                "Grow the map's towns to \(count.groupedText) residents.",
                "帶動沿線城鎮發展，讓地圖總人口達到 \(count.groupedText) 人。"
            )
        case .equity(let amount):
            let text = amount.compactText(in: language)
            return language.text(
                "Build a company with net worth of at least \(text).",
                "穩健累積資產，讓公司淨值達到 \(text)。"
            )
        case .fullMuseum:
            let count = Tourism.exhibitsCounted
            return language.text(
                "Build a railway museum and exhibit \(count) different train types.",
                "興建鐵道博物館，並收滿 \(count) 種不同車型展示。"
            )
        case .allLinesProfitable(let minimumLines):
            return language.text(
                "Run at least \(minimumLines) passenger lines with every operating line turning a profit.",
                "同時營運至少 \(minimumLines) 條客運路線，且所有營運中路線全數獲利。"
            )
        case .acquireAllRealLines:
            return language.text(
                "Acquire every real railway line available for sale on this map.",
                "收購這張地圖內所有可收購的真實鐵道路線。"
            )
        }
    }
}

/// How far the game's optional career goal stands right now (decision 1072).
public struct CareerGoalProgress: Equatable, Sendable {
    public let goal: CareerGoal
    public let title: String
    public let detail: String
    public let progressText: String
    public let fraction: Double
    public let achievedDay: Int64?
    public let creditsShown: Bool

    public var isAchieved: Bool { achievedDay != nil }

    public init?(world: GameWorld, remainingAcquirableRealLines: Int? = nil, in language: DisplayLanguage) {
        guard let state = world.careerGoal else { return nil }
        goal = state.goal
        title = state.goal.title(in: language)
        detail = state.goal.detail(in: language)
        achievedDay = state.achievedDay
        creditsShown = state.creditsShown

        switch state.goal {
        case .population(let target):
            let current = world.totalResidents()
            progressText = "\(current.groupedText) / \(target.groupedText)"
            fraction = state.isAchieved ? 1 : Self.clampedFraction(Double(current) / Double(max(1, target)))
        case .equity(let target):
            let current = world.balanceSheet().equity
            progressText = "\(current.compactText(in: language)) / \(target.compactText(in: language))"
            fraction = state.isAchieved ? 1 : Self.clampedFraction(Double(current.amount) / Double(max(1, target.amount)))
        case .fullMuseum:
            let current = world.railwayMuseum?.exhibits.count ?? 0
            let target = Tourism.exhibitsCounted
            progressText = language.text(
                "\(current) / \(target) train types on show",
                "已展示 \(current) / \(target) 種車型"
            )
            fraction = state.isAchieved ? 1 : Self.clampedFraction(Double(current) / Double(max(1, target)))
        case .allLinesProfitable(let minimumLines):
            let summary = world.profitableOperatingLineSummary()
            let denominator = max(minimumLines, summary.operating)
            progressText = language.text(
                "\(summary.profitable) / \(denominator) operating lines profitable",
                "獲利路線 \(summary.profitable) / \(denominator) 條"
            )
            fraction = state.isAchieved ? 1 : Self.clampedFraction(Double(summary.profitable) / Double(max(1, denominator)))
        case .acquireAllRealLines:
            let acquired = world.acquisitions.count { $0.kind == .railway }
            if let remaining = remainingAcquirableRealLines {
                let total = acquired + remaining
                if total > 0 {
                    progressText = language.text(
                        "\(acquired) / \(total) real lines acquired",
                        "已收購 \(acquired) / \(total) 條真實路線"
                    )
                    fraction = state.isAchieved ? 1 : Self.clampedFraction(Double(acquired) / Double(total))
                } else {
                    progressText = language.text(
                        "No real lines on sale on this map",
                        "這張地圖沒有可收購的真實路線"
                    )
                    fraction = state.isAchieved ? 1 : 0
                }
            } else {
                progressText = language.text(
                    "\(acquired) real lines acquired",
                    "已收購 \(acquired) 條真實路線"
                )
                fraction = state.isAchieved ? 1 : 0
            }
        }
    }

    private static func clampedFraction(_ value: Double) -> Double {
        max(0, min(1, value))
    }
}

/// The one-time celebration summary shown alongside credits when a career goal
/// is reached (decision 1072).
public struct CareerGoalCelebration: Equatable, Sendable {
    public struct Stat: Equatable, Identifiable, Sendable {
        public let id: String
        public let label: String
        public let value: String
    }

    public let goalTitle: String
    public let headline: String
    public let message: String
    public let achievedDayText: String
    public let stats: [Stat]

    public init?(world: GameWorld, remainingAcquirableRealLines: Int? = nil, in language: DisplayLanguage) {
        guard let state = world.careerGoal, let day = state.achievedDay else { return nil }
        goalTitle = state.goal.title(in: language)
        headline = language.text("Career Goal Reached", "達成經營志向")
        message = language.text(
            "You reached your long-term goal. Thank you for running this railway — close this screen anytime to keep playing.",
            "你達成了這局的長期經營志向。謝謝你用心經營這條鐵路——關閉畫面後就能繼續玩下去。"
        )
        let shownDay = day + 1
        achievedDayText = language.text("Reached on Day \(shownDay)", "於第 \(shownDay) 天達成")

        var rows: [Stat] = [
            Stat(
                id: "population",
                label: language.text("Residents", "城市人口"),
                value: world.totalResidents().groupedText
            ),
            Stat(
                id: "equity",
                label: language.text("Company equity", "公司淨值"),
                value: world.balanceSheet().equity.compactText(in: language)
            ),
            Stat(
                id: "lines",
                label: language.text("Operating lines", "營運中路線"),
                value: "\(world.lines.count { !$0.isFreight && !$0.assignedTrains.isEmpty })"
            ),
        ]
        if let museum = world.railwayMuseum {
            rows.append(Stat(
                id: "museum",
                label: language.text("Museum exhibits", "博物館展品"),
                value: "\(museum.exhibits.count) / \(Tourism.exhibitsCounted)"
            ))
        }
        let acquired = world.acquisitions.count { $0.kind == .railway }
        if acquired > 0 || state.goal == .acquireAllRealLines {
            let total = remainingAcquirableRealLines.map { acquired + $0 }
            let value = total.map { "\($0 > 0 ? "\(acquired) / \($0)" : "\(acquired)")" } ?? "\(acquired)"
            rows.append(Stat(
                id: "realLines",
                label: language.text("Real lines acquired", "已收購真實路線"),
                value: value
            ))
        }
        stats = rows
    }
}
