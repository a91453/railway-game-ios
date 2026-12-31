package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineJoiningEngine.SharedCorridorSpec
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Test

/** Decision 2386: the rules the lines on two others' tracks are laid by, row by row as `KansaiCorridorChainTests` holds iOS's. */
class CorridorChainRulesTest {
    private fun say(junction: SharedCorridorSpec.Junction): String = when (junction) {
        is SharedCorridorSpec.Junction.Past -> "past ${junction.name}"
        is SharedCorridorSpec.Junction.Before -> "before ${junction.name}"
        is SharedCorridorSpec.Junction.TracesMeet -> "meet ${junction.after} ${junction.before}"
        SharedCorridorSpec.Junction.LineStart -> "start"
        SharedCorridorSpec.Junction.LineEnd -> "end"
    }

    private fun say(lane: OverseasMapsEngine.RealLineLane?): String =
        lane?.let { "${it.beside} ${it.offset.toInt()} ${(it.turnCosine * 100).roundToInt()}" } ?: "-"

    private fun say(spec: SharedCorridorSpec): String =
        "${spec.host} [${say(spec.merge)}] [${say(spec.diverge)}] calls ${spec.calls.joinToString("/").ifEmpty { "-" }} below ${spec.mergesFromBelow} " +
            "beside ${say(spec.besideHost)} approach ${say(spec.approach)}"

    @Test fun theRulesAreTheSwiftOnes() {
        val rows = ArrayList<String>()
        for (id in listOf("jrwest:R", "jrwest:S", "jrwest:HRK", "nankai:NK", "nankai:NKA", "nagasakitram:5")) {
            val (system, network) = id.split(":")
            val specs = RealLineJoiningEngine.corridorSpecs(id)
            specs.mapTo(rows) { "$id on ${say(it)}" }
            specs.mapNotNull { it.leavingBeforeItsLastCall }.mapTo(rows) { "$id or ${say(it)}" }
            for (joined in listOf(true, false)) {
                val chains = RealLineJoiningEngine.corridorChains(specs) { _, _, _ -> joined }
                rows += "$id chains $joined ${chains.joinToString(" ") { chain -> chain.joinToString("+") { it.host } }.ifEmpty { "-" }}"
            }
            val line = RealLineAcquisitionEngine.RealBranchLine(network, "", "", emptyList(), system, after = "x:Y")
            rows += "$id leaves ${line.leavesAt ?: "-"} right ${line.leavesToTheRight} lane ${OverseasMapsEngine.sharesALane(id)}"
            for (name in listOf("日根野", "泉佐野")) {
                val loops = RealLineAcquisitionEngine.realLoops(system, network, name, false).orEmpty()
                rows += "$id $name ${loops.joinToString(" ") { "${(it.offset / RealLineAcquisitionEngine.METRE * 100).roundToInt()}/${it.level}/${it.second}" }.ifEmpty { "-" }}"
            }
        }
        // Haruka on the Hanwa Line, which no purchase asks yet.
        val waiting = SharedCorridorSpec.HARUKA_ON_HANWA
        rows += "not asked ${waiting.line} on ${say(waiting)}"
        waiting.leavingBeforeItsLastCall?.let { rows += "or ${say(it)}" }
        for (joined in listOf(true, false)) {
            val chains = RealLineJoiningEngine.corridorChains(listOf(waiting, SharedCorridorSpec.HARUKA_ON_KANKU)) { _, _, _ -> joined }
            rows += "chains $joined ${chains.joinToString(" ") { chain -> chain.joinToString("+") { it.host } }}"
        }
        assertEquals(RULES, rows.joinToString("\n"))
    }

    private companion object {
        val RULES = """
            jrwest:R chains true -
            jrwest:R chains false -
            jrwest:R leaves - right false lane true
            jrwest:R 日根野 1100/1/false 1800/2/false
            jrwest:R 泉佐野 -
            jrwest:S on nankai:NKA [past 臨空城] [before 關西機場] calls - below false beside nankai:NKA -25 50 approach -
            jrwest:S chains true nankai:NKA
            jrwest:S chains false nankai:NKA
            jrwest:S leaves 日根野 right true lane true
            jrwest:S 日根野 -
            jrwest:S 泉佐野 -
            jrwest:HRK on jrwest:S [past 日根野] [end] calls - below false beside - approach -
            jrwest:HRK chains true jrwest:S
            jrwest:HRK chains false jrwest:S
            jrwest:HRK leaves - right false lane true
            jrwest:HRK 日根野 -
            jrwest:HRK 泉佐野 -
            nankai:NK chains true -
            nankai:NK chains false -
            nankai:NK leaves - right false lane false
            nankai:NK 日根野 -
            nankai:NK 泉佐野 1100/1/false 1800/2/false
            nankai:NKA on jrwest:S [past 臨空城] [before 關西機場] calls - below false beside - approach -
            nankai:NKA chains true jrwest:S
            nankai:NKA chains false jrwest:S
            nankai:NKA leaves 泉佐野 right true lane true
            nankai:NKA 日根野 -
            nankai:NKA 泉佐野 -
            nagasakitram:5 on nagasakitram:3 [start] [meet 諏訪神社 市役所] calls 螢茶屋/新中川町/新大工町/諏訪神社 below false beside - approach -
            nagasakitram:5 on nagasakitram:1 [past 西濱町] [meet 新地中華街 醫療中心] calls 新地中華街 below false beside - approach -
            nagasakitram:5 chains true nagasakitram:3 nagasakitram:1
            nagasakitram:5 chains false nagasakitram:3 nagasakitram:1
            nagasakitram:5 leaves - right false lane false
            nagasakitram:5 日根野 -
            nagasakitram:5 泉佐野 -
            not asked jrwest:HRK on jrwest:R [meet 天王寺 美章園] [past 日根野] calls 日根野 below true beside jrwest:R 35 92 approach jrwest:R 15 92
            or jrwest:R [meet 天王寺 美章園] [before 日根野] calls - below true beside jrwest:R 35 92 approach jrwest:R 15 92
            chains true jrwest:R+jrwest:S
            chains false jrwest:R jrwest:S
        """.trimIndent()
    }
}
