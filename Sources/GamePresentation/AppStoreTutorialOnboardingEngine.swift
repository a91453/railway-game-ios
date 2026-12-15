// Decision 1523: the engine of ``AppStoreTutorialOnboardingRegistry``. A
// stateless set of functions on whole numbers: the tutorial's state
// machine (start, finish a step, skip, replay in a sandbox that never
// writes the career save), the rescue for the four ways a player gets
// stuck, the card length and one-card-at-a-time gate, the card's reading
// pace and height, and the reference cases'
// exact outputs. `tools/ui-checks/tutorial_onboarding_pacing_audit.py`
// carries the same rules in Python and must give the same strings.

import Foundation

/// Decision 1523's rules, on whole numbers only.
public enum AppStoreTutorialOnboardingEngine {
    public typealias Spec = AppStoreTutorialOnboardingSpec
    public typealias Registry = AppStoreTutorialOnboardingRegistry

    // MARK: - Arithmetic

    /// `ceil(a / b)` for `a >= 0`, `b > 0`.
    public static func ceilDiv(_ a: Int, _ b: Int) -> Int {
        (a + b - 1) / b
    }

    /// A card's length: its Unicode scalars (Python's `len`), so both
    /// sides count the same.
    public static func units(of text: String) -> Int {
        text.unicodeScalars.count
    }

    /// FNV-1a 64 over UTF-8.
    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// The digest of the reference cases' expected outputs.
    public static func standardCasesDigest(_ cases: [Spec.StandardCase] = Registry.standardCases) -> UInt64 {
        fnv1a64(cases.map(\.expected).joined(separator: "\n"))
    }

    // MARK: - Steps

    public static func step(_ id: Spec.StepID) -> Spec.Step {
        Registry.steps.first { $0.id == id } ?? Registry.steps[0]
    }

    public static func next(after id: Spec.StepID) -> Spec.StepID? {
        let all = Spec.StepID.allCases
        guard let index = all.firstIndex(of: id), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    /// The step that builds an asset.
    public static func producer(of asset: Spec.AssetKind) -> Spec.StepID? {
        Registry.steps.first { $0.producesAsset == asset }?.id
    }

    public static func totalBudgetSec(_ steps: [Spec.Step] = Registry.steps) -> Int {
        steps.reduce(0) { $0 + $1.budgetSec }
    }

    // MARK: - Rescue

    /// What the rescue looks at.
    public struct RescueInput: Equatable, Sendable {
        public var step: Spec.StepID
        public var balanceYuan: Int
        public var assets: [Spec.AssetKind]
        public var cameraX: Int
        public var cameraY: Int
        public var idleSec: Int
        public var grantIssuedThisStep: Bool

        public init(step: Spec.StepID, balanceYuan: Int = Registry.startingBalanceYuan, assets: [Spec.AssetKind]? = nil, cameraX: Int = Registry.homeX, cameraY: Int = Registry.homeY, idleSec: Int = 0, grantIssuedThisStep: Bool = false) {
            self.step = step
            self.balanceYuan = balanceYuan
            self.assets = assets ?? AppStoreTutorialOnboardingEngine.step(step).requiresAssets
            self.cameraX = cameraX
            self.cameraY = cameraY
            self.idleSec = idleSec
            self.grantIssuedThisStep = grantIssuedThisStep
        }
    }

    /// The rescue's verdict, in the order it is looked for.
    public enum RescueVerdict: Equatable, Sendable {
        case none
        case rewindToPrerequisiteStep(Spec.StepID)
        case rescueGrantIssued(amountYuan: Int, newBalanceYuan: Int)
        case showReturnHomePulse
        case highlightArrow
        case interactiveDemo
        case offerAutoCompleteOrSkip

        public var code: String {
            switch self {
            case .none: return "none"
            case .rewindToPrerequisiteStep(let step): return "rewind:\(step.rawValue)"
            case .rescueGrantIssued(let amount, let balance): return "grant:\(amount)->\(balance)"
            case .showReturnHomePulse: return "pulse:returnHome"
            case .highlightArrow: return "hint:arrow"
            case .interactiveDemo: return "hint:demo"
            case .offerAutoCompleteOrSkip: return "hint:offerAutoCompleteOrSkip"
            }
        }
    }

    /// The balance a grant tops up to: 1.5 times the step's cost.
    public static func grantTarget(costYuan: Int) -> Int {
        costYuan * Registry.rescueGrantPermille / 1_000
    }

    public static func isOnMap(x: Int, y: Int) -> Bool {
        x >= Registry.mapMinX && x <= Registry.mapMaxX && y >= Registry.mapMinY && y <= Registry.mapMaxY
    }

    /// The idle ladder: 20 s arrow, 45 s demonstration, 90 s offer.
    public static func idleTier(idleSec: Int) -> RescueVerdict {
        if idleSec >= Registry.idleOfferSec { return .offerAutoCompleteOrSkip }
        if idleSec >= Registry.idleDemoSec { return .interactiveDemo }
        if idleSec >= Registry.idleArrowSec { return .highlightArrow }
        return .none
    }

    /// The earliest step that builds an asset this step needs and that is
    /// gone.
    public static func rewindTarget(step id: Spec.StepID, assets: [Spec.AssetKind]) -> Spec.StepID? {
        let missing = step(id).requiresAssets.filter { !assets.contains($0) }
        return Registry.steps.first { candidate in
            guard let made = candidate.producesAsset else { return false }
            return missing.contains(made)
        }?.id
    }

    /// The rescue: a needed asset gone, then money short of the step's
    /// cost, then the camera off the map, then the idle ladder.
    public static func evaluate(_ input: RescueInput) -> RescueVerdict {
        if let target = rewindTarget(step: input.step, assets: input.assets) {
            return .rewindToPrerequisiteStep(target)
        }
        let cost = step(input.step).costYuan
        if cost > 0 && input.balanceYuan < cost {
            if input.grantIssuedThisStep { return .offerAutoCompleteOrSkip }
            let target = grantTarget(costYuan: cost)
            return .rescueGrantIssued(amountYuan: target - input.balanceYuan, newBalanceYuan: target)
        }
        if !isOnMap(x: input.cameraX, y: input.cameraY) {
            if input.idleSec >= Registry.idleOfferSec { return .offerAutoCompleteOrSkip }
            if input.idleSec >= Registry.idleArrowSec { return .showReturnHomePulse }
            return .none
        }
        return idleTier(idleSec: input.idleSec)
    }

    // MARK: - Cards

    public static func hardLimit(_ language: Spec.Language) -> Int {
        switch language {
        case .zhHant: return Registry.zhHantHardLimit
        case .ja: return Registry.jaHardLimit
        case .en: return Registry.enHardLimit
        }
    }

    public static func softLimit(_ language: Spec.Language) -> Int {
        switch language {
        case .zhHant: return Registry.zhHantSoftLimit
        case .ja: return Registry.jaSoftLimit
        case .en: return Registry.enSoftLimit
        }
    }

    public static func readPerSec(_ language: Spec.Language) -> Int {
        switch language {
        case .zhHant: return Registry.zhHantReadPerSec
        case .ja: return Registry.jaReadPerSec
        case .en: return Registry.enReadPerSec
        }
    }

    public static func glyphPt(_ language: Spec.Language) -> Int {
        language == .en ? Registry.latinGlyphPt : Registry.cjkGlyphPt
    }

    /// Whether a card may go on screen.
    public enum CalloutDecision: Equatable, Sendable {
        case show(Spec.Language, units: Int, limit: Int)
        case replace(dismissing: Spec.CalloutKind, Spec.Language, units: Int, limit: Int)
        case rejectEmpty
        case rejectOverLength(Spec.Language, units: Int, limit: Int)
        case rejectConcurrent(visible: Spec.CalloutKind)

        public var code: String {
            switch self {
            case .show(let language, let units, let limit): return "show:\(language.rawValue):\(units)/\(limit)"
            case .replace(let old, let language, let units, let limit): return "replace:\(old.rawValue):\(language.rawValue):\(units)/\(limit)"
            case .rejectEmpty: return "reject:empty"
            case .rejectOverLength(let language, let units, let limit): return "reject:overLength:\(language.rawValue):\(units)/\(limit)"
            case .rejectConcurrent(let visible): return "reject:concurrent:\(visible.rawValue)"
            }
        }

        public var isShown: Bool {
            switch self {
            case .show, .replace: return true
            default: return false
            }
        }
    }

    /// The length limit first, then one card at a time: a new card
    /// replaces the one on screen only when it ranks higher, so the screen
    /// never holds two.
    public static func decideCallout(language: Spec.Language, kind: Spec.CalloutKind, text: String, visible: Spec.CalloutKind?) -> CalloutDecision {
        let count = units(of: text)
        let limit = hardLimit(language)
        if count == 0 { return .rejectEmpty }
        if count > limit { return .rejectOverLength(language, units: count, limit: limit) }
        guard let visible else { return .show(language, units: count, limit: limit) }
        if kind.priority > visible.priority {
            return .replace(dismissing: visible, language, units: count, limit: limit)
        }
        return .rejectConcurrent(visible: visible)
    }

    // MARK: - Pace and height

    public static var cardTextWidthPt: Int {
        Registry.screenWidthPt - 2 * Registry.cardSideMarginPt - 2 * Registry.cardPaddingPt
    }

    public static func charsPerLine(_ language: Spec.Language) -> Int {
        cardTextWidthPt / glyphPt(language)
    }

    public static var maxCardHeightPt: Int {
        Registry.screenHeightPt - Registry.topReservedPt - Registry.toolbarPt - Registry.minFreeMapPt
    }

    /// A card's lines, height, shortest time on screen and when it folds.
    public struct CardPacing: Equatable, Sendable {
        public var units: Int
        public var lines: Int
        public var heightPt: Int
        public var dwellSec: Int
        public var collapseSec: Int
        public var fits: Bool

        public var code: String {
            "units=\(units) lines=\(lines) height=\(heightPt)pt dwell=\(dwellSec)s collapse=\(collapseSec)s \(fits ? "fits" : "overflows")"
        }
    }

    public static func pacing(language: Spec.Language, text: String) -> CardPacing {
        let count = units(of: text)
        let lines = ceilDiv(count, charsPerLine(language))
        let height = 2 * Registry.cardPaddingPt + Registry.titleLinePt + Registry.buttonRowPt + lines * Registry.lineHeightPt
        let dwell = max(Registry.minDwellSec, ceilDiv(count, readPerSec(language)))
        let collapse = dwell + Registry.collapseGraceSec
        let fits = height <= maxCardHeightPt && collapse < Registry.idleArrowSec
        return CardPacing(units: count, lines: lines, heightPt: height, dwellSec: dwell, collapseSec: collapse, fits: fits)
    }

    // MARK: - State machine

    public enum Mode: String, Codable, Sendable {
        case notStarted
        case active
        case completed
        case skipped
    }

    public enum SaveSlot: String, Codable, Sendable {
        case career
        case sandbox
    }

    /// The part of a world the tutorial looks at.
    public struct World: Equatable, Codable, Sendable {
        public var balanceYuan: Int
        public var assets: [Spec.AssetKind]
        public var cameraX: Int
        public var cameraY: Int
        /// How many times this world's save was written.
        public var saveRevision: Int

        public static let fresh = World(balanceYuan: Registry.startingBalanceYuan, assets: [], cameraX: Registry.homeX, cameraY: Registry.homeY, saveRevision: 0)
    }

    public struct State: Equatable, Codable, Sendable {
        public var mode: Mode
        public var step: Spec.StepID?
        public var career: World
        /// The replay's world; `nil` outside a replay.
        public var sandbox: World?
        /// The career's mode to go back to when the replay ends.
        public var resumeMode: Mode?
        public var sandboxWrites: Int
        public var grantedSteps: [Spec.StepID]
        public var grants: Int
        public var rewinds: Int
        public var idleSec: Int
        public var elapsedSec: Int
        public var visibleCallout: Spec.CalloutKind?
        public var pulseShown: Bool
        public var offerShown: Bool
        public var last: String

        public static let initial = State(mode: .notStarted, step: nil, career: .fresh, sandbox: nil, resumeMode: nil, sandboxWrites: 0, grantedSteps: [], grants: 0, rewinds: 0, idleSec: 0, elapsedSec: 0, visibleCallout: nil, pulseShown: false, offerShown: false, last: "none")

        public var slot: SaveSlot { sandbox == nil ? .career : .sandbox }

        public var world: World {
            get { sandbox ?? career }
            set {
                if sandbox != nil { sandbox = newValue } else { career = newValue }
            }
        }
    }

    /// What the player (or time) does.
    public enum Action: Equatable, Sendable {
        case start
        case replay
        case skip
        case wait(Int)
        case perform(Spec.GameEvent, afterSec: Int)
        case spend(Int)
        case delete(Spec.AssetKind)
        case pan(Int, Int)
        case tapHome
        case autoComplete
        case callout(Spec.Language, Spec.CalloutKind, String)
        case dismiss

        /// `start`, `replay`, `skip`, `wait:N`, `do:EVENT@N`, `spend:N`,
        /// `delete:ASSET`, `pan:X,Y`, `tapHome`, `autoComplete`,
        /// `card:LANG:KIND:TEXT`, `dismiss`.
        public init?(token: String) {
            let parts = token.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let name = parts[0]
            let argument = parts.count > 1 ? parts[1] : nil
            switch (name, argument) {
            case ("start", nil): self = .start
            case ("replay", nil): self = .replay
            case ("skip", nil): self = .skip
            case ("tapHome", nil): self = .tapHome
            case ("autoComplete", nil): self = .autoComplete
            case ("dismiss", nil): self = .dismiss
            case ("wait", let value?):
                guard let seconds = Int(value), seconds >= 0 else { return nil }
                self = .wait(seconds)
            case ("spend", let value?):
                guard let yuan = Int(value), yuan >= 0 else { return nil }
                self = .spend(yuan)
            case ("delete", let value?):
                guard let asset = Spec.AssetKind(rawValue: value) else { return nil }
                self = .delete(asset)
            case ("do", let value?):
                let pieces = value.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
                guard pieces.count == 2, let event = Spec.GameEvent(rawValue: pieces[0]), let seconds = Int(pieces[1]), seconds >= 0 else { return nil }
                self = .perform(event, afterSec: seconds)
            case ("pan", let value?):
                let pieces = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard pieces.count == 2, let x = Int(pieces[0]), let y = Int(pieces[1]) else { return nil }
                self = .pan(x, y)
            case ("card", let value?):
                let pieces = value.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                guard pieces.count == 3, let language = Spec.Language(rawValue: pieces[0]), let kind = Spec.CalloutKind(rawValue: pieces[1]) else { return nil }
                self = .callout(language, kind, pieces[2])
            default:
                return nil
            }
        }
    }

    /// Writes the active world's save: the sandbox's during a replay,
    /// never the career's.
    static func persist(_ state: inout State) {
        state.world.saveRevision += 1
        if state.sandbox != nil { state.sandboxWrites += 1 }
    }

    /// Finishes the current step (paid or not), moves past steps whose
    /// asset is already there, and writes the active save once.
    static func advance(_ state: inout State, from id: Spec.StepID, pay: Bool) -> String {
        let done = step(id)
        if pay { state.world.balanceYuan -= done.costYuan }
        if let made = done.producesAsset, !state.world.assets.contains(made) {
            state.world.assets = Spec.AssetKind.allCases.filter { $0 == made || state.world.assets.contains($0) }
        }
        state.idleSec = 0
        state.offerShown = false
        state.pulseShown = false
        persist(&state)
        var nextStep = next(after: id)
        while let candidate = nextStep, let made = step(candidate).producesAsset, state.world.assets.contains(made) {
            nextStep = next(after: candidate)
        }
        guard let nextStep else {
            state.step = nil
            if state.sandbox != nil {
                state.sandbox = nil
                state.mode = state.resumeMode ?? .completed
                state.resumeMode = nil
                return "sandbox:closed:completed"
            }
            state.mode = .completed
            return "completed"
        }
        state.step = nextStep
        return "advanced:\(nextStep.rawValue)"
    }

    /// Applies the rescue's verdict to the state.
    static func rescue(_ state: inout State) -> RescueVerdict {
        guard state.mode == .active, let current = state.step else { return .none }
        let world = state.world
        let verdict = evaluate(RescueInput(step: current, balanceYuan: world.balanceYuan, assets: world.assets, cameraX: world.cameraX, cameraY: world.cameraY, idleSec: state.idleSec, grantIssuedThisStep: state.grantedSteps.contains(current)))
        switch verdict {
        case .rewindToPrerequisiteStep(let target):
            state.step = target
            state.rewinds += 1
            state.idleSec = 0
            state.offerShown = false
            state.pulseShown = false
        case .rescueGrantIssued(_, let balance):
            state.world.balanceYuan = balance
            state.grantedSteps.append(current)
            state.grants += 1
        case .showReturnHomePulse:
            state.pulseShown = true
        case .offerAutoCompleteOrSkip:
            state.offerShown = true
        case .none, .highlightArrow, .interactiveDemo:
            break
        }
        return verdict
    }

    /// One action, then the rescue while the tutorial runs.
    public static func apply(_ action: Action, to state: State) -> State {
        var state = state
        let active = state.mode == .active && state.step != nil
        var result: String
        switch action {
        case .start:
            guard state.mode == .notStarted else { state.last = "ignored:start"; return state }
            state.mode = .active
            state.step = .step01CameraPanZoom
            state.idleSec = 0
            state.elapsedSec = 0
            result = "started"
        case .replay:
            guard state.mode == .completed || state.mode == .skipped, state.sandbox == nil else { state.last = "ignored:replay"; return state }
            state.resumeMode = state.mode
            state.sandbox = .fresh
            state.mode = .active
            state.step = .step01CameraPanZoom
            state.grantedSteps = []
            state.grants = 0
            state.rewinds = 0
            state.idleSec = 0
            state.elapsedSec = 0
            state.visibleCallout = nil
            state.pulseShown = false
            state.offerShown = false
            result = "replay:sandbox"
        case .skip:
            guard active, let current = state.step else { state.last = "ignored:skip"; return state }
            state.step = nil
            state.visibleCallout = nil
            state.pulseShown = false
            state.offerShown = false
            if state.sandbox != nil {
                state.sandbox = nil
                state.mode = state.resumeMode ?? .skipped
                state.resumeMode = nil
                state.last = "sandbox:closed:skipped"
            } else {
                state.mode = .skipped
                state.last = "skipped:\(current.rawValue)"
            }
            return state
        case .wait(let seconds):
            guard active else { state.last = "ignored:wait"; return state }
            state.idleSec += seconds
            state.elapsedSec += seconds
            result = "none"
        case .perform(let event, let seconds):
            guard active, let current = state.step else { state.last = "ignored:\(event.rawValue)"; return state }
            state.idleSec += seconds
            state.elapsedSec += seconds
            let wanted = step(current)
            if event != wanted.requiredEvent {
                result = "ignored:\(event.rawValue)"
            } else if wanted.costYuan > state.world.balanceYuan {
                state.idleSec = 0
                result = "blocked:funds:\(wanted.costYuan)"
            } else {
                result = advance(&state, from: current, pay: true)
            }
        case .spend(let yuan):
            let paid = min(yuan, state.world.balanceYuan)
            state.world.balanceYuan -= paid
            state.idleSec = 0
            result = "spent:\(paid)"
        case .delete(let asset):
            guard state.world.assets.contains(asset) else { state.last = "ignored:delete"; return state }
            state.world.assets.removeAll { $0 == asset }
            state.idleSec = 0
            result = "deleted:\(asset.rawValue)"
        case .pan(let x, let y):
            state.world.cameraX = x
            state.world.cameraY = y
            state.idleSec = 0
            if isOnMap(x: x, y: y) { state.pulseShown = false }
            result = "pan:\(x),\(y)"
        case .tapHome:
            guard state.pulseShown else { state.last = "ignored:tapHome"; return state }
            state.world.cameraX = Registry.homeX
            state.world.cameraY = Registry.homeY
            state.pulseShown = false
            state.idleSec = 0
            result = "recentered:\(Registry.homeX),\(Registry.homeY)"
        case .autoComplete:
            guard active, state.offerShown, let current = state.step else { state.last = "ignored:autoComplete"; return state }
            let finished = current.rawValue
            _ = advance(&state, from: current, pay: false)
            result = "autoCompleted:\(finished)"
        case .callout(let language, let kind, let text):
            let decision = decideCallout(language: language, kind: kind, text: text, visible: state.visibleCallout)
            if decision.isShown { state.visibleCallout = kind }
            state.last = decision.code
            return state
        case .dismiss:
            state.visibleCallout = nil
            state.last = "dismissed"
            return state
        }
        let verdict = rescue(&state)
        state.last = verdict == .none ? result : verdict.code
        return state
    }

    /// Runs a scenario's tokens from the start; `nil` when a token does not
    /// parse.
    public static func run(_ tokens: [String]) -> State? {
        var state = State.initial
        for token in tokens {
            guard let action = Action(token: token) else { return nil }
            state = apply(action, to: state)
        }
        return state
    }

    /// The line a scenario's `expected` holds.
    public static func outcome(_ state: State) -> String {
        let world = state.world
        return "mode=\(state.mode.rawValue) step=\(state.step?.rawValue ?? "-") slot=\(state.slot.rawValue) balance=\(world.balanceYuan) career=\(state.career.balanceYuan)/r\(state.career.saveRevision) sandboxWrites=\(state.sandboxWrites) grants=\(state.grants) rewinds=\(state.rewinds) elapsed=\(state.elapsedSec) last=\(state.last)"
    }

    // MARK: - Reference cases

    /// `budget`; `rescue step=… [balance=…] [assets=a,b|-] [idle=…]
    /// [cam=x,y] [granted=0|1]`; `callout lang=… kind=… visible=…|-
    /// text=…`; `dwell lang=… text=…`. `text=` takes the rest of the line.
    public static func runCase(_ input: String) -> String {
        var head = input
        var text: String?
        if let range = input.range(of: " text=") {
            head = String(input[..<range.lowerBound])
            text = String(input[range.upperBound...])
        }
        let words = head.split(separator: " ").map(String.init)
        guard let kind = words.first else { return "error:empty" }
        var fields: [String: String] = [:]
        for word in words.dropFirst() {
            let pair = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard pair.count == 2 else { return "error:field:\(word)" }
            fields[pair[0]] = pair[1]
        }
        switch kind {
        case "budget":
            let total = totalBudgetSec()
            let verdict = total <= Registry.tutorialBudgetLimitSec ? "within" : "over"
            return "steps=\(Registry.steps.count) total=\(total) limit=\(Registry.tutorialBudgetLimitSec) \(verdict)"
        case "rescue":
            guard let stepName = fields["step"], let id = Spec.StepID(rawValue: stepName) else { return "error:step" }
            var input = RescueInput(step: id)
            if let value = fields["balance"] {
                guard let balance = Int(value) else { return "error:balance" }
                input.balanceYuan = balance
            }
            if let value = fields["assets"] {
                if value == "-" {
                    input.assets = []
                } else {
                    var assets: [Spec.AssetKind] = []
                    for name in value.split(separator: ",") {
                        guard let asset = Spec.AssetKind(rawValue: String(name)) else { return "error:asset" }
                        assets.append(asset)
                    }
                    input.assets = assets
                }
            }
            if let value = fields["idle"] {
                guard let idle = Int(value) else { return "error:idle" }
                input.idleSec = idle
            }
            if let value = fields["cam"] {
                let pieces = value.split(separator: ",").map(String.init)
                guard pieces.count == 2, let x = Int(pieces[0]), let y = Int(pieces[1]) else { return "error:cam" }
                input.cameraX = x
                input.cameraY = y
            }
            if let value = fields["granted"] {
                guard value == "0" || value == "1" else { return "error:granted" }
                input.grantIssuedThisStep = value == "1"
            }
            return evaluate(input).code
        case "callout":
            guard let languageName = fields["lang"], let language = Spec.Language(rawValue: languageName) else { return "error:lang" }
            guard let kindName = fields["kind"], let calloutKind = Spec.CalloutKind(rawValue: kindName) else { return "error:kind" }
            var visible: Spec.CalloutKind?
            if let value = fields["visible"], value != "-" {
                guard let shown = Spec.CalloutKind(rawValue: value) else { return "error:visible" }
                visible = shown
            }
            return decideCallout(language: language, kind: calloutKind, text: text ?? "", visible: visible).code
        case "dwell":
            guard let languageName = fields["lang"], let language = Spec.Language(rawValue: languageName) else { return "error:lang" }
            return pacing(language: language, text: text ?? "").code
        default:
            return "error:kind:\(kind)"
        }
    }

    // MARK: - Checker

    /// Everything wrong with a registry; empty when it holds.
    public static func problems(
        steps: [Spec.Step] = Registry.steps,
        cards: [Spec.Card] = Registry.cards,
        scenarios: [Spec.Scenario] = Registry.scenarios,
        cases: [Spec.StandardCase] = Registry.standardCases,
        digest: UInt64 = Registry.standardCasesDigest
    ) -> [String] {
        var found: [String] = []
        // Steps.
        if steps.count != 8 { found.append("steps: \(steps.count), want 8") }
        if steps.map(\.id) != Spec.StepID.allCases { found.append("steps: not the eight steps in order") }
        var produced: [Spec.AssetKind] = []
        var previous: Spec.StepID?
        for (index, item) in steps.enumerated() {
            if item.order != index + 1 { found.append("\(item.id.rawValue): order \(item.order), want \(index + 1)") }
            if item.prerequisite != previous { found.append("\(item.id.rawValue): prerequisite is not the step before") }
            if item.budgetSec <= 0 { found.append("\(item.id.rawValue): budget must be positive") }
            if item.costYuan < 0 { found.append("\(item.id.rawValue): negative cost") }
            if item.requiresAssets != produced { found.append("\(item.id.rawValue): requires \(item.requiresAssets.map(\.rawValue)), want every earlier asset \(produced.map(\.rawValue))") }
            if let made = item.producesAsset {
                if produced.contains(made) { found.append("\(item.id.rawValue): builds \(made.rawValue) twice") }
                produced.append(made)
            }
            previous = item.id
        }
        if Set(steps.map(\.requiredEvent)).count != steps.count { found.append("steps: two steps finish on one event") }
        let total = steps.reduce(0) { $0 + $1.budgetSec }
        if total > Registry.tutorialBudgetLimitSec { found.append("steps: budget \(total) s over \(Registry.tutorialBudgetLimitSec) s") }
        let cost = steps.reduce(0) { $0 + $1.costYuan }
        if cost > Registry.startingBalanceYuan { found.append("steps: cost \(cost) over the starting balance") }
        // Thresholds.
        if !(Registry.idleArrowSec < Registry.idleDemoSec && Registry.idleDemoSec < Registry.idleOfferSec) { found.append("idle: tiers not increasing") }
        if Registry.rescueGrantPermille <= 1_000 { found.append("grant: target not above the cost") }
        if Registry.maxConcurrentCallouts != 1 { found.append("callouts: more than one at once") }
        if !isOnMap(x: Registry.homeX, y: Registry.homeY) { found.append("map: home off the map") }
        for language in Spec.Language.allCases where softLimit(language) > hardLimit(language) {
            found.append("\(language.rawValue): soft limit above hard limit")
        }
        // Cards.
        var seen: Set<String> = []
        for card in cards {
            let key = "\(card.owner.rawValue).\(card.language.rawValue)"
            if !seen.insert(key).inserted { found.append("card \(key): twice") }
            let count = units(of: card.text)
            if count == 0 { found.append("card \(key): empty") }
            if count > softLimit(card.language) { found.append("card \(key): \(count) over soft limit \(softLimit(card.language))") }
            if !pacing(language: card.language, text: card.text).fits { found.append("card \(key): does not fit") }
        }
        for owner in Spec.CardOwner.allCases {
            for language in Spec.Language.allCases where !seen.contains("\(owner.rawValue).\(language.rawValue)") {
                found.append("card \(owner.rawValue).\(language.rawValue): missing")
            }
        }
        for language in Spec.Language.allCases {
            let worst = String(repeating: "a", count: hardLimit(language))
            if !pacing(language: language, text: worst).fits { found.append("\(language.rawValue): a card at the hard limit does not fit") }
        }
        // Scenarios.
        if scenarios.count != 12 { found.append("scenarios: \(scenarios.count), want 12") }
        if Set(scenarios.map(\.id)).count != scenarios.count { found.append("scenarios: duplicate id") }
        for scenario in scenarios {
            guard let state = run(scenario.actions) else {
                found.append("\(scenario.id): a token does not parse")
                continue
            }
            let got = outcome(state)
            if got != scenario.expected { found.append("\(scenario.id): got \(got), want \(scenario.expected)") }
        }
        // Reference cases.
        if cases.count != 16 { found.append("cases: \(cases.count), want 16") }
        if Set(cases.map(\.id)).count != cases.count { found.append("cases: duplicate id") }
        for item in cases {
            let got = runCase(item.input)
            if got != item.expected { found.append("\(item.id): got \(got), want \(item.expected)") }
        }
        if standardCasesDigest(cases) != digest { found.append("cases: digest changed") }
        return found
    }
}
