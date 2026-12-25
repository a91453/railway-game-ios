package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreTutorialOnboardingRegistry as Registry
import io.github.a91453.railwaygame.AppStoreTutorialOnboardingSpec as Spec

// Decision 2127: the Android 1:1 counterpart of iOS decision 1523's engine
// (Sources/GamePresentation/AppStoreTutorialOnboardingEngine.swift). A
// stateless set of functions on whole numbers: the tutorial's state machine
// (start, finish a step, skip, replay in a sandbox that never writes the
// career save), the rescue for the four ways a player gets stuck, the card
// length and one-card-at-a-time gate, the card's reading pace and height, and
// the reference cases' exact outputs.
//
// Swift's `inout State` is a new State returned here; every type is immutable.
// Where Swift traps on a 64-bit overflow, this throws ArithmeticException.
// [AppStoreTutorialOnboardingEngine.StateCodec] stands in for Swift's Codable.

/** Decision 1523's rules, on whole numbers only. */
object AppStoreTutorialOnboardingEngine {
    // region Arithmetic

    /** `ceil(a / b)` for `a >= 0`, `b > 0`. */
    fun ceilDiv(a: Long, b: Long): Long = (Math.addExact(a, b) - 1) / b

    /** A card's length: its Unicode code points (Swift's scalars, Python's `len`), so all sides count the same. */
    fun units(text: String): Long = text.codePointCount(0, text.length).toLong()

    /** FNV-1a 64 over UTF-8. */
    fun fnv1a64(text: String): ULong {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = hash xor byte.toUByte().toULong()
            hash *= 0x0000_0100_0000_01b3uL
        }
        return hash
    }

    /** The digest of the reference cases' expected outputs. */
    fun standardCasesDigest(cases: List<Spec.StandardCase> = Registry.standardCases): ULong =
        fnv1a64(cases.joinToString("\n") { it.expected })

    /** Swift's `Int(_:)`: an optional sign and ASCII digits that fit 64 bits, nothing else. */
    private fun parseInt(text: String): Long? {
        val digits = if (text.startsWith("+") || text.startsWith("-")) text.drop(1) else text
        if (digits.isEmpty() || digits.any { it !in '0'..'9' }) return null
        return text.toLongOrNull()
    }

    // endregion
    // region Steps

    fun step(id: Spec.StepID): Spec.Step = Registry.steps.firstOrNull { it.id == id } ?: Registry.steps[0]

    fun next(after: Spec.StepID): Spec.StepID? = Spec.StepID.entries.getOrNull(after.ordinal + 1)

    /** The step that builds an asset. */
    fun producer(of: Spec.AssetKind): Spec.StepID? = Registry.steps.firstOrNull { it.producesAsset == of }?.id

    fun totalBudgetSec(steps: List<Spec.Step> = Registry.steps): Long = steps.sumOf { it.budgetSec }

    // endregion
    // region Rescue

    /** What the rescue looks at. */
    data class RescueInput(
        val step: Spec.StepID,
        val balanceYuan: Long = Registry.STARTING_BALANCE_YUAN,
        val assets: List<Spec.AssetKind> = step(step).requiresAssets,
        val cameraX: Long = Registry.HOME_X,
        val cameraY: Long = Registry.HOME_Y,
        val idleSec: Long = 0,
        val grantIssuedThisStep: Boolean = false,
    )

    /** The rescue's verdict, in the order it is looked for. */
    sealed interface RescueVerdict {
        val code: String

        data object None : RescueVerdict {
            override val code: String get() = "none"
        }

        data class RewindToPrerequisiteStep(val step: Spec.StepID) : RescueVerdict {
            override val code: String get() = "rewind:${step.rawValue}"
        }

        data class RescueGrantIssued(val amountYuan: Long, val newBalanceYuan: Long) : RescueVerdict {
            override val code: String get() = "grant:$amountYuan->$newBalanceYuan"
        }

        data object ShowReturnHomePulse : RescueVerdict {
            override val code: String get() = "pulse:returnHome"
        }

        data object HighlightArrow : RescueVerdict {
            override val code: String get() = "hint:arrow"
        }

        data object InteractiveDemo : RescueVerdict {
            override val code: String get() = "hint:demo"
        }

        data object OfferAutoCompleteOrSkip : RescueVerdict {
            override val code: String get() = "hint:offerAutoCompleteOrSkip"
        }
    }

    /** The balance a grant tops up to: 1.5 times the step's cost. */
    fun grantTarget(costYuan: Long): Long = Math.multiplyExact(costYuan, Registry.RESCUE_GRANT_PERMILLE) / 1_000

    fun isOnMap(x: Long, y: Long): Boolean =
        x >= Registry.MAP_MIN_X && x <= Registry.MAP_MAX_X && y >= Registry.MAP_MIN_Y && y <= Registry.MAP_MAX_Y

    /** The idle ladder: 20 s arrow, 45 s demonstration, 90 s offer. */
    fun idleTier(idleSec: Long): RescueVerdict = when {
        idleSec >= Registry.IDLE_OFFER_SEC -> RescueVerdict.OfferAutoCompleteOrSkip
        idleSec >= Registry.IDLE_DEMO_SEC -> RescueVerdict.InteractiveDemo
        idleSec >= Registry.IDLE_ARROW_SEC -> RescueVerdict.HighlightArrow
        else -> RescueVerdict.None
    }

    /** The earliest step that builds an asset this step needs and that is gone. */
    fun rewindTarget(step: Spec.StepID, assets: List<Spec.AssetKind>): Spec.StepID? {
        val missing = step(step).requiresAssets.filter { it !in assets }
        return Registry.steps.firstOrNull { it.producesAsset != null && it.producesAsset in missing }?.id
    }

    /**
     * The rescue: a needed asset gone, then money short of the step's cost,
     * then the camera off the map, then the idle ladder.
     */
    fun evaluate(input: RescueInput): RescueVerdict {
        rewindTarget(input.step, input.assets)?.let { return RescueVerdict.RewindToPrerequisiteStep(it) }
        val cost = step(input.step).costYuan
        if (cost > 0 && input.balanceYuan < cost) {
            if (input.grantIssuedThisStep) return RescueVerdict.OfferAutoCompleteOrSkip
            val target = grantTarget(cost)
            return RescueVerdict.RescueGrantIssued(Math.subtractExact(target, input.balanceYuan), target)
        }
        if (!isOnMap(input.cameraX, input.cameraY)) {
            if (input.idleSec >= Registry.IDLE_OFFER_SEC) return RescueVerdict.OfferAutoCompleteOrSkip
            if (input.idleSec >= Registry.IDLE_ARROW_SEC) return RescueVerdict.ShowReturnHomePulse
            return RescueVerdict.None
        }
        return idleTier(input.idleSec)
    }

    // endregion
    // region Cards

    fun hardLimit(language: Spec.Language): Long = when (language) {
        Spec.Language.ZH_HANT -> Registry.ZH_HANT_HARD_LIMIT
        Spec.Language.JA -> Registry.JA_HARD_LIMIT
        Spec.Language.EN -> Registry.EN_HARD_LIMIT
    }

    fun softLimit(language: Spec.Language): Long = when (language) {
        Spec.Language.ZH_HANT -> Registry.ZH_HANT_SOFT_LIMIT
        Spec.Language.JA -> Registry.JA_SOFT_LIMIT
        Spec.Language.EN -> Registry.EN_SOFT_LIMIT
    }

    fun readPerSec(language: Spec.Language): Long = when (language) {
        Spec.Language.ZH_HANT -> Registry.ZH_HANT_READ_PER_SEC
        Spec.Language.JA -> Registry.JA_READ_PER_SEC
        Spec.Language.EN -> Registry.EN_READ_PER_SEC
    }

    fun glyphPt(language: Spec.Language): Long =
        if (language == Spec.Language.EN) Registry.LATIN_GLYPH_PT else Registry.CJK_GLYPH_PT

    /** Whether a card may go on screen. */
    sealed interface CalloutDecision {
        val code: String
        val isShown: Boolean get() = false

        data class Show(val language: Spec.Language, val units: Long, val limit: Long) : CalloutDecision {
            override val code: String get() = "show:${language.rawValue}:$units/$limit"
            override val isShown: Boolean get() = true
        }

        data class Replace(
            val dismissing: Spec.CalloutKind,
            val language: Spec.Language,
            val units: Long,
            val limit: Long,
        ) : CalloutDecision {
            override val code: String get() = "replace:${dismissing.rawValue}:${language.rawValue}:$units/$limit"
            override val isShown: Boolean get() = true
        }

        data object RejectEmpty : CalloutDecision {
            override val code: String get() = "reject:empty"
        }

        data class RejectOverLength(val language: Spec.Language, val units: Long, val limit: Long) : CalloutDecision {
            override val code: String get() = "reject:overLength:${language.rawValue}:$units/$limit"
        }

        data class RejectConcurrent(val visible: Spec.CalloutKind) : CalloutDecision {
            override val code: String get() = "reject:concurrent:${visible.rawValue}"
        }
    }

    /**
     * The length limit first, then one card at a time: a new card replaces the
     * one on screen only when it ranks higher, so the screen never holds two.
     */
    fun decideCallout(
        language: Spec.Language,
        kind: Spec.CalloutKind,
        text: String,
        visible: Spec.CalloutKind?,
    ): CalloutDecision {
        val count = units(text)
        val limit = hardLimit(language)
        return when {
            count == 0L -> CalloutDecision.RejectEmpty
            count > limit -> CalloutDecision.RejectOverLength(language, count, limit)
            visible == null -> CalloutDecision.Show(language, count, limit)
            kind.priority > visible.priority -> CalloutDecision.Replace(visible, language, count, limit)
            else -> CalloutDecision.RejectConcurrent(visible)
        }
    }

    // endregion
    // region Pace and height

    val cardTextWidthPt: Long
        get() = Registry.SCREEN_WIDTH_PT - 2 * Registry.CARD_SIDE_MARGIN_PT - 2 * Registry.CARD_PADDING_PT

    fun charsPerLine(language: Spec.Language): Long = cardTextWidthPt / glyphPt(language)

    val maxCardHeightPt: Long
        get() = Registry.SCREEN_HEIGHT_PT - Registry.TOP_RESERVED_PT - Registry.TOOLBAR_PT - Registry.MIN_FREE_MAP_PT

    /** A card's lines, height, shortest time on screen and when it folds. */
    data class CardPacing(
        val units: Long,
        val lines: Long,
        val heightPt: Long,
        val dwellSec: Long,
        val collapseSec: Long,
        val fits: Boolean,
    ) {
        val code: String
            get() = "units=$units lines=$lines height=${heightPt}pt dwell=${dwellSec}s collapse=${collapseSec}s " +
                if (fits) "fits" else "overflows"
    }

    fun pacing(language: Spec.Language, text: String): CardPacing {
        val count = units(text)
        val lines = ceilDiv(count, charsPerLine(language))
        val height = 2 * Registry.CARD_PADDING_PT + Registry.TITLE_LINE_PT + Registry.BUTTON_ROW_PT + lines * Registry.LINE_HEIGHT_PT
        val dwell = maxOf(Registry.MIN_DWELL_SEC, ceilDiv(count, readPerSec(language)))
        val collapse = dwell + Registry.COLLAPSE_GRACE_SEC
        val fits = height <= maxCardHeightPt && collapse < Registry.IDLE_ARROW_SEC
        return CardPacing(count, lines, height, dwell, collapse, fits)
    }

    // endregion
    // region State machine

    enum class Mode(override val rawValue: String) : Spec.RawValued {
        NOT_STARTED("notStarted"),
        ACTIVE("active"),
        COMPLETED("completed"),
        SKIPPED("skipped"),
    }

    enum class SaveSlot(override val rawValue: String) : Spec.RawValued {
        CAREER("career"),
        SANDBOX("sandbox"),
    }

    /** The part of a world the tutorial looks at. */
    data class World(
        val balanceYuan: Long,
        val assets: List<Spec.AssetKind>,
        val cameraX: Long,
        val cameraY: Long,
        /** How many times this world's save was written. */
        val saveRevision: Long,
    ) {
        companion object {
            val fresh = World(
                balanceYuan = Registry.STARTING_BALANCE_YUAN,
                assets = emptyList(),
                cameraX = Registry.HOME_X,
                cameraY = Registry.HOME_Y,
                saveRevision = 0,
            )
        }
    }

    data class State(
        val mode: Mode,
        val step: Spec.StepID?,
        val career: World,
        /** The replay's world; `null` outside a replay. */
        val sandbox: World?,
        /** The career's mode to go back to when the replay ends. */
        val resumeMode: Mode?,
        val sandboxWrites: Long,
        val grantedSteps: List<Spec.StepID>,
        val grants: Long,
        val rewinds: Long,
        val idleSec: Long,
        val elapsedSec: Long,
        val visibleCallout: Spec.CalloutKind?,
        val pulseShown: Boolean,
        val offerShown: Boolean,
        val last: String,
    ) {
        val slot: SaveSlot get() = if (sandbox == null) SaveSlot.CAREER else SaveSlot.SANDBOX

        /** The active world: the sandbox during a replay, otherwise the career. */
        val world: World get() = sandbox ?: career

        /** Changes the active world only. */
        internal fun withWorld(change: (World) -> World): State =
            if (sandbox != null) copy(sandbox = change(sandbox)) else copy(career = change(career))

        companion object {
            val initial = State(
                mode = Mode.NOT_STARTED,
                step = null,
                career = World.fresh,
                sandbox = null,
                resumeMode = null,
                sandboxWrites = 0,
                grantedSteps = emptyList(),
                grants = 0,
                rewinds = 0,
                idleSec = 0,
                elapsedSec = 0,
                visibleCallout = null,
                pulseShown = false,
                offerShown = false,
                last = "none",
            )
        }
    }

    /** What the player (or time) does. */
    sealed interface Action {
        data object Start : Action
        data object Replay : Action
        data object Skip : Action
        data class Wait(val seconds: Long) : Action
        data class Perform(val event: Spec.GameEvent, val afterSec: Long) : Action
        data class Spend(val yuan: Long) : Action
        data class Delete(val asset: Spec.AssetKind) : Action
        data class Pan(val x: Long, val y: Long) : Action
        data object TapHome : Action
        data object AutoComplete : Action
        data class Callout(val language: Spec.Language, val kind: Spec.CalloutKind, val text: String) : Action
        data object Dismiss : Action

        companion object {
            /**
             * `start`, `replay`, `skip`, `wait:N`, `do:EVENT@N`, `spend:N`,
             * `delete:ASSET`, `pan:X,Y`, `tapHome`, `autoComplete`,
             * `card:LANG:KIND:TEXT`, `dismiss`; `null` for anything else.
             */
            fun parse(token: String): Action? {
                val colon = token.indexOf(':')
                if (colon < 0) {
                    return when (token) {
                        "start" -> Start
                        "replay" -> Replay
                        "skip" -> Skip
                        "tapHome" -> TapHome
                        "autoComplete" -> AutoComplete
                        "dismiss" -> Dismiss
                        else -> null
                    }
                }
                val value = token.substring(colon + 1)
                return when (token.substring(0, colon)) {
                    "wait" -> parseInt(value)?.takeIf { it >= 0 }?.let(::Wait)
                    "spend" -> parseInt(value)?.takeIf { it >= 0 }?.let(::Spend)
                    "delete" -> Spec.fromRaw<Spec.AssetKind>(value)?.let(::Delete)
                    "do" -> {
                        val pieces = value.split('@')
                        if (pieces.size != 2) return null
                        val event = Spec.fromRaw<Spec.GameEvent>(pieces[0]) ?: return null
                        val seconds = parseInt(pieces[1])?.takeIf { it >= 0 } ?: return null
                        Perform(event, seconds)
                    }
                    "pan" -> {
                        val pieces = value.split(',')
                        if (pieces.size != 2) return null
                        Pan(parseInt(pieces[0]) ?: return null, parseInt(pieces[1]) ?: return null)
                    }
                    "card" -> {
                        val pieces = value.split(':', limit = 3)
                        if (pieces.size != 3) return null
                        val language = Spec.fromRaw<Spec.Language>(pieces[0]) ?: return null
                        val kind = Spec.fromRaw<Spec.CalloutKind>(pieces[1]) ?: return null
                        Callout(language, kind, pieces[2])
                    }
                    else -> null
                }
            }
        }
    }

    /** Writes the active world's save: the sandbox's during a replay, never the career's. */
    internal fun persist(state: State): State {
        val written = state.withWorld { it.copy(saveRevision = it.saveRevision + 1) }
        return if (written.sandbox != null) written.copy(sandboxWrites = written.sandboxWrites + 1) else written
    }

    /**
     * Finishes the current step (paid or not), moves past steps whose asset is
     * already there, and writes the active save once.
     */
    internal fun advance(from: State, id: Spec.StepID, pay: Boolean): Pair<State, String> {
        val done = step(id)
        var state = from
        if (pay) state = state.withWorld { it.copy(balanceYuan = Math.subtractExact(it.balanceYuan, done.costYuan)) }
        val made = done.producesAsset
        if (made != null && made !in state.world.assets) {
            state = state.withWorld { world ->
                world.copy(assets = Spec.AssetKind.entries.filter { it == made || it in world.assets })
            }
        }
        state = persist(state.copy(idleSec = 0, offerShown = false, pulseShown = false))
        var nextStep = next(id)
        while (nextStep != null) {
            val built = step(nextStep).producesAsset
            if (built == null || built !in state.world.assets) break
            nextStep = next(nextStep)
        }
        if (nextStep != null) return state.copy(step = nextStep) to "advanced:${nextStep.rawValue}"
        if (state.sandbox != null) {
            val closed = state.copy(step = null, sandbox = null, mode = state.resumeMode ?: Mode.COMPLETED, resumeMode = null)
            return closed to "sandbox:closed:completed"
        }
        return state.copy(step = null, mode = Mode.COMPLETED) to "completed"
    }

    /** Applies the rescue's verdict to the state. */
    internal fun rescue(state: State): Pair<State, RescueVerdict> {
        val current = state.step
        if (state.mode != Mode.ACTIVE || current == null) return state to RescueVerdict.None
        val world = state.world
        val verdict = evaluate(
            RescueInput(
                step = current,
                balanceYuan = world.balanceYuan,
                assets = world.assets,
                cameraX = world.cameraX,
                cameraY = world.cameraY,
                idleSec = state.idleSec,
                grantIssuedThisStep = current in state.grantedSteps,
            ),
        )
        val rescued = when (verdict) {
            is RescueVerdict.RewindToPrerequisiteStep ->
                state.copy(step = verdict.step, rewinds = state.rewinds + 1, idleSec = 0, offerShown = false, pulseShown = false)
            is RescueVerdict.RescueGrantIssued ->
                state.withWorld { it.copy(balanceYuan = verdict.newBalanceYuan) }
                    .copy(grantedSteps = state.grantedSteps + current, grants = state.grants + 1)
            RescueVerdict.ShowReturnHomePulse -> state.copy(pulseShown = true)
            RescueVerdict.OfferAutoCompleteOrSkip -> state.copy(offerShown = true)
            RescueVerdict.None, RescueVerdict.HighlightArrow, RescueVerdict.InteractiveDemo -> state
        }
        return rescued to verdict
    }

    /** One action, then the rescue while the tutorial runs. */
    fun apply(action: Action, to: State): State {
        // The step being played, or null when the tutorial is not running.
        val current = to.step.takeIf { to.mode == Mode.ACTIVE }
        val (state, result) = when (action) {
            Action.Start -> {
                if (to.mode != Mode.NOT_STARTED) return to.copy(last = "ignored:start")
                to.copy(mode = Mode.ACTIVE, step = Spec.StepID.STEP01_CAMERA_PAN_ZOOM, idleSec = 0, elapsedSec = 0) to "started"
            }
            Action.Replay -> {
                val finished = to.mode == Mode.COMPLETED || to.mode == Mode.SKIPPED
                if (!finished || to.sandbox != null) return to.copy(last = "ignored:replay")
                to.copy(
                    resumeMode = to.mode,
                    sandbox = World.fresh,
                    mode = Mode.ACTIVE,
                    step = Spec.StepID.STEP01_CAMERA_PAN_ZOOM,
                    grantedSteps = emptyList(),
                    grants = 0,
                    rewinds = 0,
                    idleSec = 0,
                    elapsedSec = 0,
                    visibleCallout = null,
                    pulseShown = false,
                    offerShown = false,
                ) to "replay:sandbox"
            }
            Action.Skip -> {
                if (current == null) return to.copy(last = "ignored:skip")
                val left = to.copy(step = null, visibleCallout = null, pulseShown = false, offerShown = false)
                return if (left.sandbox != null) {
                    left.copy(sandbox = null, mode = left.resumeMode ?: Mode.SKIPPED, resumeMode = null, last = "sandbox:closed:skipped")
                } else {
                    left.copy(mode = Mode.SKIPPED, last = "skipped:${current.rawValue}")
                }
            }
            is Action.Wait -> {
                if (current == null) return to.copy(last = "ignored:wait")
                to.passing(action.seconds) to "none"
            }
            is Action.Perform -> {
                if (current == null) return to.copy(last = "ignored:${action.event.rawValue}")
                val later = to.passing(action.afterSec)
                val wanted = step(current)
                when {
                    action.event != wanted.requiredEvent -> later to "ignored:${action.event.rawValue}"
                    wanted.costYuan > later.world.balanceYuan -> later.copy(idleSec = 0) to "blocked:funds:${wanted.costYuan}"
                    else -> advance(later, current, pay = true)
                }
            }
            is Action.Spend -> {
                val paid = minOf(action.yuan, to.world.balanceYuan)
                to.withWorld { it.copy(balanceYuan = Math.subtractExact(it.balanceYuan, paid)) }.copy(idleSec = 0) to "spent:$paid"
            }
            is Action.Delete -> {
                if (action.asset !in to.world.assets) return to.copy(last = "ignored:delete")
                to.withWorld { world -> world.copy(assets = world.assets.filter { it != action.asset }) }.copy(idleSec = 0) to
                    "deleted:${action.asset.rawValue}"
            }
            is Action.Pan -> {
                val moved = to.withWorld { it.copy(cameraX = action.x, cameraY = action.y) }
                moved.copy(idleSec = 0, pulseShown = moved.pulseShown && !isOnMap(action.x, action.y)) to "pan:${action.x},${action.y}"
            }
            Action.TapHome -> {
                if (!to.pulseShown) return to.copy(last = "ignored:tapHome")
                to.withWorld { it.copy(cameraX = Registry.HOME_X, cameraY = Registry.HOME_Y) }.copy(pulseShown = false, idleSec = 0) to
                    "recentered:${Registry.HOME_X},${Registry.HOME_Y}"
            }
            Action.AutoComplete -> {
                if (current == null || !to.offerShown) return to.copy(last = "ignored:autoComplete")
                advance(to, current, pay = false).first to "autoCompleted:${current.rawValue}"
            }
            is Action.Callout -> {
                val decision = decideCallout(action.language, action.kind, action.text, to.visibleCallout)
                return to.copy(visibleCallout = if (decision.isShown) action.kind else to.visibleCallout, last = decision.code)
            }
            Action.Dismiss -> return to.copy(visibleCallout = null, last = "dismissed")
        }
        val (rescued, verdict) = rescue(state)
        return rescued.copy(last = if (verdict == RescueVerdict.None) result else verdict.code)
    }

    private fun State.passing(seconds: Long): State =
        copy(idleSec = Math.addExact(idleSec, seconds), elapsedSec = Math.addExact(elapsedSec, seconds))

    /** Runs a scenario's tokens from the start; `null` when a token does not parse. */
    fun run(tokens: List<String>): State? {
        var state = State.initial
        for (token in tokens) state = apply(Action.parse(token) ?: return null, state)
        return state
    }

    /** The line a scenario's `expected` holds. */
    fun outcome(state: State): String {
        val world = state.world
        return "mode=${state.mode.rawValue} step=${state.step?.rawValue ?: "-"} slot=${state.slot.rawValue} " +
            "balance=${world.balanceYuan} career=${state.career.balanceYuan}/r${state.career.saveRevision} " +
            "sandboxWrites=${state.sandboxWrites} grants=${state.grants} rewinds=${state.rewinds} " +
            "elapsed=${state.elapsedSec} last=${state.last}"
    }

    // endregion
    // region Reference cases

    /**
     * `budget`; `rescue step=… [balance=…] [assets=a,b|-] [idle=…] [cam=x,y]
     * [granted=0|1]`; `callout lang=… kind=… visible=…|- text=…`;
     * `dwell lang=… text=…`. `text=` takes the rest of the line.
     */
    fun runCase(input: String): String {
        val at = input.indexOf(TEXT_FIELD)
        val head = if (at < 0) input else input.substring(0, at)
        val text = if (at < 0) "" else input.substring(at + TEXT_FIELD.length)
        val words = head.split(' ').filter { it.isNotEmpty() }
        val kind = words.firstOrNull() ?: return "error:empty"
        val fields = HashMap<String, String>()
        for (word in words.drop(1)) {
            val equals = word.indexOf('=')
            if (equals < 0) return "error:field:$word"
            fields[word.substring(0, equals)] = word.substring(equals + 1)
        }
        return when (kind) {
            "budget" -> {
                val total = totalBudgetSec()
                val verdict = if (total <= Registry.TUTORIAL_BUDGET_LIMIT_SEC) "within" else "over"
                "steps=${Registry.steps.size} total=$total limit=${Registry.TUTORIAL_BUDGET_LIMIT_SEC} $verdict"
            }
            "rescue" -> runRescueCase(fields)
            "callout" -> {
                val language = fields["lang"]?.let { Spec.fromRaw<Spec.Language>(it) } ?: return "error:lang"
                val calloutKind = fields["kind"]?.let { Spec.fromRaw<Spec.CalloutKind>(it) } ?: return "error:kind"
                val visible = fields["visible"]?.takeIf { it != "-" }
                    ?.let { Spec.fromRaw<Spec.CalloutKind>(it) ?: return "error:visible" }
                decideCallout(language, calloutKind, text, visible).code
            }
            "dwell" -> {
                val language = fields["lang"]?.let { Spec.fromRaw<Spec.Language>(it) } ?: return "error:lang"
                pacing(language, text).code
            }
            else -> "error:kind:$kind"
        }
    }

    private const val TEXT_FIELD = " text="

    private fun runRescueCase(fields: Map<String, String>): String {
        val id = fields["step"]?.let { Spec.fromRaw<Spec.StepID>(it) } ?: return "error:step"
        var input = RescueInput(id)
        fields["balance"]?.let { value ->
            input = input.copy(balanceYuan = parseInt(value) ?: return "error:balance")
        }
        fields["assets"]?.let { value ->
            val names = if (value == "-") emptyList() else value.split(',').filter { it.isNotEmpty() }
            input = input.copy(assets = names.map { Spec.fromRaw<Spec.AssetKind>(it) ?: return "error:asset" })
        }
        fields["idle"]?.let { value ->
            input = input.copy(idleSec = parseInt(value) ?: return "error:idle")
        }
        fields["cam"]?.let { value ->
            val pieces = value.split(',').filter { it.isNotEmpty() }
            if (pieces.size != 2) return "error:cam"
            input = input.copy(
                cameraX = parseInt(pieces[0]) ?: return "error:cam",
                cameraY = parseInt(pieces[1]) ?: return "error:cam",
            )
        }
        fields["granted"]?.let { value ->
            if (value != "0" && value != "1") return "error:granted"
            input = input.copy(grantIssuedThisStep = value == "1")
        }
        return evaluate(input).code
    }

    // endregion
    // region Checker

    /** Everything wrong with a registry; empty when it holds. */
    fun problems(
        steps: List<Spec.Step> = Registry.steps,
        cards: List<Spec.Card> = Registry.cards,
        scenarios: List<Spec.Scenario> = Registry.scenarios,
        cases: List<Spec.StandardCase> = Registry.standardCases,
        digest: ULong = Registry.STANDARD_CASES_DIGEST,
    ): List<String> {
        val found = ArrayList<String>()
        // Steps.
        if (steps.size != 8) found += "steps: ${steps.size}, want 8"
        if (steps.map { it.id } != Spec.StepID.entries.toList()) found += "steps: not the eight steps in order"
        val produced = ArrayList<Spec.AssetKind>()
        var previous: Spec.StepID? = null
        steps.forEachIndexed { index, item ->
            val name = item.id.rawValue
            if (item.order != index + 1L) found += "$name: order ${item.order}, want ${index + 1}"
            if (item.prerequisite != previous) found += "$name: prerequisite is not the step before"
            if (item.budgetSec <= 0) found += "$name: budget must be positive"
            if (item.costYuan < 0) found += "$name: negative cost"
            if (item.requiresAssets != produced) {
                found += "$name: requires ${swiftList(item.requiresAssets)}, want every earlier asset ${swiftList(produced)}"
            }
            item.producesAsset?.let { made ->
                if (made in produced) found += "$name: builds ${made.rawValue} twice"
                produced += made
            }
            previous = item.id
        }
        if (steps.map { it.requiredEvent }.toSet().size != steps.size) found += "steps: two steps finish on one event"
        val total = steps.sumOf { it.budgetSec }
        if (total > Registry.TUTORIAL_BUDGET_LIMIT_SEC) found += "steps: budget $total s over ${Registry.TUTORIAL_BUDGET_LIMIT_SEC} s"
        val cost = steps.sumOf { it.costYuan }
        if (cost > Registry.STARTING_BALANCE_YUAN) found += "steps: cost $cost over the starting balance"
        found += thresholdProblems()
        // Cards.
        val seen = HashSet<String>()
        for (card in cards) {
            val key = "${card.owner.rawValue}.${card.language.rawValue}"
            if (!seen.add(key)) found += "card $key: twice"
            val count = units(card.text)
            if (count == 0L) found += "card $key: empty"
            if (count > softLimit(card.language)) found += "card $key: $count over soft limit ${softLimit(card.language)}"
            if (!pacing(card.language, card.text).fits) found += "card $key: does not fit"
        }
        for (owner in Spec.CardOwner.entries) {
            for (language in Spec.Language.entries) {
                val key = "${owner.rawValue}.${language.rawValue}"
                if (key !in seen) found += "card $key: missing"
            }
        }
        for (language in Spec.Language.entries) {
            val worst = "a".repeat(hardLimit(language).toInt())
            if (!pacing(language, worst).fits) found += "${language.rawValue}: a card at the hard limit does not fit"
        }
        // Scenarios.
        if (scenarios.size != 12) found += "scenarios: ${scenarios.size}, want 12"
        if (scenarios.map { it.id }.toSet().size != scenarios.size) found += "scenarios: duplicate id"
        for (scenario in scenarios) {
            val state = run(scenario.actions)
            if (state == null) {
                found += "${scenario.id}: a token does not parse"
                continue
            }
            val got = outcome(state)
            if (got != scenario.expected) found += "${scenario.id}: got $got, want ${scenario.expected}"
        }
        // Reference cases.
        if (cases.size != 16) found += "cases: ${cases.size}, want 16"
        if (cases.map { it.id }.toSet().size != cases.size) found += "cases: duplicate id"
        for (item in cases) {
            val got = runCase(item.input)
            if (got != item.expected) found += "${item.id}: got $got, want ${item.expected}"
        }
        if (standardCasesDigest(cases) != digest) found += "cases: digest changed"
        return found
    }

    /** The registry's own numbers, all constants here: the checks stay so a changed constant is caught. */
    @Suppress("KotlinConstantConditions")
    private fun thresholdProblems(): List<String> {
        val found = ArrayList<String>()
        val tiers = listOf(Registry.IDLE_ARROW_SEC, Registry.IDLE_DEMO_SEC, Registry.IDLE_OFFER_SEC)
        if (tiers.zipWithNext().any { (a, b) -> a >= b }) found += "idle: tiers not increasing"
        if (Registry.RESCUE_GRANT_PERMILLE <= 1_000) found += "grant: target not above the cost"
        if (Registry.MAX_CONCURRENT_CALLOUTS != 1L) found += "callouts: more than one at once"
        if (!isOnMap(Registry.HOME_X, Registry.HOME_Y)) found += "map: home off the map"
        for (language in Spec.Language.entries) {
            if (softLimit(language) > hardLimit(language)) found += "${language.rawValue}: soft limit above hard limit"
        }
        return found
    }

    /** A list of raw values as Swift prints it: `["station", "track"]`. */
    private fun swiftList(assets: List<Spec.AssetKind>): String =
        assets.joinToString(", ", "[", "]") { "\"${it.rawValue}\"" }

    // endregion
    // region Saved progress

    /**
     * The tutorial's progress as Swift's `Codable` writes it: the same keys,
     * an absent key for `nil`, sorted keys and no spaces. Reading refuses
     * (`null`) what Swift refuses: a missing key, a wrong type, an unknown
     * step, asset, mode or card kind.
     */
    object StateCodec {
        fun encode(state: State): String = AppStoreIAPEntitlementCodec.write(
            obj(
                "mode" to text(state.mode),
                "step" to text(state.step),
                "career" to worldValue(state.career),
                "sandbox" to state.sandbox?.let(::worldValue),
                "resumeMode" to text(state.resumeMode),
                "sandboxWrites" to JsonValue.Number(state.sandboxWrites),
                "grantedSteps" to JsonValue.Array(state.grantedSteps.map { JsonValue.Text(it.rawValue) }),
                "grants" to JsonValue.Number(state.grants),
                "rewinds" to JsonValue.Number(state.rewinds),
                "idleSec" to JsonValue.Number(state.idleSec),
                "elapsedSec" to JsonValue.Number(state.elapsedSec),
                "visibleCallout" to text(state.visibleCallout),
                "pulseShown" to JsonValue.Bool(state.pulseShown),
                "offerShown" to JsonValue.Bool(state.offerShown),
                "last" to JsonValue.Text(state.last),
            ),
        )

        fun decode(json: String): State? {
            val o = MiniJson.parseObject(json) ?: return null
            return State(
                mode = Spec.fromRaw<Mode>(o.string("mode") ?: return null) ?: return null,
                step = if (o.has("step")) Spec.fromRaw<Spec.StepID>(o.string("step") ?: return null) ?: return null else null,
                career = world(o.obj("career") ?: return null) ?: return null,
                sandbox = if (o.has("sandbox")) world(o.obj("sandbox") ?: return null) ?: return null else null,
                resumeMode = if (o.has("resumeMode")) Spec.fromRaw<Mode>(o.string("resumeMode") ?: return null) ?: return null else null,
                sandboxWrites = o.long("sandboxWrites") ?: return null,
                grantedSteps = (o.array("grantedSteps") ?: return null).map { item ->
                    Spec.fromRaw<Spec.StepID>((item as? JsonValue.Text)?.value ?: return null) ?: return null
                },
                grants = o.long("grants") ?: return null,
                rewinds = o.long("rewinds") ?: return null,
                idleSec = o.long("idleSec") ?: return null,
                elapsedSec = o.long("elapsedSec") ?: return null,
                visibleCallout = if (o.has("visibleCallout")) {
                    Spec.fromRaw<Spec.CalloutKind>(o.string("visibleCallout") ?: return null) ?: return null
                } else {
                    null
                },
                pulseShown = o.bool("pulseShown") ?: return null,
                offerShown = o.bool("offerShown") ?: return null,
                last = o.string("last") ?: return null,
            )
        }

        private fun obj(vararg pairs: Pair<String, JsonValue?>): JsonValue.Object =
            JsonValue.Object(pairs.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

        private fun text(value: Spec.RawValued?): JsonValue? = value?.let { JsonValue.Text(it.rawValue) }

        private fun worldValue(world: World): JsonValue = obj(
            "balanceYuan" to JsonValue.Number(world.balanceYuan),
            "assets" to JsonValue.Array(world.assets.map { JsonValue.Text(it.rawValue) }),
            "cameraX" to JsonValue.Number(world.cameraX),
            "cameraY" to JsonValue.Number(world.cameraY),
            "saveRevision" to JsonValue.Number(world.saveRevision),
        )

        /** Swift's `decodeIfPresent`: absent or `null` is `nil`. */
        private fun JsonValue.Object.has(key: String): Boolean = (members[key] ?: JsonValue.Null) != JsonValue.Null

        private fun world(o: JsonValue.Object): World? = World(
            balanceYuan = o.long("balanceYuan") ?: return null,
            assets = (o.array("assets") ?: return null).map { item ->
                Spec.fromRaw<Spec.AssetKind>((item as? JsonValue.Text)?.value ?: return null) ?: return null
            },
            cameraX = o.long("cameraX") ?: return null,
            cameraY = o.long("cameraY") ?: return null,
            saveRevision = o.long("saveRevision") ?: return null,
        )
    }

    // endregion
}
