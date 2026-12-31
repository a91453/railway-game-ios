package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.APPROACHING_INTERCHANGE
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.APPROACHING_STATION
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.SHINKANSEN_THROUGH_BORDER
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.TERMINATING_STATION
import io.github.a91453.railwaygame.JapanCorridorEntrySource.NAGOYA_WAVE1
import io.github.a91453.railwaygame.JapanCorridorEntrySource.OUTSIDE_WAVE
import io.github.a91453.railwaygame.JapanCorridorEntrySource.SHINKANSEN
import io.github.a91453.railwaygame.JapanCorridorEntrySource.TOKYO_WAVE12
import io.github.a91453.railwaygame.JapanCorridorLanguage.EN
import io.github.a91453.railwaygame.JapanCorridorLanguage.JA
import io.github.a91453.railwaygame.JapanCorridorLanguage.ZH_HANT
import io.github.a91453.railwaygame.JapanCorridorRegionID.FUKUOKA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_KANSAI
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_NAGOYA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_SANYO
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_TOKYO
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.HIGH
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.LOW
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.MEDIUM
import java.text.Normalizer
import java.util.Locale

/*
 * Decision 2094: the Android 1:1 copy of iOS's decision 1487
 * (`Sources/GamePresentation/JapanCorridorAnnouncementSpec.swift`), the spoken
 * forms of the hard station names of Japan's five regions (Tokyo, Nagoya,
 * Kansai, Sanyo and Kyushu) and the four in-car announcements built from them
 * in Japanese, Traditional Chinese and English
 * (`tools/japan-corridor/tts_announcement_spec.json`, row for row).
 *
 * Data and pure rules only: nothing here changes any announcer, map pack, save
 * or GameCore. `JapanCorridorAnnouncementSpecTest` reads the Swift source and
 * the JSON spec directly and holds every table, template and rule to them.
 */

/** How likely a Japanese voice is to misread a name: high and medium are given the reading in hiragana, low the name itself. */
internal enum class JapanCorridorTTSRisk(val rawValue: String) {
    HIGH("high"),
    MEDIUM("medium"),
    LOW("low"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): JapanCorridorTTSRisk? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The three announcement languages and the voice each is spoken in. */
internal enum class JapanCorridorLanguage(val rawValue: String) {
    JA("ja"),
    ZH_HANT("zhHant"),
    EN("en"),
    ;

    companion object {
        /** Maps Android's [AdvisorLanguage] (iOS `DisplayLanguage`) to [JapanCorridorLanguage]. */
        fun from(language: AdvisorLanguage): JapanCorridorLanguage = when (language) {
            AdvisorLanguage.JAPANESE -> JA
            AdvisorLanguage.TRADITIONAL_CHINESE -> ZH_HANT
            AdvisorLanguage.ENGLISH -> EN
        }

        fun fromRawValue(rawValue: String): JapanCorridorLanguage? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The side the doors open on. */
internal enum class JapanCorridorDoorSide(val rawValue: String) {
    LEFT("left"),
    RIGHT("right"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): JapanCorridorDoorSide? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** The four announcements. */
internal enum class JapanCorridorAnnouncementKind(val rawValue: String) {
    /** The next stop, and the side its doors open on. */
    APPROACHING_STATION("approachingStation"),

    /** The next stop and the lines to change to there. */
    APPROACHING_INTERCHANGE("approachingInterchange"),

    /** A Shinkansen running on into the next region or line, perhaps through a long tunnel, and its next stop. */
    SHINKANSEN_THROUGH_BORDER("shinkansenThroughBorder"),

    /** The last stop. */
    TERMINATING_STATION("terminatingStation"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): JapanCorridorAnnouncementKind? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** Where an entry's reading comes from. */
internal enum class JapanCorridorEntrySource(val rawValue: String) {
    SHINKANSEN("tokaido-sanyo-shinkansen"),
    NAGOYA_WAVE1("nagoya-wave1"),
    TOKYO_WAVE12("tokyo-wave12"),

    /** A name named in a region's research but on none of its wave's lines. */
    OUTSIDE_WAVE("outside-wave"),
    ;

    companion object {
        fun fromRawValue(rawValue: String): JapanCorridorEntrySource? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** A name in the three languages. */
internal data class JapanCorridorLocalizedName(
    val ja: String,
    val zhHant: String,
    val en: String,
) {
    fun text(language: JapanCorridorLanguage): String = when (language) {
        JA -> ja
        ZH_HANT -> zhHant
        EN -> en
    }
}

/** One station's names and what each voice is given for it. */
internal data class JapanCorridorPronunciation(
    /** `<regionID>:<jaName>`: one name read two ways in two regions (Tokyo 日本橋 にほんばし, Osaka にっぽんばし) is two keys. */
    val stationKey: String,
    val regionID: JapanCorridorRegionID,
    val source: JapanCorridorEntrySource,
    val zhName: String,
    val jaName: String,
    val enName: String,
    /** The reading: hiragana, the long-vowel mark and the middle dot. */
    val jaHiragana: String,
    val jaRisk: JapanCorridorTTSRisk,
    /** A Chinese voice's homophone, where [zhName] is misread. */
    val zhOverride: String?,
    /** The English the voice is given: ASCII only. */
    val enDisplay: String,
    val riskReason: String,
    /** The rows the name stands for: Nagoya's station codes, Tokyo's `<line>|<code>`; empty elsewhere. */
    val sourceRows: List<String>,
) {
    /** What [language]'s voice is given. */
    fun spoken(language: JapanCorridorLanguage): String = when (language) {
        JA -> if (jaRisk == LOW) jaName else jaHiragana
        ZH_HANT -> zhOverride ?: zhName
        EN -> enDisplay
    }

    companion object {
        fun of(
            regionID: JapanCorridorRegionID,
            source: JapanCorridorEntrySource,
            zh: String,
            ja: String,
            en: String,
            kana: String,
            jaRisk: JapanCorridorTTSRisk,
            zhOverride: String? = null,
            enDisplay: String? = null,
            rows: List<String> = emptyList(),
            reason: String,
        ): JapanCorridorPronunciation = JapanCorridorPronunciation(
            stationKey = "${regionID.rawValue}:$ja",
            regionID = regionID,
            source = source,
            zhName = zh,
            jaName = ja,
            enName = en,
            jaHiragana = kana,
            jaRisk = jaRisk,
            zhOverride = zhOverride,
            enDisplay = enDisplay ?: en,
            riskReason = reason,
            sourceRows = rows,
        )
    }
}

/** A language's door words and how it lists lines and joins sentences. */
internal data class JapanCorridorLanguageRules(
    val language: JapanCorridorLanguage,
    /** The voice's BCP 47 identifier. */
    val voice: String,
    val leftDoor: String,
    val rightDoor: String,
    val listSeparator: String,
    /** Between the last two of a list. */
    val listFinalSeparator: String,
    val sentenceSeparator: String,
) {
    fun door(side: JapanCorridorDoorSide): String =
        if (side == JapanCorridorDoorSide.LEFT) leftDoor else rightDoor

    /** [names] as one list: `A`, `A and B`, `A, B and C`. */
    fun list(names: List<String>): String {
        if (names.isEmpty()) return ""
        val last = names.last()
        val head = names.dropLast(1)
        return if (head.isEmpty()) last else head.joinToString(listSeparator) + listFinalSeparator + last
    }
}

/** One announcement in one language: `{station}`, `{transfers}`, `{corridor}`, `{tunnel}` and `{door}` are filled in. */
internal data class JapanCorridorTemplate(
    val kind: JapanCorridorAnnouncementKind,
    val language: JapanCorridorLanguage,
    val body: String,
    /** The through-border sentence when a tunnel is named. */
    val bodyWithTunnel: String? = null,
    /** Added after the body when the door side is known. */
    val doorSentence: String?,
)

/** A Shinkansen line a train runs on to. */
internal data class JapanCorridorLine(
    val id: String,
    /** The system [JapanCorridorBorderPortalSpec.systemIDs] names. */
    val systemID: String,
    val name: JapanCorridorLocalizedName,
)

/** What a region is called when a train enters it. */
internal data class JapanCorridorArea(
    val regionID: JapanCorridorRegionID,
    val name: JapanCorridorLocalizedName,
)

/** A long tunnel a through announcement may name. */
internal data class JapanCorridorTunnel(
    /** The portal's [JapanCorridorBorderPortalSpec.tunnelSectionID] where it has one. */
    val id: String,
    val portalID: String?,
    val jaName: String,
    /** What the Japanese voice is given. */
    val jaSpoken: String,
    val zhName: String,
    val enName: String,
) {
    val spokenName: JapanCorridorLocalizedName
        get() = JapanCorridorLocalizedName(ja = jaSpoken, zhHant = zhName, en = enName)
}

/** A border portal the Shinkansen crosses, the line beyond it and its tunnel. */
internal data class JapanCorridorBorder(
    val portalID: String,
    val fromRegion: JapanCorridorRegionID,
    val toRegion: JapanCorridorRegionID,
    val tunnelID: String?,
    val corridorID: String,
)

/**
 * Glyphs only one of the two languages writes: Traditional Chinese forms
 * Japanese writes otherwise (國, 鐵, 點), and Japanese new forms and Japan-made
 * characters Traditional Chinese writes otherwise or not at all (国, 鉄, 点, 込, 畑).
 */
internal data class JapanCorridorScriptMarkers(
    val zhOnly: String,
    val jaOnly: String,
)

/** What the checks find wrong. */
internal sealed interface JapanCorridorAnnouncementProblem {
    data class DuplicateKey(val value: String) : JapanCorridorAnnouncementProblem
    data class KeyMismatch(val value: String) : JapanCorridorAnnouncementProblem
    data class EmptyField(val value: String) : JapanCorridorAnnouncementProblem
    data class NotReading(val value: String) : JapanCorridorAnnouncementProblem
    data class ZhHasKana(val value: String) : JapanCorridorAnnouncementProblem
    data class EnNotLatin(val value: String) : JapanCorridorAnnouncementProblem
    data class EnDisplayNotASCII(val value: String) : JapanCorridorAnnouncementProblem
    data class OverrideUnchanged(val value: String) : JapanCorridorAnnouncementProblem
    data class NameClash(val value: String) : JapanCorridorAnnouncementProblem
    data class CountMismatch(val value: String) : JapanCorridorAnnouncementProblem
    data class Template(val value: String) : JapanCorridorAnnouncementProblem
    data class Order(val value: String) : JapanCorridorAnnouncementProblem
    data class Border(val value: String) : JapanCorridorAnnouncementProblem
    data class MissingWaveEntry(val value: String) : JapanCorridorAnnouncementProblem
    data class ExtraWaveEntry(val value: String) : JapanCorridorAnnouncementProblem
    data class WaveMismatch(val stationKey: String, val field: String) : JapanCorridorAnnouncementProblem
    data class OutsideWaveCollides(val value: String) : JapanCorridorAnnouncementProblem
    data class PlateauMismatch(val value: String) : JapanCorridorAnnouncementProblem
    data class AnnouncerConflict(val value: String) : JapanCorridorAnnouncementProblem
    data class Script(val value: String) : JapanCorridorAnnouncementProblem
}

// region Cross-spec inputs for validateAgainstWaveWiringSpecs

/** One Nagoya Wave 1 voice key (decision 1476) supplied to [JapanCorridorAnnouncementSpec.validateAgainstWaveWiringSpecs]. */
internal data class JapanCorridorNagoyaWave1VoiceKey(
    val zhKey: String,
    val jaName: String,
    val enName: String,
    val hiraganaReading: String,
    val risk: JapanCorridorTTSRisk,
    val codes: List<String>,
    val enAlt: String?,
)

/** One Tokyo Wave 1+2 voice key (decision 1478) supplied to [JapanCorridorAnnouncementSpec.validateAgainstWaveWiringSpecs]. */
internal data class JapanCorridorTokyoWave12VoiceKey(
    val key: String,
    val reading: String,
    val risk: JapanCorridorTTSRisk,
    val rows: List<String>,
    val zhKeys: List<String>,
    val enNames: List<String>,
)

/** One PLATEAU station row (decision 1476) supplied to [JapanCorridorAnnouncementSpec.validateAgainstWaveWiringSpecs]. */
internal data class JapanCorridorPlateauStation(
    val region: JapanCorridorRegionID,
    val nameJA: String,
    val nameZH: String,
    val nameEN: String,
)

/**
 * Snapshot of the companion wave wiring specs and cab announcer pronunciation
 * table used to verify cross-spec agreement without duplicating Wave 1/2
 * datasets in Android's production code.
 */
internal data class JapanCorridorWaveWiringSnapshot(
    val nagoyaKeys: List<JapanCorridorNagoyaWave1VoiceKey>,
    val tokyoKeys: List<JapanCorridorTokyoWave12VoiceKey>,
    val plateauStations: List<JapanCorridorPlateauStation>,
    val announcerSpoken: (name: String, language: JapanCorridorLanguage) -> String,
)

// endregion

internal data class JapanCorridorAnnouncementSpec(
    val version: Int,
    val decision: Int,
    val entries: List<JapanCorridorPronunciation>,
    /** The Shinkansen's stations, Tokyo to Hakata. */
    val shinkansenOrder: List<String>,
    val languages: List<JapanCorridorLanguageRules>,
    val templates: List<JapanCorridorTemplate>,
    val corridors: List<JapanCorridorLine>,
    val areas: List<JapanCorridorArea>,
    val tunnels: List<JapanCorridorTunnel>,
    val borders: List<JapanCorridorBorder>,
    val scriptMarkers: JapanCorridorScriptMarkers,
) {
    // region Lookup

    fun entry(stationKey: String): JapanCorridorPronunciation? =
        entries.firstOrNull { it.stationKey == stationKey }

    fun languageRules(language: JapanCorridorLanguage): JapanCorridorLanguageRules? =
        languages.firstOrNull { it.language == language }

    fun templateFor(kind: JapanCorridorAnnouncementKind, language: JapanCorridorLanguage): JapanCorridorTemplate? =
        templates.firstOrNull { it.kind == kind && it.language == language }

    fun corridorNamed(id: String): JapanCorridorLine? =
        corridors.firstOrNull { it.id == id }

    fun tunnelNamed(id: String): JapanCorridorTunnel? =
        tunnels.firstOrNull { it.id == id }

    fun areaOf(region: JapanCorridorRegionID): JapanCorridorArea? =
        areas.firstOrNull { it.regionID == region }

    /**
     * What [language]'s voice is given for the station: the reading for a
     * medium- or high-risk name in Japanese, the homophone where Chinese has
     * one, the ASCII spelling in English. `null` for a key not in the table.
     */
    fun spokenText(stationKey: String, language: JapanCorridorLanguage): String? =
        entry(stationKey)?.spoken(language)

    // endregion

    // region Announcements

    /**
     * One announcement, or `null` when the station is not in the table, an
     * interchange has no line to change to, a through announcement has no line
     * or area to enter, or the sentence would hold another language's script.
     */
    fun renderAnnouncement(
        kind: JapanCorridorAnnouncementKind,
        stationKey: String,
        language: JapanCorridorLanguage,
        doorSide: JapanCorridorDoorSide? = null,
        transferLines: List<JapanCorridorLocalizedName> = emptyList(),
        nextCorridorName: JapanCorridorLocalizedName? = null,
        tunnelName: JapanCorridorLocalizedName? = null,
    ): String? {
        val station = spokenText(stationKey = stationKey, language = language) ?: return null
        val form = templateFor(kind, language) ?: return null
        val rules = languageRules(language) ?: return null
        var text = form.body
        when (kind) {
            APPROACHING_INTERCHANGE -> {
                if (transferLines.isEmpty()) return null
                text = text.replace("{transfers}", rules.list(transferLines.map { it.text(language) }))
            }
            SHINKANSEN_THROUGH_BORDER -> {
                val corridor = nextCorridorName ?: return null
                val withTunnel = form.bodyWithTunnel
                if (tunnelName != null && withTunnel != null) {
                    text = withTunnel.replace("{tunnel}", tunnelName.text(language))
                }
                text = text.replace("{corridor}", corridor.text(language))
            }
            APPROACHING_STATION, TERMINATING_STATION -> Unit
        }
        text = text.replace("{station}", station)
        val sentence = form.doorSentence
        if (doorSide != null && sentence != null) {
            text += rules.sentenceSeparator + sentence.replace("{door}", rules.door(doorSide))
        }
        return if (isPure(text, language)) text else null
    }

    /**
     * The announcement as a Shinkansen enters [region] through [portalID]: the
     * region's name, the portal's tunnel where it has one, and the next stop,
     * which must be in that region.
     */
    fun throughBorderAnnouncement(
        portalID: String,
        entering: JapanCorridorRegionID,
        nextStationKey: String,
        language: JapanCorridorLanguage,
    ): String? {
        val border = borders.firstOrNull { it.portalID == portalID } ?: return null
        if (border.fromRegion != entering && border.toRegion != entering) return null
        val area = areaOf(entering) ?: return null
        if (entry(nextStationKey)?.regionID != entering) return null
        val tunnel = border.tunnelID?.let { tunnelNamed(it) }
        return renderAnnouncement(
            kind = SHINKANSEN_THROUGH_BORDER,
            stationKey = nextStationKey,
            language = language,
            nextCorridorName = area.name,
            tunnelName = tunnel?.spokenName,
        )
    }

    // endregion

    // region Script

    /** Every text the table holds in [language]: names, readings, templates, door words and separators, lines, areas and tunnels. */
    fun corpus(language: JapanCorridorLanguage): List<String> = buildList {
        for (entry in entries) {
            when (language) {
                JA -> {
                    add(entry.jaName)
                    add(entry.jaHiragana)
                }
                ZH_HANT -> {
                    add(entry.zhName)
                    if (entry.zhOverride != null) add(entry.zhOverride)
                }
                EN -> {
                    add(entry.enName)
                    add(entry.enDisplay)
                }
            }
        }
        for (form in templates) {
            if (form.language != language) continue
            listOfNotNull(form.body, form.bodyWithTunnel, form.doorSentence).forEach {
                add(withoutPlaceholders(it))
            }
        }
        for (rules in languages) {
            if (rules.language != language) continue
            add(rules.leftDoor)
            add(rules.rightDoor)
            add(rules.listSeparator)
            add(rules.listFinalSeparator)
            add(rules.sentenceSeparator)
        }
        for (line in corridors) add(line.name.text(language))
        for (area in areas) add(area.name.text(language))
        for (tunnel in tunnels) {
            when (language) {
                JA -> {
                    add(tunnel.jaName)
                    add(tunnel.jaSpoken)
                }
                ZH_HANT -> add(tunnel.zhName)
                EN -> add(tunnel.enName)
            }
        }
    }

    fun scalars(language: JapanCorridorLanguage): Set<Int> {
        val found = HashSet<Int>()
        for (text in corpus(language)) {
            forEachScalar(text) { found.add(it) }
        }
        return found
    }

    /** What a Japanese sentence must not hold: what Chinese holds and Japanese never does, plus Traditional-only markers. */
    val zhOnlyScalars: Set<Int>
        get() = (scalars(ZH_HANT) - scalars(JA)) + scalarSet(scriptMarkers.zhOnly)

    /** What a Chinese sentence must not hold: what Japanese holds and Chinese never does, plus Japanese-only markers. */
    val jaOnlyScalars: Set<Int>
        get() = (scalars(JA) - scalars(ZH_HANT)) + scalarSet(scriptMarkers.jaOnly)

    /**
     * Whether [text] is all [language]: Japanese with no Latin letter and
     * nothing only Chinese writes, Chinese with no kana (nor the middle dot or
     * long-vowel mark) and nothing only Japanese writes, English in printable
     * ASCII; none with a placeholder left.
     */
    fun isPure(text: String, language: JapanCorridorLanguage): Boolean {
        if (text.isEmpty() || anyScalar(text) { it == '{'.code || it == '}'.code }) return false
        return when (language) {
            JA -> {
                val foreign = zhOnlyScalars
                !anyScalar(text) { isLatinLetter(it) || it in foreign }
            }
            ZH_HANT -> {
                val foreign = jaOnlyScalars
                !anyScalar(text) { isKana(it) || it in foreign }
            }
            EN -> allScalars(text) { it in 0x20..0x7E }
        }
    }

    /** A template's own words are in its language's script (placeholders aside). */
    fun scriptAgrees(text: String, language: JapanCorridorLanguage): Boolean {
        val stripped = withoutPlaceholders(text)
        return when (language) {
            JA -> !anyScalar(stripped, ::isLatinLetter)
            ZH_HANT -> !anyScalar(stripped, ::isKana)
            EN -> isASCII(stripped)
        }
    }

    // endregion

    // region Checks

    /** The table against itself: keys, scripts, counts, templates, the Shinkansen's order and the border portals. */
    fun validate(): List<JapanCorridorAnnouncementProblem> {
        val found = ArrayList<JapanCorridorAnnouncementProblem>()
        val keys = HashSet<String>()
        val zhNames = HashSet<String>()
        val enNames = HashSet<String>()
        for (entry in entries) {
            val key = entry.stationKey
            if (!keys.add(key)) found.add(JapanCorridorAnnouncementProblem.DuplicateKey(key))
            if (key != "${entry.regionID.rawValue}:${entry.jaName}" || entry.regionID !in regions) {
                found.add(JapanCorridorAnnouncementProblem.KeyMismatch(key))
            }
            val fields = listOf(entry.zhName, entry.jaName, entry.enName, entry.jaHiragana, entry.enDisplay, entry.riskReason)
            if (fields.any { it.isBlank() }) found.add(JapanCorridorAnnouncementProblem.EmptyField(key))
            if (!isReading(entry.jaHiragana)) found.add(JapanCorridorAnnouncementProblem.NotReading(key))
            for (name in listOfNotNull(entry.zhName, entry.zhOverride)) {
                if (anyScalar(name, ::isKana)) found.add(JapanCorridorAnnouncementProblem.ZhHasKana(key))
            }
            if (entry.zhOverride == entry.zhName) found.add(JapanCorridorAnnouncementProblem.OverrideUnchanged(key))
            if (!isLatinName(entry.enName)) found.add(JapanCorridorAnnouncementProblem.EnNotLatin(key))
            if (!isASCII(entry.enDisplay)) found.add(JapanCorridorAnnouncementProblem.EnDisplayNotASCII(key))
            if (!zhNames.add("${entry.regionID.rawValue}:${entry.zhName}")) {
                found.add(JapanCorridorAnnouncementProblem.NameClash(key))
            }
            if (!enNames.add("${entry.regionID.rawValue}:${entry.enDisplay.lowercase(Locale.ROOT)}")) {
                found.add(JapanCorridorAnnouncementProblem.NameClash(key))
            }
            if ((entry.source == NAGOYA_WAVE1 || entry.source == TOKYO_WAVE12) != entry.sourceRows.isNotEmpty()) {
                found.add(JapanCorridorAnnouncementProblem.KeyMismatch(key))
            }
        }
        if (entries.size != EXPECTED_ENTRIES) {
            found.add(JapanCorridorAnnouncementProblem.CountMismatch("entries ${entries.size}"))
        }
        for (source in JapanCorridorEntrySource.entries) {
            if (entries.count { it.source == source } != expectedBySource[source]) {
                found.add(JapanCorridorAnnouncementProblem.CountMismatch("source ${source.rawValue}"))
            }
        }
        for (risk in JapanCorridorTTSRisk.entries) {
            if (entries.count { it.jaRisk == risk } != expectedByRisk[risk]) {
                found.add(JapanCorridorAnnouncementProblem.CountMismatch("risk ${risk.rawValue}"))
            }
        }
        if (entries.count { it.zhOverride != null } != EXPECTED_ZH_OVERRIDES) {
            found.add(JapanCorridorAnnouncementProblem.CountMismatch("zhOverride"))
        }

        // Languages and templates: one each, the placeholders each kind needs and no other, each in its own script.
        for (language in JapanCorridorLanguage.entries) {
            if (languages.count { it.language == language } != 1) {
                found.add(JapanCorridorAnnouncementProblem.Template("languages ${language.rawValue}"))
            }
        }
        for (kind in JapanCorridorAnnouncementKind.entries) {
            for (language in JapanCorridorLanguage.entries) {
                val reference = "${kind.rawValue}|${language.rawValue}"
                val forms = templates.filter { it.kind == kind && it.language == language }
                val form = forms.singleOrNull()
                if (form == null) {
                    found.add(JapanCorridorAnnouncementProblem.Template(reference))
                    continue
                }
                if (!placeholdersAgree(form)) found.add(JapanCorridorAnnouncementProblem.Template(reference))
                for (text in listOfNotNull(form.body, form.bodyWithTunnel, form.doorSentence)) {
                    if (!scriptAgrees(text, language)) found.add(JapanCorridorAnnouncementProblem.Template(reference))
                }
            }
        }
        if (templates.size != JapanCorridorAnnouncementKind.entries.size * JapanCorridorLanguage.entries.size) {
            found.add(JapanCorridorAnnouncementProblem.CountMismatch("templates ${templates.size}"))
        }

        // The Shinkansen, Tokyo to Hakata: its stations once each, each region in one run, a border portal where the region changes.
        val shinkansen = entries.filter { it.source == SHINKANSEN }.map { it.stationKey }
        if (shinkansenOrder.toSet().size != shinkansenOrder.size || shinkansenOrder.toSet() != shinkansen.toSet()) {
            found.add(JapanCorridorAnnouncementProblem.Order("stations"))
        }
        val runs = shinkansenOrder.mapNotNull { entry(it)?.regionID }
        val regionOrder = ArrayList<JapanCorridorRegionID>()
        for (region in runs) {
            if (regionOrder.lastOrNull() != region) regionOrder.add(region)
        }
        if (regionOrder != regions) found.add(JapanCorridorAnnouncementProblem.Order("regions"))
        for ((a, b) in regionOrder.zipWithNext()) {
            if (borders.none { setOf(it.fromRegion, it.toRegion) == setOf(a, b) }) {
                found.add(JapanCorridorAnnouncementProblem.Border("${a.rawValue}|${b.rawValue}"))
            }
        }

        // Script markers: none in both lists; no Traditional-only glyph in any Japanese text, no Japanese-only glyph in Chinese speech.
        val zhMarkers = scalarSet(scriptMarkers.zhOnly)
        val jaMarkers = scalarSet(scriptMarkers.jaOnly)
        if (zhMarkers.isEmpty() || jaMarkers.isEmpty() || zhMarkers.any { it in jaMarkers }) {
            found.add(JapanCorridorAnnouncementProblem.Script("markers"))
        }
        for (entry in entries) {
            if (anyScalar(entry.jaName) { it in zhMarkers }) {
                found.add(JapanCorridorAnnouncementProblem.Script("ja|${entry.stationKey}"))
            }
            if (anyScalar(entry.spoken(ZH_HANT)) { it in jaMarkers }) {
                found.add(JapanCorridorAnnouncementProblem.Script("zh|${entry.stationKey}"))
            }
        }
        for (language in listOf(JA, ZH_HANT)) {
            val markers = if (language == JA) zhMarkers else jaMarkers
            val texts = buildList {
                for (form in templates) {
                    if (form.language != language) continue
                    addAll(listOfNotNull(form.body, form.bodyWithTunnel, form.doorSentence))
                }
                addAll(corridors.map { it.name.text(language) })
                addAll(areas.map { it.name.text(language) })
                addAll(tunnels.map { it.spokenName.text(language) })
            }
            for (text in texts) {
                if (anyScalar(text) { it in markers }) {
                    found.add(JapanCorridorAnnouncementProblem.Script("${language.rawValue}|$text"))
                }
            }
        }

        // Lines, areas, tunnels and portals.
        for (region in regions) {
            if (areas.count { it.regionID == region } != 1) {
                found.add(JapanCorridorAnnouncementProblem.Border("area ${region.rawValue}"))
            }
        }
        for (tunnel in tunnels) {
            if (!isKanaOnly(tunnel.jaSpoken) || anyScalar(tunnel.zhName, ::isKana) || !isASCII(tunnel.enName)) {
                found.add(JapanCorridorAnnouncementProblem.Border("tunnel ${tunnel.id}"))
            }
        }
        for (border in borders) {
            val portal = JapanCorridorBorderPortalCatalog.portal(border.portalID)
            if (portal == null) {
                found.add(JapanCorridorAnnouncementProblem.Border(border.portalID))
                continue
            }
            if (portal.fromRegion != border.fromRegion || portal.toRegion != border.toRegion || portal.tunnelSectionID != border.tunnelID) {
                found.add(JapanCorridorAnnouncementProblem.Border(border.portalID))
            }
            val corridorSystem = corridorNamed(border.corridorID)?.systemID
            if (corridorSystem == null || corridorSystem !in portal.systemIDs) {
                found.add(JapanCorridorAnnouncementProblem.Border(border.portalID))
            }
            val tunnelID = border.tunnelID
            if (tunnelID != null && tunnelNamed(tunnelID)?.portalID != border.portalID) {
                found.add(JapanCorridorAnnouncementProblem.Border(border.portalID))
            }
        }
        for (tunnel in tunnels) {
            val portal = tunnel.portalID
            if (portal != null && borders.none { it.portalID == portal && it.tunnelID == tunnel.id }) {
                found.add(JapanCorridorAnnouncementProblem.Border("tunnel ${tunnel.id}"))
            }
        }

        return found.distinct()
    }

    /**
     * The table against decision 1476's Nagoya Wave 1, decision 1478's Tokyo
     * Wave 1 and 2, decision 1476's PLATEAU stations and
     * `CabAnnouncerPronunciation`: every medium- and high-risk voice key an
     * entry with the same reading, risk, names and rows; no entry for a
     * low-risk key or for a name outside the waves that a wave has; a
     * Shinkansen station a wave also has read and named the same.
     */
    fun validateAgainstWaveWiringSpecs(snapshot: JapanCorridorWaveWiringSnapshot): List<JapanCorridorAnnouncementProblem> {
        val found = ArrayList<JapanCorridorAnnouncementProblem>()
        val byKey = LinkedHashMap<String, JapanCorridorPronunciation>()
        for (entry in entries) {
            byKey.putIfAbsent(entry.stationKey, entry)
        }

        // Nagoya Wave 1.
        for (key in snapshot.nagoyaKeys) {
            val stationKey = "${JP_NAGOYA.rawValue}:${key.jaName}"
            val entry = byKey[stationKey]
            if (entry == null) {
                if (key.risk != LOW) found.add(JapanCorridorAnnouncementProblem.MissingWaveEntry(stationKey))
                continue
            }
            if (key.risk != LOW && entry.source != NAGOYA_WAVE1) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "source"))
            if (key.risk == LOW && entry.source == NAGOYA_WAVE1) found.add(JapanCorridorAnnouncementProblem.ExtraWaveEntry(stationKey))
            if (entry.jaHiragana != key.hiraganaReading) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "jaHiragana"))
            if (entry.jaRisk != key.risk) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "jaRisk"))
            if (entry.zhName != key.zhKey) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "zhName"))
            if (entry.enName != key.enName) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "enName"))
            if (entry.source == NAGOYA_WAVE1) {
                if (entry.sourceRows != key.codes) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "sourceRows"))
                if (entry.enDisplay != (key.enAlt ?: asciiFolded(key.enName))) {
                    found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "enDisplay"))
                }
            }
        }
        val nagoyaNames = snapshot.nagoyaKeys.mapTo(HashSet()) { it.jaName }
        for (entry in entries) {
            if (entry.source == NAGOYA_WAVE1 && entry.jaName !in nagoyaNames) {
                found.add(JapanCorridorAnnouncementProblem.ExtraWaveEntry(entry.stationKey))
            }
            if (entry.source == NAGOYA_WAVE1 && entry.regionID != JP_NAGOYA) {
                found.add(JapanCorridorAnnouncementProblem.WaveMismatch(entry.stationKey, "regionID"))
            }
        }

        // Tokyo Wave 1 and 2.
        for (key in snapshot.tokyoKeys) {
            val stationKey = "${JP_TOKYO.rawValue}:${key.key}"
            val entry = byKey[stationKey]
            if (entry == null) {
                if (key.risk != LOW) found.add(JapanCorridorAnnouncementProblem.MissingWaveEntry(stationKey))
                continue
            }
            if (key.risk != LOW && entry.source != TOKYO_WAVE12) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "source"))
            if (key.risk == LOW && entry.source == TOKYO_WAVE12) found.add(JapanCorridorAnnouncementProblem.ExtraWaveEntry(stationKey))
            if (entry.jaHiragana != key.reading) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "jaHiragana"))
            if (entry.jaRisk != key.risk) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "jaRisk"))
            if (entry.source == TOKYO_WAVE12 && entry.sourceRows != key.rows) {
                found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "sourceRows"))
            }
            for (zh in key.zhKeys) {
                if (zh != entry.zhName) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "zhName"))
            }
            for (en in key.enNames) {
                if (en != entry.enName) found.add(JapanCorridorAnnouncementProblem.WaveMismatch(stationKey, "enName"))
            }
        }
        val tokyoNames = snapshot.tokyoKeys.mapTo(HashSet()) { it.key }
        for (entry in entries) {
            if (entry.source == TOKYO_WAVE12 && entry.jaName !in tokyoNames) {
                found.add(JapanCorridorAnnouncementProblem.ExtraWaveEntry(entry.stationKey))
            }
            if (entry.source == TOKYO_WAVE12 && entry.regionID != JP_TOKYO) {
                found.add(JapanCorridorAnnouncementProblem.WaveMismatch(entry.stationKey, "regionID"))
            }
        }

        // A name outside the waves is not a wave's.
        for (entry in entries) {
            if (entry.source != OUTSIDE_WAVE) continue
            if ((entry.regionID == JP_NAGOYA && entry.jaName in nagoyaNames) ||
                (entry.regionID == JP_TOKYO && entry.jaName in tokyoNames)
            ) {
                found.add(JapanCorridorAnnouncementProblem.OutsideWaveCollides(entry.stationKey))
            }
        }

        // The PLATEAU stations in the table's regions: same names.
        for (station in snapshot.plateauStations) {
            if (station.region !in regions) continue
            val stationKey = "${station.region.rawValue}:${station.nameJA}"
            val entry = byKey[stationKey]
            if (entry == null || entry.zhName != station.nameZH || entry.enName != station.nameEN) {
                found.add(JapanCorridorAnnouncementProblem.PlateauMismatch(stationKey))
            }
        }

        // The cab announcer's table may only map a name to itself, its Japanese name, the reading or the Chinese homophone.
        for (entry in entries) {
            for (name in listOf(entry.jaName, entry.zhName)) {
                val spoken = snapshot.announcerSpoken(name, JA)
                if (spoken !in listOf(name, entry.jaName, entry.jaHiragana)) {
                    found.add(JapanCorridorAnnouncementProblem.AnnouncerConflict("ja|${entry.stationKey}"))
                }
            }
            val spokenZh = snapshot.announcerSpoken(entry.zhName, ZH_HANT)
            if (spokenZh != entry.zhName && spokenZh != entry.zhOverride) {
                found.add(JapanCorridorAnnouncementProblem.AnnouncerConflict("zh|${entry.stationKey}"))
            }
            val spokenEn = snapshot.announcerSpoken(entry.enName, EN)
            if (spokenEn != entry.enName && spokenEn != entry.enDisplay) {
                found.add(JapanCorridorAnnouncementProblem.AnnouncerConflict("en|${entry.stationKey}"))
            }
        }

        return found.distinct()
    }

    // endregion

    companion object {
        /** The regions the table covers. */
        val regions: List<JapanCorridorRegionID> = listOf(JP_TOKYO, JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA)

        const val EXPECTED_ENTRIES = 136

        val expectedBySource: Map<JapanCorridorEntrySource, Int> = mapOf(
            SHINKANSEN to 35,
            NAGOYA_WAVE1 to 22,
            TOKYO_WAVE12 to 74,
            OUTSIDE_WAVE to 5,
        )

        val expectedByRisk: Map<JapanCorridorTTSRisk, Int> = mapOf(
            HIGH to 70,
            MEDIUM to 44,
            LOW to 22,
        )

        const val EXPECTED_ZH_OVERRIDES = 6

        val placeholders: List<String> = listOf("{station}", "{transfers}", "{corridor}", "{tunnel}", "{door}")

        fun isKana(codePoint: Int): Boolean =
            codePoint in 0x3040..0x30FF || codePoint in 0x31F0..0x31FF || codePoint in 0xFF66..0xFF9F

        fun isLatinLetter(codePoint: Int): Boolean =
            codePoint in 0x41..0x5A || codePoint in 0x61..0x7A || codePoint in 0xFF21..0xFF3A || codePoint in 0xFF41..0xFF5A

        /** A reading: hiragana, the long-vowel mark and the middle dot (decision 1477's `[ぁ-ゖー・]+`). */
        fun isReading(text: String): Boolean =
            text.isNotEmpty() && allScalars(text) { it in 0x3041..0x3096 || it == 0x30FC || it == 0x30FB }

        /** Kana only: a tunnel's spoken name, hiragana and the katakana トンネル. */
        fun isKanaOnly(text: String): Boolean =
            text.isNotEmpty() && allScalars(text) { it in 0x3041..0x30FF }

        /** A Latin name: ASCII, or Latin with macrons and the middle dot, no CJK. */
        fun isLatinName(text: String): Boolean =
            text.isNotEmpty() && allScalars(text) { it in 0x20..0x7E || it in 0xA0..0x17F }

        fun isASCII(text: String): Boolean =
            text.isNotEmpty() && allScalars(text) { it in 0x20..0x7E }

        /** The macrons dropped: Ōbu → Obu, Kinjō-futō → Kinjo-futo. */
        fun asciiFolded(text: String): String {
            val normalized = Normalizer.normalize(text, Normalizer.Form.NFC)
            return buildString(normalized.length) {
                for (ch in normalized) {
                    append(
                        when (ch) {
                            'ā' -> 'a'
                            'ī' -> 'i'
                            'ū' -> 'u'
                            'ē' -> 'e'
                            'ō' -> 'o'
                            'Ā' -> 'A'
                            'Ī' -> 'I'
                            'Ū' -> 'U'
                            'Ē' -> 'E'
                            'Ō' -> 'O'
                            else -> ch
                        },
                    )
                }
            }
        }

        /** Each kind's template holds exactly the placeholders it fills. */
        fun placeholdersAgree(form: JapanCorridorTemplate): Boolean {
            fun holds(text: String?): Set<String> =
                if (text == null) emptySet() else placeholders.filterTo(HashSet()) { it in text }

            val door = form.doorSentence?.let { holds(it) == setOf("{door}") }
                ?: (form.kind == SHINKANSEN_THROUGH_BORDER)
            return when (form.kind) {
                APPROACHING_STATION, TERMINATING_STATION ->
                    holds(form.body) == setOf("{station}") && form.bodyWithTunnel == null && door
                APPROACHING_INTERCHANGE ->
                    holds(form.body) == setOf("{station}", "{transfers}") && form.bodyWithTunnel == null && door
                SHINKANSEN_THROUGH_BORDER ->
                    holds(form.body) == setOf("{station}", "{corridor}") &&
                        holds(form.bodyWithTunnel) == setOf("{station}", "{corridor}", "{tunnel}") &&
                        form.doorSentence == null
            }
        }

        /** A template's own words, its placeholders taken out. */
        fun withoutPlaceholders(text: String): String =
            placeholders.fold(text) { acc, placeholder -> acc.replace(placeholder, "") }

        private inline fun forEachScalar(text: String, action: (Int) -> Unit) {
            var index = 0
            while (index < text.length) {
                val cp = text.codePointAt(index)
                action(cp)
                index += Character.charCount(cp)
            }
        }

        private inline fun anyScalar(text: String, predicate: (Int) -> Boolean): Boolean {
            var index = 0
            while (index < text.length) {
                val cp = text.codePointAt(index)
                if (predicate(cp)) return true
                index += Character.charCount(cp)
            }
            return false
        }

        private inline fun allScalars(text: String, predicate: (Int) -> Boolean): Boolean {
            var index = 0
            while (index < text.length) {
                val cp = text.codePointAt(index)
                if (!predicate(cp)) return false
                index += Character.charCount(cp)
            }
            return true
        }

        private fun scalarSet(text: String): Set<Int> {
            val out = HashSet<Int>()
            forEachScalar(text) { out.add(it) }
            return out
        }

        // region The standard tables

        /**
         * `tools/japan-corridor/tts_announcement_spec.json`'s `entries`, in its
         * order: the Shinkansen Tokyo to Hakata, Nagoya Wave 1's and Tokyo Wave
         * 1 and 2's medium- and high-risk keys in line order, then the names
         * outside the waves.
         */
        val standardEntries: List<JapanCorridorPronunciation> = listOf(
            JapanCorridorPronunciation.of(JP_TOKYO, SHINKANSEN, zh = "東京", ja = "東京", en = "Tokyo", kana = "とうきょう", LOW, reason = "東海道新幹線起點；決策 1478 東京 Wave 1＋2 列低風險，照用"),
            JapanCorridorPronunciation.of(JP_TOKYO, SHINKANSEN, zh = "品川", ja = "品川", en = "Shinagawa", kana = "しながわ", LOW, reason = "決策 1478 列低風險（樞紐 shinagawa），本表照用以免兩邊讀稿分歧"),
            JapanCorridorPronunciation.of(JP_TOKYO, SHINKANSEN, zh = "新橫濱", ja = "新横浜", en = "Shin-Yokohama", kana = "しんよこはま", LOW, reason = "一般讀法，日文語音不會念錯"),
            JapanCorridorPronunciation.of(JP_TOKYO, SHINKANSEN, zh = "小田原", ja = "小田原", en = "Odawara", kana = "おだわら", MEDIUM, reason = "原讀わら（不是はら）：おだわら"),
            JapanCorridorPronunciation.of(JP_TOKYO, SHINKANSEN, zh = "熱海", ja = "熱海", en = "Atami", kana = "あたみ", HIGH, reason = "熱讀あた（不是ねつ）：熟字訓あたみ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "三島", ja = "三島", en = "Mishima", kana = "みしま", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "新富士", ja = "新富士", en = "Shin-Fuji", kana = "しんふじ", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "靜岡", ja = "静岡", en = "Shizuoka", kana = "しずおか", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "掛川", ja = "掛川", en = "Kakegawa", kana = "かけがわ", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "濱松", ja = "浜松", en = "Hamamatsu", kana = "はままつ", LOW, reason = "一般讀法；和東京的浜松町（はままつちょう）不同站"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "豐橋", ja = "豊橋", en = "Toyohashi", kana = "とよはし", LOW, reason = "決策 1476 名古屋 Wave 1 列低風險（樞紐 toyohashi），本表照用"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "三河安城", ja = "三河安城", en = "Mikawa-Anjo", kana = "みかわあんじょう", MEDIUM, reason = "安城讀あんじょう（城不讀しろ）"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "名古屋", ja = "名古屋", en = "Nagoya", kana = "なごや", LOW, reason = "決策 1476 名古屋 Wave 1 列低風險（樞紐 nagoya），本表照用"),
            JapanCorridorPronunciation.of(JP_NAGOYA, SHINKANSEN, zh = "岐阜羽島", ja = "岐阜羽島", en = "Gifu-Hashima", kana = "ぎふはしま", MEDIUM, reason = "羽島讀はしま（不濁成はじま）"),
            JapanCorridorPronunciation.of(JP_KANSAI, SHINKANSEN, zh = "米原", ja = "米原", en = "Maibara", kana = "まいばら", HIGH, reason = "米讀まい、原濁成ばら：まいばら；町名讀まいはら，也常被念成よねはら"),
            JapanCorridorPronunciation.of(JP_KANSAI, SHINKANSEN, zh = "京都", ja = "京都", en = "Kyoto", kana = "きょうと", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_KANSAI, SHINKANSEN, zh = "新大阪", ja = "新大阪", en = "Shin-Osaka", kana = "しんおおさか", LOW, reason = "一般讀法；東海道與山陽新幹線的接點"),
            JapanCorridorPronunciation.of(JP_KANSAI, SHINKANSEN, zh = "新神戶", ja = "新神戸", en = "Shin-Kobe", kana = "しんこうべ", MEDIUM, reason = "神戸讀こうべ（熟字訓，不是かんべ）"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "西明石", ja = "西明石", en = "Nishi-Akashi", kana = "にしあかし", MEDIUM, reason = "明石讀あかし（不是めいせき）"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "姬路", ja = "姫路", en = "Himeji", kana = "ひめじ", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "相生", ja = "相生", en = "Aioi", kana = "あいおい", HIGH, zhOverride = "香生", reason = "相生讀あいおい（不是そうせい、あいしょう）；中文語音的「相」可能念成去聲，改送同音的「香生」"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "岡山", ja = "岡山", en = "Okayama", kana = "おかやま", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "新倉敷", ja = "新倉敷", en = "Shin-Kurashiki", kana = "しんくらしき", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "福山", ja = "福山", en = "Fukuyama", kana = "ふくやま", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "新尾道", ja = "新尾道", en = "Shin-Onomichi", kana = "しんおのみち", HIGH, reason = "尾道讀おのみち：字面沒有的「の」要補上"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "三原", ja = "三原", en = "Mihara", kana = "みはら", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "東廣島", ja = "東広島", en = "Higashi-Hiroshima", kana = "ひがしひろしま", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(JP_SANYO, SHINKANSEN, zh = "廣島", ja = "広島", en = "Hiroshima", kana = "ひろしま", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "新岩國", ja = "新岩国", en = "Shin-Iwakuni", kana = "しんいわくに", MEDIUM, reason = "岩国讀いわくに（国讀くに，不是こく）"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "德山", ja = "徳山", en = "Tokuyama", kana = "とくやま", LOW, reason = "一般讀法；播報表已把中文寫法「德山」轉成日文「徳山」"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "新山口", ja = "新山口", en = "Shin-Yamaguchi", kana = "しんやまぐち", LOW, reason = "一般讀法"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "厚狹", ja = "厚狭", en = "Asa", kana = "あさ", HIGH, reason = "厚讀あ、狭讀さ：あさ，兩字都不是常用讀法"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "新下關", ja = "新下関", en = "Shin-Shimonoseki", kana = "しんしものせき", MEDIUM, reason = "下関讀しものせき：字面沒有的「の」要補上"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "小倉", ja = "小倉", en = "Kokura", kana = "こくら", MEDIUM, reason = "北九州的小倉讀こくら，京都的小倉讀おぐら（同字異音）；播報表（決策 1201）已讀こくら"),
            JapanCorridorPronunciation.of(FUKUOKA, SHINKANSEN, zh = "博多", ja = "博多", en = "Hakata", kana = "はかた", LOW, reason = "一般讀法；播報表（決策 1201）註明日文語音念得對"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "聚樂園", ja = "聚楽園", en = "Shūrakuen", kana = "しゅうらくえん", HIGH, enDisplay = "Shurakuen", rows = listOf("TA07"), reason = "聚楽讀しゅうらく（不是じゅらく）：しゅうらくえん"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "常滑", ja = "常滑", en = "Tokoname", kana = "とこなめ", HIGH, rows = listOf("TA22"), reason = "滑讀なめ：とこなめ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "中部國際機場", ja = "中部国際空港", en = "Central Japan International Airport", kana = "ちゅうぶこくさいくうこう", MEDIUM, rows = listOf("TA24"), reason = "中文另寫「中部國際空港」（決策 1405 的 zhAlt）；日文讀稿用平假名"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "蒲郡", ja = "蒲郡", en = "Gamagōri", kana = "がまごおり", HIGH, enDisplay = "Gamagori", rows = listOf("CA47"), reason = "郡讀ごおり：がまごおり"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "大府", ja = "大府", en = "Ōbu", kana = "おおぶ", HIGH, enDisplay = "Obu", rows = listOf("CA60"), reason = "府濁成ぶ：おおぶ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "鶴舞", ja = "鶴舞", en = "Tsurumai", kana = "つるまい", HIGH, rows = listOf("CF02"), reason = "站名讀つるまい；同名的鶴舞公園讀つるま"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "勝川", ja = "勝川", en = "Kachigawa", kana = "かちがわ", HIGH, rows = listOf("CF06"), reason = "勝讀かち：かちがわ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "神領", ja = "神領", en = "Jinryō", kana = "じんりょう", HIGH, enDisplay = "Jinryo", rows = listOf("CF08"), reason = "じんりょう，不是かみりょう"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "近鐵富田", ja = "近鉄富田", en = "Kintetsu-Tomida", kana = "きんてつとみだ", HIGH, rows = listOf("E17"), reason = "富田讀とみだ（濁），不是とみた"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "白子", ja = "白子", en = "Shiroko", kana = "しろこ", HIGH, rows = listOf("E31"), reason = "しろこ，不是しらこ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "高畑", ja = "高畑", en = "Takabata", kana = "たかばた", HIGH, zhOverride = "高田", rows = listOf("H01"), reason = "畑是和製漢字，讀たかばた（濁）；中文語音改送「高田」，照決策 1201 花畑町的做法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "星丘", ja = "星ヶ丘", en = "Hoshigaoka", kana = "ほしがおか", MEDIUM, rows = listOf("H18"), reason = "ヶ讀が：ほしがおか；中文另寫「星ヶ丘」（zhAlt）"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "上社", ja = "上社", en = "Kamiyashiro", kana = "かみやしろ", HIGH, rows = listOf("H20"), reason = "社讀やしろ：かみやしろ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "藤丘", ja = "藤が丘", en = "Fujigaoka", kana = "ふじがおか", MEDIUM, rows = listOf("H22"), reason = "2004 年起站名寫作「藤が丘」（原「藤ヶ丘」）"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "上前津", ja = "上前津", en = "Kami-Maezu", kana = "かみまえづ", HIGH, rows = listOf("M03"), reason = "津濁成づ：かみまえづ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "名古屋城", ja = "名古屋城", en = "Nagoya-jō", kana = "なごやじょう", MEDIUM, enDisplay = "Nagoyajo", rows = listOf("M07"), reason = "2023-01-04 由「市役所」改名"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "八事", ja = "八事", en = "Yagoto", kana = "やごと", HIGH, rows = listOf("M20"), reason = "やごと，不是はちじ"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "新瑞橋", ja = "新瑞橋", en = "Aratamabashi", kana = "あらたまばし", HIGH, rows = listOf("M23"), reason = "瑞讀あらたま（熟字訓）：あらたまばし"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "笹島演奏廳", ja = "ささしまライブ", en = "Sasashima-raibu", kana = "ささしまらいぶ", MEDIUM, zhOverride = "替島演奏廳", rows = listOf("AN02"), reason = "官方英文採羅馬字 Sasashima-raibu；笹是和製漢字，中文語音改送「替島演奏廳」，照決策 1201 笹貫的做法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "港北", ja = "港北", en = "Kōhoku", kana = "こうほく", MEDIUM, enDisplay = "Kohoku", rows = listOf("AN07"), reason = "2022-03-12 由「名古屋競馬場前」改名"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "稻永", ja = "稲永", en = "Inaei", kana = "いなえい", HIGH, rows = listOf("AN09"), reason = "永讀えい：いなえい"),
            JapanCorridorPronunciation.of(JP_NAGOYA, NAGOYA_WAVE1, zh = "金城埠頭", ja = "金城ふ頭", en = "Kinjō-futō", kana = "きんじょうふとう", MEDIUM, enDisplay = "Kinjo-futo", rows = listOf("AN11"), reason = "ふ頭讀ふとう；中文另寫「金城ふ頭」（zhAlt）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "御徒町", ja = "御徒町", en = "Okachimachi", kana = "おかちまち", HIGH, rows = listOf("jreast:JY|JY04", "jreast:JK|JK29"), reason = "御徒讀おかち，不是ごと"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "鶯谷", ja = "鶯谷", en = "Uguisudani", kana = "うぐいすだに", HIGH, rows = listOf("jreast:JY|JY06", "jreast:JK|JK31"), reason = "うぐいすだに，谷讀だに"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "日暮里", ja = "日暮里", en = "Nippori", kana = "にっぽり", HIGH, rows = listOf("jreast:JY|JY07", "jreast:JK|JK32"), reason = "熟字訓にっぽり"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "西日暮里", ja = "西日暮里", en = "Nishi-Nippori", kana = "にしにっぽり", HIGH, rows = listOf("jreast:JY|JY08", "jreast:JK|JK33"), reason = "熟字訓にしにっぽり"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "駒込", ja = "駒込", en = "Komagome", kana = "こまごめ", MEDIUM, zhOverride = "駒入", rows = listOf("jreast:JY|JY10"), reason = "和別站讀音相套（決策 1477 的規則）；込是和製漢字，中文語音改送「駒入」"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "高田馬場", ja = "高田馬場", en = "Takadanobaba", kana = "たかだのばば", HIGH, rows = listOf("jreast:JY|JY15"), reason = "たかだのばば：田不濁、中間多一個の；和新馬場的「ばんば」不同"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "高輪Gateway", ja = "高輪ゲートウェイ", en = "Takanawa Gateway", kana = "たかなわげーとうぇい", HIGH, rows = listOf("jreast:JY|JY26", "jreast:JK|JK21"), reason = "漢字加外來語，讀稿用平假名たかなわげーとうぇい"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "田町", ja = "田町", en = "Tamachi", kana = "たまち", MEDIUM, rows = listOf("jreast:JY|JY27", "jreast:JK|JK22"), reason = "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "濱松町", ja = "浜松町", en = "Hamamatsucho", kana = "はままつちょう", MEDIUM, rows = listOf("jreast:JY|JY28", "jreast:JK|JK23"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "新橋", ja = "新橋", en = "Shimbashi", kana = "しんばし", HIGH, rows = listOf("jreast:JY|JY29", "jreast:JK|JK24", "jreast:JT|JT02", "metro:G|G08", "toei:A|A10", "jreast:JO|JO18"), reason = "しんばし，橋連濁；和中野新橋同字串，不可共用語音"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "有樂町", ja = "有楽町", en = "Yurakucho", kana = "ゆうらくちょう", MEDIUM, rows = listOf("jreast:JY|JY30", "jreast:JK|JK25"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "磯子", ja = "磯子", en = "Isogo", kana = "いそご", HIGH, rows = listOf("jreast:JK|JK06"), reason = "子濁成ご：いそご"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "山手", ja = "山手", en = "Yamate", kana = "やまて", HIGH, rows = listOf("jreast:JK|JK08"), reason = "根岸線的山手讀やまて，不是山手線的やまのて"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "石川町", ja = "石川町", en = "Ishikawacho", kana = "いしかわちょう", MEDIUM, rows = listOf("jreast:JK|JK09"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "櫻木町", ja = "桜木町", en = "Sakuragicho", kana = "さくらぎちょう", MEDIUM, rows = listOf("jreast:JK|JK11"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "大井町", ja = "大井町", en = "Oimachi", kana = "おおいまち", MEDIUM, rows = listOf("jreast:JK|JK19"), reason = "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "上中里", ja = "上中里", en = "Kami-Nakazato", kana = "かみなかざと", HIGH, rows = listOf("jreast:JK|JK35"), reason = "かみなかざと，里讀ざと"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "蕨", ja = "蕨", en = "Warabi", kana = "わらび", HIGH, rows = listOf("jreast:JK|JK41"), reason = "單字罕用字：わらび"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "與野", ja = "与野", en = "Yono", kana = "よの", HIGH, rows = listOf("jreast:JK|JK45"), reason = "よの，野讀の"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "御茶之水", ja = "御茶ノ水", en = "Ochanomizu", kana = "おちゃのみず", HIGH, rows = listOf("jreast:JC|JC03", "metro:M|M20"), reason = "御讀お、ノ讀の：おちゃのみず"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "四谷", ja = "四ツ谷", en = "Yotsuya", kana = "よつや", HIGH, rows = listOf("jreast:JC|JC04", "metro:M|M12"), reason = "JR 和丸ノ内線寫「四ツ谷」，丸ノ内線四谷三丁目寫「四谷」：同音異寫，讀稿核對"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "中野", ja = "中野", en = "Nakano", kana = "なかの", MEDIUM, rows = listOf("jreast:JC|JC06"), reason = "和別站讀音相套（決策 1477 的規則）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "阿佐谷", ja = "阿佐ケ谷", en = "Asagaya", kana = "あさがや", MEDIUM, rows = listOf("jreast:JC|JC08"), reason = "ケ讀が（決策 1477 的規則）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "吉祥寺", ja = "吉祥寺", en = "Kichijoji", kana = "きちじょうじ", HIGH, rows = listOf("jreast:JC|JC11"), reason = "きちじょうじ，不是きっしょうじ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "國立", ja = "国立", en = "Kunitachi", kana = "くにたち", HIGH, rows = listOf("jreast:JC|JC18"), reason = "くにたち，不是こくりつ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "豐田", ja = "豊田", en = "Toyoda", kana = "とよだ", HIGH, rows = listOf("jreast:JC|JC21"), reason = "中央線的豊田讀とよだ，愛知的豊田讀とよた"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "日本橋", ja = "日本橋", en = "Nihombashi", kana = "にほんばし", HIGH, rows = listOf("metro:G|G11", "toei:A|A13"), reason = "東京讀にほんばし，大阪的日本橋讀にっぽんばし（同字異音）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "末廣町", ja = "末広町", en = "Suehirocho", kana = "すえひろちょう", MEDIUM, rows = listOf("metro:G|G14"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "稻荷町", ja = "稲荷町", en = "Inaricho", kana = "いなりちょう", MEDIUM, rows = listOf("metro:G|G17"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "田原町", ja = "田原町", en = "Tawaramachi", kana = "たわらまち", HIGH, rows = listOf("metro:G|G18"), reason = "たわらまち，不是たはらちょう"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "南阿佐谷", ja = "南阿佐ケ谷", en = "Minami-Asagaya", kana = "みなみあさがや", MEDIUM, rows = listOf("metro:M|M02"), reason = "ケ讀が（決策 1477 的規則）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "中野坂上", ja = "中野坂上", en = "Nakano-Sakaue", kana = "なかのさかうえ", MEDIUM, rows = listOf("metro:M|M06", "metro:M|m06"), reason = "丸ノ内線本線 M06 與方南町支線 m06 的接點：一個語音鍵、兩個站碼"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "新宿御苑前", ja = "新宿御苑前", en = "Shinjuku-Gyoemmae", kana = "しんじゅくぎょえんまえ", HIGH, rows = listOf("metro:M|M10"), reason = "御苑讀ぎょえん"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "四谷三丁目", ja = "四谷三丁目", en = "Yotsuya-Sanchome", kana = "よつやさんちょうめ", HIGH, rows = listOf("metro:M|M11"), reason = "寫「四谷」不帶ツ，和四ツ谷同音異寫；丁目讀ちょうめ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "霞關", ja = "霞ケ関", en = "Kasumigaseki", kana = "かすみがせき", MEDIUM, rows = listOf("metro:M|M15"), reason = "ケ讀が（決策 1477 的規則）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "大手町", ja = "大手町", en = "Otemachi", kana = "おおてまち", MEDIUM, rows = listOf("metro:M|M18"), reason = "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "淡路町", ja = "淡路町", en = "Awajicho", kana = "あわじちょう", MEDIUM, rows = listOf("metro:M|M19"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "茗荷谷", ja = "茗荷谷", en = "Myogadani", kana = "みょうがだに", HIGH, rows = listOf("metro:M|M23"), reason = "みょうがだに，谷讀だに"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "方南町", ja = "方南町", en = "Honancho", kana = "ほうなんちょう", MEDIUM, rows = listOf("metro:M|m03"), reason = "方南町支線終點，站碼小寫 m03"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "中野富士見町", ja = "中野富士見町", en = "Nakano-Fujimicho", kana = "なかのふじみちょう", MEDIUM, rows = listOf("metro:M|m04"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "中野新橋", ja = "中野新橋", en = "Nakano-Shimbashi", kana = "なかのしんばし", MEDIUM, rows = listOf("metro:M|m05"), reason = "含「新橋」兩字，播報不可截成新橋"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "馬込", ja = "馬込", en = "Magome", kana = "まごめ", MEDIUM, zhOverride = "馬入", rows = listOf("toei:A|A02"), reason = "和別站讀音相套（決策 1477 的規則）；込是和製漢字，中文語音改送「馬入」"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "中延", ja = "中延", en = "Nakanobu", kana = "なかのぶ", HIGH, rows = listOf("toei:A|A03"), reason = "なかのぶ；和中野（なかの）讀音相套"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "戶越", ja = "戸越", en = "Togoshi", kana = "とごし", HIGH, rows = listOf("toei:A|A04"), reason = "とごし，越濁成ごし"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "三田", ja = "三田", en = "Mita", kana = "みた", HIGH, rows = listOf("toei:A|A08"), reason = "東京讀みた，京阪神三田讀さんだ（同字異音）；和三鷹（みたか）只差一音"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "大門", ja = "大門", en = "Daimon", kana = "だいもん", HIGH, rows = listOf("toei:A|A09"), reason = "だいもん，不是おおもん"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "寶町", ja = "宝町", en = "Takaracho", kana = "たからちょう", MEDIUM, rows = listOf("toei:A|A12"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "人形町", ja = "人形町", en = "Ningyocho", kana = "にんぎょうちょう", MEDIUM, rows = listOf("toei:A|A14"), reason = "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "東日本橋", ja = "東日本橋", en = "Higashi-Nihombashi", kana = "ひがしにほんばし", HIGH, rows = listOf("toei:A|A15"), reason = "ひがしにほんばし，日本橋同字異音"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "淺草橋", ja = "浅草橋", en = "Asakusabashi", kana = "あさくさばし", HIGH, rows = listOf("toei:A|A16"), reason = "あさくさばし，橋連濁；和浅草不同站"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "本所吾妻橋", ja = "本所吾妻橋", en = "Honjo-Azumabashi", kana = "ほんじょあづまばし", HIGH, rows = listOf("toei:A|A19"), reason = "吾妻讀あづま（づ不是ず）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "押上", ja = "押上", en = "Oshiage", kana = "おしあげ", HIGH, rows = listOf("toei:A|A20"), reason = "おしあげ，上讀あげ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "北品川", ja = "北品川", en = "Kitashinagawa", kana = "きたしながわ", MEDIUM, rows = listOf("keikyu:KK|KK02"), reason = "在品川站的南邊，播報方向容易說錯"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "新馬場", ja = "新馬場", en = "Shimbamba", kana = "しんばんば", HIGH, rows = listOf("keikyu:KK|KK03"), reason = "しんばんば；和高田馬場的「ばば」不同"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "鮫洲", ja = "鮫洲", en = "Samezu", kana = "さめず", HIGH, rows = listOf("keikyu:KK|KK05"), reason = "さめず，洲讀ず"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "立會川", ja = "立会川", en = "Tachiaigawa", kana = "たちあいがわ", HIGH, rows = listOf("keikyu:KK|KK06"), reason = "会讀あい：たちあいがわ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "大森町", ja = "大森町", en = "Omorimachi", kana = "おおもりまち", MEDIUM, rows = listOf("keikyu:KK|KK09"), reason = "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "京急蒲田", ja = "京急蒲田", en = "Keikyu Kamata", kana = "けいきゅうかまた", MEDIUM, rows = listOf("keikyu:KK|KK11"), reason = "和 JR 蒲田不同站"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "雜色", ja = "雑色", en = "Zoshiki", kana = "ぞうしき", HIGH, rows = listOf("keikyu:KK|KK18"), reason = "ぞうしき，不是ざっしょく"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "京急川崎", ja = "京急川崎", en = "Keikyu Kawasaki", kana = "けいきゅうかわさき", MEDIUM, rows = listOf("keikyu:KK|KK20"), reason = "和 JR 川崎不同站"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "八丁畷", ja = "八丁畷", en = "Hatchonawate", kana = "はっちょうなわて", HIGH, rows = listOf("keikyu:KK|KK27"), reason = "畷為罕用字：はっちょうなわて"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "花月總持寺", ja = "花月総持寺", en = "Kagetsu-Sojiji", kana = "かげつそうじじ", HIGH, rows = listOf("keikyu:KK|KK30"), reason = "持讀じ：かげつそうじじ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "生麥", ja = "生麦", en = "Namamugi", kana = "なまむぎ", HIGH, rows = listOf("keikyu:KK|KK31"), reason = "なまむぎ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "神奈川新町", ja = "神奈川新町", en = "Kanagawa-Shimmachi", kana = "かながわしんまち", MEDIUM, rows = listOf("keikyu:KK|KK34"), reason = "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "糀谷", ja = "糀谷", en = "Kojiya", kana = "こうじや", HIGH, zhOverride = "麴谷", rows = listOf("keikyu:KK-airport|KK12"), reason = "糀為和製漢字：こうじや；和麹町（こうじまち）同音異字；中文語音改送「麴谷」"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "天空橋", ja = "天空橋", en = "Tenkubashi", kana = "てんくうばし", HIGH, rows = listOf("keikyu:KK-airport|KK15"), reason = "てんくうばし，橋連濁"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "羽田機場第3航廈", ja = "羽田空港第3ターミナル", en = "Haneda Airport Terminal 3", kana = "はねだくうこうだいさんたーみなる", HIGH, rows = listOf("keikyu:KK-airport|KK16"), reason = "數字念成だいさん；和第1・第2ターミナル只差一個數字"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "羽田機場第1、第2航廈", ja = "羽田空港第1・第2ターミナル", en = "Haneda Airport Terminal 1 and 2", kana = "はねだくうこうだいいち・だいにたーみなる", HIGH, rows = listOf("keikyu:KK-airport|KK17"), reason = "數字念成だいいち・だいに；和第3ターミナル只差一個數字"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "保土谷", ja = "保土ケ谷", en = "Hodogaya", kana = "ほどがや", HIGH, rows = listOf("jreast:JO|JO12"), reason = "ケ讀が：ほどがや"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "祐天寺", ja = "祐天寺", en = "Yutenji", kana = "ゆうてんじ", HIGH, rows = listOf("tokyu:TY|TY04"), reason = "ゆうてんじ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "妙蓮寺", ja = "妙蓮寺", en = "Myorenji", kana = "みょうれんじ", HIGH, rows = listOf("tokyu:TY|TY17"), reason = "みょうれんじ"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "白樂", ja = "白楽", en = "Hakuraku", kana = "はくらく", HIGH, rows = listOf("tokyu:TY|TY18"), reason = "はくらく，不是しらく"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "東白樂", ja = "東白楽", en = "Higashi-Hakuraku", kana = "ひがしはくらく", HIGH, rows = listOf("tokyu:TY|TY19"), reason = "ひがしはくらく"),
            JapanCorridorPronunciation.of(JP_TOKYO, TOKYO_WAVE12, zh = "反町", ja = "反町", en = "Tammachi", kana = "たんまち", HIGH, rows = listOf("tokyu:TY|TY20"), reason = "たんまち，不是そりまち"),
            JapanCorridorPronunciation.of(JP_TOKYO, OUTSIDE_WAVE, zh = "馬喰町", ja = "馬喰町", en = "Bakurocho", kana = "ばくろちょう", HIGH, reason = "東京 Wave 1＋2 以外，決策 1477 已記讀音（namedOutOfScope）：馬喰讀ばくろ"),
            JapanCorridorPronunciation.of(JP_TOKYO, OUTSIDE_WAVE, zh = "麴町", ja = "麹町", en = "Kojimachi", kana = "こうじまち", HIGH, reason = "東京 Wave 1＋2 以外，決策 1477 已記讀音（namedOutOfScope）：和糀谷（こうじや）同音異字"),
            JapanCorridorPronunciation.of(JP_NAGOYA, OUTSIDE_WAVE, zh = "大須觀音", ja = "大須観音", en = "Osu Kannon", kana = "おおすかんのん", MEDIUM, reason = "名古屋 Wave 1 以外（鶴舞線）：大須讀おおす，観音讀かんのん"),
            JapanCorridorPronunciation.of(JP_NAGOYA, OUTSIDE_WAVE, zh = "御器所", ja = "御器所", en = "Gokiso", kana = "ごきそ", HIGH, reason = "名古屋 Wave 1 以外（鶴舞線、櫻通線）：御讀ご、器讀き、所讀そ，三字都不是常用讀法"),
            JapanCorridorPronunciation.of(JP_NAGOYA, OUTSIDE_WAVE, zh = "吹上", ja = "吹上", en = "Fukiage", kana = "ふきあげ", MEDIUM, reason = "名古屋 Wave 1 以外（櫻通線）：上讀あげ（不是うえ、かみ）"),
        )

        val standardLanguages: List<JapanCorridorLanguageRules> = listOf(
            JapanCorridorLanguageRules(language = JA, voice = "ja-JP", leftDoor = "左側", rightDoor = "右側", listSeparator = "、", listFinalSeparator = "、", sentenceSeparator = ""),
            JapanCorridorLanguageRules(language = ZH_HANT, voice = "zh-TW", leftDoor = "左", rightDoor = "右", listSeparator = "、", listFinalSeparator = "、", sentenceSeparator = ""),
            JapanCorridorLanguageRules(language = EN, voice = "en-US", leftDoor = "left", rightDoor = "right", listSeparator = ", ", listFinalSeparator = " and ", sentenceSeparator = " "),
        )

        val standardTemplates: List<JapanCorridorTemplate> = listOf(
            JapanCorridorTemplate(APPROACHING_STATION, JA, body = "まもなく、{station}です。", doorSentence = "お出口は{door}です。"),
            JapanCorridorTemplate(APPROACHING_STATION, ZH_HANT, body = "列車即將抵達{station}。", doorSentence = "請由{door}側車門下車。"),
            JapanCorridorTemplate(APPROACHING_STATION, EN, body = "We will soon arrive at {station}.", doorSentence = "The doors on the {door} side will open."),
            JapanCorridorTemplate(APPROACHING_INTERCHANGE, JA, body = "まもなく、{station}です。{transfers}は、お乗り換えです。", doorSentence = "お出口は{door}です。"),
            JapanCorridorTemplate(APPROACHING_INTERCHANGE, ZH_HANT, body = "列車即將抵達{station}，要轉乘{transfers}的旅客，請在本站下車。", doorSentence = "請由{door}側車門下車。"),
            JapanCorridorTemplate(APPROACHING_INTERCHANGE, EN, body = "We will soon arrive at {station}. Please change here for {transfers}.", doorSentence = "The doors on the {door} side will open."),
            JapanCorridorTemplate(
                SHINKANSEN_THROUGH_BORDER, JA,
                body = "この列車は、まもなく{corridor}に入ります。次は、{station}に停まります。",
                bodyWithTunnel = "この列車は、まもなく{tunnel}を通過し、{corridor}に入ります。次は、{station}に停まります。",
                doorSentence = null,
            ),
            JapanCorridorTemplate(
                SHINKANSEN_THROUGH_BORDER, ZH_HANT,
                body = "本列車即將進入{corridor}。下一停靠站，{station}。",
                bodyWithTunnel = "本列車即將通過{tunnel}，進入{corridor}。下一停靠站，{station}。",
                doorSentence = null,
            ),
            JapanCorridorTemplate(
                SHINKANSEN_THROUGH_BORDER, EN,
                body = "This train will soon enter the {corridor}. The next stop is {station}.",
                bodyWithTunnel = "This train will soon pass through the {tunnel} and enter the {corridor}. The next stop is {station}.",
                doorSentence = null,
            ),
            JapanCorridorTemplate(TERMINATING_STATION, JA, body = "まもなく、終点、{station}です。お忘れ物のないよう、ご注意ください。", doorSentence = "お出口は{door}です。"),
            JapanCorridorTemplate(TERMINATING_STATION, ZH_HANT, body = "列車即將抵達終點站{station}，請記得攜帶您的隨身物品。", doorSentence = "請由{door}側車門下車。"),
            JapanCorridorTemplate(TERMINATING_STATION, EN, body = "We will soon make our final stop at {station}. Please make sure you have all your belongings with you.", doorSentence = "The doors on the {door} side will open."),
        )

        val standardCorridors: List<JapanCorridorLine> = listOf(
            JapanCorridorLine(id = "tokaido-shinkansen", systemID = "tokaidoshinkansen", name = JapanCorridorLocalizedName(ja = "東海道新幹線", zhHant = "東海道新幹線", en = "Tokaido Shinkansen line")),
            JapanCorridorLine(id = "sanyo-shinkansen", systemID = "sanyoshinkansen", name = JapanCorridorLocalizedName(ja = "山陽新幹線", zhHant = "山陽新幹線", en = "Sanyo Shinkansen line")),
            JapanCorridorLine(id = "kyushu-shinkansen", systemID = "kyushushinkansen", name = JapanCorridorLocalizedName(ja = "九州新幹線", zhHant = "九州新幹線", en = "Kyushu Shinkansen line")),
        )

        val standardAreas: List<JapanCorridorArea> = listOf(
            JapanCorridorArea(regionID = JP_TOKYO, name = JapanCorridorLocalizedName(ja = "首都圏", zhHant = "首都圈", en = "Tokyo area")),
            JapanCorridorArea(regionID = JP_NAGOYA, name = JapanCorridorLocalizedName(ja = "東海地方", zhHant = "東海地區", en = "Tokai area")),
            JapanCorridorArea(regionID = JP_KANSAI, name = JapanCorridorLocalizedName(ja = "関西地方", zhHant = "關西地區", en = "Kansai area")),
            JapanCorridorArea(regionID = JP_SANYO, name = JapanCorridorLocalizedName(ja = "山陽地方", zhHant = "山陽地區", en = "Sanyo area")),
            JapanCorridorArea(regionID = FUKUOKA, name = JapanCorridorLocalizedName(ja = "九州・山口地方", zhHant = "九州與山口地區", en = "Kyushu and Yamaguchi area")),
        )

        val standardTunnels: List<JapanCorridorTunnel> = listOf(
            JapanCorridorTunnel(id = "tokaido-shin-tanna-tunnel", portalID = "portal-tokaido-east", jaName = "新丹那トンネル", jaSpoken = "しんたんなトンネル", zhName = "新丹那隧道", enName = "Shin-Tanna Tunnel"),
            JapanCorridorTunnel(id = "sanyo-rokko-tunnel", portalID = null, jaName = "六甲トンネル", jaSpoken = "ろっこうトンネル", zhName = "六甲隧道", enName = "Rokko Tunnel"),
            JapanCorridorTunnel(id = "sanyo-kobe-tunnel", portalID = "portal-sanyo-kansai", jaName = "神戸トンネル", jaSpoken = "こうべトンネル", zhName = "神戶隧道", enName = "Kobe Tunnel"),
            JapanCorridorTunnel(id = "sanyo-iwakuni-tunnel", portalID = "portal-kanmon", jaName = "岩国トンネル", jaSpoken = "いわくにトンネル", zhName = "岩國隧道", enName = "Iwakuni Tunnel"),
            JapanCorridorTunnel(id = "sanyo-shin-kanmon-tunnel", portalID = null, jaName = "新関門トンネル", jaSpoken = "しんかんもんトンネル", zhName = "新關門隧道", enName = "Shin-Kanmon Tunnel"),
        )

        val standardScriptMarkers = JapanCorridorScriptMarkers(
            zhOnly = "國鐵點廣濱戶櫻樂關轉乘將靜豐會總與寶淺稻雜麥觀區圈攜帶隨廳驛狹德姬橫號您",
            jaOnly = "国鉄点広浜戸桜楽関転乗将静豊会総与宝浅稲雑麦観区圏携帯随庁駅狭徳姫横号込畑糀笹栄",
        )

        val standardBorders: List<JapanCorridorBorder> = listOf(
            JapanCorridorBorder(portalID = "portal-kanmon", fromRegion = FUKUOKA, toRegion = JP_SANYO, tunnelID = "sanyo-iwakuni-tunnel", corridorID = "sanyo-shinkansen"),
            JapanCorridorBorder(portalID = "portal-sanyo-kansai", fromRegion = JP_SANYO, toRegion = JP_KANSAI, tunnelID = "sanyo-kobe-tunnel", corridorID = "sanyo-shinkansen"),
            JapanCorridorBorder(portalID = "portal-tokaido-central", fromRegion = JP_KANSAI, toRegion = JP_NAGOYA, tunnelID = null, corridorID = "tokaido-shinkansen"),
            JapanCorridorBorder(portalID = "portal-tokaido-east", fromRegion = JP_NAGOYA, toRegion = JP_TOKYO, tunnelID = "tokaido-shin-tanna-tunnel", corridorID = "tokaido-shinkansen"),
        )

        val STANDARD = JapanCorridorAnnouncementSpec(
            version = 1,
            decision = 1487,
            entries = standardEntries,
            shinkansenOrder = standardEntries.filter { it.source == SHINKANSEN }.map { it.stationKey },
            languages = standardLanguages,
            templates = standardTemplates,
            corridors = standardCorridors,
            areas = standardAreas,
            tunnels = standardTunnels,
            borders = standardBorders,
            scriptMarkers = standardScriptMarkers,
        )

        // endregion
    }
}
