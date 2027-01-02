package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.GameLauncherEngine.Claim
import io.github.a91453.railwaygame.GameLauncherEngine.CloudSaveMark
import io.github.a91453.railwaygame.GameLauncherEngine.CloudSaves
import io.github.a91453.railwaygame.GameLauncherEngine.GameLauncher
import io.github.a91453.railwaygame.GameLauncherEngine.Ground
import io.github.a91453.railwaygame.GameLauncherEngine.Issue
import io.github.a91453.railwaygame.GameLauncherEngine.Lesson
import io.github.a91453.railwaygame.GameLauncherEngine.LessonPlay
import io.github.a91453.railwaygame.GameLauncherEngine.Network
import io.github.a91453.railwaygame.GameLauncherEngine.Options
import io.github.a91453.railwaygame.GameLauncherEngine.Place
import io.github.a91453.railwaygame.GameLauncherEngine.Preferences
import io.github.a91453.railwaygame.GameLauncherEngine.RealWorldData
import io.github.a91453.railwaygame.GameLauncherEngine.Reason
import io.github.a91453.railwaygame.GameLauncherEngine.StatusMessage
import io.github.a91453.railwaygame.GameLauncherEngine.WorldPlan
import io.github.a91453.railwaygame.MapPackDownloadsEngine.MapPackStatus
import io.github.a91453.railwaygame.MapPackDownloadsEngine.OverseasMap
import io.github.a91453.railwaygame.SaveLibraryEngine.Kind
import io.github.a91453.railwaygame.SaveLibraryEngine.SaveLibrary
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.security.MessageDigest

class GameLauncherEngineTest {
    @get:Rule val folder = TemporaryFolder()
    private var time = 1_700_000_000.0
    private val lessons = GameLauncherEngine.allLessons
    private fun launcher() = GameLauncher(SaveLibrary(folder.newFolder()), DisplayLanguage.ENGLISH, { time })
    /** What Swift's lessons without trains begin with. */
    private val lessonBalances = mapOf("lesson.1" to 900_000_000L)
    private fun world(balance: Long = 900_000_000L) = GameWorldEngine.GameWorld(
        bounds = CatalogWorldBounds(1_048_576L, 1_048_576L),
        economy = GameEconomy(Money(balance)),
        clock = GameClock(now = GameTime.ZERO, speed = GameSpeed.PAUSED),
    )

    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes)
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

    @Test fun swiftSourceLocks() {
        val bytes = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/GameLauncher.swift").readBytes()
        val bare = bytes.decodeToString().replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        // iOS's decision 2322 made the launcher keep the railway passport too; Android's is kept by
        // PassportDesk (decision 2323). Since decision 2552 both take a map as its game begins,
        // since decision 2560 a loading stopped ends only itself, and since decision 2599 whole-
        // Taiwan and overseas starts pass their mode-shift cap explicitly.
        val locks = listOf(
            "4d529a19a9953ab515fd4bf7e522674f3d6a0cfef669303116a141f5dd0cac21" to "ff9aad1aa5854f0878956bf3095a0632f60cbadec841ec4ced852c9a5613683e",
        )
        val lock = sha(bytes) to sha(bare.encodeToByteArray())
        assertTrue("GameLauncher.swift changed: $lock", lock in locks)
    }

    @Test fun launcherConstantsFollowSwift() = with(GameLauncherEngine) {
        assertEquals(900L, autosaveInterval)
        assertEquals(250L, meterIntervalMillis)
        assertEquals(300L, loadingScreenDelayMillis)
        assertEquals("launcher-preferences.data", preferencesFileName)
        assertEquals(67_108_864, maximumSaveBytes)
        assertEquals(setOf("fukuoka", "kansai"), highStartCostRealLineRegions)
        assertEquals(370L, wholeTaiwanModeShiftCap)
        for (city in OverseasMap.entries) assertEquals(ModeShift.NATIONAL_SHARE, overseasModeShiftCap(city))
    }

    @Test fun launcherStaysInOneObjectWithAnInjectedClock() {
        val code = StringsAndWiringTestSources.source("GameLauncherEngine.kt")
            .replace(Regex("""(?s)/\*.*?\*/|//[^\n]*"""), "")
        val outer = code.lineSequence().filter {
            it.isNotBlank() && !it.first().isWhitespace() && !it.startsWith("package ") && !it.startsWith("import ")
        }.toList()
        assertEquals(listOf("internal object GameLauncherEngine {", "}"), outer)
        val forbidden = Regex(
            """\b(android|androidx|java\.time|kotlin\.time|System|Clock|Date|Calendar|Locale|TimeZone|Random|SecureRandom|UUID|ThreadLocalRandom|SimpleDateFormat|DateFormat|NumberFormat)\b""" +
                """|\.(random|shuffled|shuffle|randomOrNull|format)\s*\("""
        )
        assertEquals(emptyList<String>(), forbidden.findAll(code).map { it.value }.toList())
    }

    // Swift 6.4.4, @testable import GamePresentation. Missing seconds use -1.
    // Write UTF-8 with LF between records only. Swift reads each mask from a fresh preferences write.
    @Test fun swiftGoldenSweep() {
        val lines = mutableListOf<String>()
        fun sample(t: String) {
            lines.add((GameLauncherEngine.secondOfDay(t) ?: -1).toString())
        }
        for (h in 0..25) for (m in 0..61) sample(h.toString().padStart(2, '0') + ":" + m.toString().padStart(2, '0'))
        listOf("+1:02", "-0:+3", "-1:01", "00:-0", "00: 1", "1:02", "12:1", "00:00:", ":", "１２:００", "٠٠:١٢", "").forEach(::sample)
        for (language in DisplayLanguage.entries) {
            val g = GameLauncher(SaveLibrary(folder.newFolder()), language, { time }, edition = "current")
            lines += listOf(g.realWorldLoadingHint, g.firstMapConfirmationMessage(), g.firstMapConfirmationConfirmLabel("taiwan"),
                g.firstMapConfirmationCancelLabel(), g.lookingIsNotSaved())
            g.continueGame()
            lines += requireNotNull(g.message).text
            lines += "${g.isFirstLaunch}|${g.showsWhatsNew}|${g.showsFirstGameCard}|${g.passedEveryLesson}|${g.lessonStarTotal}"
            g.dismissFirstGameCard()
            lines += g.showsFirstGameCard.toString()
            for (s in listOf("", "a,b,a", ",=a,=b=,a==1,c=x,b=3,b=4", "fukuoka=-22,taiwan=+3,foo=1=2,==",
                "=0,abc=9223372036854775808,x=-9223372036854775808", "a=０,b=3 , c, ,e=2")) {
                g.setAirMapsForScreenshot(s)
                val p = g.preferences
                lines += p.airRoutesOpened.orEmpty().joinToString(",") + "|" +
                    p.airRouteBest.orEmpty().map { "${it.key}=${it.value}" }.sorted().joinToString(",")
            }
        }
        for (language in DisplayLanguage.entries) {
            val library = SaveLibrary(folder.newFolder())
            for (mask in 0..127) {
                fun bit(value: Int) = mask and value != 0
                val p = Preferences(
                    hasLaunched = bit(1), airMapsChosen = bit(2),
                    airRoutesOpened = if (bit(4)) listOf("kansai", "taiwan") else listOf("hongKong"),
                    firstGameCardDismissed = bit(8), tutorialCompleted = bit(16),
                    lessonStars = lessons.associate { it.id to (mask + it.number) % 4 },
                    lessonPlays = lessons.take(2).associate {
                        it.id to LessonPlay(mask.toLong() * it.number, mask.toLong().takeIf { bit(32) }, starts = mask % 4L)
                    },
                )
                val g = GameLauncher(library, language, { time }, p)
                g.isDemoMode = bit(64)
                val open = lessons.joinToString("") { if (g.isOpen(it)) "1" else "0" }
                lines += "${g.isFirstLaunch}|${g.showsFirstGameCard}|$open|${g.lessonStarTotal}|${g.preferences.airRoutesOpened.orEmpty().joinToString(",")}"
                lines += g.lessonReport().orEmpty()
            }
        }
        assertEquals(2434, lines.size)
        assertEquals("af2490922033960b48eedff594bfe4aea22739cef57f78655466cbe313f60c68",
            sha(lines.joinToString("\n").encodeToByteArray()))
    }

    private val anchor = requireNotNull(GeoAnchor.create(250_330_000, 1_215_654_000))
    private fun outcomeWorld(lesson: Lesson, outcome: GameGoalScenarioOutcome?, balance: Long = 900_000_000L) = world(balance).also {
        val scenario = GameGoalScenario(lesson.id, listOf(GameGoal.DailyRiders(1)), 1, 2, 3)
        it.scenario = GameGoalScenarioState(scenario, 0, outcome = outcome)
    }
    private fun say(message: StatusMessage?) = message?.let { (if (it.success) "+" else "-") + it.text }.orEmpty()
    private fun bit(value: Boolean) = if (value) "1" else "0"

    /** The random numbers the Swift generators draw. */
    private class Draw(var state: UInt) {
        fun next(count: Int): Int {
            state = state * 1_103_515_245u + 12_345u
            return ((state shr 16) and 0x7fffu).toInt() % count
        }
    }

    /** One seed of the save trace: the same operations as Swift's launcher was given, one line a step. */
    private inner class SaveTrace(val seed: Int) {
        val draw = Draw(seed.toUInt() * 7919u + 17u)
        val dir = folder.newFolder().resolve("Saves").also { it.mkdirs() }
        val hidden = dir.resolveSibling("hidden")
        val startable = lessons.filter { it.id in lessonBalances }
        val g = GameLauncher(
            SaveLibrary(dir, clock = { time }), DisplayLanguage.entries[seed % DisplayLanguage.entries.size], { time },
        ).also { it.makeLesson = { lesson -> outcomeWorld(lesson, null, lessonBalances.getValue(lesson.id)) } }
        val lines = mutableListOf<String>()
        val labels = mutableMapOf<String, String>()
        var balance = 1_000L
        var blocked = false

        fun normal(text: String) = Regex("save-[\\d-]+ \\d+(-\\d+)?|\\b\\d\\d:\\d\\d\\b").replace(text) {
            if (it.value.startsWith("save-")) labels.getOrPut(it.value) { "S${labels.size + 1}" } else "HH:MM"
        }
        fun world() = world(++balance).also { it.clock = GameClock(speed = GameSpeed.NORMAL) }
        fun write(op: String) {
            val s = g.session
            val p = g.preferences
            val entries = g.entries.joinToString(",") {
                listOf(it.id, if (it.kind == Kind.AUTOSAVE) "a" else "m", it.summary?.balance ?: "-", it.name.orEmpty(), it.earlierVersions,
                    it.problem?.toString()?.replaceFirstChar(Char::lowercaseChar).orEmpty(), it.row.orEmpty()).joinToString(":")
            }
            lines += normal(listOf(
                op, s?.world?.economy?.balance?.amount ?: "-", s?.lesson?.id.orEmpty(), bit(s?.news?.isDemo == true), g.gameRow.orEmpty(),
                say(g.message), say(s?.message), g.unsavedLeaving.orEmpty(),
                bit(g.isKeepingGame) + bit(g.isReturningToStart) + bit(g.isLoadingSave) + bit(g.isLookingAtSharedNetwork) +
                    bit(g.isReadingReceivedNetwork) + bit(g.showsFirstGameCard),
                g.gameBeforeLesson?.id.orEmpty(), g.autosave?.id.orEmpty(), "${g.olderAutosaves.size}/${g.otherSaves.size}", entries,
                s?.christmas.orEmpty().sorted().joinToString(" "),
                p.christmasLiveries.map { "${it.key}=${it.value.joinToString(" ")}" }.sorted().joinToString(","),
                p.lessonPlays.map { "${it.key}=${it.value.starts}" }.sorted().joinToString(","), p.firstLineGuide.orEmpty(),
            ).joinToString("|"))
        }
        fun act(step: Int, second: Boolean = false): String {
            val drawn = draw.next(34)
            val pick = draw.next(1000)
            val op = if (blocked && !second && pick % 3 == 0) 31 else drawn
            // Each of these is a step of its own: with another it is a race.
            if (second && (op == 9 || op == 30 || op == 31 || op in 24..25 && pick % 2 == 1)) return "-"
            val entry = g.entries.getOrNull(pick % maxOf(1, g.entries.size))
            val s = g.session
            when (op) {
                0, 1, 2 -> {
                    val bytes = SaveLibraryEngine.encode(world(), atEpochSeconds = time)
                    g.importSave { bytes }
                    return "import"
                }
                3, 4 -> g.saveCurrentGame().also { return "save" }
                5, 6 -> g.saveCurrentGame(name = "n$step").also { return "name" }
                7 -> g.autosaveInBackground().also { return "auto" }
                8 -> g.autosaveSlotInBackground().also { return "slot" }
                10 -> return "now${g.autosaveCurrentGame()}"
                11, 12 -> g.continueGame().also { return "continue" }
                13, 14, 15 -> {
                    entry?.let { g.load(it) }
                    return "load"
                }
                16 -> {
                    if (entry == null) return "version0"
                    var old = emptyList<SaveLibraryEngine.Entry>()
                    g.earlierVersions(entry) { old = it }
                    g.saves.run()
                    while (g.saves.deliver()) { /* until none is left */ }
                    if (old.isNotEmpty()) g.load(old[pick % old.size])
                    return "version${old.size}"
                }
                17 -> g.returnToStart().also { return "start" }
                18, 19 -> g.returnToStartInBackground().also { return "leave" }
                20, 21 -> return "lesson${g.startLesson(startable[pick % startable.size])}"
                22, 23 -> return "back${g.returnToGameBeforeLesson()}"
                24, 25 -> {
                    val sent = world()
                    val opened = pick % 5 != 1
                    if (opened) sent.accounts = sent.accounts.copy(mode = EconomyMode.MANAGEMENT, openedAt = GameTime.ZERO)
                    // SharedNetwork.newGameWorld() finds no books to start again in a world that never opened them.
                    fun newGame() = if (opened) sent.also { it.economy = GameEconomy(Money(900_000_000)) }
                        else throw SaveLibraryEngine.SaveLibraryException(SaveLibraryEngine.SaveError.Damaged)
                    g.play(Network(sent, SaveLibraryEngine.NewsLogData(), "co$step"), if (pick % 2 == 0) null else ::newGame)
                    return "play${pick % 2}"
                }
                26 -> {
                    entry?.let(g::delete)
                    return "delete"
                }
                27 -> {
                    entry?.let { g.rename(it, if (pick % 3 == 0) "" else " r$step ") }
                    return "rename"
                }
                28, 29 -> {
                    if (s == null || s.lesson != null) return "speed-"
                    s.world.clock = s.world.clock.setSpeed(if (s.world.clock.speed == GameSpeed.NORMAL) GameSpeed.FAST else GameSpeed.NORMAL)
                    return "speed"
                }
                9, 30 -> {
                    val newest = if (!blocked && g.autosaveCurrentGame()) g.autosave else null
                    if (newest == null) return "damage-"
                    val file = dir.resolve(newest.id)
                    file.writeText(file.readText().replace("\"stations\":[]", "\"stations\":false"))
                    if (pick % 3 == 0) g.load(newest) else g.continueGame()
                    return "damage"
                }
                31 -> {
                    if (blocked) {
                        assertTrue(dir.delete() && hidden.renameTo(dir))
                    } else {
                        assertTrue(dir.renameTo(hidden))
                        dir.writeText("x")
                    }
                    blocked = !blocked
                    return "block$blocked"
                }
                32 -> {
                    if (s == null) return "paint-"
                    s.christmas = (0 until pick % 3).map { it * 7L + pick % 5 }.toSet()
                    g.keepChoice(s, GameLauncher.Choice.CHRISTMAS)
                    return "paint"
                }
                else -> g.chooseFirstLineGuide(if (pick % 2 == 0) "tutorial" else "selfGuided").also { return "guide" }
            }
        }
        fun run(): List<String> {
            write("begin")
            for (step in 0 until 48) {
                time += 1
                val answer = draw.next(4)
                if (g.unsavedLeaving != null && answer < 3) {
                    when (answer) {
                        0 -> g.keepPlayingUnsaved()
                        1 -> g.leaveWithoutSaving()
                        else -> g.tryLeavingAgain()
                    }
                    g.drain()
                    write("answer$answer")
                    continue
                }
                var name = act(step)
                if (draw.next(3) == 0 && name != "play1") name += "+" + act(step, second = true)
                g.drain()
                if (draw.next(12) == 0) {
                    g.refresh()
                    name += "+refresh"
                }
                write(name)
            }
            return lines
        }
    }

    /** Swift 6.4.4, an unmodified GameLauncher given these operations a second apart, seed by seed. */
    @Test fun swiftSaveTrace() = assertGolden((1..8).flatMap { SaveTrace(it).run() }, 392, "fefeb849f73adf391db7ceba2a668a425d4e4454acc2b7c8898d7c1c2a9b1cf3")

    private fun manifest(north: Double, south: Double, west: Double, east: Double) =
        """{"id":"x","extent":{"north":$north,"south":$south,"west":$west,"east":$east},"files":{}}""".encodeToByteArray()

    /** Swift 6.4.4: the constants, the overseas maps' states and messages, then the lessons' clock. */
    @Test fun swiftMapAndLessonTrace() {
        val log = mutableListOf(GameLauncherEngine.tutorialSteps.joinToString(" "))
        for (lesson in lessons) log += "${lesson.id} ${lesson.number} ${lesson.guide.joinToString(" ")}"
        log += with(GameLauncherEngine) {
            "${wholeTaiwanAnchor.latitude} ${wholeTaiwanAnchor.longitude} ${wholeTaiwanBounds.width} ${wholeTaiwanBounds.height} $maximumSaveBytes"
        }
        for (city in OverseasMap.entries)
            log += "${city.rawValue} " + (-1..16).joinToString(" ") { GameLauncherEngine.partFolder(city, it) ?: "-" }
        for (language in DisplayLanguage.entries) for (count in listOf(1, 2, 11)) log += CloudSaves.keptTwiceText(count, language)
        val here = manifest(34.72, 34.62, 135.44, 135.56)
        val wider = manifest(35.8, 34.15, 135.0, 136.46)
        val layout = requireNotNull(OverseasMapsEngine.Layout.fromManifest(here))
        log += "${layout.anchor.latitude} ${layout.anchor.longitude} ${layout.bounds.width} ${layout.bounds.height}"
        for (language in DisplayLanguage.entries) for (state in 0..4) for (carried in 0..1) for (moment in 0..2) for (atOnce in 0..1)
            for (later in 1..3) {
                if ((language.ordinal + state + carried + moment + atOnce + later) % 3 == 0)
                    log += mapTrace(language, state, carried == 1, moment, atOnce == 1, later, here, wider, layout)
            }
        log += lessonBalances.keys.joinToString(" ")
        val draw = Draw(77u)
        for (language in DisplayLanguage.entries) log += lessonTrace(language, draw)
        assertGolden(log, 3106, "056e96c76bc462215b41ce09f3dc64b2718a7e5d5621d971e4bb89bae4019f74")
    }

    private fun mapTrace(
        language: DisplayLanguage, state: Int, carried: Boolean, moment: Int, atOnce: Boolean, later: Int,
        here: ByteArray, wider: ByteArray, layout: OverseasMapsEngine.Layout,
    ): List<String> {
        val log = mutableListOf<String>()
        val city = if ((state + moment) % 2 == 0) OverseasMap.KANSAI else OverseasMap.FUKUOKA
        fun data(state: Int): RealWorldData {
            fun place(bytes: ByteArray) = requireNotNull(Place.fromManifest(city, bytes))
            fun ground(bytes: ByteArray) = Ground(place(bytes),
                { OverseasMapsEngine.MapPack.extent(bytes).holds(it.latitude / 10_000_000.0, it.longitude / 10_000_000.0) })
            return when (state) {
                1 -> RealWorldData(awaited = listOf(place(here)))
                2 -> RealWorldData(unreadable = listOf(place(here)))
                3 -> RealWorldData(overseas = listOf(ground(here)))
                4 -> RealWorldData(overseas = listOf(ground(wider)))
                else -> RealWorldData()
            }
        }
        val store = MapPackDownloadsEngine.Store()
        var asks = 0
        store.note(city, MapPackStatus.NotAsked)
        store.setAsker { asks++ }
        val g = GameLauncher(SaveLibrary(folder.newFolder()), language, { time }, downloads = store)
        g.carriedManifest = { if (carried) listOfNotNull(Place.fromManifest(city, here)) else emptyList() }
        g.readsSavesAtOnce = atOnce
        val world = GameWorldEngine.GameWorld(layout.bounds, GameEconomy(Money(777)), geoAnchor = layout.anchor)
        fun write(op: String) {
            log += listOf(
                op, g.unplayable(world)?.let { "${it.city.rawValue} ${reasonNames.getValue(it.reason)}" }.orEmpty(),
                g.awaitedCity(SaveLibraryEngine.SavedMap.fromWorld(world))?.rawValue.orEmpty(),
                g.outdatedCity(SaveLibraryEngine.SavedMap.fromWorld(world))?.rawValue.orEmpty(), g.paywallMapID(world).orEmpty(),
                bit(g.holdsUnplayableGame), bit(g.session != null), g.session?.city?.rawValue.orEmpty(), say(g.message), say(g.session?.message),
                g.entries.size, asks, bit(g.isLoadingRealWorldData),
            ).joinToString("|")
        }
        write("${language.ordinal}$state${if (carried) 1 else 0}$moment${if (atOnce) 1 else 0}$later")
        if (moment > 0) g.loadRealWorldData { data(state) }
        if (moment == 2) g.drain()
        write("read")
        val bytes = SaveLibraryEngine.encode(world, atEpochSeconds = 1_700_000_000.0)
        g.importSave { bytes }
        if (moment == 1 && atOnce) {
            write("opened")
            g.saveCurrentGame(1_700_000_100.0)
        }
        // The data comes in before the save is read, as it did for Swift.
        do g.background.run() while (g.background.deliver())
        g.drain()
        write("import")
        write("auto ${g.autosaveCurrentGame(1_700_000_200.0)}")
        g.saveCurrentGame(1_700_000_300.0)
        g.drain()
        write("save")
        if (state < 3) write("new ${g.startOverseasMap(city, NoBuilder)}")
        for (status in listOf(MapPackStatus.Downloading, MapPackStatus.Failed("x"), MapPackStatus.Downloading)) {
            store.note(city, status)
            g.refreshMapPackMessage()
            write("status")
            if (status == MapPackStatus.Downloading) {
                store.noteProgress(city, 0.42)
                g.refreshMapPackMessage()
                write("progress")
            }
        }
        store.note(city, MapPackStatus.Downloaded)
        g.reloadRealWorldData { data(later) }
        g.drain()
        write("reload")
        g.reloadRealWorldData { data(3) }
        g.drain()
        write("again")
        g.continueGame(1_700_000_400.0)
        g.drain()
        write("continue")
        g.returnToStart()
        write("start")
        return log
    }

    /** Refuses to build: no world is made where no ground is read. */
    private object NoBuilder : GameLauncherEngine.WorldBuilder {
        private fun no(): Nothing = error("No world is built here")
        override fun ridersStep(anchor: GeoAnchor, data: RealWorldData) = no()
        override fun land(anchor: GeoAnchor, population: Any, places: Any?, water: Any?) = no()
        override fun cover(anchor: GeoAnchor, cells: List<CityLandCell>, coverage: Any) = no()
        override fun water(anchor: GeoAnchor, grid: Any) = no()
        override fun steep(anchor: GeoAnchor, grid: Any) = no()
        override fun setLandLocations(world: GameWorldEngine.GameWorld, anchor: GeoAnchor, prices: Any) = no()
        override fun applyOptions(world: GameWorldEngine.GameWorld, options: Options, anchor: GeoAnchor?, placeNames: Any?, modeShiftCap: Long?) = no()
        override fun layOut(plan: WorldPlan, data: RealWorldData) = no()
        override fun mapGround(world: GameWorldEngine.GameWorld, heights: Any) = no()
        override fun starterLoan(world: GameWorldEngine.GameWorld, plan: WorldPlan, demo: Boolean) = no()
    }

    private fun lessonTrace(language: DisplayLanguage, draw: Draw): List<String> {
        val log = mutableListOf<String>()
        time = 1_700_000_000.0
        val g = GameLauncher(SaveLibrary(folder.newFolder()), language, { time })
        val startable = lessons.filter { it.id in lessonBalances }
        g.makeLesson = { outcomeWorld(it, null) }
        // The session tells of a step only when it is another than the one it told of last.
        g.startGuide = { s, _ ->
            val first = requireNotNull(s.lesson).guide.first()
            if (s.tutorialStepToResume != first) g.tutorialStepChanged(first)
        }
        for (step in 0 until 140) {
            time += draw.next(2000) / 10.0
            val op = draw.next(12)
            val pick = draw.next(1000)
            val lesson = lessons[pick % 4]
            val name = when (op) {
                0, 1 -> "active".also { g.setActive(!g.isActive) }
                2, 3, 4 -> "lesson ${g.startLesson(startable[pick % startable.size])}"
                5, 6 -> "step".also {
                    if (g.session != null) g.tutorialStepChanged(if (pick % 7 == 0) null else lesson.guide[pick % lesson.guide.size])
                }
                7, 8, 9 -> "result".also {
                    g.recordLessonResult(outcomeWorld(lesson, when (pick % 5) {
                        0 -> GameGoalScenarioOutcome.Failed(3, GameGoalScenarioFailure.DEADLINE)
                        1 -> null
                        else -> GameGoalScenarioOutcome.Completed(3, GameGoalScenarioRating.entries[pick % 3])
                    }))
                }
                10 -> "start".also { g.returnToStart() }
                else -> "guide".also { g.chooseFirstLineGuide(if (pick % 2 == 0) "tutorial" else "selfGuided") }
            }
            g.drain()
            val p = g.preferences
            log += listOf(
                "$step $name", g.session?.lesson?.id.orEmpty(), g.lessonReport().orEmpty(),
                lessons.joinToString("") { "${g.stars(it)}${bit(g.isOpen(it))}" }, g.lessonStarTotal, bit(p.tutorialCompleted),
                p.tutorialStepToResume.orEmpty(), p.firstLineGuide.orEmpty(),
                p.lessonPlays.map { "${it.key}=${it.value.seconds},${it.value.passedAfter ?: -1},${it.value.step.orEmpty()},${it.value.starts}" }
                    .sorted().joinToString(" "),
            ).joinToString("|")
        }
        return log
    }

    private val reasonNames = mapOf(Reason.NOT_READ to "notRead", Reason.NOT_DOWNLOADED to "notDownloaded",
        Reason.UNREADABLE to "unreadable", Reason.OUTDATED to "outdated")
    private fun assertGolden(lines: List<String>, count: Int, golden: String) {
        assertEquals(count, lines.size)
        assertEquals(golden, sha(lines.joinToString("\n").encodeToByteArray()))
    }

    @Test fun migrationIsOrderedAndScreenshotIsTransient() {
        val writes = mutableListOf<Preferences>()
        val g = GameLauncher(SaveLibrary(folder.newFolder()), DisplayLanguage.ENGLISH, { time },
            Preferences(hasLaunched = true, airRoutesOpened = listOf("kansai")), "today", persist = { writes.add(it) })
        assertEquals(listOf("taiwan", "kansai"), writes.single().airRoutesOpened)
        assertTrue(g.showsWhatsNew)
        g.dismissWhatsNew()
        g.dismissWhatsNew()
        g.rememberAirRoutes(listOf("kansai", "hongKong", "hongKong"))
        g.rememberAirRoutes(listOf("hongKong"))
        assertEquals(listOf("taiwan", "kansai", "hongKong"), g.starterEvidence().opened)
        g.setAirMapsForScreenshot("foo=100")
        assertEquals(3, writes.size)
        assertEquals(listOf("taiwan", "kansai", "hongKong"), writes.last().airRoutesOpened)
    }

    @Test fun freePlayFundsRequirePreviouslyOpenedAccounts() {
        val w = world()
        assertFalse(GameLauncherEngine.withFreePlayFunds(w).economy.unlimitedFunds)
        w.accounts = w.accounts.copy(openedAt = GameTime.ZERO)
        assertTrue(GameLauncherEngine.withFreePlayFunds(w).economy.unlimitedFunds)
        assertFalse(w.economy.unlimitedFunds)
        w.accounts = w.accounts.copy(mode = EconomyMode.MANAGEMENT)
        assertFalse(GameLauncherEngine.withFreePlayFunds(w).economy.unlimitedFunds)
    }

    /** Decision 2257: money rules easier than standard count no feats, as unlimited funds do not. */
    @Test fun easierMoneyRulesCountNoFeats() {
        fun counts(rules: WorldRuleModifiers) = !GameLauncherEngine.moneyRulesCountNoFeats(world().apply { ruleModifiers = rules })
        assertTrue(counts(WorldRuleModifiers.STANDARD))
        assertTrue(counts(WorldRuleModifiers(misbuildRefundWindowSeconds = 60L)))
        assertTrue(counts(WorldRuleModifiers(revenueMultiplierPermille = 500L, constructionCostMultiplierPermille = 2_000L)))
        assertFalse(counts(WorldRuleModifiers(noCosts = true)))
        assertFalse(counts(WorldRuleModifiers(revenueMultiplierPermille = 1_250L)))
        assertFalse(counts(WorldRuleModifiers(constructionCostMultiplierPermille = 750L)))
        assertFalse(counts(WorldRuleModifiers(maintenanceCostMultiplierPermille = 750L)))
        assertTrue(GameLauncherEngine.moneyRulesCountNoFeats(world().apply { economy = economy.copy(unlimitedFunds = true) }))
    }

    @Test fun optionalGridsAndLateLandCoverFollowSwiftIssueSnapshot() {
        val missing = OverseasMap.FUKUOKA
        val bad = OverseasMap.KANSAI
        val read = mutableListOf<String>()
        val data = RealWorldData.load(setOf(bad, missing), { name, _ ->
            read.add(name)
            if (name in setOf("taiwan_places.json", "taiwan_road_levels.dat", "taiwan_landcover.dat")) error(name)
            name
        }, { _, _ -> }, { null to listOf(Issue("MapPacks/${missing.packFolder}", "gone"), Issue("rail", "bad")) },
            { it == bad }, { error("corrupt") }, { city, _ -> Place(city) { false } })
        assertEquals(listOf("taiwan_places.json", "MapPacks/${bad.packFolder}/pack.json", "rail"), data.issues.map(Issue::file))
        assertEquals("bad", data.issues.last().reason)
        assertFalse("taiwan_no_build.json" in read)
        assertEquals("taiwan_landcover.dat", read.last())
        assertEquals(bad, data.unreadable.single().city)
        assertEquals(missing, data.awaited.single().city)
    }

    @Test fun loadingScreenComesLateAndACancelledReadOpensNothing() {
        val g = launcher()
        val bytes = SaveLibraryEngine.encode(world(), atEpochSeconds = time)
        assertTrue(g.importSave { bytes })
        assertFalse(g.importSave { bytes })
        g.tick(time + 0.299)
        assertNull(g.realWorldLoading)
        g.tick(time + 0.301)
        assertEquals(listOf(GameLauncherEngine.Step.READING_SAVE, GameLauncherEngine.Step.READING_ROADS), g.realWorldLoading!!.steps)
        g.cancelLoading()
        assertFalse(g.isLoadingSave)
        g.drain()
        assertNull(g.session)
        assertTrue(g.importSave { bytes })
        g.begin(world(1234), false)
        g.drain()
        assertEquals(Money(1234), g.session!!.world.economy.balance)
        g.importSave { bytes.copyOf(bytes.size - 1) }
        g.drain()
        assertFalse(g.message!!.success)
        g.importSave { error("gone") }
        assertEquals(SaveLibraryEngine.SaveError.FileSystem.playerMessage(DisplayLanguage.ENGLISH), g.message!!.text)
    }

    private fun saved(balance: Long) = SaveLibraryEngine.encode(world(balance), atEpochSeconds = time)

    /** What a round of the saves' queue is told of a game being open, asked whenever it is called. */
    private fun gameOpen(g: GameLauncher): () -> Boolean {
        lateinit var asked: () -> Boolean
        g.cloudSync = { request ->
            asked = request.gameOpen
            null
        }
        g.syncSaves()
        g.drain()
        g.cloudSync = null
        return asked
    }

    /** Decision 2560: a loading ends only its own hold on the saves, once or twice. */
    @Test fun aLoadingReleasesOnlyItsOwnHold() {
        val flag = GameLauncherEngine.GameOpenFlag()
        val (old, new) = List(2) { GameLauncherEngine.LoadingRun(GameLauncherEngine.RealWorldLoading(null, emptyList())) }
        flag.beginLoading(old)
        flag.beginLoading(new)
        flag.endLoading(old)
        flag.endLoading(old)
        assertTrue(flag.value)
        flag.endLoading(new)
        assertFalse(flag.value)
        flag.endLoading(new)
        flag.beginLoading(old)
        assertTrue(flag.value)
        flag.endLoading(old)
        flag.isOpen = true
        assertTrue(flag.value)
    }

    @Test fun aSaveStoppedDoesNotEndTheNextOnesLoading() {
        val g = launcher()
        val isOpen = gameOpen(g)
        assertTrue(g.importSave { saved(1_000) })
        assertTrue(isOpen())
        g.tick(time + 0.301)
        // Read, and not yet handed back.
        g.saves.run()
        g.cancelLoading()
        assertFalse(g.isLoadingSave)
        assertFalse("let go at once, not when the read comes back", isOpen())

        time += 1
        assertTrue(g.importSave { saved(2_000) })
        assertTrue(g.saves.deliver())
        assertTrue("the next is still loading", g.isLoadingSave)
        assertTrue(isOpen())
        assertFalse(g.importSave { saved(3_000) })
        g.tick(time + 0.301)
        assertNotNull("and has a screen of its own", g.realWorldLoading)
        g.drain()
        assertFalse(g.isLoadingSave)
        assertNull(g.realWorldLoading)
        assertEquals(Money(2_000), g.session!!.world.economy.balance)
        g.returnToStart()
        assertFalse(isOpen())
    }

    /** The step running is waited for, one still in the queue never begins, nor is a save stopped there read. */
    @Test fun aSaveWaitsForTheStepOfTheLoadingStoppedBeforeIt() {
        val g = launcher()
        val read = mutableListOf<Long>()
        g.roadsReadAhead = { world, _, _, _ -> read.add(world.economy.balance.amount) }
        fun open(balance: Long) {
            assertTrue(g.importSave { saved(balance) })
            g.tick(time + 0.301)
            assertNotNull(g.realWorldLoading)
        }
        open(1_000)
        g.saves.run()
        // Its roads are queued.
        assertTrue(g.saves.deliver())
        g.cancelLoading()
        open(2_000)
        assertEquals("not read before the step has ended", 0, g.saves.waiting)
        g.cancelLoading()
        open(3_000)
        g.drain()
        assertEquals(listOf(3_000L), read)
        assertEquals(Money(3_000), g.session!!.world.economy.balance)
        assertFalse(g.isLoadingSave)
        assertNull(g.realWorldLoading)
    }

    @Test fun aMapStoppedDoesNotReplaceTheNext() {
        val g = launcher()
        val (stopped, next) = Builder() to Builder()
        assertTrue(g.openRealWorldGame(stopped, anchor))
        g.cancelLoading()
        assertTrue(g.openRealWorldGame(next, anchor))
        g.background.run()
        assertTrue(g.background.deliver())
        assertNotNull("the next one's screen is its own", g.realWorldLoading)
        g.drain()
        assertTrue("never begun", stopped.calls.isEmpty())
        assertTrue("layOut" in next.calls)
        assertNotNull(g.session)
        assertNull(g.realWorldLoading)
    }

    /** Going back to an earlier autosave, held at the write before it opens. */
    private fun goingBack(g: GameLauncher, showsEarly: Boolean = true, then: () -> Unit = {}) {
        val earlier = g.library.saveAutosaveSlot(world(1_000), null, time - 60).entry
        g.library.save(world(2_000), null, Kind.AUTOSAVE, time)
        g.refresh()
        assertTrue(g.load(earlier, then = then))
        if (showsEarly) g.tick(time + 0.301)
        g.saves.run()
        assertTrue(g.saves.deliver())
        g.background.run()
        assertTrue(g.background.deliver())
        assertEquals("the write is queued", 1, g.saves.waiting)
    }

    /** No start screen that takes no taps between the read and the game. */
    @Test fun theLoadingScreenStaysUntilTheGameOpens() {
        for (showsEarly in listOf(true, false)) {
            val g = launcher()
            goingBack(g, showsEarly)
            // Slow to write rather than to read: its screen comes up then.
            if (!showsEarly) g.tick(time + 0.301)
            assertTrue(g.realWorldLoading!!.isDone)
            assertNull(g.session)
            assertTrue(g.isLoadingSave)
            g.drain()
            assertNull(g.realWorldLoading)
            assertFalse(g.isLoadingSave)
            assertEquals(Money(1_000), g.session!!.world.economy.balance)
            g.tick(time + 10)
            assertNull("nothing left to put up", g.realWorldLoading)
        }
    }

    @Test fun stoppedDuringTheWriteNoGameOpens() {
        val g = launcher()
        val isOpen = gameOpen(g)
        var ended = 0
        goingBack(g) { ended++ }
        g.cancelLoading()
        assertNull("the screen goes at once", g.realWorldLoading)
        // Until the list says where the autosaves went.
        assertFalse(g.continueGame())
        assertEquals(0, ended)
        g.drain()
        assertNull(g.session)
        assertFalse(g.isLoadingSave)
        assertFalse(isOpen())
        assertEquals(1, ended)
        assertEquals(g.library.entries().map { it.id }, g.entries.map { it.id })
        assertEquals(2, g.entries.count { it.kind == Kind.AUTOSAVE && it.problem == null })
        assertTrue(g.continueGame())
        g.drain()
        assertEquals(Money(2_000), g.session!!.world.economy.balance)
    }

    /** In a game there is no list to wait for: another save opens at once, and the first never does. */
    @Test fun stoppedDuringTheWriteInAGameAnotherOpensAtOnce() {
        val g = launcher()
        assertTrue(g.begin(world(500), true))
        val playing = g.session
        goingBack(g)
        assertTrue(g.realWorldLoading!!.backToGame)
        g.cancelLoading()
        assertFalse(g.isLoadingSave)
        assertTrue(g.importSave { saved(3_000) })
        g.saves.run()
        assertTrue(g.saves.deliver())
        assertSame(playing, g.session)
        assertTrue("the next is still loading", g.isLoadingSave)
        g.drain()
        assertEquals(Money(3_000), g.session!!.world.economy.balance)
        assertFalse(g.isLoadingSave)
    }

    /** An earlier version opens before its autosave is written; a save opened meanwhile is not ended by it. */
    @Test fun aVersionStillBeingWrittenDoesNotEndTheNextLoading() {
        val g = launcher()
        assertTrue(g.begin(world(1_000), true))
        repeat(2) {
            time += 60
            g.session!!.world = world(1_000L + it)
            g.saveCurrentGame()
            g.drain()
        }
        var versions = emptyList<SaveLibraryEngine.Entry>()
        g.earlierVersions(g.entries.first { it.kind == Kind.MANUAL }) { versions = it }
        g.drain()
        var ended = 0
        assertTrue(g.load(versions.first()) { ended++ })
        g.saves.run()
        assertTrue(g.saves.deliver())
        g.background.run()
        assertTrue(g.background.deliver())
        assertEquals(Money(1_000), g.session!!.world.economy.balance)
        assertFalse("the game is open", g.isLoadingSave)
        assertTrue(g.importSave { saved(3_000) })
        while (ended == 0) {
            g.saves.run()
            assertTrue(g.saves.deliver())
        }
        assertTrue(g.isLoadingSave)
        g.drain()
        assertEquals(1, ended)
        assertEquals(Money(3_000), g.session!!.world.economy.balance)
    }

    @Test fun autosaveSlotIsTakenInTurnOnlyInTheForeground() {
        val g = launcher()
        g.setActive(true)
        g.begin(world(), true)
        assertFalse(g.autosaveSlotInBackground())
        g.session!!.world = world(111)
        g.tick(time + 899)
        assertEquals(0, g.saves.waiting)
        g.tick(time + 900)
        g.session!!.world = world(222)
        g.drain()
        val slot = g.library.autosaves().single()
        assertEquals(Money(111), g.library.load(slot).economy.balance)
        assertNotEquals(SaveLibraryEngine.AUTOSAVE_FILE, slot.id)
        time += 901
        g.setActive(false)
        g.drain()
        assertFalse(g.session!!.running)
        assertEquals(Money(222), g.library.load(g.library.newestAutosave()!!).economy.balance)
        g.tick(time + 1000)
        assertEquals(0, g.saves.waiting)
    }

    @Test fun aFailedSlotStillCountsAsTheLastSnapshotInSwift() {
        val g = launcher()
        assertTrue(g.begin(world(), true))
        g.session!!.world = world(111)
        val dir = g.library.directory
        assertTrue(dir.deleteRecursively())
        dir.writeText("blocked")
        assertTrue(g.autosaveSlotInBackground())
        g.drain()
        assertFalse(requireNotNull(g.session!!.message).success)
        assertTrue(dir.delete())
        assertTrue(dir.mkdir())
        assertFalse(g.autosaveSlotInBackground())
        g.session!!.world = world(222)
        assertTrue(g.autosaveSlotInBackground())
        g.drain()
        assertEquals(Money(222), g.library.load(g.library.autosaves().single()).economy.balance)
    }

    @Test fun aDamagedNewestAutosaveFallsBackOnlyForContinue() {
        val g = launcher()
        val slot = g.library.saveAutosaveSlot(world(300), null, time - 1).entry
        val main = g.library.save(world(500), null, Kind.AUTOSAVE, time)
        g.refresh()
        val file = g.library.directory.resolve(main.id)
        file.writeText(file.readText().replace("\"stations\":[]", "\"stations\":false"))
        g.load(main)
        g.drain()
        assertNull(g.session)
        assertTrue(g.continueGame())
        g.drain()
        assertEquals(Money(300), g.session!!.world.economy.balance)
        assertFalse(g.session!!.message!!.success)
        assertEquals(Money(300), g.library.load(slot).economy.balance)
    }

    @Test fun aGameNotWrittenComesBackBeforeAnotherOpens() {
        val g = launcher()
        g.setActive(true)
        g.begin(world(), true)
        val s = g.session
        val dir = g.library.directory
        assertTrue(dir.deleteRecursively())
        dir.writeText("blocked")
        assertTrue(g.returnToStartInBackground())
        assertNull(g.session)
        assertFalse(g.begin(world(1), true))
        assertSame(s, g.session)
        assertTrue(s!!.running)
        assertNotNull(g.unsavedLeaving)
        assertTrue(dir.delete())
        g.tryLeavingAgain()
        g.drain()
        assertNull(g.unsavedLeaving)
        assertNull(g.session)
        assertNotNull(g.autosave)
    }

    @Test fun lookingNeverWritesAndNamesTheSendersCompany() {
        val g = launcher()
        g.receiveNetwork { Network(world(), SaveLibraryEngine.NewsLogData(), null) }
        assertTrue(g.isReadingReceivedNetwork)
        g.drain()
        assertTrue(g.play(requireNotNull(g.receivedNetwork)))
        assertNull(g.receivedNetwork)
        assertNull(g.companyNameToShare("own"))
        g.saveCurrentGame()
        assertEquals(g.lookingIsNotSaved(), g.session!!.message?.text)
        assertTrue(g.autosaveCurrentGame())
        assertFalse(g.autosaveInBackground())
        g.returnToStart()
        assertEquals("own", g.companyNameToShare("own"))
        assertTrue(g.library.entries().isEmpty())
        g.receiveNetwork { throw SaveLibraryEngine.SaveLibraryException(SaveLibraryEngine.SaveError.TooLarge) }
        g.drain()
        assertNull(g.receivedNetwork)
        assertFalse(g.message!!.success)
    }

    @Test fun cloudRoundsMoveTheRowYieldToSavesAndSayWhatWasKeptTwice() {
        val g = launcher()
        g.begin(world(), true)
        val s = g.session!!
        s.christmas = setOf(4, 1)
        g.saveCurrentGame(name = "first")
        g.drain()
        val row = requireNotNull(g.gameRow)
        val entry = g.otherSaves.single()
        assertEquals(listOf(1L, 4L), g.preferences.christmasLiveries[row])
        g.cloudSync = { request ->
            assertTrue(request.keepingDevice && request.gameOpen() && request.yielding())
            GameLauncherEngine.SyncOutcome(movedRows = mapOf(row to "other.json"), keptBoth = listOf("a", "b"))
        }
        assertTrue(g.syncSaves())
        assertFalse(g.syncNow())
        g.autosaveInBackground()
        g.saves.run()
        g.cloudSync = { GameLauncherEngine.SyncOutcome(marks = mapOf(entry.id.removeSuffix(".json") to CloudSaveMark.WAITING), needsUpdate = 1) }
        g.syncSaves()
        g.drain()
        assertEquals(CloudSaveMark.WAITING, g.cloudMark(entry))
        assertEquals(CloudSaves.Waiting(1, 0, 1), g.cloudSaves)
        assertEquals("other.json", g.gameRow)
        assertEquals(mapOf("other.json" to listOf(1L, 4L)), g.preferences.christmasLiveries)
        g.cloudSync = { null }
        g.returnToStart()
        assertEquals(CloudSaves.keptTwiceText(2, DisplayLanguage.ENGLISH), g.message?.text)
        g.drain()
        assertEquals(CloudSaves.CloudOff, g.cloudSaves)
        g.cloudSync = { GameLauncherEngine.SyncOutcome() }
        assertTrue(g.syncNow(5.0))
        g.drain()
        assertEquals(CloudSaves.Synced(5.0), g.cloudSaves)
    }

    @Test fun choicesAndLineErasAreKeptByTheRow() {
        val g = launcher()
        val keys = mutableListOf<String?>()
        g.attachLineEras = { _, key -> keys.add(key) }
        g.begin(world(), true)
        val s = g.session!!
        g.keepChoice(s, GameLauncher.Choice.PAINTS)
        assertNull(g.gameRow)
        s.paints = mapOf(3L to mapOf("body" to "red"))
        g.keepChoice(s, GameLauncher.Choice.PAINTS)
        val row = requireNotNull(g.gameRow)
        g.saveCurrentGame()
        g.returnToStart()
        g.drain()
        g.load(g.otherSaves.single())
        g.drain()
        assertEquals(mapOf(3L to mapOf("body" to "red")), g.session!!.paints)
        assertEquals(listOf(null, "row:$row"), keys)
    }

    @Test fun aStarterClaimEndsInOneOfThreeWays() {
        val g = launcher()
        val region = AppStoreIAPRegion.entries.first()
        var claim: Claim = Claim.StorageUnavailable("full")
        g.paywall = GameLauncherEngine.Paywall({ region }, { false }, setOf(region), { claim }, { "t" }, { "ok" }, "body", "no", status = { "status" })
        g.install(RealWorldData(awaited = listOf(Place(OverseasMap.KANSAI) { false })))
        val builder = Builder()
        g.isExpansion = { true }
        assertFalse(g.startNewGame(builder, anchor))
        assertEquals("full", g.message!!.text)
        assertNull(g.pendingUnlock)
        claim = Claim.Blocked
        assertFalse(g.startNewGame(builder, anchor))
        assertEquals("status", g.message!!.text)
        assertNull(g.pendingUnlock)
        assertNull(g.session)
        assertNull(g.preferences.freeMap)
        claim = Claim.Claimed("taiwan")
        assertTrue(g.startNewGame(builder, anchor))
        assertEquals("taiwan", g.preferences.freeMap)
    }

    /** Decision 2552: the free region is claimed as the game begins, never while its map is built. */
    @Test fun aLoadingStoppedClaimsNothing() {
        val g = launcher()
        val region = AppStoreIAPRegion.entries.first()
        var claims = 0
        var chosen = false
        var unreadable: String? = null
        g.paywall = GameLauncherEngine.Paywall(
            { region }, { false }, setOf(region), { if (chosen) Claim.Blocked else Claim.Claimed("taiwan").also { claims++ } },
            { "t" }, { "ok" }, "body", "no", { unreadable }, { "status" },
        )
        g.isExpansion = { true }
        val builder = Builder()
        assertTrue(g.openRealWorldGame(builder, anchor))
        g.background.run()
        g.cancelLoading()
        g.drain()
        assertNull(g.session)
        assertEquals(0, claims)
        assertNull(g.preferences.freeMap)
        // Not known whether one was chosen: said before anything is built.
        unreadable = "full"
        builder.calls.clear()
        assertFalse(g.openRealWorldGame(builder, anchor))
        assertEquals("full", g.message!!.text)
        assertTrue(builder.calls.isEmpty())
        unreadable = null
        // Closed while it was built: no game, and it is said.
        assertTrue(g.openRealWorldGame(builder, anchor))
        chosen = true
        g.drain()
        assertNull(g.session)
        assertNull(g.pendingUnlock)
        assertEquals("status", g.message!!.text)
        assertNull(g.preferences.freeMap)
        chosen = false
        assertTrue(g.openRealWorldGame(builder, anchor))
        g.drain()
        assertNotNull(g.session)
        assertEquals(1, claims)
        assertEquals("taiwan", g.preferences.freeMap)
    }

    @Test fun aMapNotOpenYetIsNotAskedFor() {
        val store = MapPackDownloadsEngine.Store()
        val asked = mutableListOf<OverseasMap>()
        store.setAsker(asked::add)
        val g = GameLauncher(SaveLibrary(folder.newFolder()), DisplayLanguage.ENGLISH, { time }, downloads = store)
        store.note(OverseasMap.KANSAI, MapPackStatus.NotAsked)
        g.install(RealWorldData(awaited = listOf(Place(OverseasMap.KANSAI) { false })))
        var open = false
        g.airMaps = object : GameLauncherEngine.AirMaps {
            override fun canStart(id: String) = open
        }
        assertFalse(g.startOverseasMap(OverseasMap.KANSAI, Builder()))
        assertTrue(asked.isEmpty())
        open = true
        assertFalse(g.startOverseasMap(OverseasMap.KANSAI, Builder()))
        assertEquals(listOf(OverseasMap.KANSAI), asked)
    }

    /** Notes what it is asked for, and makes an empty world. */
    private inner class Builder : GameLauncherEngine.WorldBuilder {
        val calls = mutableListOf<String>()
        val plans = mutableListOf<WorldPlan>()
        val appliedModeShiftCaps = mutableListOf<Long?>()
        private fun <T> note(name: String, value: T) = value.also { calls.add(name) }
        override fun ridersStep(anchor: GeoAnchor, data: RealWorldData) = note("riders", 7L)
        override fun land(anchor: GeoAnchor, population: Any, places: Any?, water: Any?) = note("land", null)
        override fun cover(anchor: GeoAnchor, cells: List<CityLandCell>, coverage: Any) = note("cover", cells)
        override fun water(anchor: GeoAnchor, grid: Any) = note("water", emptyList<LandBlockPosition>())
        override fun steep(anchor: GeoAnchor, grid: Any) = note("steep", emptyList<LandBlockPosition>())
        override fun setLandLocations(world: GameWorldEngine.GameWorld, anchor: GeoAnchor, prices: Any) = note("prices", Unit)
        override fun applyOptions(world: GameWorldEngine.GameWorld, options: Options, anchor: GeoAnchor?, placeNames: Any?, modeShiftCap: Long?) =
            note("options", Unit).also { appliedModeShiftCaps.add(modeShiftCap) }
        override fun layOut(plan: WorldPlan, data: RealWorldData) = note("layOut", world()).also { plans.add(plan) }
        override fun mapGround(world: GameWorldEngine.GameWorld, heights: Any) = note("ground", Unit)
        override fun starterLoan(world: GameWorldEngine.GameWorld, plan: WorldPlan, demo: Boolean) = note("loan", "Borrowed")
    }

    @Test fun aRealMapIsBuiltStepByStepAndCanBeStopped() {
        val g = launcher()
        val all = mapOf("population" to 1, "water" to 2, "coverage" to 3, "heights" to 4, "landPrice" to 5)
        g.install(RealWorldData(all))
        g.placeName = { "Taipei" }
        val builder = Builder()
        assertTrue(g.openRealWorldGame(builder, anchor))
        assertFalse(g.openRealWorldGame(builder, anchor))
        assertTrue(builder.calls.isEmpty())
        assertEquals("Taipei", g.realWorldLoading!!.place)
        assertEquals(2, g.realWorldLoading!!.steps.size)
        g.background.run()
        assertTrue(g.background.deliver())
        assertEquals(0.5, g.realWorldLoading!!.fraction, 0.0)
        g.drain()
        assertNull(g.realWorldLoading)
        assertNotNull(g.session)
        assertEquals(listOf("land", "water", "steep", "layOut", "options", "ground"), builder.calls)
        g.returnToStart()
        g.isExpansion = { true }
        builder.calls.clear()
        assertTrue(g.openRealWorldGame(builder, anchor))
        g.drain()
        assertEquals(listOf("riders", "layOut", "options", "ground"), builder.calls)
        assertEquals(7L, builder.plans.last().ridersStep)
        g.returnToStart()
        assertTrue(g.openRealWorldGame(builder, anchor))
        g.background.run()
        g.cancelLoading()
        g.drain()
        assertNull(g.session)
        assertNull(g.realWorldLoading)
    }

    @Test fun anOverseasGameTellsOfItsLoanAndAsksForItsPart() {
        val store = MapPackDownloadsEngine.Store()
        val parts = mutableListOf<String>()
        store.setPartAsker { parts.add(it.folder) }
        for (folder in listOf("kansai-kyoto", "kansai-nara"))
            store.note(MapPackDownloadsEngine.MapPackPart(OverseasMap.KANSAI, folder), MapPackStatus.NotAsked)
        val g = GameLauncher(SaveLibrary(folder.newFolder()), DisplayLanguage.ENGLISH, { time }, downloads = store)
        val place = Place(OverseasMap.KANSAI) { true }
        g.install(RealWorldData(overseas = listOf(Ground(place, { true }, needed = { setOf("kansai-nara") }, activeParts = emptySet()))))
        val builder = Builder()
        assertTrue(g.startOverseasMap(OverseasMap.KANSAI, builder, start = 1))
        assertEquals(listOf("kansai-kyoto", "kansai-nara"), parts)
        assertEquals(OverseasMap.KANSAI.partsStillComingText(DisplayLanguage.ENGLISH.toAdvisorLanguage()), g.session!!.message!!.text)
        g.removedParts = setOf("kansai-nara")
        assertTrue(g.startOverseasMap(OverseasMap.KANSAI, builder))
        assertEquals("Borrowed", g.session!!.message!!.text)
    }

    /** Decision 2599: whole-Taiwan and overseas starts pass their mode-shift cap explicitly. */
    @Test fun wholeTaiwanAndOverseasGamesPassTheirModeShiftCap() {
        val g = launcher()
        val builder = Builder()
        g.install(RealWorldData(
            layers = mapOf("placeNames" to "names"),
            overseas = OverseasMap.entries.map { city -> Ground(Place(city) { true }, { true }) },
        ))
        assertTrue(g.startWholeTaiwan(builder))
        assertEquals(370L, builder.appliedModeShiftCaps.last())
        assertNotEquals(ModeShift.NATIONAL_SHARE, builder.appliedModeShiftCaps.last())
        g.returnToStart()
        assertTrue(g.startNewGame(builder, anchor))
        assertNull("anchor-based starts resolve county cap from anchor and placeNames", builder.appliedModeShiftCaps.last())
        g.returnToStart()
        for (city in listOf(OverseasMap.HONG_KONG, OverseasMap.FUKUOKA, OverseasMap.KANSAI, OverseasMap.ROVANIEMI)) {
            assertTrue(g.startOverseasMap(city, builder))
            assertEquals(ModeShift.NATIONAL_SHARE, builder.appliedModeShiftCaps.last())
            g.returnToStart()
        }
    }

    @Test fun demosReadTheirRoadsBeforeTheyOpen() {
        val g = launcher()
        val done = mutableListOf<String>()
        assertTrue(g.openHighSpeedDemo({ error("no line") }) { _, _ -> done.add("roads") })
        assertTrue(g.isOpeningHighSpeedDemo && g.isOpeningADemo)
        assertFalse(g.openTRADemo({ world() }) { _, _ -> })
        g.drain()
        assertTrue(done.isEmpty())
        assertFalse(g.isOpeningADemo)
        assertFalse(g.message!!.success)
        assertTrue(g.openTRADemo({ world(5) }) { _, run ->
            run.share = 0.5
            done.add("roads")
        })
        g.drain()
        assertEquals(listOf("roads"), done)
        assertTrue(g.session!!.news.isDemo)
        g.returnToStart()
        assertTrue(g.openRealWorldDemo(world()) { _, _ -> })
        g.cancelLoading()
        assertFalse(g.isOpeningADemo)
        g.drain()
        assertNull(g.session)
        assertFalse(g.startChallenge(GameLauncher.Challenge.PINGXI, Builder(), { world() }) { _, _ -> })
        assertFalse(g.openDemo("24:00", false) { world() })
        assertTrue(g.openDemo("08:01", true) {
            assertEquals(GameLauncherEngine.DemoTime(48, 60, true), it)
            world()
        })
        g.drain()
        assertNotNull(g.session)
    }

    @Test fun aTutorialStepIsReachedByItsCommands() {
        val g = launcher()
        g.makeLesson = { outcomeWorld(it, null) }
        val sent = mutableListOf<GameLauncher.TutorialAction>()
        g.tutorialCommand = { _, command -> sent.add(command.action) }
        val shown = mutableListOf<String?>()
        g.startGuide = { _, step -> shown.add(step) }
        assertTrue(g.startTutorial("map.move"))
        assertTrue(sent.isEmpty())
        assertEquals(listOf(null, "map.move"), shown)
        assertEquals("map.move", g.session!!.tutorialStep)
        assertTrue(g.startTutorial("line.create"))
        assertEquals(GameLauncher.TutorialAction.DRAFT_LAST_TWO, sent.last())
        assertTrue(g.startTutorial("time.play"))
        assertEquals(GameLauncher.TutorialAction.CREATE_LINE, sent.last())
        assertEquals(3, g.preferences.lessonPlays.getValue("lesson.1").starts)
    }

    @Test fun aChallengeResultIsReportedOnceItIsTheBest() {
        val g = launcher()
        g.begin(outcomeWorld(lessons[1], GameGoalScenarioOutcome.Completed(1, GameGoalScenarioRating.SILVER)), true)
        val reports = mutableListOf<GameLauncher.GameCenterReport>()
        g.reportToGameCenter = { reports.add(it) }
        g.recordChallengeResult()
        assertTrue(reports.isEmpty())
        assertEquals(2, g.stars(lessons[1]))
        g.challengeRecord = { _, _ -> "3 days" }
        g.recordChallengeResult(9.0)
        assertEquals(GameLauncher.GameCenterReport(9.0), reports.single())
        assertEquals("New best! 3 days", g.session!!.message!!.text)
    }

    @Test fun savesQueuedAreCountedUntilTheyBegin() {
        val queue = GameLauncherEngine.Queue()
        val order = mutableListOf<String>()
        queue.enqueue(work = { order.add("save ${queue.waiting}") }) { order.add("saved") }
        queue.enqueue(false, { order.add("list ${queue.waiting}") }) { order.add("listed") }
        assertEquals(1, queue.waiting)
        queue.sync { order.add("sync ${queue.waiting}") }
        assertEquals(listOf("save 1", "list 1", "sync 0"), order)
        while (queue.deliver()) { /* until none is left */ }
        assertEquals(listOf("saved", "listed"), order.takeLast(2))
        assertTrue(runCatching { queue.sync { error("x") } }.isFailure)
        assertEquals(0, queue.waiting)
    }
}
