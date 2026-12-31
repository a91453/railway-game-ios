package io.github.a91453.railwaygame

import kotlin.math.*

internal object RealLineQuadConnectionsEngine {
    val hubCodes = listOf("JR-A38", "JR-A46", "JR-A47", "JR-A49", "JR-A54", "JR-A61", "JR-A63")
    val transferSeconds = mapOf("sameIsland" to 60, "crossIsland" to 180, "changeLevel" to 240)
    val resourceKinds = listOf("section", "switch", "crossing", "face", "siding")
    const val serviceDayEnd = 100_800
    const val notice = "合成驗證例，核定前不冒稱實車還原"
    class ContractError(message: String) : IllegalArgumentException("B8: $message")
    private fun checkRule(ok: Boolean, message: String) {
        if (!ok) throw ContractError(message)
    }
    private val character = Regex("\\X")
    fun letter(text: String, index: Int) = character.findAll(text).drop(index).firstOrNull()?.value.orEmpty()

    private class Json(val raw: Any?) {
        operator fun get(key: String) = Json((raw as Map<*, *>)[key])
        fun <T> list(read: (Json) -> T) = (raw as List<*>).map { read(Json(it)) }
        fun <T> dict(read: (Json) -> T) = (raw as Map<*, *>).entries.associate { it.key as String to read(Json(it.value)) }
    }

    data class LayoutFace(
        val faceID: String,
        val trackKey: String,
        val islandID: String?,
        val boardRule: String,
        val operational: Boolean,
        val daytimeEnabled: Boolean,
        val maxCars: Int,
        val publicNumber: Int?,
        val peakWindowOnly: Boolean?,
    )
    private fun readLayoutFace(j: Json) = LayoutFace(
        j["faceID"].raw as String,
        j["trackKey"].raw as String,
        if (j["islandID"].raw == null) null else j["islandID"].raw as String,
        j["boardRule"].raw as String,
        j["operational"].raw as Boolean,
        j["daytimeEnabled"].raw as Boolean,
        (j["maxCars"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        if (j["publicNumber"].raw == null) null else (j["publicNumber"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        if (j["peakWindowOnly"].raw == null) null else j["peakWindowOnly"].raw as Boolean,
    )
    data class LayoutSpecialCase(
        val sharedWith: List<String>?,
    )
    private fun readLayoutSpecialCase(j: Json) = LayoutSpecialCase(
        if (j["sharedWith"].raw == null) null else j["sharedWith"].list { it.raw as String },
    )
    data class LayoutStation(
        val code: String,
        val zh: String,
        val elevated: Boolean,
        val trackKeys: List<String>,
        val faces: List<LayoutFace>,
        val excludedPublicTracks: List<Int>?,
        val specialCase: LayoutSpecialCase?,
    )
    private fun readLayoutStation(j: Json) = LayoutStation(
        j["code"].raw as String,
        j["zh"].raw as String,
        j["elevated"].raw as Boolean,
        j["trackKeys"].list { it.raw as String },
        j["faces"].list { readLayoutFace(it) },
        if (j["excludedPublicTracks"].raw == null) null else j["excludedPublicTracks"].list { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
        if (j["specialCase"].raw == null) null else readLayoutSpecialCase(j["specialCase"]),
    )
    data class LayoutSection(
        val fromCode: String,
        val toCode: String,
        val lengthKm: Double,
        val maxSpeedKmh: Map<String, Int>,
    )
    private fun readLayoutSection(j: Json) = LayoutSection(
        j["fromCode"].raw as String,
        j["toCode"].raw as String,
        (j["lengthKm"].raw as StyleJsonNumber).text.toDouble(),
        j["maxSpeedKmh"].dict { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
    )
    data class LayoutServicesMorningRapid(
        val peakOnlyOuterStops: List<String>,
    )
    private fun readLayoutServicesMorningRapid(j: Json) = LayoutServicesMorningRapid(
        j["peakOnlyOuterStops"].list { it.raw as String },
    )
    data class LayoutServices(
        val morningRapid: LayoutServicesMorningRapid,
    )
    private fun readLayoutServices(j: Json) = LayoutServices(
        readLayoutServicesMorningRapid(j["morningRapid"]),
    )
    data class Layout(
        val realLineID: String,
        val layoutVersion: String,
        val gaugeMm: Int,
        val electrification: String,
        val services: LayoutServices,
        val stations: List<LayoutStation>,
        val sections: List<LayoutSection>,
    )
    private fun readLayout(j: Json) = Layout(
        j["realLineID"].raw as String,
        j["layoutVersion"].raw as String,
        (j["gaugeMm"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["electrification"].raw as String,
        readLayoutServices(j["services"]),
        j["stations"].list { readLayoutStation(it) },
        j["sections"].list { readLayoutSection(it) },
    )
    data class DiagramCall(
        val code: String,
        val arrSec: Int,
        val depSec: Int,
        val trackKey: String,
        val faceID: String?,
        val publicNumber: Int?,
    )
    private fun readDiagramCall(j: Json) = DiagramCall(
        j["code"].raw as String,
        (j["arrSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        (j["depSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["trackKey"].raw as String,
        if (j["faceID"].raw == null) null else j["faceID"].raw as String,
        if (j["publicNumber"].raw == null) null else (j["publicNumber"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
    )
    data class DiagramRun(
        val id: String,
        val service: String,
        val direction: String,
        val lane: String,
        val cars: Int,
        val origin: String,
        val destination: String,
        val calls: List<DiagramCall>,
    )
    private fun readDiagramRun(j: Json) = DiagramRun(
        j["id"].raw as String,
        j["service"].raw as String,
        j["direction"].raw as String,
        j["lane"].raw as String,
        (j["cars"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["origin"].raw as String,
        j["destination"].raw as String,
        j["calls"].list { readDiagramCall(it) },
    )
    data class Diagram(
        val realLineID: String,
        val layoutVersion: String,
        val windowSec: List<Int>,
        val clearanceSec: Int,
        val runs: List<DiagramRun>,
    )
    private fun readDiagram(j: Json) = Diagram(
        j["realLineID"].raw as String,
        j["layoutVersion"].raw as String,
        j["windowSec"].list { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
        (j["clearanceSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["runs"].list { readDiagramRun(it) },
    )
    data class SpecResources(
        val kinds: List<String>,
        val blockMetres: Int,
        val approachSec: Int,
        val clearanceSec: Int,
        val branchCrossing: List<String>,
        val turnMoveSec: Int,
        val turnReadySec: Int,
    )
    private fun readSpecResources(j: Json) = SpecResources(
        j["kinds"].list { it.raw as String },
        (j["blockMetres"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        (j["approachSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        (j["clearanceSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["branchCrossing"].list { it.raw as String },
        (j["turnMoveSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        (j["turnReadySec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
    )
    data class SpecHub(
        val name: String,
        val tracks: Map<String, List<String>>,
        val excludedPublicTracks: List<Int>?,
        val path: String,
        val match: String,
        val pairs: List<Map<String, String>>,
    )
    private fun readSpecHub(j: Json) = SpecHub(
        j["name"].raw as String,
        j["tracks"].dict { it.list { it.raw as String } },
        if (j["excludedPublicTracks"].raw == null) null else j["excludedPublicTracks"].list { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
        j["path"].raw as String,
        j["match"].raw as String,
        j["pairs"].list { it.dict { it.raw as String } },
    )
    data class SpecMorning(
        val windowSec: List<Int>,
        val peakFaces: List<String>,
        val outerSpans: Map<String, List<List<String>>>,
    )
    private fun readSpecMorning(j: Json) = SpecMorning(
        j["windowSec"].list { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
        j["peakFaces"].list { it.raw as String },
        j["outerSpans"].dict { it.list { it.list { it.raw as String } } },
    )
    data class SpecOvertakeStop(
        val id: String,
        val track: String,
        val arrSec: Int,
        val depSec: Int,
    )
    private fun readSpecOvertakeStop(j: Json) = SpecOvertakeStop(
        j["id"].raw as String,
        j["track"].raw as String,
        (j["arrSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        (j["depSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
    )
    data class SpecOvertakePass(
        val id: String,
        val track: String,
        val atSec: Int,
    )
    private fun readSpecOvertakePass(j: Json) = SpecOvertakePass(
        j["id"].raw as String,
        j["track"].raw as String,
        (j["atSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
    )
    data class SpecOvertake(
        val stop: SpecOvertakeStop,
        val pass: SpecOvertakePass,
    )
    private fun readSpecOvertake(j: Json) = SpecOvertake(
        readSpecOvertakeStop(j["stop"]),
        readSpecOvertakePass(j["pass"]),
    )
    data class SpecDepotRun(
        val id: String,
        val from: String,
        val depSec: Int,
        val via: String,
        val atSec: Int,
        val to: String,
        val arrSec: Int,
        val tracks: List<String>,
    )
    private fun readSpecDepotRun(j: Json) = SpecDepotRun(
        j["id"].raw as String,
        j["from"].raw as String,
        (j["depSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["via"].raw as String,
        (j["atSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["to"].raw as String,
        (j["arrSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["tracks"].list { it.raw as String },
    )
    data class Spec(
        val decision: Int,
        val testDataOnly: Boolean,
        val realLineID: String,
        val layoutVersion: String,
        val notice: String,
        val transferSec: Map<String, Int>,
        val maxHoldSec: Int,
        val rejectWaitCycles: Boolean,
        val resources: SpecResources,
        val hubs: Map<String, SpecHub>,
        val morning: SpecMorning,
        val ashiyaOvertake: SpecOvertake,
        val hyogo: SpecDepotRun,
    )
    private fun readSpec(j: Json) = Spec(
        (j["decision"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["testDataOnly"].raw as Boolean,
        j["realLineID"].raw as String,
        j["layoutVersion"].raw as String,
        j["notice"].raw as String,
        j["transferSec"].dict { (it.raw as StyleJsonNumber).text.toBigDecimal().intValueExact() },
        (j["maxHoldSec"].raw as StyleJsonNumber).text.toBigDecimal().intValueExact(),
        j["rejectWaitCycles"].raw as Boolean,
        readSpecResources(j["resources"]),
        j["hubs"].dict { readSpecHub(it) },
        readSpecMorning(j["morning"]),
        readSpecOvertake(j["ashiyaOvertake"]),
        readSpecDepotRun(j["hyogo"]),
    )
    data class Call(
        val code: String,
        val arrSec: Int,
        val depSec: Int,
        val trackKey: String,
        val faceID: String?,
        val entry: String,
        val exit: String,
    )
    data class Run(
        val id: String,
        val service: String,
        val direction: String,
        val cars: Int,
        val origin: String,
        val destination: String,
        val calls: List<Call>,
    ) {
        fun call(code: String) = calls.firstOrNull { it.code == code } ?: throw ContractError("$id: no call at $code")
    }
    data class Resource(
        val station: String,
        val kind: String,
        val key: String,
    )
    data class Lock(
        val station: String,
        val kind: String,
        val key: String,
        val start: Int,
        val end: Int,
        val train: String,
    ) {
        val resource get() = Resource(station, kind, key)
        fun overlaps(other: Lock) = start < other.end && other.start < end
    }
    data class Conflict(
        val first: Lock,
        val second: Lock,
    )
    data class Pair(
        val code: String,
        val feeder: String,
        val receiver: String,
        val path: String,
        val seconds: Int,
    )
    data class Outcome(
        val pair: Pair,
        val wait: Int,
        val miss: Miss?,
    )
    data class HubSummary(
        val code: String,
        val name: String,
        val planned: Int,
        val achieved: Int,
        val missed: Int,
        val counts: List<Int>,
        val throatSeconds: Int,
    )
    data class Link(
        val stationCode: String,
        val target: String,
        val kind: LinkKind,
        val level: Level?,
        val gaugeMm: Int,
        val power: Power,
        val branch: String?,
        val tracks: List<String>,
    )
    data class Visit(
        val trackKey: String,
        val arrSec: Int,
        val depSec: Int,
        val faceID: String?,
        val publicNumber: Int?,
    )
    data class Train(
        val id: String,
        val service: String,
        val direction: String,
        val cars: Int,
    )
    sealed class Miss(val reason: String) {
        data object SameFaceNotClear : Miss("同面未清空")
        data object WaitCycle : Miss("循環等待")
        data class OverHoldCap(val cap: Int) : Miss("超過${cap}秒")
        data class Occupied(val kind: String) : Miss("占用衝突/$kind")
        data object PastServiceDay : Miss("超出營業日")
        data object BreaksAccepted : Miss("破壞既有接續")
    }

    data class Report(val runs: List<Run>, val locks: List<Lock>, val outcomes: List<Outcome>,
                      val conflicts: List<Conflict>, val hubNames: Map<String, String>) {
        val achieved get() = outcomes.count { it.miss == null }
        val missed get() = outcomes.size - achieved
        val heldAndAchieved get() = outcomes.count { it.miss == null && it.wait > 0 }
        val missReasons get() = outcomes.mapNotNull { it.miss?.reason }.groupingBy { it }.eachCount()
        val pairsByRun get() = outcomes.flatMap { (p) ->
            setOf(p.feeder, p.receiver).map { it to p }
        }.groupBy({ it.first }, { it.second })

        fun summary(code: String): HubSummary {
            val group = outcomes.filter { it.pair.code == code }
            val missed = group.count { it.miss != null }
            val local = locks.filter { it.station == code }
            return HubSummary(code, hubNames[code] ?: code, group.size, group.size - missed, missed,
                resourceKinds.map { kind -> local.count { it.kind == kind } },
                local.filter { it.kind == "switch" || it.kind == "crossing" }.sumOf { it.end - it.start })
        }

        val diagnostics get() = buildList {
            add(notice)
            add("樞紐 預定 達成 失接 有向區間 道岔 交叉區 月台股 引上線 咽喉占用秒")
            for (code in hubCodes) {
                val s = summary(code)
                add("${s.name} ${s.planned} ${s.achieved} ${s.missed} ${s.counts.joinToString(" ")} ${s.throatSeconds}")
            }
            add("失接原因 " + missReasons.toSortedMap().entries.joinToString(" ").ifEmpty { "無" })
            add("路徑 ${runs.size} 預定 ${outcomes.size} 達成 $achieved 失接 $missed 加等達成 $heldAndAchieved 衝突 ${conflicts.size}")
            for ((a, b) in conflicts) {
                add("衝突 ${a.station}/${a.kind}/${a.key} ${a.train} ${b.train} ${max(a.start,b.start)} ${min(a.end,b.end)}")
            }
        }.joinToString("\n")
    }

    enum class Level { ground, elevated, underground }
    enum class Power(val rawValue: String) {
        dc1500Overhead("DC 1500 V overhead"), dc750ThirdRail("DC 750 V third rail"), ac25kOverhead("AC 25 kV overhead")
    }
    enum class LinkKind { transfer, throughRunning }
    enum class Kind {
        missingHub, missingLink, unknownHub, unknownTransfer, unknownBranch, duplicate,
        gaugeMismatchThrough, powerMismatchThrough, undeclaredLevel, gradeSeparatedThrough, unknownTrack, unknownPower
    }
    data class LinkProblem(val kind: Kind, val stationCode: String, val target: String, val detail: String) {
        val description get() = "[$stationCode] $target：$detail"
    }
    val jrwestALinks = listOf(
        Link("JR-A31", "tokaidoshinkansen:TK", LinkKind.transfer, Level.elevated,
             1_435, Power.ac25kOverhead, null, listOf()),
        Link("JR-A46", "osakametro:M", LinkKind.transfer, Level.elevated,
             1_435, Power.dc750ThirdRail, null, listOf()),
        Link("JR-A46", "sanyoshinkansen:SYK", LinkKind.transfer, Level.elevated,
             1_435, Power.ac25kOverhead, null, listOf()),
        Link("JR-A46", "tokaidoshinkansen:TK", LinkKind.transfer, Level.elevated,
             1_435, Power.ac25kOverhead, null, listOf()),
        Link("JR-A47", "jrwest:O", LinkKind.transfer, Level.elevated,
             1_067, Power.dc1500Overhead, null, listOf()),
        Link("JR-A49", "jrwest:G", LinkKind.throughRunning, Level.ground,
             1_067, Power.dc1500Overhead, "A49/Takarazuka", listOf("LD", "LU")),
        Link("JR-A49", "jrwest:H", LinkKind.throughRunning, Level.ground,
             1_067, Power.dc1500Overhead, "A49/Tozai", listOf("LD", "LU")),
        Link("JR-A63", "jrwest:A", LinkKind.throughRunning, Level.ground,
             1_067, Power.dc1500Overhead, "A63/Suma", listOf("LD", "LU")),
        Link("JR-A63", "jrwest:A", LinkKind.throughRunning, Level.ground,
             1_067, Power.dc1500Overhead, "A63/NishiAkashi", listOf("LD", "LU")),
    )

    fun station(branch: String) = branch.trimStart('/').substringBefore('/').takeIf { it.isNotEmpty() && '/' in branch }?.let { "JR-$it" }
    fun isBeyondCore(branch: String) = branch.trimStart('/').substringAfter('/', "").any { it.isLowerCase() }
    fun hostPower(layout: Layout) = Power.entries.find { it.rawValue == layout.electrification }

    fun linkProblems(links: List<Link>, layout: Layout, runs: List<DiagramRun>,
                     hubRules: Map<String, SpecHub> = emptyMap()): List<LinkProblem> = buildList {
        val stations = layout.stations.asReversed().associateBy { it.code }
        val power = hostPower(layout) ?: return listOf(LinkProblem(Kind.unknownPower, "*", layout.realLineID,
            "本線供電「${layout.electrification}」不明"))
        val shared = layout.stations.flatMap { s -> s.specialCase?.sharedWith.orEmpty().map { s.code + "|" + it } }.toSet()
        val branches = (runs.flatMap { listOf(it.origin, it.destination) } +
            hubRules.values.flatMap { h -> h.pairs.mapNotNull { it["branch"] } }).filter(::isBeyondCore).toSet()
        val required = shared.map { it.substringBefore('|') }.toSet() + branches.mapNotNull(::station)
        val present = links.map { it.stationCode }.toSet()
        for (code in (required - present).sorted()) {
            add(LinkProblem(Kind.missingHub, code, "*", "缺樞紐：${stations[code]?.zh ?: code} 沒有任何接續"))
        }
        val seen = mutableSetOf<String>()
        for (link in links) {
            val code = link.stationCode
            val target = link.target
            fun problem(kind: Kind, detail: String) { add(LinkProblem(kind, code, target, detail)) }
            val s = stations[code]
            if (s == null) {
                problem(Kind.unknownHub, "不在本線的站")
                continue
            }
            if (code !in required) problem(Kind.unknownHub, "${s.zh} 沒有共站或界外接軌")
            if (!seen.add("$code|$target|" + link.branch.orEmpty())) problem(Kind.duplicate, "重複宣告")
            val host = if (s.elevated) Level.elevated else Level.ground
            if (link.level == null) {
                problem(Kind.undeclaredLevel, "未宣告層級，不得匯入或轉乘")
                continue
            }
            if (link.kind == LinkKind.transfer) {
                if ("$code|$target" !in shared) problem(Kind.unknownTransfer, "${s.zh} 的共站清單沒有此線")
                if (link.branch != null || link.tracks.isNotEmpty()) problem(Kind.unknownTrack, "轉乘不接股道")
            } else {
                if (link.gaugeMm != layout.gaugeMm) problem(Kind.gaugeMismatchThrough,
                    "異軌距（${link.gaugeMm} mm 對 ${layout.gaugeMm} mm）不得實體直通，只能轉乘")
                if (link.power != power) problem(Kind.powerMismatchThrough,
                    "異供電（${link.power.rawValue} 對 ${power.rawValue}）不得實體直通，只能轉乘")
                if (link.level != host) problem(Kind.gradeSeparatedThrough,
                    "立體交差匯入（${link.level} 對本線 $host）未宣告引道")
                if (link.branch == null || link.branch !in branches || station(link.branch) != code)
                    problem(Kind.unknownBranch, "直通未對應 B2 界外端點")
                if (link.tracks.isEmpty() || !s.trackKeys.containsAll(link.tracks))
                    problem(Kind.unknownTrack, "接軌股道 ${link.tracks.joinToString(", ", "[", "]") { "\"$it\"" }} 不在站內")
            }
        }
        for (key in shared.sorted()) {
            val parts = key.split('|').filter { it.isNotEmpty() }
            if (parts.size == 2 && parts[0] in present && links.none { it.stationCode == parts[0] && it.target == parts[1] })
                add(LinkProblem(Kind.missingLink, parts[0], parts[1], "共站未宣告接續"))
        }
        for (branch in branches.sorted()) {
            val code = station(branch) ?: continue
            if (code in present && links.none { it.branch == branch && it.kind == LinkKind.throughRunning })
                add(LinkProblem(Kind.missingLink, code, branch, "界外端點未宣告直通"))
        }
    }

    fun diagnostics(problems: List<LinkProblem>) = problems.joinToString("\n") { it.description }.ifEmpty { "接續 0 問題" }
    fun layout(json: String) = readLayout(Json(StyleJson.parse(json)))
    fun diagram(json: String) = readDiagram(Json(StyleJson.parse(json)))
    fun spec(json: String) = readSpec(Json(StyleJson.parse(json)))
    fun evaluate(layout: String, diagram: String, spec: String) = evaluate(layout(layout), diagram(diagram), spec(spec))
    fun sectionKey(a: String, b: String) = if (a < b) "$a|$b" else "$b|$a"

    fun evaluate(layout: Layout, diagram: Diagram, spec: Spec): Report {
        checkRule(layout.realLineID == diagram.realLineID && layout.layoutVersion == diagram.layoutVersion, "B1 and B2 disagree")
        val stations = mutableMapOf<String, LayoutStation>()
        for (s in layout.stations) checkRule(stations.put(s.code,s) == null, "${s.code}: duplicate station")
        val sections = layout.sections.associateBy { sectionKey(it.fromCode,it.toCode) }
        validate(spec,layout,diagram,stations)
        val runs = diagram.runs.map { compile(it,stations,spec.morning) }
        val o = spec.ashiyaOvertake
        val names = runs.map { it.id } + listOf(o.stop.id,o.pass.id,spec.hyogo.id)
        checkRule(names.distinct().size == names.size, "duplicate train ID")
        val fixed = turnLocks(runs,spec.resources) + exampleLocks(spec,stations)
        val pairs = requests(runs,spec,diagram.windowSec)
        checkRule(pairs.distinct().size == pairs.size, "duplicate connection")
        return schedule(runs,pairs,sections,spec,fixed,spec.hubs.mapValues { it.value.name })
    }

    fun validate(spec: Spec, layout: Layout, diagram: Diagram, stations: Map<String, LayoutStation>) {
        val missing = hubCodes - spec.hubs.keys
        val extra = (spec.hubs.keys - hubCodes.toSet()).sorted()
        checkRule(missing.isEmpty() && extra.isEmpty(), "缺樞紐 ${missing.joinToString(",")} 多餘樞紐 ${extra.joinToString(",")}")
        checkRule(spec.decision == 1371 && spec.testDataOnly && spec.realLineID == layout.realLineID &&
            spec.layoutVersion == layout.layoutVersion && notice in spec.notice, "invalid B8 header or hubs")
        checkRule(spec.transferSec == transferSeconds && spec.maxHoldSec == 120 && spec.rejectWaitCycles, "invalid transfer policy")
        val p = spec.resources
        checkRule(p.kinds == resourceKinds && p.clearanceSec == diagram.clearanceSec && p.blockMetres == 500 &&
            p.approachSec == 10 && p.turnMoveSec == 60 && p.turnReadySec == 360 &&
            p.branchCrossing.toSet() == setOf("A49/Takarazuka","A49/Tozai","A49/L_TURN"), "invalid resource policy")
        val m = spec.morning
        checkRule(m.windowSec == listOf(21600,32400) && m.peakFaces == layout.services.morningRapid.peakOnlyOuterStops &&
            m.outerSpans.keys == diagram.runs.filter { it.service == "Rm" }.map { it.id }.toSet(), "invalid morning authorization")
        checkRule(diagram.windowSec.size == 2, "invalid B2 window")
        for (code in hubCodes) {
            val h = spec.hubs.getValue(code)
            val s = stations[code] ?: throw ContractError("$code: unknown hub station")
            checkRule(h.excludedPublicTracks.orEmpty() == s.excludedPublicTracks.orEmpty(), "$code: excluded tracks disagree")
            checkRule((h.path in transferSeconds || h.path == "sameFace") && h.match in listOf("nearest","next") &&
                h.pairs.isNotEmpty(), "$code: invalid connection rule")
            if (code == "JR-A49") checkRule(h.path in listOf("crossIsland","changeLevel"), "JR-A49: island not confirmed")
            val faces = s.faces.associateBy { it.trackKey }
            for (d in listOf("D","U")) {
                val pair = h.tracks[d].orEmpty()
                checkRule(pair.size == 2 && pair.all { it in faces } && (pair[0] == pair[1]) == (h.path == "sameFace"),
                    "$code: invalid face pair")
                if (h.path == "sameIsland") {
                    val island = faces.getValue(pair[0]).islandID
                    checkRule(!island.isNullOrEmpty() && island == faces.getValue(pair[1]).islandID, "$code: not on same island")
                }
                for (rule in h.pairs) checkRule(rule[d] in listOf("R>P","P>R","S>P","P>S"), "$code: invalid pair")
            }
        }
    }

    fun checkFace(s: LayoutStation, c: Visit, run: Train, m: SpecMorning) {
        val code = s.code
        val track = c.trackKey
        checkRule(track in s.trackKeys && letter(track,1) == run.direction, "$code: wrong track $track")
        if (c.faceID == null) {
            checkRule(c.arrSec == c.depSec && !track.endsWith("_STOP") && c.publicNumber == null, "$code: invalid pass")
            return
        }
        val f = s.faces.find { it.faceID == c.faceID }?.takeIf { it.trackKey == track }
            ?: throw ContractError("$code: mismatched face $track")
        checkRule(f.publicNumber !in s.excludedPublicTracks.orEmpty() && (c.publicNumber ?: f.publicNumber) == f.publicNumber,
            "$code: excluded or mismatched public track")
        checkRule(run.cars in 1..f.maxCars && c.arrSec < c.depSec, "$code: length or dwell")
        if (f.boardRule == "peak_only") {
            checkRule(m.windowSec.size == 2, "invalid morning window")
            checkRule(run.service == "Rm" && run.id in m.outerSpans && code in m.peakFaces && f.peakWindowOnly == true &&
                !f.daytimeEnabled && m.windowSec[0] <= c.arrSec && c.depSec < m.windowSec[1], "$code: unauthorized peak stop")
        } else checkRule(f.boardRule == "open" && f.operational && f.daytimeEnabled, "$code: closed face")
    }

    fun compile(run: DiagramRun, stations: Map<String, LayoutStation>, morning: SpecMorning): Run {
        val d = run.direction
        val lines = MutableList(max(0,run.calls.size-1)) { (if (run.lane == "express") "E" else "L") + d }
        val faces = run.calls.map { it.faceID }.toMutableList()
        val tracks = run.calls.map { it.trackKey }.toMutableList()
        if (run.service == "Rm") {
            val codes = run.calls.map { it.code }
            for (span in morning.outerSpans[run.id].orEmpty()) {
                checkRule(span.size == 2, "invalid morning span")
                val i = codes.indexOf(span[0])
                val j = codes.indexOf(span[1])
                checkRule(span.toSet() in listOf(setOf("JR-A38","JR-A54"),setOf("JR-A58","JR-A61")) &&
                    i >= 0 && i < j && (i until j).all { lines[it].startsWith("L") }, "invalid morning span")
                for (k in i until j) lines[k] = "E$d"
                for (k in i..j) {
                    val code = codes[k]
                    tracks[k] = "E$d" + if (code == "JR-A54") "_STOP" else ""
                    if (faces[k] != null) faces[k] = stations[code]?.faces?.find { it.trackKey == tracks[k] }?.faceID
                        ?: throw ContractError("$code: missing morning face")
                }
            }
            val used = codes.filterIndexed { i, code -> tracks[i].startsWith("E") && code in morning.peakFaces }
            checkRule(used.toSet() == morning.peakFaces.toSet(), "${run.id}: incomplete morning route")
        }
        val train = Train(run.id,run.service,d,run.cars)
        return Run(run.id,run.service,d,run.cars,run.origin,run.destination,run.calls.mapIndexed { i,c ->
            val s = stations[c.code] ?: throw ContractError("${run.id}: unknown station ${c.code}")
            checkFace(s,Visit(tracks[i],c.arrSec,c.depSec,faces[i],c.publicNumber),train,morning)
            val own = tracks[i].take(2)
            Call(c.code,c.arrSec,c.depSec,tracks[i],faces[i],lines.getOrNull(i-1) ?: own,lines.getOrNull(i) ?: own)
        })
    }

    fun stationLocks(code: String, train: String, arr: Int, dep: Int, track: String, entry: String,
                     exit: String, policy: SpecResources, turnSide: String? = null) = buildList {
        add(Lock(code,"face",track,arr,dep+policy.clearanceSec,train))
        if (code !in hubCodes && code != "JR-A58" && entry == exit && exit == track) return@buildList
        val own = track.take(2)
        for ((side,line,event) in listOf(Triple("in",entry,arr),Triple("out",exit,dep))) {
            val start = event - policy.approachSec - if (side == turnSide && side == "in") policy.turnMoveSec else 0
            val end = event + policy.clearanceSec + if (side == turnSide && side == "out") policy.turnMoveSec else 0
            for (leg in setOf(line,own).sorted()) add(Lock(code,"switch","$side-$leg",start,end,train))
            if (line != own) add(Lock(code,"crossing","$side-${letter(line, 1)}",start,end,train))
        }
    }

    fun runLocks(run: Run, sections: Map<String, LayoutSection>, policy: SpecResources) = buildList {
        val calls = run.calls
        val name = run.id
        val margin = policy.clearanceSec
        for ((i,c) in calls.withIndex()) {
            var turn: String? = null
            if (i == 0 && run.origin == "A49/L_TURN") turn = "in"
            if (i == calls.lastIndex && run.destination == "A49/L_TURN") turn = "out"
            addAll(stationLocks(c.code,name,c.arrSec,c.depSec,c.trackKey,c.entry,c.exit,policy,turn))
        }
        for ((a,b) in calls.zipWithNext()) {
            val line = a.exit
            val s = sections[sectionKey(a.code,b.code)]
            val speed = s?.maxSpeedKmh?.get(letter(line,0)) ?: throw ContractError("$name: no section ${a.code}-${b.code}")
            val duration = b.arrSec - a.depSec
            checkRule(line == b.entry && duration.toLong()*speed >= s.lengthKm*3600, "$name: disconnected or too fast at ${a.code}")
            val n = ceil(s.lengthKm*1000/policy.blockMetres).toInt()
            for (i in 0 until n) add(Lock(a.code,"section","$line>${b.code}/$i",a.depSec+duration*i/n,
                a.depSec+duration*(i+1)/n+margin,name))
        }
        if (calls.isEmpty()) return@buildList
        for ((branch,t,origin) in listOf(Triple(run.origin,calls.first().arrSec,true),Triple(run.destination,calls.last().depSec,false))) {
            if (branch !in policy.branchCrossing) continue
            val move = if (branch == "A49/L_TURN") policy.turnMoveSec else 0
            val start = (if (origin) t-move else t) - policy.approachSec
            val end = (if (origin) t else t+move) + margin
            add(Lock("JR-A49","crossing","branches",start,end,name))
            add(Lock("JR-A49","switch",branch,start,end,name))
        }
    }

    fun turnLocks(runs: List<Run>, policy: SpecResources): List<Lock> {
        val moves = runs.filter { it.destination == "A49/L_TURN" }.mapNotNull { r ->
            r.calls.lastOrNull()?.let { it.depSec to r.id }
        }.sortedWith(compareBy({ it.first },{ it.second }))
        val returns = runs.filter { it.origin == "A49/L_TURN" }.mapNotNull { it.calls.firstOrNull()?.arrSec }.sorted()
        checkRule(moves.size == 2 && returns.size == 2,"unbalanced turnbacks")
        return moves.zip(returns).map { (move,end) ->
            checkRule(move.first + policy.turnReadySec <= end - policy.turnMoveSec,"turnback not ready")
            Lock("JR-A49","siding","L_TURN",move.first,end+policy.clearanceSec,move.second)
        }
    }

    fun exampleLocks(spec: Spec, stations: Map<String, LayoutStation>) = buildList {
        val p = spec.resources
        val (s,t) = spec.ashiyaOvertake
        checkRule(s.track == "ED_STOP" && t.track == "ED" && s.arrSec < t.atSec && t.atSec < s.depSec,"invalid Ashiya overtake")
        val ashiya = stations["JR-A54"] ?: throw ContractError("no JR-A54")
        val trial = Train("","","D",12)
        for ((id,v) in listOf(s.id to Visit(s.track,s.arrSec,s.depSec,"A54-ED_STOP",null),
                t.id to Visit(t.track,t.atSec,t.atSec,null,null))) {
            checkFace(ashiya,v,trial,spec.morning)
            addAll(stationLocks("JR-A54",id,v.arrSec,v.depSec,v.trackKey,"ED","ED",p))
        }
        val h = spec.hyogo
        val a = h.depSec
        val b = h.atSec
        val c = h.arrSec
        checkRule(h.from == "JR-A63" && h.via == "JR-A64" && h.to == "depot" && h.tracks == listOf("ED","LD") &&
            a in 82800 until 86400 && 86400 <= b && b < c && c < serviceDayEnd,"invalid Hyogo depot route")
        val from = stations[h.from] ?: throw ContractError("no ${h.from}")
        val (entry,onward) = h.tracks
        checkFace(from,Visit(entry,a-30,a,"A63-ED",null),trial,spec.morning)
        addAll(stationLocks(h.from,h.id,a-30,a,entry,entry,entry,p))
        add(Lock(h.from,"section","$entry>${h.via}",a,b+p.clearanceSec,h.id))
        addAll(stationLocks(h.via,h.id,b,b,entry,entry,onward,p))
        add(Lock(h.via,"section","$onward>${h.to}",b,c+p.clearanceSec,h.id))
        add(Lock("depot","siding","L",c,serviceDayEnd,h.id))
    }

    fun requests(runs: List<Run>, spec: Spec, window: List<Int>) = buildList {
        checkRule(window.size == 2,"invalid B2 window")
        for (code in hubCodes) {
            val h = spec.hubs[code] ?: throw ContractError("缺樞紐 $code")
            val stops = runs.flatMap { r -> r.calls.filter { it.code == code && it.faceID != null }.map { r to it } }
            for (d in listOf("D","U")) {
                val tracks = h.tracks[d].orEmpty()
                checkRule(tracks.size == 2,"$code: invalid face pair")
                for (rule in h.pairs) {
                    val services = rule[d].orEmpty().split('>').filter { it.isNotEmpty() }
                    val branch = rule["branch"] ?: throw ContractError("$code: invalid pair")
                    checkRule(services.size == 2,"$code: invalid pair")
                    val (source,target) = services
                    val candidates = stops.filter { (r,c) ->
                        if (r.direction != d || r.service !in services ||
                            (r.service == "P" && branch != r.origin && branch != r.destination)) return@filter false
                        checkRule(c.trackKey == tracks[if (r.service == "P") 1 else 0],"$code: wrong transfer face on ${r.id}")
                        true
                    }.groupBy { it.first.service }
                    val feeders = candidates[source].orEmpty().filter { it.second.arrSec in window[0] until window[1] }
                    checkRule(feeders.size == 8,"$code: missing feeder cycles for $rule")
                    for ((r,c) in feeders) {
                        val best = candidates[target].orEmpty().filter { h.match == "nearest" || it.second.arrSec >= c.arrSec }
                            .minWithOrNull(compareBy({ abs(it.second.depSec-c.arrSec) },{ it.second.depSec },{ it.first.id }))
                            ?: throw ContractError("$code: no receiver for ${r.id}")
                        add(Pair(code,r.id,best.first.id,h.path,spec.transferSec[h.path] ?: 60))
                    }
                }
            }
        }
    }

    fun conflicts(locks: List<Lock>) = buildList {
        val groups = locks.groupBy {
            checkRule(it.start < it.end,"empty interval $it")
            it.resource
        }
        for (key in groups.keys.sortedWith(compareBy({ it.station },{ it.kind },{ it.key }))) {
            val active = mutableListOf<Lock>()
            for (b in groups.getValue(key).sortedWith(compareBy({ it.start },{ it.end },{ it.train }))) {
                active.removeAll { it.end <= b.start }
                for (a in active) if (a.train != b.train) add(Conflict(a,b))
                active.add(b)
            }
        }
    }

    fun waitCycles(edges: List<Pair>): Set<Pair> {
        val graph = edges.groupBy({ it.receiver },{ it.feeder })
        return edges.filterTo(mutableSetOf()) { pair ->
            val todo = mutableListOf(pair.feeder)
            val seen = mutableSetOf<String>()
            while (todo.isNotEmpty()) {
                val node = todo.removeAt(todo.lastIndex)
                if (node == pair.receiver) return@filterTo true
                if (seen.add(node)) todo.addAll(graph[node].orEmpty())
            }
            false
        }
    }

    fun delayed(run: Run, code: String, seconds: Int): Run {
        var shift = 0
        return run.copy(calls = run.calls.map {
            val arrival = it.arrSec + shift
            if (it.code == code) shift = seconds
            it.copy(arrSec = arrival, depSec = it.depSec + shift)
        })
    }

    fun schedule(runs: List<Run>, pairs: List<Pair>, sections: Map<String, LayoutSection>, spec: Spec,
                 fixed: List<Lock>, hubNames: Map<String,String>): Report {
        val policy = spec.resources
        val cap = spec.maxHoldSec
        val order = runs.map { it.id }
        val trains = runs.associateBy { it.id }.toMutableMap()
        val locks = runs.associate { it.id to runLocks(it,sections,policy) }.toMutableMap()
        fun all() = fixed + order.flatMap { locks[it].orEmpty() }
        fun train(name: String) = trains[name] ?: throw ContractError("unknown train $name")
        val initial = all()
        val collisions = conflicts(initial)
        if (collisions.isNotEmpty()) return Report(runs,initial,emptyList(),collisions,hubNames)
        val occupied = mutableMapOf<Resource,MutableSet<Lock>>()
        fun occupy(w: Lock) { occupied.getOrPut(w.resource) { mutableSetOf() }.add(w) }
        initial.forEach(::occupy)
        fun gap(p: Pair) = train(p.feeder).call(p.code).arrSec + p.seconds - train(p.receiver).call(p.code).depSec
        val cycles = waitCycles(pairs.filter { gap(it) in 1..cap })
        // Sort once against the original timetable. Each gap uses the latest accepted times.
        val keyed = pairs.sortedWith(compareBy({ train(it.receiver).call(it.code).depSec },{ it.code },{ it.receiver },{ it.feeder }))
        val held = mutableMapOf<String,Int>()
        val accepted = mutableListOf<Pair>()
        val outcomes = keyed.map { p ->
            val name = p.receiver
            val wait = max(0,gap(p))
            val a = train(p.feeder).call(p.code)
            val b = train(name).call(p.code)
            val key = "$name|${p.code}"
            val total = (held[key] ?: 0) + wait
            val miss = when {
                p.path == "sameFace" && a.depSec + policy.clearanceSec > b.arrSec -> Miss.SameFaceNotClear
                p in cycles -> Miss.WaitCycle
                total > cap -> Miss.OverHoldCap(cap)
                wait > 0 -> {
                    val trial = delayed(train(name), p.code, wait)
                    val proposed = runLocks(trial, sections, policy)
                    val blocked = proposed.find { w -> occupied[w.resource].orEmpty().any { it.train != name && it.overlaps(w) } }
                    val breaks = accepted.any { q -> q.feeder == name &&
                        trial.call(q.code).arrSec + q.seconds > train(q.receiver).call(q.code).depSec }
                    when {
                        blocked != null -> Miss.Occupied(blocked.kind)
                        (trial.calls.lastOrNull()?.depSec ?: 0) >= serviceDayEnd -> Miss.PastServiceDay
                        breaks -> Miss.BreaksAccepted
                        else -> {
                            for (w in locks[name].orEmpty()) occupied[w.resource]?.remove(w)
                            proposed.forEach(::occupy)
                            trains[name] = trial
                            locks[name] = proposed
                            held[key] = total
                            null
                        }
                    }
                }
                else -> null
            }
            if (miss == null) accepted.add(p)
            Outcome(p, wait, miss)
        }
        val final = all()
        return Report(order.map(::train), final, outcomes, conflicts(final), hubNames)
    }
}
