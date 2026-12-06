import GameCore

// Decision 1206: high-speed (60× and faster) operational UX guardrail.
//
// While running at 60×, 600×, 1200× or 6000×, a severe incident (a deadlocked
// or blocked train, an overflowing station, or an insolvency countdown) can
// snowball across a large network before the player reacts. Instead of a
// blocking modal or an abrupt pause, the guardrail smoothly steps the clock
// down to 10× (``HighSpeedGuardrail/safeSpeed``) and surfaces a non-blocking
// banner with the exact cause, a one-tap jump to the incident, and a one-tap
// button to return to the previous speed.
//
// Purely screen / session state (settings live on the device via UserDefaults);
// nothing is stored in ``SavedGame``.

/// Automatic slowdown guardrail and non-blocking alert model for high-speed
/// play (60× and faster; decision 1206).
public enum HighSpeedGuardrail {
    /// Fastest speed that runs without triggering the high-speed guardrail is
    /// below this threshold; 60× and faster are guarded.
    public static let triggerSpeed: GameSpeed = .x60

    /// The safe observation speed the guardrail steps down to instead of a
    /// full pause.
    public static let safeSpeed: GameSpeed = .x10

    /// Whether `speed` is high enough (60× or faster) for the guardrail to
    /// watch and step down.
    public static func isHighSpeed(_ speed: GameSpeed) -> Bool {
        speed.tenthsPerTick >= triggerSpeed.tenthsPerTick
    }

    /// Severe operational incident categories watched at high speed.
    public enum Category: String, CaseIterable, Hashable, Sendable, Identifiable {
        /// A train is deadlocked, blocked by a stopped train, or held with no path.
        case trainStuck
        /// A station reached full passenger capacity and passengers are leaving.
        case stationFull
        /// Cash stayed below zero in a challenge with an active insolvency countdown.
        case cashCrisis

        public var id: String { rawValue }

        /// Lower number means higher urgency when multiple incidents happen in
        /// the same tick.
        public var priority: Int {
            switch self {
            case .trainStuck: 0
            case .stationFull: 1
            case .cashCrisis: 2
            }
        }

        public var symbolName: String {
            switch self {
            case .trainStuck: "tram.fill"
            case .stationFull: "person.3.fill"
            case .cashCrisis: "banknote.fill"
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .trainStuck: language.text("Stuck trains", "列車卡住")
            case .stationFull: language.text("Full stations", "車站客滿")
            case .cashCrisis: language.text("Cash crisis", "資金危機")
            }
        }

        /// Maps a ``MapAlert/Kind`` to its guardrail category, or `nil` for
        /// non-severe informational alerts.
        public static func from(_ kind: MapAlert.Kind) -> Category? {
            switch kind {
            case .trainStuck: .trainStuck
            case .full: .stationFull
            case .insolvency: .cashCrisis
            case .crowded, .lineWithoutTrains, .lineLosingMoney, .materialsShort, .sightWithoutStation:
                nil
            }
        }
    }

    /// Per-device preferences for which incidents trigger high-speed
    /// auto-slowdown.
    public struct Settings: Equatable, Sendable {
        public var enabled: Bool
        public var trainStuck: Bool
        public var stationFull: Bool
        public var cashCrisis: Bool

        public init(enabled: Bool, trainStuck: Bool = true, stationFull: Bool = true, cashCrisis: Bool = true) {
            self.enabled = enabled
            self.trainStuck = trainStuck
            self.stationFull = stationFull
            self.cashCrisis = cashCrisis
        }

        public static let allOn = Settings(enabled: true, trainStuck: true, stationFull: true, cashCrisis: true)
        public static let off = Settings(enabled: false, trainStuck: true, stationFull: true, cashCrisis: true)

        public func monitors(_ category: Category) -> Bool {
            guard enabled else { return false }
            switch category {
            case .trainStuck: return trainStuck
            case .stationFull: return stationFull
            case .cashCrisis: return cashCrisis
            }
        }

        public mutating func set(_ category: Category, enabled value: Bool) {
            switch category {
            case .trainStuck: trainStuck = value
            case .stationFull: stationFull = value
            case .cashCrisis: cashCrisis = value
            }
        }
    }

    /// A non-blocking notice shown after the guardrail stepped the game down
    /// from a high speed to ``HighSpeedGuardrail/safeSpeed``.
    public struct Notice: Equatable, Sendable, Identifiable {
        public let alert: MapAlert
        public let category: Category
        public let subject: String
        public let previousSpeed: GameSpeed
        public let slowedTo: GameSpeed
        public let triggeredAt: GameTime

        public var id: MapAlert.ID { alert.id }

        public init(
            alert: MapAlert,
            category: Category,
            subject: String,
            previousSpeed: GameSpeed,
            slowedTo: GameSpeed = HighSpeedGuardrail.safeSpeed,
            triggeredAt: GameTime
        ) {
            self.alert = alert
            self.category = category
            self.subject = subject
            self.previousSpeed = previousSpeed
            self.slowedTo = slowedTo
            self.triggeredAt = triggeredAt
        }

        /// Compact banner headline naming the speed transition and subject.
        public func headline(in language: DisplayLanguage) -> String {
            let from = previousSpeed.label(in: language)
            let to = slowedTo.label(in: language)
            switch category {
            case .trainStuck:
                return language.text("\(from) → \(to) · \(subject) stuck", "\(from) → \(to) · \(subject) 卡住了")
            case .stationFull:
                return language.text("\(from) → \(to) · \(subject) full", "\(from) → \(to) · \(subject) 客滿")
            case .cashCrisis:
                return language.text("\(from) → \(to) · Cash crisis", "\(from) → \(to) · 資金危機")
            }
        }

        /// Clear explanation of why the game slowed down.
        public func detail(in language: DisplayLanguage) -> String {
            switch alert.kind {
            case .trainStuck:
                language.text(
                    "\(subject) is blocked or waiting in a deadlock. Slowed down so you can clear it.",
                    "\(subject) 被擋住或發生死結。已自動降速方便處理。"
                )
            case .full(let waiting):
                language.text(
                    "\(subject) is full (\(waiting.groupedText) waiting) and passengers are leaving.",
                    "\(subject) 已經客滿（\(waiting.groupedText) 人候車），旅客正在離開。"
                )
            case .insolvency(let days):
                language.text(
                    "Cash is below zero with \(days) day\(days == 1 ? "" : "s") left before insolvency.",
                    "現金低於零，再 \(days) 天就會破產。"
                )
            default:
                language.text("Slowed down so you can inspect this alert.", "已自動降速，方便前往查看。")
            }
        }

        /// Verb-first primary action button label.
        public func jumpTitle(in language: DisplayLanguage) -> String {
            switch category {
            case .trainStuck: language.text("Go to Train", "前往列車")
            case .stationFull: language.text("Go to Station", "前往車站")
            case .cashCrisis: language.text("Open Finance", "查看財務")
            }
        }

        /// Secondary button label to return to the pre-slowdown speed.
        public func resumeTitle(in language: DisplayLanguage) -> String {
            let previous = previousSpeed.label(in: language)
            return language.text("Back to \(previous)", "恢復 \(previous)")
        }

        /// Accessibility label for dismissing the guardrail banner.
        public func dismissTitle(in language: DisplayLanguage) -> String {
            language.text("Dismiss slowdown notice", "關閉降速提示")
        }
    }

    /// Stateful watcher that fires at most once per active incident and resets
    /// once that incident clears from the network.
    public struct Watch: Equatable, Sendable {
        private var acknowledged: Set<MapAlert.ID> = []

        public init() {}

        public mutating func reset() {
            acknowledged.removeAll()
        }

        public mutating func acknowledge(_ id: MapAlert.ID) {
            acknowledged.insert(id)
        }

        /// Evaluates active `alerts` at `speed` and returns a ``Notice`` when
        /// the guardrail should step the game down.
        public mutating func evaluate(
            alerts: [MapAlert],
            speed: GameSpeed,
            settings: Settings,
            world: GameWorld,
            now: GameTime,
            language: DisplayLanguage
        ) -> Notice? {
            let activeIDs = Set(alerts.map(\.id))
            acknowledged.formIntersection(activeIDs)

            guard settings.enabled, HighSpeedGuardrail.isHighSpeed(speed) else { return nil }

            let candidates: [(index: Int, alert: MapAlert, category: Category)] = alerts.enumerated().compactMap { index, alert in
                guard let category = Category.from(alert.kind),
                      settings.monitors(category),
                      !acknowledged.contains(alert.id) else { return nil }
                return (index, alert, category)
            }
            guard let chosen = candidates.min(by: { lhs, rhs in
                if lhs.category.priority != rhs.category.priority {
                    return lhs.category.priority < rhs.category.priority
                }
                return lhs.index < rhs.index
            }) else { return nil }

            acknowledged.insert(chosen.alert.id)
            let subject = Self.subject(of: chosen.alert, in: world, language: language)
            return Notice(
                alert: chosen.alert,
                category: chosen.category,
                subject: subject,
                previousSpeed: speed,
                slowedTo: HighSpeedGuardrail.safeSpeed,
                triggeredAt: now
            )
        }

        private static func subject(of alert: MapAlert, in world: GameWorld, language: DisplayLanguage) -> String {
            switch alert.kind {
            case .trainStuck(let id):
                return world.train(id: id)?.name ?? language.text("Train", "列車")
            case .full, .crowded, .materialsShort:
                if let stationID = alert.station, let name = world.station(id: stationID)?.name {
                    return name
                }
                return language.text("Station", "車站")
            case .insolvency:
                return language.text("Cash", "現金")
            default:
                return language.text("Alert", "警訊")
            }
        }
    }

    // MARK: - Settings copy

    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Auto-slow at 60× and faster", "60× 以上異常自動降速")
    }

    public static func settingFooter(in language: DisplayLanguage) -> String {
        language.text(
            "When running at 60× or faster, automatically steps down to 10× without pausing if a train gets stuck, a station fills up, or cash enters insolvency.",
            "以 60× 以上高速運轉時，若發生列車卡住、車站客滿或資金危機，會自動降速到 10× 而不彈窗暫停。"
        )
    }
}

extension GameSession {
    /// Evaluates active severe alerts after a simulation step and steps high
    /// speed (60× and faster) safely down to 10× when needed (decision 1206).
    func observeHighSpeedGuardrail() {
        guard highSpeedGuardrailSettings.enabled,
              !world.clock.isPaused,
              HighSpeedGuardrail.isHighSpeed(world.clock.speed),
              tutorial == nil,
              nightSkipRun == nil,
              !news.isDemo,
              !isLayingDemoRealLines
        else { return }

        let alerts = world.mapAlerts() + situationAlerts
        guard let notice = highSpeedGuardrailWatch.evaluate(
            alerts: alerts,
            speed: world.clock.speed,
            settings: highSpeedGuardrailSettings,
            world: world,
            now: world.clock.now,
            language: language
        ) else { return }

        setRunningSpeed(notice.slowedTo)
        highSpeedGuardrailNotice = notice
    }

    /// Jumps to the station, train or panel behind ``highSpeedGuardrailNotice``
    /// and clears the banner. Returns whether the Lines panel should open.
    @discardableResult
    public func goToHighSpeedGuardrailNotice() -> Bool {
        guard let notice = highSpeedGuardrailNotice else { return false }
        highSpeedGuardrailNotice = nil
        return respond(to: notice.alert)
    }

    /// Restores the speed the game ran at before the guardrail slowed it down
    /// and dismisses the banner.
    public func resumeSpeedAfterGuardrail() {
        guard let notice = highSpeedGuardrailNotice else { return }
        highSpeedGuardrailNotice = nil
        setSpeed(notice.previousSpeed)
    }

    /// Dismisses the active high-speed guardrail notice while keeping the
    /// current safe speed.
    public func dismissHighSpeedGuardrailNotice() {
        highSpeedGuardrailNotice = nil
    }

    /// Mutes one incident category from triggering automatic high-speed
    /// slowdowns and dismisses the active notice.
    public func muteHighSpeedGuardrailCategory(_ category: HighSpeedGuardrail.Category) {
        highSpeedGuardrailSettings.set(category, enabled: false)
        highSpeedGuardrailNotice = nil
    }

    /// Clears a stale slowdown notice once the player manually picks another
    /// speed.
    func clearHighSpeedGuardrailOnManualSpeedChange(_ speed: GameSpeed) {
        if let notice = highSpeedGuardrailNotice, speed != notice.slowedTo {
            highSpeedGuardrailNotice = nil
        }
    }
}
