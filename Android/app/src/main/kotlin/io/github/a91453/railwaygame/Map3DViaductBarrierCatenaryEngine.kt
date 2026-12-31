package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DViaductBarrierCatenaryRegistry as Registry

/*
 * Decision 2062: the Android copy of iOS's decision 1530 engine
 * (Sources/GamePresentation/Map3DViaductBarrierCatenaryEngine.swift). Whole
 * numbers only, so every platform gives the same answer:
 *
 * - [VBCBarrierSelector] picks each side's noise barrier from the line class x
 *   sensitivity matrix, upgrades both sides to a full acoustic tube on a fast
 *   high-speed line between hospitals or schools, caps a steel truss at a low
 *   parapet and steps down under an airport height limit;
 * - [VBCHoodPlanner] finds a tunnel portal's micro-pressure wave hood from the
 *   design speed and tunnel length, one step shorter on ballast, then steps it
 *   down until it stops short of a turnout throat and a platform end;
 * - [VBCCatenaryPlanner] refuses every mast on a third-rail line, picks a
 *   cantilever mast for one track and a portal gantry for two to four, takes the
 *   longest span whose chord sagitta stays within `maxStaggerDevCm`, and lays the
 *   masts evenly, a dead-end anchor mast at each end of a neutral section;
 * - [VBCStandardCaseRunner] formats the sixteen standard cases word for word.
 *
 * Where a sum or product does not fit 64 bits, Swift stops the app; here it is an
 * ArithmeticException, never a wrong answer.
 */

/** The engine's version. */
internal object Map3DViaductBarrierCatenaryEngine {
    const val FORMULA_VERSION = "viaduct-barrier-catenary-v1"
}

// Barriers

/** One side's barrier. */
internal data class VBCBarrierSide(
    val type: VBCBarrierType,
    val heightCm: Long,
    /** Track centre to the barrier's inner face plus its outward hood. */
    val clearanceCm: Long,
    /** `matrix` or `fullTube`, then `+steelTruss`, `+airportCap` for each cap that lowered it. */
    val reason: String,
) {
    val formatted: String get() = "${type.rawValue}@${heightCm}cm/clr$clearanceCm/$reason"
}

/** Both sides' barriers, or why the input was refused. */
internal sealed interface VBCBarrierResult {
    val formatted: String

    data class Placed(val left: VBCBarrierSide, val right: VBCBarrierSide) : VBCBarrierResult {
        override val formatted: String get() = "barrier(L=${left.formatted},R=${right.formatted})"
    }

    data class Invalid(val why: String) : VBCBarrierResult {
        override val formatted: String get() = "barrier(invalid,$why)"
    }
}

internal object VBCBarrierSelector {
    fun select(lineClass: VBCLineClass, designSpeedKmh: Long, viaduct: VBCViaductInput): VBCBarrierResult {
        val cap = viaduct.airportHeightCapCm
        if (cap != null && cap < 0) return VBCBarrierResult.Invalid("cap=$cap")
        val lineRule = Registry.lineClassRule(lineClass) ?: return VBCBarrierResult.Invalid("lineClass=${lineClass.rawValue}")
        val fullTube = lineClass == VBCLineClass.HIGH_SPEED &&
            designSpeedKmh >= Registry.constant("fullTubeMinSpeedKmh") &&
            viaduct.left == VBCSensitivity.HOSPITAL_SCHOOL_DENSE &&
            viaduct.right == VBCSensitivity.HOSPITAL_SCHOOL_DENSE

        fun side(sensitivity: VBCSensitivity): VBCBarrierSide {
            var type = if (fullTube) VBCBarrierType.FULL_ACOUSTIC_TUBE else Registry.matrixBarrier(lineClass, sensitivity)
            var reason = if (fullTube) "fullTube" else "matrix"
            if (viaduct.structure == VBCDeckStructure.STEEL_TRUSS_BRIDGE && rank(type) > rank(VBCBarrierType.LOW_PARAPET110CM)) {
                type = VBCBarrierType.LOW_PARAPET110CM
                reason += "+steelTruss"
            }
            if (cap != null && height(type) > cap) {
                while (height(type) > cap) type = stepDown(type) ?: break
                reason += "+airportCap"
            }
            val extra = Registry.barrierRule(type)?.extraClearanceCm ?: 0
            return VBCBarrierSide(type, height(type), lineRule.deckClearanceCm + extra, reason)
        }
        return VBCBarrierResult.Placed(left = side(viaduct.left), right = side(viaduct.right))
    }

    fun rank(type: VBCBarrierType): Long = Registry.barrierRule(type)?.rank ?: 0

    fun height(type: VBCBarrierType): Long = Registry.barrierRule(type)?.heightCm ?: 0

    /** The barrier one rank lower; null below `none`. */
    fun stepDown(type: VBCBarrierType): VBCBarrierType? {
        val below = rank(type) - 1
        return Registry.barrierRules.firstOrNull { it.rank == below }?.type
    }
}

// Micro-pressure wave hoods

/** Why a hood is as long as it is. */
internal enum class VBCHoodReason(val rawValue: String) {
    /** No hood is wanted (too slow, too short, or ballast took it away). */
    NOT_REQUIRED("notRequired"),

    /** The wanted hood fits. */
    FIT("fit"),

    /** Shortened (or refused) to keep a turnout throat's clearance. */
    TURNOUT_THROAT("turnoutThroat"),

    /** Shortened (or refused) to keep a platform end's clearance. */
    PLATFORM_END("platformEnd"),
}

internal data class VBCHoodResult(
    /** From the speed and length table. */
    val tableM: Long,
    /** After the track bed's step. */
    val wantM: Long,
    /** What is built. */
    val lengthM: Long,
    val reason: VBCHoodReason,
) {
    val formatted: String get() = "hood(len=${lengthM}m,table=${tableM}m,want=${wantM}m,why=${reason.rawValue})"
}

internal object VBCHoodPlanner {
    /** The table's hood for a speed and a tunnel length. */
    fun tableLength(designSpeedKmh: Long, tunnelLengthM: Long): Long {
        if (designSpeedKmh <= Registry.constant("conventionalMaxKmh")) return 0
        return Registry.hoodRows.firstOrNull { designSpeedKmh >= it.minSpeedKmh && tunnelLengthM >= it.minTunnelM }?.hoodM ?: 0
    }

    /** One rung lower on the hood ladder; 0 stays 0, and so does a length that is no rung. */
    fun stepDown(lengthM: Long): Long {
        val index = Registry.hoodLadderM.indexOf(lengthM)
        return if (index < 0) 0 else Registry.hoodLadderM.getOrElse(index + 1) { 0 }
    }

    fun turnoutClear(lengthM: Long, tunnel: VBCTunnelInput): Boolean {
        val distance = tunnel.turnoutThroatDistanceM
        return lengthM <= 0 || distance == null || Math.addExact(lengthM, Registry.constant("hoodTurnoutClearM")) <= distance
    }

    fun platformClear(lengthM: Long, tunnel: VBCTunnelInput): Boolean {
        val distance = tunnel.platformEndDistanceM
        return lengthM <= 0 || distance == null || Math.addExact(lengthM, Registry.constant("hoodPlatformClearM")) <= distance
    }

    fun plan(designSpeedKmh: Long, tunnel: VBCTunnelInput): VBCHoodResult {
        val table = tableLength(designSpeedKmh, tunnel.tunnelLengthM)
        val want = if (tunnel.trackBed == VBCTrackBed.BALLAST) stepDown(table) else table
        if (want == 0L) return VBCHoodResult(tableM = table, wantM = 0, lengthM = 0, reason = VBCHoodReason.NOT_REQUIRED)
        val length = Registry.hoodLadderM.firstOrNull { it <= want && turnoutClear(it, tunnel) && platformClear(it, tunnel) } ?: 0
        val reason = when {
            length == want -> VBCHoodReason.FIT
            !turnoutClear(want, tunnel) -> VBCHoodReason.TURNOUT_THROAT
            else -> VBCHoodReason.PLATFORM_END
        }
        return VBCHoodResult(tableM = table, wantM = want, lengthM = length, reason = reason)
    }
}

// Catenary masts

/** What a stretch's masts are. */
internal enum class VBCMastKind(val rawValue: String) {
    /** One track: a single mast with a cantilever. */
    CANTILEVER_SINGLE("cantileverSingle"),

    /** Two to four tracks: a portal gantry across them, two posts. */
    PORTAL_GANTRY("portalGantry"),

    /** A third-rail line: no mast at all. */
    THIRD_RAIL("thirdRail"),

    /** Even the shortest span's sagitta passes `maxStaggerDevCm`. */
    RADIUS_TOO_TIGHT("radiusTooTight"),

    /** The input is out of range. */
    INVALID("invalid"),
}

internal data class VBCCatenaryResult(
    val kind: VBCMastKind,
    val spanM: Long,
    val sagittaCm: Long,
    /** Every mast (or gantry) position from the start, ascending. */
    val mastPositionsM: List<Long>,
    /** Posts in the ground: one per cantilever mast, two per gantry. */
    val posts: Long,
    /** The dead-end anchor masts' positions. */
    val anchorsM: List<Long>,
    /** For `radiusTooTight` the radius, for `invalid` what was wrong. */
    val detail: String,
) {
    val formatted: String
        get() = when (kind) {
            VBCMastKind.THIRD_RAIL -> "catenary(thirdRail,masts=0,posts=0,anchors=none)"
            VBCMastKind.RADIUS_TOO_TIGHT -> "catenary(radiusTooTight,$detail,sag$spanM=${sagittaCm}cm,masts=0)"
            VBCMastKind.INVALID -> "catenary(invalid,$detail)"
            VBCMastKind.CANTILEVER_SINGLE, VBCMastKind.PORTAL_GANTRY -> {
                val anchors = if (anchorsM.isEmpty()) "none" else anchorsM.joinToString("/") { "${it}m" }
                "catenary(${kind.rawValue},span=${spanM}m,sag=${sagittaCm}cm,masts=${mastPositionsM.size},posts=$posts,anchors=$anchors)"
            }
        }
}

internal object VBCCatenaryPlanner {
    /**
     * The chord's sagitta at mid-span, rounded up:
     * `ceil(cmPerMetre x L² / (sagittaDivisor x R))`; 0 on straight track.
     */
    fun sagittaCm(spanM: Long, radiusM: Long): Long {
        if (radiusM <= 0) return 0
        val numerator = Math.multiplyExact(Math.multiplyExact(Registry.constant("cmPerMetre"), spanM), spanM)
        val denominator = Math.multiplyExact(Registry.constant("sagittaDivisor"), radiusM)
        return (Math.addExact(numerator, denominator) - 1) / denominator
    }

    /** The spans a line class may use, longest first. */
    fun ladder(lineClass: VBCLineClass): List<Long> {
        val base = Registry.lineClassRule(lineClass)?.baseSpanM ?: 0
        return Registry.spanLadderM.filter { it <= base }
    }

    /** The longest usable span on a radius; null when none keeps the sagitta within `maxStaggerDevCm`. */
    fun span(lineClass: VBCLineClass, radiusM: Long): Long? {
        val limit = Registry.constant("maxStaggerDevCm")
        return ladder(lineClass).firstOrNull { sagittaCm(it, radiusM) <= limit }
    }

    /**
     * Masts evenly from the start of each piece the neutral section's ends cut the
     * stretch into, and one at each piece's end. [spanM] must be over 0, as every
     * span of the ladder is; iOS does not check it either.
     */
    fun positions(sectionLengthM: Long, spanM: Long, neutral: VBCNeutralSection?): List<Long> {
        val breaks = listOfNotNull(0L, neutral?.startM, neutral?.endM, sectionLengthM)
        val result = mutableListOf<Long>()
        for ((from, to) in breaks.zipWithNext()) {
            if (to <= from) continue
            var at = from
            while (at < to) {
                if (result.lastOrNull() != at) result += at
                at = Math.addExact(at, spanM)
            }
            if (result.lastOrNull() != to) result += to
        }
        return result
    }

    fun plan(
        lineClass: VBCLineClass,
        traction: VBCTraction,
        tracks: Long,
        radiusM: Long,
        sectionLengthM: Long,
        neutral: VBCNeutralSection?,
    ): VBCCatenaryResult {
        fun refused(kind: VBCMastKind, detail: String, span: Long = 0, sagitta: Long = 0) =
            VBCCatenaryResult(kind, span, sagitta, mastPositionsM = emptyList(), posts = 0, anchorsM = emptyList(), detail = detail)
        // A third rail comes first: whatever else the input says, no mast.
        if (traction == VBCTraction.THIRD_RAIL) return refused(VBCMastKind.THIRD_RAIL, "")
        if (tracks < 1 || tracks > Registry.constant("maxTracks")) return refused(VBCMastKind.INVALID, "tracks=$tracks")
        if (radiusM < 0) return refused(VBCMastKind.INVALID, "R=$radiusM")
        if (sectionLengthM <= 0) return refused(VBCMastKind.INVALID, "section=$sectionLengthM")
        if (neutral != null && !(0 <= neutral.startM && neutral.startM < neutral.endM && neutral.endM <= sectionLengthM)) {
            return refused(VBCMastKind.INVALID, "neutral=${neutral.startM}-${neutral.endM}")
        }
        val span = span(lineClass, radiusM)
        if (span == null) {
            val shortest = ladder(lineClass).lastOrNull() ?: 0
            return refused(VBCMastKind.RADIUS_TOO_TIGHT, "R=${radiusM}m", shortest, sagittaCm(shortest, radiusM))
        }
        val kind = if (tracks >= Registry.constant("portalMinTracks")) VBCMastKind.PORTAL_GANTRY else VBCMastKind.CANTILEVER_SINGLE
        val masts = positions(sectionLengthM, span, neutral)
        return VBCCatenaryResult(
            kind = kind,
            spanM = span,
            sagittaCm = sagittaCm(span, radiusM),
            mastPositionsM = masts,
            posts = masts.size * (if (kind == VBCMastKind.PORTAL_GANTRY) 2L else 1L),
            anchorsM = listOfNotNull(neutral?.startM, neutral?.endM),
            detail = "",
        )
    }
}

// Standard cases

internal data class VBCCaseResult(val id: String, val expected: String, val actual: String) {
    val matches: Boolean get() = expected == actual
}

internal object VBCStandardCaseRunner {
    /** One scenario with a case's overrides, formatted as `barrier(…) ; hood(…) ; catenary(…)`. */
    fun output(scenario: VBCScenario, standardCase: VBCStandardCase): String {
        val speed = standardCase.speedOverrideKmh ?: scenario.designSpeedKmh
        val radius = standardCase.radiusOverrideM ?: scenario.curveRadiusM
        val barrier = scenario.viaduct?.let {
            val input = it.copy(airportHeightCapCm = standardCase.heightCapOverrideCm ?: it.airportHeightCapCm)
            VBCBarrierSelector.select(scenario.lineClass, speed, input).formatted
        } ?: "barrier(n/a)"
        val hood = scenario.tunnel?.let {
            val input = it.copy(turnoutThroatDistanceM = standardCase.turnoutOverrideM ?: it.turnoutThroatDistanceM)
            VBCHoodPlanner.plan(speed, input).formatted
        } ?: "hood(n/a)"
        val catenary = VBCCatenaryPlanner.plan(
            scenario.lineClass, scenario.traction, scenario.tracks, radius, scenario.sectionLengthM, scenario.neutralSection,
        ).formatted
        return "$barrier ; $hood ; $catenary"
    }

    fun run(standardCase: VBCStandardCase): VBCCaseResult {
        val actual = Registry.scenario(standardCase.scenario)?.let { output(it, standardCase) } ?: "unknownScenario(${standardCase.scenario})"
        return VBCCaseResult(standardCase.id, standardCase.expected, actual)
    }

    fun runAll(): List<VBCCaseResult> = Registry.standardCases.map(::run)

    /** Whether every standard case gives its expected output. */
    val allMatch: Boolean get() = runAll().all { it.matches }
}
