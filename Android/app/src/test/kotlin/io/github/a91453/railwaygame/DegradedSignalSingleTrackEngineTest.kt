package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DegradedSignalSingleTrackAdvisor.Target
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.DegradedSignalSingleTrackConstants as C
import io.github.a91453.railwaygame.DegradedSignalSingleTrackEngine as Engine
import io.github.a91453.railwaygame.DegradedSignalSingleTrackError as Failure
import io.github.a91453.railwaygame.DegradedSignalSingleTrackSpec as Spec

/**
 * Decision 2095: direct Swift-source zero-drift lock and differential parity
 * verification for Android's pure-Kotlin port of Decisions 1559 and 1635
 * ([DegradedSignalSingleTrackSpec], [DegradedSignalSingleTrackEngine], and
 * [DegradedSignalSingleTrackAdvisor], ported in Decision 1728).
 *
 * Reads the authoritative iOS Swift sources, GameCore constant definitions,
 * Japanese translation tables, Swift unit tests, Decision 1559 markdown tables,
 * and the independent Python audit directly so any unported iOS drift breaks
 * JVM unit tests immediately.
 */
class DegradedSignalSingleTrackEngineTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    /** Swift source with line comments removed (none of these files carry `//` in strings). */
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText(Charsets.UTF_8).replace(Regex("//.*"), "")

    private val specSwift = swift("Sources/GamePresentation/DegradedSignalSingleTrackSpec.swift")
    private val engineSwift = swift("Sources/GamePresentation/DegradedSignalSingleTrackEngine.swift")
    private val advisorSwift = swift("Sources/GamePresentation/DegradedSignalSingleTrackAdvisor.swift")

    /** `substituteBlockFaultMin` -> `SUBSTITUTE_BLOCK_FAULT_MIN`. */
    private fun kotlinConstName(swiftName: String): String =
        swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** Body between top-level `(public )?(enum|struct) Name ... {` and its matching `}` at column 0. */
    private fun topLevelBody(source: String, kind: String, name: String): String {
        val declaration = Regex(
            """^(?:public )?$kind $name\b[^{]*\{\n(.*?)^\}""",
            setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE),
        )
        return declaration.findAll(source).single().groupValues[1]
    }

    /** Body of a nested declaration indented by 4 spaces. */
    private fun nestedBody(parentBody: String, kind: String, name: String): String {
        val declaration = Regex(
            """^ {4}(?:public )?$kind $name\b[^{]*\{\n(.*?)^ {4}\}""",
            setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE),
        )
        return declaration.findAll(parentBody).single().groupValues[1]
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        return hash.toString(16)
    }

    private fun regionFromRaw(raw: String): DegradedSignalRegion =
        DegradedSignalRegion.entries.single { it.raw == raw }

    private fun lineClassFromRaw(raw: String): DegradedSignalLineClass =
        DegradedSignalLineClass.entries.single { it.raw == raw }

    private fun statusFromRaw(raw: String): DegradedSignalValueStatus =
        DegradedSignalValueStatus.entries.single { it.raw == raw }

    private fun tierFromRaw(raw: String): DegradedSignalServiceTier =
        DegradedSignalServiceTier.entries.single { it.raw == raw }

    private fun directionFromRaw(raw: String): DegradedSignalSingleTrackDirection =
        DegradedSignalSingleTrackDirection.entries.single { it.raw == raw }

    // MARK: - 1. Swift Spec source parity (constants, enums, structs, tables, scenarios, cases)

    @Test
    fun everySwiftConstantMatchesKotlinObjectAndSpecTable() {
        val constantsBody = topLevelBody(specSwift, "enum", "DegradedSignalSingleTrackConstants")
        val swiftConstants = Regex("""static let (\w+) = ([\d_]+)""")
            .findAll(constantsBody)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(
            "Unparsed static let/var in DegradedSignalSingleTrackConstants",
            Regex("""\bstatic (let|var)\b""").findAll(constantsBody).count(),
            swiftConstants.size,
        )
        assertEquals(15, swiftConstants.size)

        val kotlinFields = C::class.java.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }
            .associateBy { it.name }
        assertEquals(swiftConstants.keys.map(::kotlinConstName).toSet(), kotlinFields.keys)
        for ((swiftName, expectedValue) in swiftConstants) {
            val actual = kotlinFields.getValue(kotlinConstName(swiftName)).apply { isAccessible = true }.getLong(null)
            assertEquals(swiftName, expectedValue, actual)
        }

        // Spec metadata: decision number and specID.
        val specBody = topLevelBody(specSwift, "enum", "DegradedSignalSingleTrackSpec")
        val swiftDecision = Regex("""static let decision = (\d+)""").find(specBody)!!.groupValues[1].toInt()
        val swiftSpecId = Regex("""static let specID = "([^"]+)"""").find(specBody)!!.groupValues[1]
        assertEquals(swiftDecision, Spec.DECISION)
        assertEquals(swiftSpecId, Spec.SPEC_ID)

        // Full constants table: order, name, value, unit, status, note.
        val swiftRows = Regex(
            """DegradedSignalContractConstant\(name: "(\w+)", value: ([\d_]+), unit: "([^"]*)", status: \.(\w+), note: "([^"]*)"\)""",
        ).findAll(specBody).map { match ->
            DegradedSignalContractConstant(
                name = match.groupValues[1],
                value = match.groupValues[2].replace("_", "").toLong(),
                unit = match.groupValues[3],
                status = statusFromRaw(match.groupValues[4]),
                note = match.groupValues[5],
            )
        }.toList()
        assertEquals(swiftConstants.size, swiftRows.size)
        assertEquals(swiftRows, Spec.constants)
    }

    @Test
    fun everySwiftEnumAndErrorMatchesKotlinInOrderAndRawValues() {
        val stringEnums: Map<String, Pair<String, List<Pair<String, String>>>> = linkedMapOf(
            "DegradedSignalValueStatus" to (
                topLevelBody(specSwift, "enum", "DegradedSignalValueStatus") to
                    DegradedSignalValueStatus.entries.map { it.name to it.raw }
                ),
            "DegradedSignalRegion" to (
                topLevelBody(specSwift, "enum", "DegradedSignalRegion") to
                    DegradedSignalRegion.entries.map { it.name to it.raw }
                ),
            "DegradedSignalLineClass" to (
                topLevelBody(specSwift, "enum", "DegradedSignalLineClass") to
                    DegradedSignalLineClass.entries.map { it.name to it.raw }
                ),
            "DegradedSignalMode" to (
                topLevelBody(specSwift, "enum", "DegradedSignalMode") to
                    DegradedSignalMode.entries.map { it.name to it.raw }
                ),
            "DegradedSignalServiceTier" to (
                topLevelBody(specSwift, "enum", "DegradedSignalServiceTier") to
                    DegradedSignalServiceTier.entries.map { it.name to it.raw }
                ),
            "SingleTrackDirection" to (
                topLevelBody(specSwift, "enum", "SingleTrackDirection") to
                    DegradedSignalSingleTrackDirection.entries.map { it.name to it.raw }
                ),
            "ResponseDecision" to (
                nestedBody(topLevelBody(engineSwift, "enum", "DegradedSignalSingleTrackEngine"), "enum", "ResponseDecision") to
                    Engine.ResponseDecision.entries.map { it.name to it.raw }
                ),
        )

        val declaredTopLevelStringEnums = Regex("""(?m)^enum (\w+): String\b""")
            .findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        val declaredNestedStringEnums = Regex("""(?m)^ {4}enum (\w+): String\b""")
            .findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(stringEnums.keys.toList(), declaredTopLevelStringEnums + declaredNestedStringEnums)

        for ((name, pair) in stringEnums) {
            val (body, kotlinEntries) = pair
            val swiftCases = Regex("""(?m)^ {4,8}case (\w+)$""")
                .findAll(body)
                .map { it.groupValues[1] }
                .toList()
            assertEquals(name, swiftCases, kotlinEntries.map { it.second })
            for ((kotlinName, rawValue) in kotlinEntries) {
                assertEquals("$name.$rawValue", kotlinConstName(rawValue), kotlinName)
            }
        }

        // DegradedSignalMode.level switch values.
        val modeBody = topLevelBody(specSwift, "enum", "DegradedSignalMode")
        val swiftLevels = Regex("""case \.(\w+): (\d+)""").findAll(modeBody)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(DegradedSignalMode.entries.size, swiftLevels.size)
        for (mode in DegradedSignalMode.entries) {
            assertEquals(mode.raw, swiftLevels.getValue(mode.raw), mode.level)
        }

        // Non-String enums: SingleTrackTokenEvent, DegradedSignalAuditInput, DegradedSignalSingleTrackError.
        val tokenCases = Regex("""(?m)^ {4}case (\w+)""")
            .findAll(topLevelBody(specSwift, "enum", "SingleTrackTokenEvent"))
            .map { it.groupValues[1] }.toList()
        assertEquals(listOf("enter", "clear", "handBack"), tokenCases)
        assertEquals(
            setOf("Enter", "Clear", "HandBack"),
            DegradedSignalSingleTrackTokenEvent::class.java.declaredClasses.map { it.simpleName }.toSet(),
        )

        val inputCases = Regex("""(?m)^ {4}case (\w+)""")
            .findAll(topLevelBody(specSwift, "enum", "DegradedSignalAuditInput"))
            .map { it.groupValues[1] }.toList()
        assertEquals(listOf("escalation", "singleTrack", "token", "response"), inputCases)
        assertEquals(
            setOf("Escalation", "SingleTrack", "Token", "Response"),
            DegradedSignalAuditInput::class.java.declaredClasses.map { it.simpleName }.toSet(),
        )

        val errorBody = topLevelBody(engineSwift, "enum", "DegradedSignalSingleTrackError")
        val swiftErrorCases = Regex("""(?m)^ {4}case (\w+)""").findAll(errorBody).map { it.groupValues[1] }.toList()
        val swiftTraceNames = Regex("""case \.(\w+): "(\w+)"""").findAll(errorBody)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(14, swiftErrorCases.size)
        assertEquals(swiftErrorCases.toSet(), swiftTraceNames.keys)

        val kotlinErrorSamples: List<Failure> = listOf(
            Failure.OutOfRange("f"),
            Failure.NoSightCap(DegradedSignalRegion.TAIWAN, DegradedSignalLineClass.METRO),
            Failure.ConvoyBatchOutOfRange(0),
            Failure.InvalidTrainID(""),
            Failure.OpposingTokenConflict("T1"),
            Failure.ConvoyLimitReached("T1"),
            Failure.DuplicateTrain("T1"),
            Failure.UnknownTrain("T1"),
            Failure.SectionOccupied,
            Failure.TokenNotHeld,
            Failure.OpposingHoldersDetected,
            Failure.CorruptTokenState,
            Failure.DeescalationSkipsStep(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, DegradedSignalMode.NORMAL),
            Failure.RepairNotConfirmed,
        )
        assertEquals(
            swiftErrorCases.map { it.replaceFirstChar(Char::uppercase) }.toSet(),
            Failure::class.java.declaredClasses.map { it.simpleName }.toSet(),
        )
        assertEquals(swiftErrorCases.map { swiftTraceNames.getValue(it) }, kotlinErrorSamples.map { it.traceName })
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        fun kotlinFields(clazz: Class<*>): List<String> =
            clazz.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic && !it.name.endsWith("\$delegate") }
                .map { it.name }

        fun swiftStoredFields(body: String, indent: Int): List<String> =
            Regex("""(?m)^ {$indent}(?:public )?(?:let|var) (\w+): [^{\n]+$""")
                .findAll(body)
                .map { it.groupValues[1] }
                .toList()

        val specTypes: List<Pair<String, Class<*>>> = listOf(
            "DegradedSignalContractConstant" to DegradedSignalContractConstant::class.java,
            "DegradedSignalSightCap" to DegradedSignalSightCap::class.java,
            "DegradedSignalBusActivation" to DegradedSignalBusActivation::class.java,
            "DegradedSignalFormula" to DegradedSignalFormula::class.java,
            "DegradedSignalPendingAssumption" to DegradedSignalPendingAssumption::class.java,
            "DegradedSignalFault" to DegradedSignalFault::class.java,
            "SingleTrackWorkingSection" to DegradedSignalSingleTrackWorkingSection::class.java,
            "SingleTrackOccupant" to DegradedSignalSingleTrackOccupant::class.java,
            "SingleTrackTokenState" to DegradedSignalSingleTrackTokenState::class.java,
            "DisruptionResponseRequest" to DegradedSignalDisruptionResponseRequest::class.java,
            "DegradedSignalScenario" to DegradedSignalScenario::class.java,
            "DegradedSignalAuditCase" to DegradedSignalAuditCase::class.java,
        )
        val declaredSpecStructs = Regex("""(?m)^struct (\w+)\b""").findAll(specSwift).map { it.groupValues[1] }.toList()
        assertEquals(declaredSpecStructs, specTypes.map { it.first })
        for ((swiftName, kotlinClass) in specTypes) {
            assertEquals(swiftName, swiftStoredFields(topLevelBody(specSwift, "struct", swiftName), 4), kotlinFields(kotlinClass))
        }

        val engineBody = topLevelBody(engineSwift, "enum", "DegradedSignalSingleTrackEngine")
        val engineNestedTypes: List<Pair<String, Class<*>>> = listOf(
            "EscalationResult" to Engine.EscalationResult::class.java,
            "SingleTrackCycleResult" to Engine.SingleTrackCycleResult::class.java,
            "TokenRunResult" to Engine.TokenRunResult::class.java,
            "DisruptionResponse" to Engine.DisruptionResponse::class.java,
        )
        val declaredEngineStructs = Regex("""(?m)^ {4}struct (\w+)\b""").findAll(engineBody).map { it.groupValues[1] }.toList()
        assertEquals(declaredEngineStructs, engineNestedTypes.map { it.first })
        for ((swiftName, kotlinClass) in engineNestedTypes) {
            assertEquals(swiftName, swiftStoredFields(nestedBody(engineBody, "struct", swiftName), 8), kotlinFields(kotlinClass))
        }

        val advisorBody = topLevelBody(advisorSwift, "struct", "DegradedSignalSingleTrackAdvisor")
        assertEquals(
            swiftStoredFields(advisorBody, 4),
            kotlinFields(DegradedSignalSingleTrackAdvisor::class.java),
        )
        assertEquals(
            swiftStoredFields(nestedBody(advisorBody, "struct", "Estimate"), 8),
            kotlinFields(DegradedSignalSingleTrackAdvisor.Estimate::class.java),
        )
        assertEquals(
            swiftStoredFields(nestedBody(advisorBody, "struct", "Section"), 8),
            kotlinFields(DegradedSignalSingleTrackAdvisor.Section::class.java),
        )
    }

    @Test
    fun everySwiftRuleTableMatchesKotlinExactly() {
        val specBody = topLevelBody(specSwift, "enum", "DegradedSignalSingleTrackSpec")

        val swiftSightCaps = Regex(
            """DegradedSignalSightCap\(region: \.(\w+), lineClass: \.(\w+), kmh: (\d+), status: \.(\w+), note: "([^"]*)"\)""",
        ).findAll(specBody).map { m ->
            DegradedSignalSightCap(
                region = regionFromRaw(m.groupValues[1]),
                lineClass = lineClassFromRaw(m.groupValues[2]),
                kmh = m.groupValues[3].toLong(),
                status = statusFromRaw(m.groupValues[4]),
                note = m.groupValues[5],
            )
        }.toList()
        assertEquals(5, swiftSightCaps.size)
        assertEquals(swiftSightCaps, Spec.sightCaps)

        val swiftBusActivations = Regex(
            """DegradedSignalBusActivation\(region: \.(\w+), minutes: (\d+), status: \.(\w+), note: "([^"]*)"\)""",
        ).findAll(specBody).map { m ->
            DegradedSignalBusActivation(
                region = regionFromRaw(m.groupValues[1]),
                minutes = m.groupValues[2].toLong(),
                status = statusFromRaw(m.groupValues[3]),
                note = m.groupValues[4],
            )
        }.toList()
        assertEquals(4, swiftBusActivations.size)
        assertEquals(swiftBusActivations, Spec.busActivations)

        val withdrawalRaw = Regex("""static let withdrawalOrder: \[DegradedSignalServiceTier\] = \[([^\]]*)]""")
            .find(specBody)!!.groupValues[1]
        val swiftWithdrawal = Regex("""\.(\w+)""").findAll(withdrawalRaw).map { tierFromRaw(it.groupValues[1]) }.toList()
        assertEquals(swiftWithdrawal, Spec.withdrawalOrder)

        val swiftFormulas = Regex(
            """DegradedSignalFormula\(id: "(\w+)", expression: "([^"]*)", status: \.(\w+)\)""",
        ).findAll(specBody).map { m ->
            DegradedSignalFormula(
                id = m.groupValues[1],
                expression = m.groupValues[2],
                status = statusFromRaw(m.groupValues[3]),
            )
        }.toList()
        assertEquals(7, swiftFormulas.size)
        assertEquals(swiftFormulas, Spec.formulas)

        val expectedPending = Spec.constants.filter { it.status == DegradedSignalValueStatus.GAME_DEFAULT }
            .map { DegradedSignalPendingAssumption("constant.${it.name}", "${it.value} ${it.unit}") } +
            swiftSightCaps.map { DegradedSignalPendingAssumption("sightCap.${it.region.raw}.${it.lineClass.raw}", "${it.kmh} km/h") } +
            swiftBusActivations.map { DegradedSignalPendingAssumption("busActivation.${it.region.raw}", "${it.minutes} min") } +
            listOf(DegradedSignalPendingAssumption("withdrawalOrder", swiftWithdrawal.joinToString(">") { it.raw }))
        assertEquals(expectedPending, Spec.pendingAssumptions)
    }

    @Test
    fun everySwiftScenarioAndStandardCaseMatchesKotlinAndRecomputes() {
        val specBody = topLevelBody(specSwift, "enum", "DegradedSignalSingleTrackSpec")

        val swiftScenarios = Regex(
            """DegradedSignalScenario\(id: "(S\d\d)", region: \.(\w+), caseIDs: \[([^\]]*)], title: "([^"]*)"\)""",
        ).findAll(specBody).map { m ->
            DegradedSignalScenario(
                id = m.groupValues[1],
                region = regionFromRaw(m.groupValues[2]),
                caseIDs = Regex(""""(C\d\d)"""").findAll(m.groupValues[3]).map { it.groupValues[1] }.toList(),
                title = m.groupValues[4],
            )
        }.toList()
        assertEquals(12, swiftScenarios.size)
        assertEquals(swiftScenarios, Spec.standardScenarios)

        val casePattern = Regex(
            """DegradedSignalAuditCase\(\s*id: "(C\d\d)", scenarioID: "(S\d\d)",\s*input: \.(\w+)\((.*?)\),\s*expected: "(.*?)"\s*\)""",
            RegexOption.DOT_MATCHES_ALL,
        )
        val swiftCases = casePattern.findAll(specBody).map { m ->
            val id = m.groupValues[1]
            val scenarioID = m.groupValues[2]
            val kind = m.groupValues[3]
            val body = m.groupValues[4]
            val expected = m.groupValues[5]
            val input: DegradedSignalAuditInput = when (kind) {
                "token" -> {
                    val events = Regex("""\.(enter|clear|handBack)(?:\("([\w-]+)"(?:, \.(up|down))?\))?""")
                        .findAll(body)
                        .map { em ->
                            when (em.groupValues[1]) {
                                "enter" -> DegradedSignalSingleTrackTokenEvent.Enter(em.groupValues[2], directionFromRaw(em.groupValues[3]))
                                "clear" -> DegradedSignalSingleTrackTokenEvent.Clear(em.groupValues[2])
                                "handBack" -> DegradedSignalSingleTrackTokenEvent.HandBack
                                else -> error("Unknown token event ${em.groupValues[1]}")
                            }
                        }.toList()
                    DegradedSignalAuditInput.Token(events)
                }
                else -> {
                    val fields = Regex("""(\w+): (\.\w+|true|false|[\d_]+)""")
                        .findAll(body)
                        .associate { fm -> fm.groupValues[1] to fm.groupValues[2] }
                    fun num(key: String) = fields.getValue(key).replace("_", "").toLong()
                    fun bool(key: String) = fields.getValue(key).toBooleanStrict()
                    fun enumRaw(key: String) = fields.getValue(key).removePrefix(".")
                    when (kind) {
                        "escalation" -> DegradedSignalAuditInput.Escalation(
                            DegradedSignalFault(
                                region = regionFromRaw(enumRaw("region")),
                                lineClass = lineClassFromRaw(enumRaw("lineClass")),
                                lineSpeedKmh = num("lineSpeedKmh"),
                                failedTrackCircuits = num("failedTrackCircuits"),
                                expectedFaultMin = num("expectedFaultMin"),
                                usableTracks = num("usableTracks"),
                                frozenSwitchAlarm = bool("frozenSwitchAlarm"),
                                dispatcherConfirmed = bool("dispatcherConfirmed"),
                                sightDistanceM = num("sightDistanceM"),
                                sectionLengthM = num("sectionLengthM"),
                            ),
                        )
                        "singleTrack" -> DegradedSignalAuditInput.SingleTrack(
                            DegradedSignalSingleTrackWorkingSection(
                                sectionLengthM = num("sectionLengthM"),
                                speedKmh = num("speedKmh"),
                                marginSec = num("marginSec"),
                                upBatch = num("upBatch"),
                                downBatch = num("downBatch"),
                                convoyFollowSec = num("convoyFollowSec"),
                                handoverSec = num("handoverSec"),
                            ),
                        )
                        "response" -> DegradedSignalAuditInput.Response(
                            DegradedSignalDisruptionResponseRequest(
                                region = regionFromRaw(enumRaw("region")),
                                remainingCapacityPermille = num("remainingCapacityPermille"),
                                estimatedRepairMin = num("estimatedRepairMin"),
                                hasCrossoverBeforeFault = bool("hasCrossoverBeforeFault"),
                                priorityTph = num("priorityTph"),
                                localTph = num("localTph"),
                                affectedDemandPph = num("affectedDemandPph"),
                                busCycleMin = num("busCycleMin"),
                                busCapacity = num("busCapacity"),
                            ),
                        )
                        else -> error("Unknown audit case kind $kind")
                    }
                }
            }
            DegradedSignalAuditCase(id, scenarioID, input, expected)
        }.toList()

        assertEquals(16, swiftCases.size)
        assertEquals(swiftCases, Spec.standardAuditCases)
        assertEquals(emptyList<String>(), Engine.auditStandardCases(swiftCases))
        for (parsed in swiftCases) {
            assertEquals(parsed.id, parsed.expected, Engine.format(parsed))
        }

        // Decision 1559 markdown tables and pinned lines also agree with Kotlin Spec and Engine.
        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/1559.md").readText(Charsets.UTF_8)
        val docConstants = Regex("""(?m)^\| `(\w+)` \| (\d+) \| (\S+) \| (exactMath|gameDefault) \|""")
            .findAll(doc)
            .associate { it.groupValues[1] to Triple(it.groupValues[2].toLong(), it.groupValues[3], statusFromRaw(it.groupValues[4])) }
        assertEquals(
            Spec.constants.associate { it.name to Triple(it.value, it.unit, it.status) },
            docConstants,
        )
        val docCaps = Regex("""(?m)^\| (taiwan|hongKong|japan|finland) \| (conventional|metro|shinkansen) \| (\d+) \| gameDefault \|""")
            .findAll(doc)
            .associate { (regionFromRaw(it.groupValues[1]) to lineClassFromRaw(it.groupValues[2])) to it.groupValues[3].toLong() }
        assertEquals(Spec.sightCaps.associate { (it.region to it.lineClass) to it.kmh }, docCaps)
        val docBuses = Regex("""(?m)^\| (taiwan|hongKong|japan|finland) \| (\d+) \| gameDefault \|""")
            .findAll(doc)
            .associate { regionFromRaw(it.groupValues[1]) to it.groupValues[2].toLong() }
        assertEquals(Spec.busActivations.associate { it.region to it.minutes }, docBuses)
    }

    // MARK: - 2. Python audit script & Swift test suite parity

    @Test
    fun pythonAuditScriptMatchesKotlinSpecAndSwiftEngineLines() {
        val audit = StringsAndWiringTestSources.repositoryFile("tools/real-timetables/degraded_signal_single_track_audit.py")
            .readText(Charsets.UTF_8)

        val pyConstantsBlock = audit.substringAfter("\nCONSTANTS = {").substringBefore("\n}\n")
        val pyConstants = Regex(""""(\w+)": \((\d+), "([^"]*)", "(\w+)"\)""")
            .findAll(pyConstantsBlock)
            .associate { it.groupValues[1] to Triple(it.groupValues[2].toLong(), it.groupValues[3], statusFromRaw(it.groupValues[4])) }
        assertEquals(Spec.constants.associate { it.name to Triple(it.value, it.unit, it.status) }, pyConstants)

        val pyCapsBlock = audit.substringAfter("\nSIGHT_CAPS = {").substringBefore("\n}\n")
        val pyCaps = Regex("""\("(\w+)", "(\w+)"\): (\d+)""")
            .findAll(pyCapsBlock)
            .associate { (regionFromRaw(it.groupValues[1]) to lineClassFromRaw(it.groupValues[2])) to it.groupValues[3].toLong() }
        assertEquals(Spec.sightCaps.associate { (it.region to it.lineClass) to it.kmh }, pyCaps)

        val pyBusLine = Regex("""(?m)^BUS_ACTIVATION = \{([^}]+)\}$""").find(audit)!!.groupValues[1]
        val pyBuses = Regex(""""(\w+)": (\d+)""").findAll(pyBusLine)
            .associate { regionFromRaw(it.groupValues[1]) to it.groupValues[2].toLong() }
        assertEquals(Spec.busActivations.associate { it.region to it.minutes }, pyBuses)

        val pyOrderLine = Regex("""(?m)^WITHDRAWAL_ORDER = \[([^\]]+)]$""").find(audit)!!.groupValues[1]
        val pyOrder = Regex(""""(\w+)"""").findAll(pyOrderLine).map { tierFromRaw(it.groupValues[1]) }.toList()
        assertEquals(Spec.withdrawalOrder, pyOrder)

        val pyFormulasLine = Regex("""(?m)^FORMULAS = \[([^\]]+)]$""").find(audit)!!.groupValues[1]
        val pyFormulas = Regex(""""(\w+)"""").findAll(pyFormulasLine).map { it.groupValues[1] }.toList()
        assertEquals(Spec.formulas.map { it.id }, pyFormulas)

        val pyRegionsLine = Regex("""(?m)^REGIONS = \[([^\]]+)]$""").find(audit)!!.groupValues[1]
        val pyRegions = Regex(""""(\w+)"""").findAll(pyRegionsLine).map { regionFromRaw(it.groupValues[1]) }.toList()
        assertEquals(DegradedSignalRegion.entries, pyRegions)

        // Every critical Swift formula/interlock line checked by the Python audit stays intact.
        val engineLinesBlock = audit.substringAfter("\nENGINE_LINES = [").substringBefore("\n]\n")
        val requiredLines = Regex("""(?m)^ {4}"(.*)",$""").findAll(engineLinesBlock).map { it.groupValues[1] }.toList()
        assertEquals(12, requiredLines.size)
        for (line in requiredLines) {
            assertTrue("Swift engine lost required line: $line", line in engineSwift)
        }
    }

    @Test
    fun everySwiftTestHasADocumentedKotlinCounterpart() {
        fun swiftTests(path: String): Set<String> = Regex("""func test(\w+)\(\)""")
            .findAll(swift(path))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()

        val engineSwiftTests = swiftTests("Tests/GamePresentationStandaloneTests/DegradedSignalSingleTrackTests.swift")
        val advisorSwiftTests = swiftTests("Tests/GamePresentationStandaloneTests/DegradedSignalSingleTrackAdvisorTests.swift")
        assertEquals(19, engineSwiftTests.size)
        assertEquals(8, advisorSwiftTests.size)

        val kotlinAdvisorTests = DegradedSignalSingleTrackAdvisorTest::class.java.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()

        // Four Swift test names differ only because Android has no Codable, GameSession tool picker, or Swift Task cancellation.
        val renamedCounterparts = mapOf(
            "deterministicAndCodable" to "deterministicValues",
            "emptyWorldUnrelatedToolsAndMissingTrackHideTheCard" to "emptyWorldAndMissingTrackHideTheCard",
            "stationAndSignalUseTheirOwnPlatformAndNetworkUsesTheClosedTrack" to "stationUsesItsOwnPlatformAndNetworkUsesTheClosedTrack",
            "lowerLineSpeedAndCancelledRequest" to "lowerLineSpeed",
        )
        fun isUnmapped(name: String): Boolean {
            val mapped = renamedCounterparts[name]
            return mapped == null || mapped !in kotlinAdvisorTests
        }
        val unmappedEngine = (engineSwiftTests - kotlinAdvisorTests).filter(::isUnmapped)
        val unmappedAdvisor = (advisorSwiftTests - kotlinAdvisorTests).filter(::isUnmapped)
        assertEquals("Unported engine Swift test(s)", emptyList<String>(), unmappedEngine)
        assertEquals("Unported advisor Swift test(s)", emptyList<String>(), unmappedAdvisor)
    }

    // MARK: - 3. Advisor parity: GameCore constants, Swift strings, Japanese table, source hashes

    @Test
    fun advisorGameCoreConstantsMatchSwiftSources() {
        val worldCoord = swift("Sources/GameCore/Geometry/WorldCoordinate.swift")
        val unitsPerMetre = Regex("""static let unitsPerMetre: Int64 = (\d+)""").find(worldCoord)!!.groupValues[1].toLong()
        assertEquals(unitsPerMetre, DegradedSignalNetwork.UNITS_PER_METRE)

        val network = swift("Sources/GameCore/Railway/RailwayNetwork.swift")
        val trackSpacing = Regex("""static let trackSpacing: Int64 = (\d+)""").find(network)!!.groupValues[1].toLong()
        assertEquals(trackSpacing, DegradedSignalNetwork.TRACK_SPACING)

        val platformTrack = swift("Sources/GamePresentation/PlatformTrack.swift")
        val sideMultiplier = Regex("""case \.side: (\d+) \* WorldCoordinate\.unitsPerMetre""").find(platformTrack)!!.groupValues[1].toLong()
        val doubleTrack = swift("Sources/GamePresentation/DoubleTrack.swift")
        assertTrue("DoubleTrack.spacing must match PlatformTrackLayout.side.spacing", "static let spacing: Int64 = PlatformTrackLayout.side.spacing" in doubleTrack)
        assertTrue("DoubleTrack.joinReach must match WorldCoordinate.unitsPerMetre", "static let joinReach: Int64 = WorldCoordinate.unitsPerMetre" in doubleTrack)
        assertEquals(sideMultiplier * unitsPerMetre, DegradedSignalNetwork.DOUBLE_TRACK_SPACING)
        assertEquals(unitsPerMetre, DegradedSignalNetwork.DOUBLE_TRACK_JOIN_REACH)

        val runningCurve = swift("Sources/GameCore/Railway/RunningCurve.swift")
        val standardTopSpeed = Regex("""static let standard = TrainPerformance\([^)]*topSpeed: (\d+)""").find(runningCurve)!!.groupValues[1].toLong()
        val metroTopSpeed = Regex("""static let metro = TrainPerformance\([^)]*topSpeed: (\d+)""").find(runningCurve)!!.groupValues[1].toLong()
        assertEquals(standardTopSpeed, DegradedSignalNetwork.STANDARD_TOP_SPEED_KMH)
        assertEquals(metroTopSpeed, DegradedSignalNetwork.METRO_TOP_SPEED_KMH)

        val holidays = swift("Sources/GameCore/Passenger/Holidays.swift")
        val homeCountry = Regex("""static let home = "([A-Z]+)"""").find(holidays)!!.groupValues[1]
        assertEquals(homeCountry, DegradedSignalNetwork.HOME_COUNTRY)

        val trackSystem = swift("Sources/GameCore/Railway/TrackSystem.swift")
        assertTrue("TrackSystem.isGuideway rule changed", "var isGuideway: Bool { self != .conventional }" in trackSystem)
        assertEquals("conventional", DegradedSignalNetwork.CONVENTIONAL)
    }

    @Test
    fun advisorTemplatesAndJapaneseTranslationsMatchSwiftSources() {
        // Advisor Swift uses C03's convoy follow (180 s) and handover (240 s) constants.
        assertTrue("convoyFollowSec: 180, handoverSec: 240" in advisorSwift)

        // All four region ISO codes in Swift switch match Kotlin.
        val swiftCountryCodes = Regex("""case "([A-Z]{2})": \(region, place\)""").findAll(advisorSwift).map { it.groupValues[1] }.toList()
        assertEquals(listOf("TW", "HK", "JP", "FI"), swiftCountryCodes)

        // Target enum cases match Kotlin Target sealed hierarchy.
        val targetBody = nestedBody(topLevelBody(advisorSwift, "struct", "DegradedSignalSingleTrackAdvisor"), "enum", "Target")
        val swiftTargetCases = Regex("""case ([^\n]+)""").findAll(targetBody)
            .flatMap { it.groupValues[1].split(",") }
            .map { it.trim().substringBefore("(") }
            .toList()
        assertEquals(listOf("edge", "station", "node", "network"), swiftTargetCases)
        assertEquals(
            setOf("Edge", "Station", "Node", "Network"),
            Target::class.java.declaredClasses.map { it.simpleName }.toSet(),
        )

        // Load the full iOS Japanese translation table (`en\tja`) directly from Swift sources.
        val translationsDir = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations")
        val jaTable = translationsDir.listFiles()!!
            .filter { it.name.startsWith("Japanese_") && it.name.endsWith(".swift") }
            .flatMap { it.readLines(Charsets.UTF_8) }
            .mapNotNull { line ->
                val tab = line.indexOf('\t')
                if (tab > 0) line.substring(0, tab) to line.substring(tab + 1) else null
            }
            .toMap()

        // Verify every fixed English/Chinese phrase in Advisor Swift + DisplayText Swift + Japanese table against Kotlin output.
        val displayText = swift("Sources/GamePresentation/DisplayText.swift")
        assertTrue("Track #\\(number)" in displayText && "軌段 #\\(number)" in displayText)

        fun networkFor(country: String, doubleTrack: Boolean = false, closeFirst: Boolean = false, closingFirst: Boolean = false): DegradedSignalNetwork {
            val nodes = mutableListOf(
                DegradedSignalNode(1, DegradedSignalPoint(10_000, 40_000), listOf(1)),
                DegradedSignalNode(2, DegradedSignalPoint(355_600, 40_000), listOf(1)),
            )
            val edges = mutableListOf(
                DegradedSignalTrack(1, 1, 2, 345_600, midpoint = DegradedSignalPoint(182_800, 40_000)),
            )
            if (doubleTrack) {
                val y = 40_000L + DegradedSignalNetwork.DOUBLE_TRACK_SPACING
                nodes += DegradedSignalNode(3, DegradedSignalPoint(10_000, y), listOf(2))
                nodes += DegradedSignalNode(4, DegradedSignalPoint(355_600, y), listOf(2))
                edges += DegradedSignalTrack(2, 3, 4, 345_600, midpoint = DegradedSignalPoint(182_800, y))
            }
            return DegradedSignalNetwork(
                nodes = nodes,
                edges = edges,
                closedEdges = if (closeFirst) listOf(1) else emptyList(),
                closingEdges = if (closingFirst) listOf(1) else emptyList(),
                country = country,
            )
        }

        val expectedJa: (String, List<Any>) -> String = { template, args ->
            var text = checkNotNull(jaTable[template]) { "Missing Japanese translation for: $template" }
            args.forEachIndexed { index, arg -> text = text.replace("{$index}", arg.toString()) }
            text
        }

        // Check all 4 countries (single track), double track open, one track open + closing, and network example.
        val countries = listOf(
            Triple("TW", "Taiwan", "台灣"),
            Triple("HK", "Hong Kong", "香港"),
            Triple("JP", "Japan", "日本"),
            Triple("FI", "Finland", "芬蘭"),
        )
        for ((iso, enPlace, zhPlace) in countries) {
            assertTrue("Missing $iso place in Advisor Swift", "\"$enPlace\", \"$zhPlace\"" in advisorSwift)
            val net = networkFor(iso)
            val cardEn = checkNotNull(DegradedSignalSingleTrackAdvisor.make(net, Target.Edge(1), en))
            val cardZh = checkNotNull(DegradedSignalSingleTrackAdvisor.make(net, Target.Edge(1), zh))
            val cardJa = checkNotNull(DegradedSignalSingleTrackAdvisor.make(net, Target.Edge(1), ja))

            assertEquals(expectedJa(cardEn.title, emptyList()), cardJa.title)
            assertEquals(expectedJa(cardEn.comparisonTitle, emptyList()), cardJa.comparisonTitle)
            assertEquals(
                expectedJa(
                    "One token allows up to {0} trains in one direction. Reverse only after all trains clear and the token returns.",
                    listOf(C.MAX_CONVOY_COUNT),
                ),
                cardJa.token,
            )
            assertEquals(
                expectedJa(
                    "Plan buses on full closure, or below {0}% capacity if repairs exceed {1} min and trains cannot turn back. First bus after {2} min.",
                    listOf(70, C.SHORT_REPAIR_MIN, cardEn.activationMin),
                ),
                cardJa.bus,
            )
            assertEquals(
                listOf(
                    expectedJa(enPlace, emptyList()),
                    expectedJa("Track #{0}", listOf(1)),
                    expectedJa("{0} m", listOf(5400)),
                    expectedJa("Single track", emptyList()),
                    expectedJa("Regional sight limit {0} km/h", listOf(cardEn.sightKmh)),
                ).joinToString(" · "),
                cardJa.section,
            )
            assertTrue(cardZh.section.startsWith("$zhPlace · 軌段 #1 · 5400 公尺 · 單線 · 區域目視限速 ${cardEn.sightKmh} km/h"))

            // Current + all 3 comparison estimates match Swift EN/ZH templates and Japanese table.
            val allEn = listOf(cardEn.current) + cardEn.comparisons
            val allJa = listOf(cardJa.current) + cardJa.comparisons
            assertEquals(4, allEn.size)
            assertEquals(expectedJa("Normal operation", emptyList()), allJa[0].title)
            assertEquals(expectedJa("Automatic block failure · run on sight", emptyList()), allJa[1].title)
            assertEquals(
                expectedJa("Confirmed single-track token · visibility under {0} m", listOf(C.SUBSTITUTE_BLOCK_CLEAR_SIGHT_M)),
                allJa[2].title,
            )
            assertEquals(expectedJa("Full closure for repairs", emptyList()), allJa[3].title)
            for (i in 0..2) {
                assertEquals(
                    expectedJa("{0} km/h · {1} s · single track up to {2} pairs/h", listOf(allEn[i].speedKmh, allEn[i].traverseSec!!, allEn[i].pairsPerHour)),
                    allJa[i].metrics,
                )
            }
            assertEquals(expectedJa("No through trains · 0 pairs/h", emptyList()), allJa[3].metrics)
        }

        // Verify double-track, closing, and Network example status labels against iOS Japanese table.
        val bothJa = checkNotNull(DegradedSignalSingleTrackAdvisor.make(networkFor("TW", doubleTrack = true), Target.Network, ja))
        assertTrue(bothJa.section.startsWith(expectedJa("Network example", emptyList()) + " · "))
        assertTrue(expectedJa("Both tracks open", emptyList()) in bothJa.section)

        val closingOneOpenJa = checkNotNull(
            DegradedSignalSingleTrackAdvisor.make(networkFor("TW", doubleTrack = true, closingFirst = true), Target.Edge(1), ja),
        )
        assertTrue(expectedJa("Closing after trains clear", emptyList()) in closingOneOpenJa.section)
        assertTrue(expectedJa("One track remains open", emptyList()) in closingOneOpenJa.section)
    }

    /**
     * Comment- and whitespace-stripped FNV-1a 64-bit hashes of the three Swift
     * source files. If any Swift algorithm, validation rule, or wording changes,
     * port the change to Kotlin first and update the hash here.
     */
    @Test
    fun swiftSourceHashLocksCatchAnyUnportedChange() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals(
            "DegradedSignalSingleTrackSpec.swift changed: port to Kotlin, then update lock",
            "48d5d86846716a35",
            lock(specSwift),
        )
        assertEquals(
            "DegradedSignalSingleTrackEngine.swift changed: port to Kotlin, then update lock",
            "c34c7ecb658efc78",
            lock(engineSwift),
        )
        assertEquals(
            "DegradedSignalSingleTrackAdvisor.swift changed: port to Kotlin, then update lock",
            "33cf4307bcb3424e",
            lock(advisorSwift),
        )
    }

    // MARK: - 4. Pure-Kotlin & integer-only invariants

    @Test
    fun kotlinFilesRemainPureKotlinAndEngineUsesOnlyWholeNumbers() {
        val engineSource = StringsAndWiringTestSources.source("DegradedSignalSingleTrackEngine.kt")
        val advisorSource = StringsAndWiringTestSources.source("DegradedSignalSingleTrackAdvisor.kt")

        for ((name, source) in listOf("DegradedSignalSingleTrackEngine.kt" to engineSource, "DegradedSignalSingleTrackAdvisor.kt" to advisorSource)) {
            val code = source
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name has non-package imports: $imports", imports.all { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse("$name references Android/Google platform APIs", Regex("""\b(android|androidx|com\.google)\.""").containsMatchIn(code))
        }

        // Decision 1559 invariant: the spec + engine file uses whole numbers only (zero floats/decimals).
        val engineCodeNoStringsOrComments = engineSource
            .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("//.*"), "")
            .replace(Regex(""""[^"\n]*""""), "")
        assertFalse(
            "DegradedSignalSingleTrackEngine.kt must use whole numbers only",
            Regex("""\b(Double|Float|BigDecimal|toDouble|toFloat)\b|\d[fF]\b""").containsMatchIn(engineCodeNoStringsOrComments),
        )
        // No currency literals (`$` followed by space or digit).
        assertFalse(
            "DegradedSignalSingleTrackEngine.kt must not contain currency signs",
            Regex("""\$(?: |[0-9])""").containsMatchIn(engineSource),
        )
    }

    // MARK: - 5. Independent reference oracle (10,000 randomized differential cases)

    private class Draw(private var state: ULong) {
        fun below(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> one(items: List<T>): T = items[below(items.size)]

        fun flag(): Boolean = below(2) == 0

        fun edgeValue(edges: List<Long>, normalMax: Long): Long = when (below(4)) {
            0 -> one(edges)
            1 -> one(edges) + (below(3) - 1)
            2 -> below(normalMax.toInt().coerceAtLeast(1)).toLong()
            else -> one(listOf(-1L, 0L, 1L, C.MAXIMUM_INPUT_VALUE, C.MAXIMUM_INPUT_VALUE + 1L))
        }
    }

    private fun oracleCeilDiv(a: Long, b: Long): Long = (a + b - 1L) / b

    private fun oracleEscalate(fault: DegradedSignalFault): String {
        val max = 1_000_000_000L
        if (fault.lineSpeedKmh !in 1L..max) return "ERR:outOfRange:lineSpeedKmh"
        if (fault.failedTrackCircuits !in 0L..max) return "ERR:outOfRange:failedTrackCircuits"
        if (fault.expectedFaultMin !in 0L..max) return "ERR:outOfRange:expectedFaultMin"
        if (fault.usableTracks !in 0L..2L) return "ERR:outOfRange:usableTracks"
        if (fault.sightDistanceM !in 0L..max) return "ERR:outOfRange:sightDistanceM"
        if (fault.sectionLengthM !in 0L..max) return "ERR:outOfRange:sectionLengthM"

        val mode = when {
            fault.usableTracks == 0L -> DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE
            fault.failedTrackCircuits == 0L && !fault.frozenSwitchAlarm -> DegradedSignalMode.NORMAL
            (fault.failedTrackCircuits >= 3L || fault.expectedFaultMin >= 20L) && fault.dispatcherConfirmed -> DegradedSignalMode.SUBSTITUTE_BLOCK
            else -> DegradedSignalMode.RESTRICTIVE_SIGHT
        }
        val sightTable = mapOf(
            (DegradedSignalRegion.TAIWAN to DegradedSignalLineClass.CONVENTIONAL) to 25L,
            (DegradedSignalRegion.HONG_KONG to DegradedSignalLineClass.METRO) to 22L,
            (DegradedSignalRegion.JAPAN to DegradedSignalLineClass.CONVENTIONAL) to 25L,
            (DegradedSignalRegion.JAPAN to DegradedSignalLineClass.SHINKANSEN) to 30L,
            (DegradedSignalRegion.FINLAND to DegradedSignalLineClass.CONVENTIONAL) to 35L,
        )
        return when (mode) {
            DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE -> "OK:fullClosureBusBridge:0:null:null:null"
            DegradedSignalMode.NORMAL -> {
                val run = oracleCeilDiv(fault.sectionLengthM * 3600L, fault.lineSpeedKmh * 1000L)
                "OK:normal:${fault.lineSpeedKmh}:$run:0:$run"
            }
            DegradedSignalMode.RESTRICTIVE_SIGHT -> {
                val cap = sightTable[fault.region to fault.lineClass]
                    ?: return "ERR:noSightCap:${fault.region.raw}:${fault.lineClass.raw}"
                val speed = minOf(fault.lineSpeedKmh, cap)
                val run = oracleCeilDiv(fault.sectionLengthM * 3600L, speed * 1000L)
                "OK:restrictiveSight:$speed:$run:60:${run + 60L}"
            }
            DegradedSignalMode.SUBSTITUTE_BLOCK -> {
                val cap = if (fault.sightDistanceM >= 400L) 60L else 45L
                val speed = minOf(fault.lineSpeedKmh, cap)
                val run = oracleCeilDiv(fault.sectionLengthM * 3600L, speed * 1000L)
                "OK:substituteBlock:$speed:$run:120:${run + 120L}"
            }
        }
    }

    private fun oracleSingleTrack(s: DegradedSignalSingleTrackWorkingSection): String {
        val max = 1_000_000_000L
        if (s.sectionLengthM !in 0L..max) return "ERR:outOfRange:sectionLengthM"
        if (s.speedKmh !in 1L..max) return "ERR:outOfRange:speedKmh"
        if (s.marginSec !in 0L..max) return "ERR:outOfRange:marginSec"
        if (s.convoyFollowSec !in 0L..max) return "ERR:outOfRange:convoyFollowSec"
        if (s.handoverSec !in 0L..max) return "ERR:outOfRange:handoverSec"
        if (s.upBatch !in 1L..3L) return "ERR:convoyBatchOutOfRange:${s.upBatch}"
        if (s.downBatch !in 1L..3L) return "ERR:convoyBatchOutOfRange:${s.downBatch}"
        if (s.sectionLengthM == 0L && s.marginSec == 0L && s.handoverSec == 0L && s.convoyFollowSec == 0L) {
            return "ERR:outOfRange:cycleSec"
        }
        val traverse = oracleCeilDiv(s.sectionLengthM * 3600L, s.speedKmh * 1000L) + s.marginSec
        val upClear = traverse + (s.upBatch - 1L) * s.convoyFollowSec
        val downClear = traverse + (s.downBatch - 1L) * s.convoyFollowSec
        val cycle = upClear + downClear + 2L * s.handoverSec
        val pairs = minOf(s.upBatch, s.downBatch) * 3600L / cycle
        val upH = s.upBatch * 3600L / cycle
        val downH = s.downBatch * 3600L / cycle
        return "OK:$traverse:$upClear:$downClear:$cycle:$pairs:$upH:$downH"
    }

    private fun oracleRespond(r: DegradedSignalDisruptionResponseRequest): String {
        val max = 1_000_000_000L
        if (r.remainingCapacityPermille !in 0L..1000L) return "ERR:outOfRange:remainingCapacityPermille"
        if (r.estimatedRepairMin !in 0L..max) return "ERR:outOfRange:estimatedRepairMin"
        if (r.priorityTph !in 0L..max) return "ERR:outOfRange:priorityTph"
        if (r.localTph !in 0L..max) return "ERR:outOfRange:localTph"
        if (r.affectedDemandPph !in 0L..max) return "ERR:outOfRange:affectedDemandPph"
        if (r.busCycleMin !in 1L..max) return "ERR:outOfRange:busCycleMin"
        if (r.busCapacity !in 1L..max) return "ERR:outOfRange:busCapacity"

        val total = r.priorityTph + r.localTph
        if (r.remainingCapacityPermille > 0L && (r.remainingCapacityPermille >= 700L || r.estimatedRepairMin <= 30L)) {
            return "OK:speedRestrictionOnly:null:${r.priorityTph}:${r.localTph}:0:0:null"
        }
        if (r.remainingCapacityPermille > 0L && r.hasCrossoverBeforeFault) {
            val capacity = total * r.remainingCapacityPermille / 1000L
            val keptP = minOf(r.priorityTph, capacity)
            val keptL = minOf(r.localTph, capacity - keptP)
            return "OK:shortTurn:$capacity:$keptP:$keptL:${total - keptP - keptL}:0:null"
        }
        val buses = oracleCeilDiv(r.affectedDemandPph * r.busCycleMin, 60L * r.busCapacity)
        val activation = when (r.region) {
            DegradedSignalRegion.TAIWAN, DegradedSignalRegion.FINLAND -> 60L
            DegradedSignalRegion.HONG_KONG -> 30L
            DegradedSignalRegion.JAPAN -> 45L
        }
        return "OK:busBridge:null:0:0:$total:$buses:$activation"
    }

    private fun encodeError(error: Failure): String = when (error) {
        is Failure.OutOfRange -> "ERR:outOfRange:${error.field}"
        is Failure.NoSightCap -> "ERR:noSightCap:${error.region.raw}:${error.lineClass.raw}"
        is Failure.ConvoyBatchOutOfRange -> "ERR:convoyBatchOutOfRange:${error.batch}"
        is Failure.InvalidTrainID -> "ERR:invalidTrainID:${error.trainID}"
        is Failure.OpposingTokenConflict -> "ERR:opposingTokenConflict:${error.trainID}"
        is Failure.ConvoyLimitReached -> "ERR:convoyLimitReached:${error.trainID}"
        is Failure.DuplicateTrain -> "ERR:duplicateTrain:${error.trainID}"
        is Failure.UnknownTrain -> "ERR:unknownTrain:${error.trainID}"
        Failure.SectionOccupied -> "ERR:sectionOccupied"
        Failure.TokenNotHeld -> "ERR:tokenNotHeld"
        Failure.OpposingHoldersDetected -> "ERR:opposingHoldersDetected"
        Failure.CorruptTokenState -> "ERR:corruptTokenState"
        is Failure.DeescalationSkipsStep -> "ERR:deescalationSkipsStep:${error.from.raw}:${error.to.raw}"
        Failure.RepairNotConfirmed -> "ERR:repairNotConfirmed"
    }

    @Test
    fun independentOracleMatchesEngineOverTenThousandRandomInputs() {
        val draw = Draw(2095uL)
        val seenModes = mutableSetOf<DegradedSignalMode>()
        val seenDecisions = mutableSetOf<Engine.ResponseDecision>()
        val seenErrors = mutableSetOf<String>()

        // 2,500 random escalation faults.
        repeat(2_500) {
            val fault = DegradedSignalFault(
                region = draw.one(DegradedSignalRegion.entries),
                lineClass = draw.one(DegradedSignalLineClass.entries),
                lineSpeedKmh = draw.edgeValue(listOf(0, 1, 15, 25, 45, 60, 110, 300), 320),
                failedTrackCircuits = draw.edgeValue(listOf(-1, 0, 1, 2, 3, 6), 10),
                expectedFaultMin = draw.edgeValue(listOf(-1, 0, 19, 20, 45, 120), 200),
                usableTracks = draw.one(listOf(-1L, 0L, 1L, 2L, 3L)),
                frozenSwitchAlarm = draw.flag(),
                dispatcherConfirmed = draw.flag(),
                sightDistanceM = draw.edgeValue(listOf(-1, 0, 399, 400, 500), 1_000),
                sectionLengthM = draw.edgeValue(listOf(-1, 0, 1, 101, 5_400), 20_000),
            )
            val actual = try {
                val r = Engine.escalate(fault)
                seenModes += r.mode
                "OK:${r.mode.raw}:${r.capKmh}:${r.runSec}:${r.marginSec}:${r.traverseSec}"
            } catch (e: Failure) {
                seenErrors += e.traceName
                encodeError(e)
            }
            assertEquals("fault #$it: $fault", oracleEscalate(fault), actual)
        }

        // 2,500 random single-track sections.
        repeat(2_500) {
            val section = DegradedSignalSingleTrackWorkingSection(
                sectionLengthM = draw.edgeValue(listOf(-1, 0, 1, 3_200, 6_000), 15_000),
                speedKmh = draw.edgeValue(listOf(-1, 0, 1, 22, 45, 60, 110), 200),
                marginSec = draw.edgeValue(listOf(-1, 0, 60, 120), 300),
                upBatch = draw.one(listOf(-1L, 0L, 1L, 2L, 3L, 4L)),
                downBatch = draw.one(listOf(-1L, 0L, 1L, 2L, 3L, 4L)),
                convoyFollowSec = draw.edgeValue(listOf(-1, 0, 180, 240), 400),
                handoverSec = draw.edgeValue(listOf(-1, 0, 240, 300), 500),
            )
            val actual = try {
                val r = Engine.singleTrackCycle(section)
                "OK:${r.traverseSec}:${r.upClearSec}:${r.downClearSec}:${r.cycleSec}:${r.pairsPerHour}:${r.upPerHour}:${r.downPerHour}"
            } catch (e: Failure) {
                seenErrors += e.traceName
                encodeError(e)
            }
            assertEquals("section #$it: $section", oracleSingleTrack(section), actual)
        }

        // 2,500 random disruption responses.
        repeat(2_500) {
            val req = DegradedSignalDisruptionResponseRequest(
                region = draw.one(DegradedSignalRegion.entries),
                remainingCapacityPermille = draw.edgeValue(listOf(-1, 0, 1, 699, 700, 1_000, 1_001), 1_001),
                estimatedRepairMin = draw.edgeValue(listOf(-1, 0, 29, 30, 31, 120), 600),
                hasCrossoverBeforeFault = draw.flag(),
                priorityTph = draw.edgeValue(listOf(-1, 0, 4, 6), 30),
                localTph = draw.edgeValue(listOf(-1, 0, 8, 20), 40),
                affectedDemandPph = draw.edgeValue(listOf(-1, 0, 1, 9_000, 30_000), 50_000),
                busCycleMin = draw.edgeValue(listOf(-1, 0, 1, 45, 70), 120),
                busCapacity = draw.edgeValue(listOf(-1, 0, 1, 45, 80, 120), 150),
            )
            val actual = try {
                val r = Engine.respond(req)
                seenDecisions += r.decision
                "OK:${r.decision.raw}:${r.capacityTph}:${r.keptPriorityTph}:${r.keptLocalTph}:${r.withdrawnTph}:${r.buses}:${r.activationMin}"
            } catch (e: Failure) {
                seenErrors += e.traceName
                encodeError(e)
            }
            assertEquals("response #$it: $req", oracleRespond(req), actual)
        }

        // 2,500 mode transition + token state machine steps covering every error path.
        val trainPool = listOf("T1", "T2", "T3", "T4", "T-5", "", "BAD ID", "12345678901234567")
        var state = DegradedSignalSingleTrackTokenState.IDLE
        repeat(2_500) {
            val from = draw.one(DegradedSignalMode.entries)
            val to = draw.one(DegradedSignalMode.entries)
            val confirmed = draw.flag()
            val expectedTransition = when {
                to.level >= from.level -> "OK:${to.raw}"
                !confirmed -> "ERR:repairNotConfirmed"
                from.level - to.level != 1 -> "ERR:deescalationSkipsStep:${from.raw}:${to.raw}"
                else -> "OK:${to.raw}"
            }
            val actualTransition = try {
                "OK:${Engine.transition(from, to, confirmed).raw}"
            } catch (e: Failure) {
                seenErrors += e.traceName
                encodeError(e)
            }
            assertEquals(expectedTransition, actualTransition)

            val event = when (draw.below(4)) {
                0, 1 -> DegradedSignalSingleTrackTokenEvent.Enter(
                    draw.one(trainPool),
                    draw.one(DegradedSignalSingleTrackDirection.entries),
                )
                2 -> DegradedSignalSingleTrackTokenEvent.Clear(draw.one(trainPool))
                else -> DegradedSignalSingleTrackTokenEvent.HandBack
            }
            try {
                val next = Engine.apply(event, state)
                Engine.validate(next)
                state = next
            } catch (e: Failure) {
                seenErrors += e.traceName
                // Refused event never mutates state.
                Engine.validate(state)
            }
        }

        // Also cover the two corruption errors explicitly so every single error variant is exercised.
        val up = DegradedSignalSingleTrackOccupant("U1", DegradedSignalSingleTrackDirection.UP)
        val down = DegradedSignalSingleTrackOccupant("D1", DegradedSignalSingleTrackDirection.DOWN)
        try {
            Engine.validate(DegradedSignalSingleTrackTokenState(DegradedSignalSingleTrackDirection.UP, 2, listOf(up, down)))
        } catch (e: Failure) {
            seenErrors += e.traceName
        }
        try {
            Engine.validate(DegradedSignalSingleTrackTokenState(null, 1, emptyList()))
        } catch (e: Failure) {
            seenErrors += e.traceName
        }

        assertEquals(DegradedSignalMode.entries.toSet(), seenModes)
        assertEquals(Engine.ResponseDecision.entries.toSet(), seenDecisions)
        assertEquals(14, seenErrors.size)
    }

    // MARK: - 6. Advisor edge cases (parallel geometry bounds, priority, purchase parsing, error swallowing)

    @Test
    fun advisorParallelTrackBoundsAndEdgeCasesMatchSwift() {
        val spacing = DegradedSignalNetwork.TRACK_SPACING // 256 (4 m)
        val reach = DegradedSignalNetwork.DOUBLE_TRACK_SPACING + DegradedSignalNetwork.DOUBLE_TRACK_JOIN_REACH // 384 (6 m)
        val zReach = DegradedSignalNetwork.DOUBLE_TRACK_JOIN_REACH // 64 (1 m)

        fun twoTrackNetwork(
            dx: Long = 0,
            dy: Long = DegradedSignalNetwork.DOUBLE_TRACK_SPACING,
            dz: Long = 0,
            reversed: Boolean = false,
            otherGauge: String = "standard",
            otherSystem: String = DegradedSignalNetwork.CONVENTIONAL,
            midShiftY: Long = 0,
            nullMidpoint: Boolean = false,
        ): DegradedSignalNetwork {
            val n1 = DegradedSignalNode(1, DegradedSignalPoint(10_000, 40_000, 0), listOf(1))
            val n2 = DegradedSignalNode(2, DegradedSignalPoint(74_000, 40_000, 0), listOf(1))
            val p3 = DegradedSignalPoint(10_000 + dx, 40_000 + dy, dz)
            val p4 = DegradedSignalPoint(74_000 + dx, 40_000 + dy, dz)
            val n3 = DegradedSignalNode(3, if (reversed) p4 else p3, listOf(2))
            val n4 = DegradedSignalNode(4, if (reversed) p3 else p4, listOf(2))
            val e1 = DegradedSignalTrack(1, 1, 2, 64_000, midpoint = DegradedSignalPoint(42_000, 40_000, 0))
            val e2 = DegradedSignalTrack(
                id = 2,
                from = 3,
                to = 4,
                lengthUnits = 64_000,
                system = otherSystem,
                gauge = otherGauge,
                midpoint = if (nullMidpoint) null else DegradedSignalPoint(42_000 + dx, 40_000 + dy + midShiftY, dz),
            )
            return DegradedSignalNetwork(nodes = listOf(n1, n2, n3, n4), edges = listOf(e1, e2), country = "TW")
        }

        fun isPaired(net: DegradedSignalNetwork): Boolean =
            "Both tracks open" in checkNotNull(DegradedSignalSingleTrackAdvisor.make(net, Target.Edge(1), en)).section

        // Spacing boundaries: [256, 384] inclusive; 255 and 385 excluded.
        assertTrue(isPaired(twoTrackNetwork(dy = spacing)))
        assertFalse(isPaired(twoTrackNetwork(dy = spacing - 1)))
        assertTrue(isPaired(twoTrackNetwork(dy = reach)))
        assertFalse(isPaired(twoTrackNetwork(dy = reach + 1)))
        // Euclidean diagonal: (256, 256) -> 256^2*2 = 131072 <= 384^2 (147456) passes; (300, 300) -> 180000 > 147456 fails.
        assertTrue(isPaired(twoTrackNetwork(dx = 256, dy = 256)))
        assertFalse(isPaired(twoTrackNetwork(dx = 300, dy = 300)))
        // Elevation boundary: |dz| <= 64 passes, 65 fails.
        assertTrue(isPaired(twoTrackNetwork(dz = zReach)))
        assertFalse(isPaired(twoTrackNetwork(dz = zReach + 1)))
        // Reversed parallel edge still pairs; different gauge/system, shifted midpoint, or null midpoint do not.
        assertTrue(isPaired(twoTrackNetwork(reversed = true)))
        assertFalse(isPaired(twoTrackNetwork(otherGauge = "cape")))
        assertFalse(isPaired(twoTrackNetwork(otherSystem = "monorail")))
        assertFalse(isPaired(twoTrackNetwork(midShiftY = 200)))
        assertFalse(isPaired(twoTrackNetwork(nullMidpoint = true)))

        // Purchase parsing edge cases: leading colon, highSpeed flag on Japan vs Taiwan, missing line skipped.
        val base = twoTrackNetwork()
        val leadingColonJp = base.copy(
            country = "JP",
            purchases = listOf(
                DegradedSignalPurchase(listOf(1), 99, "ignored:missing-line"),
                DegradedSignalPurchase(listOf(1), 2, ":tohoku-shinkansen:main"),
            ),
            lines = listOf(DegradedSignalServiceLine(2, 320, false)),
        )
        val jpShinkansen = checkNotNull(DegradedSignalSingleTrackAdvisor.make(leadingColonJp, Target.Edge(1), en))
        assertEquals(30L, jpShinkansen.sightKmh)
        assertEquals(320L, jpShinkansen.current.speedKmh)

        val twHighSpeed = leadingColonJp.copy(
            country = "TW",
            lines = listOf(DegradedSignalServiceLine(2, 300, true)),
        )
        assertEquals(25L, checkNotNull(DegradedSignalSingleTrackAdvisor.make(twHighSpeed, Target.Edge(1), en)).sightKmh)

        // Station and Network selection skip guideways and prioritize closed/closing edges.
        val guidewayAndRail = DegradedSignalNetwork(
            nodes = listOf(
                DegradedSignalNode(1, DegradedSignalPoint(0, 0), listOf(1, 2, 3)),
                DegradedSignalNode(2, DegradedSignalPoint(64_000, 0), listOf(1, 2, 3)),
            ),
            edges = listOf(
                DegradedSignalTrack(1, 1, 2, 64_000, system = "cableway", midpoint = DegradedSignalPoint(32_000, 0)),
                DegradedSignalTrack(2, 1, 2, 64_000, midpoint = DegradedSignalPoint(32_000, 0)),
                DegradedSignalTrack(3, 1, 2, 64_000, midpoint = DegradedSignalPoint(32_000, 0)),
            ),
            closedEdges = listOf(1),
            closingEdges = listOf(3),
            platforms = mapOf(10L to listOf(1, 2, 3)),
            country = "TW",
        )
        assertEquals(3L, checkNotNull(DegradedSignalSingleTrackAdvisor.make(guidewayAndRail, Target.Station(10L), en)).edge)
        assertEquals(3L, checkNotNull(DegradedSignalSingleTrackAdvisor.make(guidewayAndRail, Target.Network, en)).edge)
        assertNull(
            DegradedSignalSingleTrackAdvisor.make(
                guidewayAndRail.copy(edges = guidewayAndRail.edges.take(1)),
                Target.Network,
                en,
            ),
        )

        // `advisory` catches DegradedSignalSingleTrackError (e.g. negative length) and returns null instead of throwing.
        val invalidLength = base.copy(edges = listOf(base.edges.first().copy(lengthUnits = -640)))
        assertNull(DegradedSignalSingleTrackAdvisor.advisory(invalidLength, Target.Edge(1), en))
    }
}
