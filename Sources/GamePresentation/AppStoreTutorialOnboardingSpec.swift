// Decision 1523 (APPSTORE-TUTORIAL-ONBOARDING-PACING-SPEC): the App Store
// 1.0 first-run tutorial as a contract: eight steps from moving the map to
// the first fare and the timetable, each with its prerequisite, the game
// event that finishes it and a time budget (all eight within five
// minutes); a skip that works from every step; a replay from Settings that
// runs in a sandbox and never writes the player's own save; a rescue for
// the four ways a new player gets stuck (out of money, a needed building
// deleted, the camera lost off the map, no progress for a while); and the
// length and reading pace of the tutorial's cards in Traditional Chinese,
// Japanese and English, one card at a time.
//
// Data and checks only: the app's tutorial (`Tutorial`, `TutorialSession`,
// `TutorialCardPlacement`) does not read it yet, and GameCore knows nothing
// of it. No save, golden scenario, replay or GameCore type changes. Every
// value is a whole number (seconds `s`, characters, points `pt`, yuan,
// permille), so ``AppStoreTutorialOnboardingEngine`` gives the same answer
// on every platform, and
// `tools/ui-checks/tutorial_onboarding_pacing_audit.py --check` reads the
// rows of this file and recomputes them in Python.
//
// The idle thresholds, card length limits, rescue grant, step costs and
// budgets are game defaults (``AppStoreTutorialOnboardingSpec/Certainty/gameDefault``)
// that no player test has tuned yet; they are all in
// ``AppStoreTutorialOnboardingRegistry/pendingItems``.

import Foundation

/// The types of decision 1523's tutorial contract.
public enum AppStoreTutorialOnboardingSpec {
    /// How sure a number is.
    public enum Certainty: String, CaseIterable, Codable, Sendable {
        /// A formula, or a value derived from others by one: exact.
        case exactMath
        /// A published device fact (the iPhone SE's screen in points).
        case deviceSpec
        /// A value this project chose; to be tuned in player tests.
        case gameDefault
    }

    /// The eight steps of the tutorial, in order.
    public enum StepID: String, CaseIterable, Codable, Sendable {
        case step01CameraPanZoom
        case step02BuildFirstStation
        case step03LayFirstTrack
        case step04PlaceDepot
        case step05BuyFirstTrain
        case step06AssignRouteAndDepart
        case step07WatchFirstFareIncome
        case step08OpenTimetableAndRealMap
    }

    /// The game event that finishes a step.
    public enum GameEvent: String, CaseIterable, Codable, Sendable {
        case cameraPannedAndZoomed
        case stationBuilt
        case trackLaid
        case depotPlaced
        case trainBought
        case trainDeparted
        case fareCollected
        case timetableAndRealMapOpened
    }

    /// What a step builds, and what later steps need to still be there.
    public enum AssetKind: String, CaseIterable, Codable, Sendable {
        case station
        case track
        case depot
        case train
        /// The train assigned to the line and running.
        case route
    }

    /// The tutorial's three languages.
    public enum Language: String, CaseIterable, Codable, Sendable {
        case zhHant
        case ja
        case en
    }

    /// What a card on screen is for. A card replaces the one on screen only
    /// when its priority is higher.
    public enum CalloutKind: String, CaseIterable, Codable, Sendable {
        case step
        case hint
        case rescue

        public var priority: Int {
            switch self {
            case .step: return 1
            case .hint: return 2
            case .rescue: return 3
            }
        }
    }

    /// The device a scenario was written for. The rules are the same on
    /// both; the iPhone SE's screen is the strictest and sets the card
    /// geometry.
    public enum Device: String, CaseIterable, Codable, Sendable {
        case iPhone
        case iPad
    }

    /// The four ways a new player gets stuck in the tutorial.
    public enum StuckSituation: String, CaseIterable, Codable, Sendable {
        case balanceBelowStepCost
        case requiredAssetDeleted
        case cameraLostOffMap
        case inactivityProlonged
    }

    /// Who a card belongs to: a step, or a rescue.
    public enum CardOwner: String, CaseIterable, Codable, Sendable {
        case step01CameraPanZoom
        case step02BuildFirstStation
        case step03LayFirstTrack
        case step04PlaceDepot
        case step05BuyFirstTrain
        case step06AssignRouteAndDepart
        case step07WatchFirstFareIncome
        case step08OpenTimetableAndRealMap
        case rescueGrant
        case rescueRewind
        case rescueReturnHome
        case rescueOffer
    }

    /// One tutorial step.
    public struct Step: Equatable, Codable, Sendable {
        public var id: StepID
        /// 1 to 8.
        public var order: Int
        /// The step that must be done first (`nil` for the first).
        public var prerequisite: StepID?
        /// The game event that finishes it.
        public var requiredEvent: GameEvent
        /// What must still exist while the player is on this step: every
        /// asset an earlier step built.
        public var requiresAssets: [AssetKind]
        /// What finishing it builds, if anything.
        public var producesAsset: AssetKind?
        /// What the step costs the player, in yuan (0: free).
        public var costYuan: Int
        /// How long a new player should take, in seconds.
        public var budgetSec: Int
    }

    /// A tunable number with its unit and certainty.
    public struct Tunable: Equatable, Codable, Sendable {
        public var id: String
        public var value: Int
        public var unit: String
        public var certainty: Certainty
        public var note: String
    }

    /// An exact formula of the contract.
    public struct Formula: Equatable, Codable, Sendable {
        public var id: String
        public var expression: String
        public var certainty: Certainty
    }

    /// One tutorial card's text in one language.
    public struct Card: Equatable, Codable, Sendable {
        public var owner: CardOwner
        public var language: Language
        public var text: String
    }

    /// A playtest scenario: the actions a player takes (tokens, see
    /// ``AppStoreTutorialOnboardingEngine/Action/init(token:)``) and the
    /// state they end in (``AppStoreTutorialOnboardingEngine/outcome(_:)``).
    public struct Scenario: Equatable, Codable, Sendable {
        public var id: String
        public var device: Device
        public var title: String
        public var actions: [String]
        public var expected: String
    }

    /// A reference case: one input line for
    /// ``AppStoreTutorialOnboardingEngine/runCase(_:)`` and its exact
    /// output, which the Python audit computes too.
    public struct StandardCase: Equatable, Codable, Sendable {
        public var id: String
        public var input: String
        public var expected: String
    }
}

/// Decision 1523's numbers, steps, cards, scenarios and reference cases.
public enum AppStoreTutorialOnboardingRegistry {
    public typealias Spec = AppStoreTutorialOnboardingSpec

    // MARK: Time

    public static let tutorialBudgetLimitSec = 300
    public static let idleArrowSec = 20
    public static let idleDemoSec = 45
    public static let idleOfferSec = 90

    // MARK: Money

    public static let startingBalanceYuan = 150_000
    public static let rescueGrantPermille = 1_500

    // MARK: Card length and pace

    public static let zhHantHardLimit = 36
    public static let jaHardLimit = 42
    public static let enHardLimit = 120
    public static let zhHantSoftLimit = 30
    public static let jaSoftLimit = 36
    public static let enSoftLimit = 100
    public static let maxConcurrentCallouts = 1
    public static let zhHantReadPerSec = 6
    public static let jaReadPerSec = 7
    public static let enReadPerSec = 15
    public static let minDwellSec = 3
    public static let collapseGraceSec = 6

    // MARK: Card geometry (iPhone SE, the narrowest supported screen)

    public static let screenWidthPt = 375
    public static let screenHeightPt = 667
    public static let cardSideMarginPt = 16
    public static let cardPaddingPt = 16
    public static let cjkGlyphPt = 17
    public static let latinGlyphPt = 9
    public static let lineHeightPt = 22
    public static let titleLinePt = 22
    public static let buttonRowPt = 44
    public static let topReservedPt = 64
    public static let toolbarPt = 96
    public static let minFreeMapPt = 300

    // MARK: Tutorial map (metres)

    public static let mapMinX = 0
    public static let mapMaxX = 4_000
    public static let mapMinY = 0
    public static let mapMaxY = 3_000
    public static let homeX = 1_200
    public static let homeY = 900

    // MARK: Steps

    public static let steps: [Spec.Step] = [
        Spec.Step(id: .step01CameraPanZoom, order: 1, prerequisite: nil, requiredEvent: .cameraPannedAndZoomed, requiresAssets: [], producesAsset: nil, costYuan: 0, budgetSec: 20),
        Spec.Step(id: .step02BuildFirstStation, order: 2, prerequisite: .step01CameraPanZoom, requiredEvent: .stationBuilt, requiresAssets: [], producesAsset: .station, costYuan: 30_000, budgetSec: 40),
        Spec.Step(id: .step03LayFirstTrack, order: 3, prerequisite: .step02BuildFirstStation, requiredEvent: .trackLaid, requiresAssets: [.station], producesAsset: .track, costYuan: 24_000, budgetSec: 50),
        Spec.Step(id: .step04PlaceDepot, order: 4, prerequisite: .step03LayFirstTrack, requiredEvent: .depotPlaced, requiresAssets: [.station, .track], producesAsset: .depot, costYuan: 20_000, budgetSec: 35),
        Spec.Step(id: .step05BuyFirstTrain, order: 5, prerequisite: .step04PlaceDepot, requiredEvent: .trainBought, requiresAssets: [.station, .track, .depot], producesAsset: .train, costYuan: 36_000, budgetSec: 30),
        Spec.Step(id: .step06AssignRouteAndDepart, order: 6, prerequisite: .step05BuyFirstTrain, requiredEvent: .trainDeparted, requiresAssets: [.station, .track, .depot, .train], producesAsset: .route, costYuan: 0, budgetSec: 45),
        Spec.Step(id: .step07WatchFirstFareIncome, order: 7, prerequisite: .step06AssignRouteAndDepart, requiredEvent: .fareCollected, requiresAssets: [.station, .track, .depot, .train, .route], producesAsset: nil, costYuan: 0, budgetSec: 40),
        Spec.Step(id: .step08OpenTimetableAndRealMap, order: 8, prerequisite: .step07WatchFirstFareIncome, requiredEvent: .timetableAndRealMapOpened, requiresAssets: [.station, .track, .depot, .train, .route], producesAsset: nil, costYuan: 0, budgetSec: 30),
    ]

    // MARK: Tunables and formulas

    public static let tunables: [Spec.Tunable] = [
        Spec.Tunable(id: "tutorialBudgetLimitSec", value: tutorialBudgetLimitSec, unit: "s", certainty: .gameDefault, note: "all eight steps within five minutes"),
        Spec.Tunable(id: "idleArrowSec", value: idleArrowSec, unit: "s", certainty: .gameDefault, note: "arrow hint, and the return-home pulse off the map"),
        Spec.Tunable(id: "idleDemoSec", value: idleDemoSec, unit: "s", certainty: .gameDefault, note: "interactive demonstration"),
        Spec.Tunable(id: "idleOfferSec", value: idleOfferSec, unit: "s", certainty: .gameDefault, note: "offer to finish the step or skip"),
        Spec.Tunable(id: "startingBalanceYuan", value: startingBalanceYuan, unit: "yuan", certainty: .gameDefault, note: "tutorial starting money"),
        Spec.Tunable(id: "rescueGrantPermille", value: rescueGrantPermille, unit: "permille", certainty: .gameDefault, note: "grant tops the balance up to 1.5 times the step cost"),
        Spec.Tunable(id: "zhHantHardLimit", value: zhHantHardLimit, unit: "chars", certainty: .gameDefault, note: "Traditional Chinese card hard limit"),
        Spec.Tunable(id: "jaHardLimit", value: jaHardLimit, unit: "chars", certainty: .gameDefault, note: "Japanese card hard limit"),
        Spec.Tunable(id: "enHardLimit", value: enHardLimit, unit: "chars", certainty: .gameDefault, note: "English card hard limit"),
        Spec.Tunable(id: "zhHantSoftLimit", value: zhHantSoftLimit, unit: "chars", certainty: .gameDefault, note: "Traditional Chinese limit for the registry's own cards"),
        Spec.Tunable(id: "jaSoftLimit", value: jaSoftLimit, unit: "chars", certainty: .gameDefault, note: "Japanese limit for the registry's own cards"),
        Spec.Tunable(id: "enSoftLimit", value: enSoftLimit, unit: "chars", certainty: .gameDefault, note: "English limit for the registry's own cards"),
        Spec.Tunable(id: "maxConcurrentCallouts", value: maxConcurrentCallouts, unit: "cards", certainty: .gameDefault, note: "cards on screen at once"),
        Spec.Tunable(id: "zhHantReadPerSec", value: zhHantReadPerSec, unit: "chars/s", certainty: .gameDefault, note: "Traditional Chinese reading pace"),
        Spec.Tunable(id: "jaReadPerSec", value: jaReadPerSec, unit: "chars/s", certainty: .gameDefault, note: "Japanese reading pace"),
        Spec.Tunable(id: "enReadPerSec", value: enReadPerSec, unit: "chars/s", certainty: .gameDefault, note: "English reading pace"),
        Spec.Tunable(id: "minDwellSec", value: minDwellSec, unit: "s", certainty: .gameDefault, note: "shortest time a card stays open"),
        Spec.Tunable(id: "collapseGraceSec", value: collapseGraceSec, unit: "s", certainty: .gameDefault, note: "time after the dwell before a card folds to its title"),
        Spec.Tunable(id: "screenWidthPt", value: screenWidthPt, unit: "pt", certainty: .deviceSpec, note: "iPhone SE width"),
        Spec.Tunable(id: "screenHeightPt", value: screenHeightPt, unit: "pt", certainty: .deviceSpec, note: "iPhone SE height"),
        Spec.Tunable(id: "cardSideMarginPt", value: cardSideMarginPt, unit: "pt", certainty: .gameDefault, note: "card margin to the screen edge"),
        Spec.Tunable(id: "cardPaddingPt", value: cardPaddingPt, unit: "pt", certainty: .gameDefault, note: "card inner padding"),
        Spec.Tunable(id: "cjkGlyphPt", value: cjkGlyphPt, unit: "pt", certainty: .gameDefault, note: "Chinese and Japanese glyph width"),
        Spec.Tunable(id: "latinGlyphPt", value: latinGlyphPt, unit: "pt", certainty: .gameDefault, note: "English average glyph width, rounded up"),
        Spec.Tunable(id: "lineHeightPt", value: lineHeightPt, unit: "pt", certainty: .gameDefault, note: "body line height"),
        Spec.Tunable(id: "titleLinePt", value: titleLinePt, unit: "pt", certainty: .gameDefault, note: "card title line"),
        Spec.Tunable(id: "buttonRowPt", value: buttonRowPt, unit: "pt", certainty: .gameDefault, note: "Skip and Next row"),
        Spec.Tunable(id: "topReservedPt", value: topReservedPt, unit: "pt", certainty: .gameDefault, note: "status bar and top HUD"),
        Spec.Tunable(id: "toolbarPt", value: toolbarPt, unit: "pt", certainty: .gameDefault, note: "bottom toolbar and home indicator"),
        Spec.Tunable(id: "minFreeMapPt", value: minFreeMapPt, unit: "pt", certainty: .gameDefault, note: "map band left free to tap"),
        Spec.Tunable(id: "mapMinX", value: mapMinX, unit: "m", certainty: .gameDefault, note: "tutorial map west edge"),
        Spec.Tunable(id: "mapMaxX", value: mapMaxX, unit: "m", certainty: .gameDefault, note: "tutorial map east edge"),
        Spec.Tunable(id: "mapMinY", value: mapMinY, unit: "m", certainty: .gameDefault, note: "tutorial map south edge"),
        Spec.Tunable(id: "mapMaxY", value: mapMaxY, unit: "m", certainty: .gameDefault, note: "tutorial map north edge"),
        Spec.Tunable(id: "homeX", value: homeX, unit: "m", certainty: .gameDefault, note: "start point east"),
        Spec.Tunable(id: "homeY", value: homeY, unit: "m", certainty: .gameDefault, note: "start point north"),
    ]

    public static let formulas: [Spec.Formula] = [
        Spec.Formula(id: "budgetTotal", expression: "total = sum(step.budgetSec) <= tutorialBudgetLimitSec", certainty: .exactMath),
        Spec.Formula(id: "grantTarget", expression: "target = costYuan * rescueGrantPermille / 1000; grant = target - balance when 0 < costYuan and balance < costYuan", certainty: .exactMath),
        Spec.Formula(id: "idleTier", expression: "idle >= idleOfferSec: offer; >= idleDemoSec: demo; >= idleArrowSec: arrow; else none", certainty: .exactMath),
        Spec.Formula(id: "offMap", expression: "x < mapMinX or x > mapMaxX or y < mapMinY or y > mapMaxY", certainty: .exactMath),
        Spec.Formula(id: "rewindTarget", expression: "earliest step whose producesAsset is a missing requiresAsset", certainty: .exactMath),
        Spec.Formula(id: "units", expression: "units = count of Unicode scalars", certainty: .exactMath),
        Spec.Formula(id: "cardTextWidth", expression: "screenWidthPt - 2 * cardSideMarginPt - 2 * cardPaddingPt", certainty: .exactMath),
        Spec.Formula(id: "charsPerLine", expression: "cardTextWidth / glyphPt", certainty: .exactMath),
        Spec.Formula(id: "lines", expression: "ceil(units / charsPerLine)", certainty: .exactMath),
        Spec.Formula(id: "cardHeight", expression: "2 * cardPaddingPt + titleLinePt + buttonRowPt + lines * lineHeightPt", certainty: .exactMath),
        Spec.Formula(id: "maxCardHeight", expression: "screenHeightPt - topReservedPt - toolbarPt - minFreeMapPt", certainty: .exactMath),
        Spec.Formula(id: "dwell", expression: "max(minDwellSec, ceil(units / readPerSec))", certainty: .exactMath),
        Spec.Formula(id: "collapse", expression: "dwell + collapseGraceSec < idleArrowSec", certainty: .exactMath),
        Spec.Formula(id: "casesDigest", expression: "FNV-1a 64 of the UTF-8 of every expected output joined by newlines", certainty: .exactMath),
    ]

    // MARK: Cards

    public static let cards: [Spec.Card] = [
        Spec.Card(owner: .step01CameraPanZoom, language: .zhHant, text: "拖曳地圖移動，兩指捏合縮放，找到發光的起點。"),
        Spec.Card(owner: .step01CameraPanZoom, language: .ja, text: "ドラッグで地図を動かし、ピンチで拡大縮小して光る起点を探そう。"),
        Spec.Card(owner: .step01CameraPanZoom, language: .en, text: "Drag to move the map and pinch to zoom. Find the glowing start point."),
        Spec.Card(owner: .step02BuildFirstStation, language: .zhHant, text: "點建造並選車站，在發光處放下第一座車站。"),
        Spec.Card(owner: .step02BuildFirstStation, language: .ja, text: "建設をタップして駅を選び、光る場所に最初の駅を置こう。"),
        Spec.Card(owner: .step02BuildFirstStation, language: .en, text: "Tap Build, choose Station, and place your first station on the glowing spot."),
        Spec.Card(owner: .step03LayFirstTrack, language: .zhHant, text: "選鐵軌，從車站拉到下一個發光點，鋪好第一段路線。"),
        Spec.Card(owner: .step03LayFirstTrack, language: .ja, text: "線路を選び、駅から次の光る地点までなぞって最初の線路を敷こう。"),
        Spec.Card(owner: .step03LayFirstTrack, language: .en, text: "Choose Track and drag from your station to the next glowing spot to lay your first line."),
        Spec.Card(owner: .step04PlaceDepot, language: .zhHant, text: "在路線旁蓋一座機廠，列車會在這裡出入庫與保養。"),
        Spec.Card(owner: .step04PlaceDepot, language: .ja, text: "線路の横に車両基地を建てよう。列車はここから出入りして点検を受けます。"),
        Spec.Card(owner: .step04PlaceDepot, language: .en, text: "Build a depot beside the line. Trains leave from it and return there for upkeep."),
        Spec.Card(owner: .step05BuyFirstTrain, language: .zhHant, text: "打開列車，買下第一列火車，它會停在機廠等你派車。"),
        Spec.Card(owner: .step05BuyFirstTrain, language: .ja, text: "列車を開いて最初の車両を買おう。車両基地で出番を待ちます。"),
        Spec.Card(owner: .step05BuyFirstTrain, language: .en, text: "Open Trains and buy your first train. It waits in the depot until you send it out."),
        Spec.Card(owner: .step06AssignRouteAndDepart, language: .zhHant, text: "把列車指定到這條路線，按發車，看它開出第一班。"),
        Spec.Card(owner: .step06AssignRouteAndDepart, language: .ja, text: "列車をこの路線に割り当てて発車を押し、最初の便を見送ろう。"),
        Spec.Card(owner: .step06AssignRouteAndDepart, language: .en, text: "Assign the train to this line and tap Depart to watch its first run."),
        Spec.Card(owner: .step07WatchFirstFareIncome, language: .zhHant, text: "列車到站載客，第一筆車資就會進帳。"),
        Spec.Card(owner: .step07WatchFirstFareIncome, language: .ja, text: "列車が駅で乗客を乗せると、最初の運賃が入ります。"),
        Spec.Card(owner: .step07WatchFirstFareIncome, language: .en, text: "When the train picks up passengers at a station, your first fares come in."),
        Spec.Card(owner: .step08OpenTimetableAndRealMap, language: .zhHant, text: "打開時刻表看班次，再切到實景地圖看真實路線。"),
        Spec.Card(owner: .step08OpenTimetableAndRealMap, language: .ja, text: "時刻表で便を確かめ、実景地図に切り替えて本物の路線を見よう。"),
        Spec.Card(owner: .step08OpenTimetableAndRealMap, language: .en, text: "Open the timetable to see your runs, then switch to the real-world map to see real lines."),
        Spec.Card(owner: .rescueGrant, language: .zhHant, text: "教學補助已入帳，不必歸還，繼續下一步吧。"),
        Spec.Card(owner: .rescueGrant, language: .ja, text: "チュートリアル用の資金を追加しました。返済は不要です。"),
        Spec.Card(owner: .rescueGrant, language: .en, text: "Tutorial funds added. You do not need to pay them back."),
        Spec.Card(owner: .rescueRewind, language: .zhHant, text: "這一步需要的設施不見了，先回上一步重蓋。"),
        Spec.Card(owner: .rescueRewind, language: .ja, text: "必要な施設がなくなったので、前の手順に戻って建て直そう。"),
        Spec.Card(owner: .rescueRewind, language: .en, text: "Something this step needs is gone, so we went back a step to build it again."),
        Spec.Card(owner: .rescueReturnHome, language: .zhHant, text: "點這裡回到起點車站。"),
        Spec.Card(owner: .rescueReturnHome, language: .ja, text: "ここをタップすると最初の駅に戻ります。"),
        Spec.Card(owner: .rescueReturnHome, language: .en, text: "Tap here to go back to your first station."),
        Spec.Card(owner: .rescueOffer, language: .zhHant, text: "卡住了嗎？可以代你完成這一步，或跳過教學。"),
        Spec.Card(owner: .rescueOffer, language: .ja, text: "困ったら、この手順をおまかせするかチュートリアルをスキップできます。"),
        Spec.Card(owner: .rescueOffer, language: .en, text: "Stuck? Let us finish this step for you, or skip the tutorial."),
    ]

    // MARK: Scenarios

    public static let scenarios: [Spec.Scenario] = [
        Spec.Scenario(id: "S01", device: .iPhone, title: "iPhone smooth run through all eight steps", actions: ["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "do:trainBought@30", "do:trainDeparted@45", "do:fareCollected@40", "do:timetableAndRealMapOpened@30"], expected: "mode=completed step=- slot=career balance=40000 career=40000/r8 sandboxWrites=0 grants=0 rewinds=0 elapsed=290 last=completed"),
        Spec.Scenario(id: "S02", device: .iPad, title: "iPad smooth run, faster than the budgets", actions: ["start", "do:cameraPannedAndZoomed@12", "do:stationBuilt@25", "do:trackLaid@38", "do:depotPlaced@22", "do:trainBought@18", "do:trainDeparted@30", "do:fareCollected@35", "do:timetableAndRealMapOpened@20"], expected: "mode=completed step=- slot=career balance=40000 career=40000/r8 sandboxWrites=0 grants=0 rewinds=0 elapsed=200 last=completed"),
        Spec.Scenario(id: "S03", device: .iPhone, title: "skip at step 2 into free play, no hints after", actions: ["start", "do:cameraPannedAndZoomed@15", "skip", "wait:120"], expected: "mode=skipped step=- slot=career balance=150000 career=150000/r1 sandboxWrites=0 grants=0 rewinds=0 elapsed=15 last=ignored:wait"),
        Spec.Scenario(id: "S04", device: .iPhone, title: "overspending at step 3 gets the 1.5x grant", actions: ["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "spend:110000"], expected: "mode=active step=step03LayFirstTrack slot=career balance=36000 career=36000/r2 sandboxWrites=0 grants=1 rewinds=0 elapsed=60 last=grant:26000->36000"),
        Spec.Scenario(id: "S05", device: .iPhone, title: "depot deleted at step 5 rewinds to step 4", actions: ["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "delete:depot"], expected: "mode=active step=step04PlaceDepot slot=career balance=76000 career=76000/r4 sandboxWrites=0 grants=0 rewinds=1 elapsed=145 last=rewind:step04PlaceDepot"),
        Spec.Scenario(id: "S06", device: .iPhone, title: "idle at step 1: 19 s nothing, 20 s arrow, 45 s demo, 90 s offer", actions: ["start", "wait:19", "wait:1", "wait:25", "wait:45"], expected: "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=90 last=hint:offerAutoCompleteOrSkip"),
        Spec.Scenario(id: "S07", device: .iPad, title: "camera off the map, pulse at 20 s, tap brings it home", actions: ["start", "do:cameraPannedAndZoomed@20", "pan:5200,900", "wait:19", "wait:1", "tapHome"], expected: "mode=active step=step02BuildFirstStation slot=career balance=150000 career=150000/r1 sandboxWrites=0 grants=0 rewinds=0 elapsed=40 last=recentered:1200,900"),
        Spec.Scenario(id: "S08", device: .iPhone, title: "Traditional Chinese card of 37 characters is refused", actions: ["start", "card:zhHant:step:先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段新鐵軌吧。"], expected: "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:overLength:zhHant:37/36"),
        Spec.Scenario(id: "S09", device: .iPad, title: "English card of 121 characters is refused", actions: ["start", "card:en:step:Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon!!"], expected: "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:overLength:en:121/120"),
        Spec.Scenario(id: "S10", device: .iPhone, title: "a second card while one is shown is refused", actions: ["start", "card:zhHant:step:拖曳地圖移動，兩指捏合縮放，找到發光的起點。", "card:ja:step:駅を選んで光る場所に置こう。", "card:en:rescue:Tap here to go back to your first station.", "card:zhHant:step:點建造並選車站，在發光處放下第一座車站。"], expected: "mode=active step=step01CameraPanZoom slot=career balance=150000 career=150000/r0 sandboxWrites=0 grants=0 rewinds=0 elapsed=0 last=reject:concurrent:rescue"),
        Spec.Scenario(id: "S11", device: .iPhone, title: "replay from Settings in the sandbox, track deleted and relaid, the career save untouched", actions: ["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "do:trainBought@30", "do:trainDeparted@45", "do:fareCollected@40", "do:timetableAndRealMapOpened@30", "replay", "do:cameraPannedAndZoomed@10", "do:stationBuilt@10", "do:trackLaid@10", "do:depotPlaced@10", "do:trainBought@10", "delete:track", "do:trackLaid@10"], expected: "mode=active step=step06AssignRouteAndDepart slot=sandbox balance=16000 career=40000/r8 sandboxWrites=6 grants=0 rewinds=1 elapsed=60 last=advanced:step06AssignRouteAndDepart"),
        Spec.Scenario(id: "S12", device: .iPad, title: "a veteran skips at step 1, replays all eight in the sandbox, the career save untouched", actions: ["start", "skip", "replay", "do:cameraPannedAndZoomed@10", "do:stationBuilt@10", "do:trackLaid@10", "do:depotPlaced@10", "do:trainBought@10", "do:trainDeparted@10", "do:fareCollected@10", "do:timetableAndRealMapOpened@10"], expected: "mode=skipped step=- slot=career balance=150000 career=150000/r0 sandboxWrites=8 grants=0 rewinds=0 elapsed=80 last=sandbox:closed:completed"),
    ]

    // MARK: Reference cases

    public static let standardCases: [Spec.StandardCase] = [
        Spec.StandardCase(id: "C01", input: "budget", expected: "steps=8 total=290 limit=300 within"),
        Spec.StandardCase(id: "C02", input: "rescue step=step03LayFirstTrack balance=24000", expected: "none"),
        Spec.StandardCase(id: "C03", input: "rescue step=step03LayFirstTrack balance=10000", expected: "grant:26000->36000"),
        Spec.StandardCase(id: "C04", input: "rescue step=step03LayFirstTrack balance=5000 granted=1", expected: "hint:offerAutoCompleteOrSkip"),
        Spec.StandardCase(id: "C05", input: "rescue step=step05BuyFirstTrain assets=station,track", expected: "rewind:step04PlaceDepot"),
        Spec.StandardCase(id: "C06", input: "rescue step=step07WatchFirstFareIncome assets=depot,train,route", expected: "rewind:step02BuildFirstStation"),
        Spec.StandardCase(id: "C07", input: "rescue step=step01CameraPanZoom idle=19", expected: "none"),
        Spec.StandardCase(id: "C08", input: "rescue step=step01CameraPanZoom idle=20", expected: "hint:arrow"),
        Spec.StandardCase(id: "C09", input: "rescue step=step01CameraPanZoom idle=45", expected: "hint:demo"),
        Spec.StandardCase(id: "C10", input: "rescue step=step01CameraPanZoom idle=90", expected: "hint:offerAutoCompleteOrSkip"),
        Spec.StandardCase(id: "C11", input: "rescue step=step02BuildFirstStation idle=20 cam=5200,900", expected: "pulse:returnHome"),
        Spec.StandardCase(id: "C12", input: "callout lang=zhHant kind=step visible=- text=先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段鐵軌吧。", expected: "show:zhHant:36/36"),
        Spec.StandardCase(id: "C13", input: "callout lang=zhHant kind=step visible=- text=先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段新鐵軌吧。", expected: "reject:overLength:zhHant:37/36"),
        Spec.StandardCase(id: "C14", input: "callout lang=en kind=step visible=- text=Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon!!", expected: "reject:overLength:en:121/120"),
        Spec.StandardCase(id: "C15", input: "callout lang=ja kind=step visible=step text=駅を選んで光る場所に置こう。", expected: "reject:concurrent:step"),
        Spec.StandardCase(id: "C16", input: "dwell lang=en text=Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon.", expected: "units=120 lines=4 height=186pt dwell=8s collapse=14s fits"),
    ]

    /// FNV-1a 64 of the sixteen expected outputs joined by newlines: the
    /// Swift tests and the Python audit both recompute it.
    public static let standardCasesDigest: UInt64 = 0x5b70_a8f6_6b2d_2a03

    // MARK: Pending

    /// Every number not yet tuned in a player test: the game-default
    /// tunables, each step's time budget and each costed step's price.
    public static var pendingItems: [String] {
        var items = tunables.filter { $0.certainty == .gameDefault }.map { "\($0.id) = \($0.value) \($0.unit)" }
        items += steps.map { "budget.\($0.id.rawValue) = \($0.budgetSec) s" }
        items += steps.filter { $0.costYuan > 0 }.map { "cost.\($0.id.rawValue) = \($0.costYuan) yuan" }
        return items
    }
}
