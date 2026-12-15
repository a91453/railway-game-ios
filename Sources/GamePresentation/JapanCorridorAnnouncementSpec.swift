// Decision 1487 (JAPAN-CORRIDOR-TTS-ANNOUNCEMENT-SPEC): the spoken forms
// of the hard station names of Japan's five regions (Tokyo, Nagoya,
// Kansai, Sanyo and Kyushu) and the four in-car announcements built from
// them in Japanese, Traditional Chinese and English
// (`tools/japan-corridor/tts_announcement_spec.json`, row for row).
//
// With them: the 35 Tokaido and Sanyo Shinkansen stations, every medium-
// and high-risk voice key of decision 1476's Nagoya Wave 1 and decision
// 1478's Tokyo Wave 1 and 2, and five names outside those waves; what each
// voice is given for a station (``JapanCorridorAnnouncementSpec/spokenText(forStationKey:language:)``);
// the sentences (``JapanCorridorAnnouncementSpec/renderAnnouncement(kind:stationKey:language:doorSide:transferLines:nextCorridorName:tunnelName:)``),
// each held to its language's script; and the checks that hold the table
// to the two wave specs, the PLATEAU stations, the border portals and
// ``CabAnnouncerPronunciation``.
//
// Data and checks only: nothing here changes ``CabAnnouncerPronunciation``,
// `CabAnnouncer`, a map pack, a save or GameCore.
// `JapanCorridorAnnouncementTests` holds it to the JSON.

import Foundation
import GameCore

/// How likely a Japanese voice is to misread a name: high and medium are
/// given the reading in hiragana, low the name itself.
enum JapanCorridorTTSRisk: String, Hashable, Sendable, Codable, CaseIterable {
    case high
    case medium
    case low
}

/// The three announcement languages and the voice each is spoken in.
enum JapanCorridorLanguage: String, Hashable, Sendable, Codable, CaseIterable {
    case ja
    case zhHant
    case en

    init(_ language: DisplayLanguage) {
        switch language {
        case .japanese: self = .ja
        case .traditionalChinese: self = .zhHant
        case .english: self = .en
        }
    }
}

/// The side the doors open on.
enum JapanCorridorDoorSide: String, Hashable, Sendable, Codable, CaseIterable {
    case left
    case right
}

/// The four announcements.
enum JapanCorridorAnnouncementKind: String, Hashable, Sendable, Codable, CaseIterable {
    /// The next stop, and the side its doors open on.
    case approachingStation
    /// The next stop and the lines to change to there.
    case approachingInterchange
    /// A Shinkansen running on into the next region or line, perhaps
    /// through a long tunnel, and its next stop.
    case shinkansenThroughBorder
    /// The last stop.
    case terminatingStation
}

/// Where an entry's reading comes from.
enum JapanCorridorEntrySource: String, Hashable, Sendable, Codable, CaseIterable {
    case shinkansen = "tokaido-sanyo-shinkansen"
    case nagoyaWave1 = "nagoya-wave1"
    case tokyoWave12 = "tokyo-wave12"
    /// A name named in a region's research but on none of its wave's lines.
    case outsideWave = "outside-wave"
}

/// A name in the three languages.
struct JapanCorridorLocalizedName: Hashable, Sendable, Codable {
    var ja: String
    var zhHant: String
    var en: String

    func text(_ language: JapanCorridorLanguage) -> String {
        switch language {
        case .ja: ja
        case .zhHant: zhHant
        case .en: en
        }
    }
}

/// One station's names and what each voice is given for it.
struct JapanCorridorPronunciation: Hashable, Sendable, Codable {
    /// `<regionID>:<jaName>`: one name read two ways in two regions
    /// (Tokyo's 日本橋 にほんばし, Osaka's にっぽんばし) is two keys.
    var stationKey: String
    var regionID: RegionID
    var source: JapanCorridorEntrySource
    var zhName: String
    var jaName: String
    var enName: String
    /// The reading: hiragana, the long-vowel mark and the middle dot.
    var jaHiragana: String
    var jaRisk: JapanCorridorTTSRisk
    /// A Chinese voice's homophone, where `zhName` is misread.
    var zhOverride: String?
    /// The English the voice is given: ASCII only.
    var enDisplay: String
    var riskReason: String
    /// The rows the name stands for: Nagoya's station codes, Tokyo's
    /// `<line>|<code>`; empty elsewhere.
    var sourceRows: [String]

    init(
        _ regionID: RegionID, _ source: JapanCorridorEntrySource, zh: String, ja: String, en: String, kana: String,
        _ jaRisk: JapanCorridorTTSRisk, zhOverride: String? = nil, enDisplay: String? = nil, rows: [String] = [], reason: String
    ) {
        self.stationKey = "\(regionID.rawValue):\(ja)"
        self.regionID = regionID
        self.source = source
        self.zhName = zh
        self.jaName = ja
        self.enName = en
        self.jaHiragana = kana
        self.jaRisk = jaRisk
        self.zhOverride = zhOverride
        self.enDisplay = enDisplay ?? en
        self.riskReason = reason
        self.sourceRows = rows
    }

    /// What `language`'s voice is given.
    func spoken(_ language: JapanCorridorLanguage) -> String {
        switch language {
        case .ja: jaRisk == .low ? jaName : jaHiragana
        case .zhHant: zhOverride ?? zhName
        case .en: enDisplay
        }
    }
}

/// A language's door words and how it lists lines and joins sentences.
struct JapanCorridorLanguageRules: Hashable, Sendable, Codable {
    var language: JapanCorridorLanguage
    /// The voice's BCP 47 identifier.
    var voice: String
    var leftDoor: String
    var rightDoor: String
    var listSeparator: String
    /// Between the last two of a list.
    var listFinalSeparator: String
    var sentenceSeparator: String

    func door(_ side: JapanCorridorDoorSide) -> String { side == .left ? leftDoor : rightDoor }

    /// `names` as one list: `A`, `A and B`, `A, B and C`.
    func list(_ names: [String]) -> String {
        guard let last = names.last else { return "" }
        let head = names.dropLast()
        return head.isEmpty ? last : head.joined(separator: listSeparator) + listFinalSeparator + last
    }
}

/// One announcement in one language: `{station}`, `{transfers}`,
/// `{corridor}`, `{tunnel}` and `{door}` are filled in.
struct JapanCorridorTemplate: Hashable, Sendable, Codable {
    var kind: JapanCorridorAnnouncementKind
    var language: JapanCorridorLanguage
    var body: String
    /// The through-border sentence when a tunnel is named.
    var bodyWithTunnel: String?
    /// Added after the body when the door side is known.
    var doorSentence: String?

    init(_ kind: JapanCorridorAnnouncementKind, _ language: JapanCorridorLanguage, body: String, bodyWithTunnel: String? = nil, doorSentence: String?) {
        self.kind = kind
        self.language = language
        self.body = body
        self.bodyWithTunnel = bodyWithTunnel
        self.doorSentence = doorSentence
    }
}

/// A Shinkansen line a train runs on to.
struct JapanCorridorLine: Hashable, Sendable, Codable {
    var id: String
    /// The system ``BorderPortalSpec/systemIDs`` names.
    var systemID: String
    var name: JapanCorridorLocalizedName
}

/// What a region is called when a train enters it.
struct JapanCorridorArea: Hashable, Sendable, Codable {
    var regionID: RegionID
    var name: JapanCorridorLocalizedName
}

/// A long tunnel a through announcement may name.
struct JapanCorridorTunnel: Hashable, Sendable, Codable {
    /// The portal's ``BorderPortalSpec/tunnelSectionID`` where it has one.
    var id: String
    var portalID: String?
    var jaName: String
    /// What the Japanese voice is given.
    var jaSpoken: String
    var zhName: String
    var enName: String

    var spokenName: JapanCorridorLocalizedName { .init(ja: jaSpoken, zhHant: zhName, en: enName) }
}

/// A border portal the Shinkansen crosses, the line beyond it and its
/// tunnel.
struct JapanCorridorBorder: Hashable, Sendable, Codable {
    var portalID: String
    var fromRegion: RegionID
    var toRegion: RegionID
    var tunnelID: String?
    var corridorID: String
}

/// Glyphs only one of the two languages writes: Traditional Chinese
/// forms Japanese writes otherwise (國, 鐵, 點), and Japanese new forms
/// and Japan-made characters Traditional Chinese writes otherwise or not
/// at all (国, 鉄, 点, 込, 畑).
struct JapanCorridorScriptMarkers: Hashable, Sendable, Codable {
    var zhOnly: String
    var jaOnly: String
}

/// What the checks find wrong.
enum JapanCorridorAnnouncementProblem: Hashable, Sendable {
    case duplicateKey(String)
    case keyMismatch(String)
    case emptyField(String)
    case notReading(String)
    case zhHasKana(String)
    case enNotLatin(String)
    case enDisplayNotASCII(String)
    case overrideUnchanged(String)
    case nameClash(String)
    case countMismatch(String)
    case template(String)
    case order(String)
    case border(String)
    case missingWaveEntry(String)
    case extraWaveEntry(String)
    case waveMismatch(String, String)
    case outsideWaveCollides(String)
    case plateauMismatch(String)
    case announcerConflict(String)
    case script(String)
}

struct JapanCorridorAnnouncementSpec: Hashable, Sendable, Codable {
    var version: Int
    var decision: Int
    var entries: [JapanCorridorPronunciation]
    /// The Shinkansen's stations, Tokyo to Hakata.
    var shinkansenOrder: [String]
    var languages: [JapanCorridorLanguageRules]
    var templates: [JapanCorridorTemplate]
    var corridors: [JapanCorridorLine]
    var areas: [JapanCorridorArea]
    var tunnels: [JapanCorridorTunnel]
    var borders: [JapanCorridorBorder]
    var scriptMarkers: JapanCorridorScriptMarkers

    /// The regions the table covers.
    static let regions: [RegionID] = [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]
    static let expectedEntries = 136
    static let expectedBySource: [JapanCorridorEntrySource: Int] = [.shinkansen: 35, .nagoyaWave1: 22, .tokyoWave12: 74, .outsideWave: 5]
    static let expectedByRisk: [JapanCorridorTTSRisk: Int] = [.high: 70, .medium: 44, .low: 22]
    static let expectedZhOverrides = 6
    static let placeholders = ["{station}", "{transfers}", "{corridor}", "{tunnel}", "{door}"]

    static let standard = JapanCorridorAnnouncementSpec(
        version: 1, decision: 1487, entries: standardEntries,
        shinkansenOrder: standardEntries.filter { $0.source == .shinkansen }.map(\.stationKey),
        languages: standardLanguages, templates: standardTemplates, corridors: standardCorridors,
        areas: standardAreas, tunnels: standardTunnels, borders: standardBorders, scriptMarkers: standardScriptMarkers
    )

    // MARK: - Lookup

    func entry(forStationKey key: String) -> JapanCorridorPronunciation? { entries.first { $0.stationKey == key } }

    func languageRules(for language: JapanCorridorLanguage) -> JapanCorridorLanguageRules? {
        languages.first { $0.language == language }
    }

    func templateFor(_ kind: JapanCorridorAnnouncementKind, _ language: JapanCorridorLanguage) -> JapanCorridorTemplate? {
        templates.first { $0.kind == kind && $0.language == language }
    }

    func corridorNamed(_ id: String) -> JapanCorridorLine? { corridors.first { $0.id == id } }

    func tunnelNamed(_ id: String) -> JapanCorridorTunnel? { tunnels.first { $0.id == id } }

    func areaOf(_ region: RegionID) -> JapanCorridorArea? { areas.first { $0.regionID == region } }

    /// What `language`'s voice is given for the station: the reading for a
    /// medium- or high-risk name in Japanese, the homophone where Chinese
    /// has one, the ASCII spelling in English. `nil` for a key not in the
    /// table.
    func spokenText(forStationKey key: String, language: JapanCorridorLanguage) -> String? {
        entry(forStationKey: key)?.spoken(language)
    }

    // MARK: - Announcements

    /// One announcement, or `nil` when the station is not in the table, an
    /// interchange has no line to change to, a through announcement has no
    /// line or area to enter, or the sentence would hold another
    /// language's script (a name passed in the wrong language).
    func renderAnnouncement(
        kind: JapanCorridorAnnouncementKind, stationKey: String, language: JapanCorridorLanguage,
        doorSide: JapanCorridorDoorSide? = nil, transferLines: [JapanCorridorLocalizedName] = [],
        nextCorridorName: JapanCorridorLocalizedName? = nil, tunnelName: JapanCorridorLocalizedName? = nil
    ) -> String? {
        guard let station = spokenText(forStationKey: stationKey, language: language),
              let form = templateFor(kind, language),
              let rules = languageRules(for: language)
        else { return nil }
        var text = form.body
        switch kind {
        case .approachingInterchange:
            guard !transferLines.isEmpty else { return nil }
            text = text.replacingOccurrences(of: "{transfers}", with: rules.list(transferLines.map { $0.text(language) }))
        case .shinkansenThroughBorder:
            guard let corridor = nextCorridorName else { return nil }
            if let tunnel = tunnelName, let withTunnel = form.bodyWithTunnel {
                text = withTunnel.replacingOccurrences(of: "{tunnel}", with: tunnel.text(language))
            }
            text = text.replacingOccurrences(of: "{corridor}", with: corridor.text(language))
        case .approachingStation, .terminatingStation:
            break
        }
        text = text.replacingOccurrences(of: "{station}", with: station)
        if let side = doorSide, let sentence = form.doorSentence {
            text += rules.sentenceSeparator + sentence.replacingOccurrences(of: "{door}", with: rules.door(side))
        }
        return isPure(text, language) ? text : nil
    }

    /// The announcement as a Shinkansen enters `region` through
    /// `portalID`: the region's name, the portal's tunnel where it has one,
    /// and the next stop, which must be in that region.
    func throughBorderAnnouncement(
        portalID: String, entering region: RegionID, nextStationKey: String, language: JapanCorridorLanguage
    ) -> String? {
        guard let border = borders.first(where: { $0.portalID == portalID }),
              border.fromRegion == region || border.toRegion == region,
              let area = areaOf(region),
              entry(forStationKey: nextStationKey)?.regionID == region
        else { return nil }
        let tunnel = border.tunnelID.flatMap { tunnelNamed($0) }
        return renderAnnouncement(
            kind: .shinkansenThroughBorder, stationKey: nextStationKey, language: language,
            nextCorridorName: area.name, tunnelName: tunnel?.spokenName
        )
    }

    // MARK: - Script

    /// Every text the table holds in `language`: names, readings, the
    /// templates, door words and separators, lines, areas and tunnels.
    func corpus(_ language: JapanCorridorLanguage) -> [String] {
        var texts: [String] = []
        for entry in entries {
            switch language {
            case .ja: texts += [entry.jaName, entry.jaHiragana]
            case .zhHant:
                texts.append(entry.zhName)
                if let homophone = entry.zhOverride { texts.append(homophone) }
            case .en: texts += [entry.enName, entry.enDisplay]
            }
        }
        for form in templates where form.language == language {
            texts += [form.body, form.bodyWithTunnel, form.doorSentence].compactMap { $0 }.map(Self.withoutPlaceholders)
        }
        for rules in languages where rules.language == language {
            texts += [rules.leftDoor, rules.rightDoor, rules.listSeparator, rules.listFinalSeparator, rules.sentenceSeparator]
        }
        for line in corridors { texts.append(line.name.text(language)) }
        for area in areas { texts.append(area.name.text(language)) }
        for tunnel in tunnels {
            switch language {
            case .ja: texts += [tunnel.jaName, tunnel.jaSpoken]
            case .zhHant: texts.append(tunnel.zhName)
            case .en: texts.append(tunnel.enName)
            }
        }
        return texts
    }

    func scalars(_ language: JapanCorridorLanguage) -> Set<UInt32> {
        var found: Set<UInt32> = []
        for text in corpus(language) {
            for scalar in text.unicodeScalars { found.insert(scalar.value) }
        }
        return found
    }

    /// What a Japanese sentence must not hold: what the Chinese texts hold
    /// and the Japanese never do (國, 鐵, the full-width comma), and the
    /// Traditional-only markers.
    var zhOnlyScalars: Set<UInt32> {
        scalars(.zhHant).subtracting(scalars(.ja)).union(scriptMarkers.zhOnly.unicodeScalars.map(\.value))
    }

    /// What a Chinese sentence must not hold: what the Japanese texts hold
    /// and the Chinese never do (kana, 鉄, 浜), and the Japanese-only
    /// markers.
    var jaOnlyScalars: Set<UInt32> {
        scalars(.ja).subtracting(scalars(.zhHant)).union(scriptMarkers.jaOnly.unicodeScalars.map(\.value))
    }

    /// Whether `text` is all `language`: Japanese with no Latin letter and
    /// nothing only Chinese writes, Chinese with no kana (nor the middle
    /// dot or long-vowel mark) and nothing only Japanese writes, English
    /// in printable ASCII; none with a placeholder left.
    func isPure(_ text: String, _ language: JapanCorridorLanguage) -> Bool {
        let scalars = text.unicodeScalars
        if text.isEmpty || scalars.contains(where: { $0 == "{" || $0 == "}" }) { return false }
        switch language {
        case .ja:
            let foreign = zhOnlyScalars
            return !scalars.contains { Self.isLatinLetter($0) || foreign.contains($0.value) }
        case .zhHant:
            let foreign = jaOnlyScalars
            return !scalars.contains { Self.isKana($0) || foreign.contains($0.value) }
        case .en:
            return scalars.allSatisfy { (0x20...0x7E).contains($0.value) }
        }
    }

    static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0x31F0...0x31FF).contains(scalar.value) || (0xFF66...0xFF9F).contains(scalar.value)
    }

    static func isLatinLetter(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value)
            || (0xFF21...0xFF3A).contains(value) || (0xFF41...0xFF5A).contains(value)
    }

    /// A reading: hiragana, the long-vowel mark and the middle dot
    /// (decision 1477's `[ぁ-ゖー・]+`).
    static func isReading(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy {
            (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC || $0.value == 0x30FB
        }
    }

    /// Kana only: a tunnel's spoken name, hiragana and the katakana トンネル.
    static func isKanaOnly(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x30FF).contains($0.value) }
    }

    /// A Latin name: ASCII, or Latin with macrons and the middle dot, no
    /// CJK.
    static func isLatinName(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) || (0xA0...0x17F).contains($0.value) }
    }

    static func isASCII(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) }
    }

    /// The macrons dropped: Ōbu → Obu, Kinjō-futō → Kinjo-futo.
    static func asciiFolded(_ text: String) -> String {
        let table: [Character: String] = [
            "ā": "a", "ī": "i", "ū": "u", "ē": "e", "ō": "o", "Ā": "A", "Ī": "I", "Ū": "U", "Ē": "E", "Ō": "O",
        ]
        return text.map { table[$0] ?? String($0) }.joined()
    }

    // MARK: - Checks

    /// The table against itself: keys, scripts, counts, templates, the
    /// Shinkansen's order and the border portals.
    func validate() -> [JapanCorridorAnnouncementProblem] {
        var found: [JapanCorridorAnnouncementProblem] = []
        var keys: Set<String> = []
        var zhNames: Set<String> = []
        var enNames: Set<String> = []
        for entry in entries {
            let key = entry.stationKey
            if !keys.insert(key).inserted { found.append(.duplicateKey(key)) }
            if key != "\(entry.regionID.rawValue):\(entry.jaName)" || !Self.regions.contains(entry.regionID) {
                found.append(.keyMismatch(key))
            }
            let fields = [entry.zhName, entry.jaName, entry.enName, entry.jaHiragana, entry.enDisplay, entry.riskReason]
            if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(key)) }
            if !Self.isReading(entry.jaHiragana) { found.append(.notReading(key)) }
            for name in [entry.zhName, entry.zhOverride].compactMap({ $0 }) where name.unicodeScalars.contains(where: Self.isKana) {
                found.append(.zhHasKana(key))
            }
            if entry.zhOverride == entry.zhName { found.append(.overrideUnchanged(key)) }
            if !Self.isLatinName(entry.enName) { found.append(.enNotLatin(key)) }
            if !Self.isASCII(entry.enDisplay) { found.append(.enDisplayNotASCII(key)) }
            if !zhNames.insert("\(entry.regionID.rawValue):\(entry.zhName)").inserted { found.append(.nameClash(key)) }
            if !enNames.insert("\(entry.regionID.rawValue):\(entry.enDisplay.lowercased())").inserted { found.append(.nameClash(key)) }
            if (entry.source == .nagoyaWave1 || entry.source == .tokyoWave12) != !entry.sourceRows.isEmpty {
                found.append(.keyMismatch(key))
            }
        }
        if entries.count != Self.expectedEntries { found.append(.countMismatch("entries \(entries.count)")) }
        for source in JapanCorridorEntrySource.allCases where entries.filter({ $0.source == source }).count != Self.expectedBySource[source] {
            found.append(.countMismatch("source \(source.rawValue)"))
        }
        for risk in JapanCorridorTTSRisk.allCases where entries.filter({ $0.jaRisk == risk }).count != Self.expectedByRisk[risk] {
            found.append(.countMismatch("risk \(risk.rawValue)"))
        }
        if entries.filter({ $0.zhOverride != nil }).count != Self.expectedZhOverrides { found.append(.countMismatch("zhOverride")) }

        // Languages and templates: one each, the placeholders each kind
        // needs and no other, each in its own script.
        for language in JapanCorridorLanguage.allCases where languages.filter({ $0.language == language }).count != 1 {
            found.append(.template("languages \(language.rawValue)"))
        }
        for kind in JapanCorridorAnnouncementKind.allCases {
            for language in JapanCorridorLanguage.allCases {
                let reference = "\(kind.rawValue)|\(language.rawValue)"
                let forms = templates.filter { $0.kind == kind && $0.language == language }
                guard forms.count == 1, let form = forms.first else {
                    found.append(.template(reference))
                    continue
                }
                if !Self.placeholdersAgree(form) { found.append(.template(reference)) }
                for text in [form.body, form.bodyWithTunnel, form.doorSentence].compactMap({ $0 }) where !scriptAgrees(text, language) {
                    found.append(.template(reference))
                }
            }
        }
        if templates.count != JapanCorridorAnnouncementKind.allCases.count * JapanCorridorLanguage.allCases.count {
            found.append(.countMismatch("templates \(templates.count)"))
        }

        // The Shinkansen, Tokyo to Hakata: its stations once each, each
        // region in one run, a border portal where the region changes.
        let shinkansen = entries.filter { $0.source == .shinkansen }.map(\.stationKey)
        if Set(shinkansenOrder).count != shinkansenOrder.count || Set(shinkansenOrder) != Set(shinkansen) {
            found.append(.order("stations"))
        }
        let runs = shinkansenOrder.compactMap { entry(forStationKey: $0)?.regionID }
        var regionOrder: [RegionID] = []
        for region in runs where regionOrder.last != region { regionOrder.append(region) }
        if regionOrder != Self.regions { found.append(.order("regions")) }
        for (a, b) in zip(regionOrder, regionOrder.dropFirst())
        where !borders.contains(where: { Set([$0.fromRegion, $0.toRegion]) == Set([a, b]) }) {
            found.append(.border("\(a.rawValue)|\(b.rawValue)"))
        }

        // Script markers: none in both lists; no Traditional-only glyph in
        // any Japanese text, no Japanese-only glyph in what a Chinese voice
        // is given (a Chinese name with a Japan-made character needs its
        // homophone).
        let zhMarkers = Set(scriptMarkers.zhOnly.unicodeScalars.map(\.value))
        let jaMarkers = Set(scriptMarkers.jaOnly.unicodeScalars.map(\.value))
        if zhMarkers.isEmpty || jaMarkers.isEmpty || !zhMarkers.isDisjoint(with: jaMarkers) { found.append(.script("markers")) }
        for entry in entries {
            if entry.jaName.unicodeScalars.contains(where: { zhMarkers.contains($0.value) }) { found.append(.script("ja|\(entry.stationKey)")) }
            if entry.spoken(.zhHant).unicodeScalars.contains(where: { jaMarkers.contains($0.value) }) {
                found.append(.script("zh|\(entry.stationKey)"))
            }
        }
        for language in [JapanCorridorLanguage.ja, .zhHant] {
            let markers = language == .ja ? zhMarkers : jaMarkers
            var texts: [String] = []
            for form in templates where form.language == language {
                texts += [form.body, form.bodyWithTunnel, form.doorSentence].compactMap { $0 }
            }
            texts += corridors.map { $0.name.text(language) }
            texts += areas.map { $0.name.text(language) }
            texts += tunnels.map { $0.spokenName.text(language) }
            for text in texts where text.unicodeScalars.contains(where: { markers.contains($0.value) }) {
                found.append(.script("\(language.rawValue)|\(text)"))
            }
        }

        // Lines, areas, tunnels and portals.
        for region in Self.regions where areas.filter({ $0.regionID == region }).count != 1 { found.append(.border("area \(region.rawValue)")) }
        for tunnel in tunnels {
            if !Self.isKanaOnly(tunnel.jaSpoken) || tunnel.zhName.unicodeScalars.contains(where: Self.isKana) || !Self.isASCII(tunnel.enName) {
                found.append(.border("tunnel \(tunnel.id)"))
            }
        }
        for border in borders {
            guard let portal = BorderPortalCatalog.portal(id: border.portalID) else {
                found.append(.border(border.portalID))
                continue
            }
            if portal.fromRegion != border.fromRegion || portal.toRegion != border.toRegion || portal.tunnelSectionID != border.tunnelID {
                found.append(.border(border.portalID))
            }
            let corridorSystem = corridorNamed(border.corridorID)?.systemID
            if corridorSystem.map({ portal.systemIDs.contains($0) }) != true { found.append(.border(border.portalID)) }
            if let id = border.tunnelID, tunnelNamed(id)?.portalID != border.portalID { found.append(.border(border.portalID)) }
        }
        for tunnel in tunnels {
            if let portal = tunnel.portalID, !borders.contains(where: { $0.portalID == portal && $0.tunnelID == tunnel.id }) {
                found.append(.border("tunnel \(tunnel.id)"))
            }
        }

        var unique: [JapanCorridorAnnouncementProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    /// Each kind's template holds exactly the placeholders it fills.
    static func placeholdersAgree(_ form: JapanCorridorTemplate) -> Bool {
        func holds(_ text: String?) -> Set<String> { Set(Self.placeholders.filter { text?.contains($0) ?? false }) }
        let door = form.doorSentence.map { holds($0) == ["{door}"] } ?? (form.kind == .shinkansenThroughBorder)
        switch form.kind {
        case .approachingStation, .terminatingStation:
            return holds(form.body) == ["{station}"] && form.bodyWithTunnel == nil && door
        case .approachingInterchange:
            return holds(form.body) == ["{station}", "{transfers}"] && form.bodyWithTunnel == nil && door
        case .shinkansenThroughBorder:
            return holds(form.body) == ["{station}", "{corridor}"]
                && holds(form.bodyWithTunnel) == ["{station}", "{corridor}", "{tunnel}"] && form.doorSentence == nil
        }
    }

    /// A template's own words, its placeholders taken out.
    static func withoutPlaceholders(_ text: String) -> String {
        placeholders.reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
    }

    /// A template's own words are in its language's script (placeholders
    /// aside).
    func scriptAgrees(_ text: String, _ language: JapanCorridorLanguage) -> Bool {
        let stripped = Self.withoutPlaceholders(text)
        let scalars = stripped.unicodeScalars
        switch language {
        case .ja: return !scalars.contains(where: Self.isLatinLetter)
        case .zhHant: return !scalars.contains(where: Self.isKana)
        case .en: return Self.isASCII(stripped)
        }
    }

    /// The table against decision 1476's Nagoya Wave 1, decision 1478's
    /// Tokyo Wave 1 and 2, decision 1476's PLATEAU stations and
    /// ``CabAnnouncerPronunciation``: every medium- and high-risk voice key
    /// an entry with the same reading, risk, names and rows; no entry for
    /// a low-risk key or for a name outside the waves that a wave has; a
    /// Shinkansen station a wave also has read and named the same.
    func validateAgainstWaveWiringSpecs() -> [JapanCorridorAnnouncementProblem] {
        var found: [JapanCorridorAnnouncementProblem] = []
        let byKey = Dictionary(entries.map { ($0.stationKey, $0) }, uniquingKeysWith: { first, _ in first })

        // Nagoya Wave 1.
        let nagoyaStations = NagoyaWave1WiringSpec.lines.flatMap(\.stations)
        let nagoyaKeys = NagoyaWave1Voice.keys
        for key in nagoyaKeys {
            let stationKey = "\(RegionID.jpNagoya.rawValue):\(key.jaName)"
            let risk = Self.risk(key.risk)
            guard let entry = byKey[stationKey] else {
                if risk != .low { found.append(.missingWaveEntry(stationKey)) }
                continue
            }
            if risk != .low && entry.source != .nagoyaWave1 { found.append(.waveMismatch(stationKey, "source")) }
            if risk == .low && entry.source == .nagoyaWave1 { found.append(.extraWaveEntry(stationKey)) }
            if entry.jaHiragana != key.hiraganaReading { found.append(.waveMismatch(stationKey, "jaHiragana")) }
            if entry.jaRisk != risk { found.append(.waveMismatch(stationKey, "jaRisk")) }
            if entry.zhName != key.zhKey { found.append(.waveMismatch(stationKey, "zhName")) }
            if entry.enName != key.enName { found.append(.waveMismatch(stationKey, "enName")) }
            if entry.source == .nagoyaWave1 {
                if entry.sourceRows != key.codes { found.append(.waveMismatch(stationKey, "sourceRows")) }
                let enAlt = nagoyaStations.first { $0.jaName == key.jaName }?.enAlt
                if entry.enDisplay != (enAlt ?? Self.asciiFolded(key.enName)) { found.append(.waveMismatch(stationKey, "enDisplay")) }
            }
        }
        let nagoyaNames = Set(nagoyaKeys.map(\.jaName))
        for entry in entries where entry.source == .nagoyaWave1 && !nagoyaNames.contains(entry.jaName) {
            found.append(.extraWaveEntry(entry.stationKey))
        }
        for entry in entries where entry.source == .nagoyaWave1 && entry.regionID != .jpNagoya {
            found.append(.waveMismatch(entry.stationKey, "regionID"))
        }

        // Tokyo Wave 1 and 2.
        let tokyoRows = TokyoWave12WiringSpec.rows
        let tokyoKeys = TokyoWave12VoiceKey.wave12
        for key in tokyoKeys {
            let stationKey = "\(RegionID.jpTokyo.rawValue):\(key.key)"
            let risk = JapanCorridorTTSRisk(rawValue: key.risk.rawValue) ?? .low
            guard let entry = byKey[stationKey] else {
                if risk != .low { found.append(.missingWaveEntry(stationKey)) }
                continue
            }
            if risk != .low && entry.source != .tokyoWave12 { found.append(.waveMismatch(stationKey, "source")) }
            if risk == .low && entry.source == .tokyoWave12 { found.append(.extraWaveEntry(stationKey)) }
            if entry.jaHiragana != key.reading { found.append(.waveMismatch(stationKey, "jaHiragana")) }
            if entry.jaRisk != risk { found.append(.waveMismatch(stationKey, "jaRisk")) }
            if entry.source == .tokyoWave12, entry.sourceRows != key.rows { found.append(.waveMismatch(stationKey, "sourceRows")) }
            // The Tokyo map pack names the stations later; once it does,
            // its names are the table's.
            for row in tokyoRows where row.station.jaName == key.key {
                if let zh = row.station.zhKey, zh != entry.zhName { found.append(.waveMismatch(stationKey, "zhName")) }
                if let en = row.station.enName, en != entry.enName { found.append(.waveMismatch(stationKey, "enName")) }
            }
        }
        let tokyoNames = Set(tokyoKeys.map(\.key))
        for entry in entries where entry.source == .tokyoWave12 && !tokyoNames.contains(entry.jaName) {
            found.append(.extraWaveEntry(entry.stationKey))
        }
        for entry in entries where entry.source == .tokyoWave12 && entry.regionID != .jpTokyo {
            found.append(.waveMismatch(entry.stationKey, "regionID"))
        }

        // A name outside the waves is not a wave's.
        for entry in entries where entry.source == .outsideWave {
            if (entry.regionID == .jpNagoya && nagoyaNames.contains(entry.jaName))
                || (entry.regionID == .jpTokyo && tokyoNames.contains(entry.jaName)) {
                found.append(.outsideWaveCollides(entry.stationKey))
            }
        }

        // The PLATEAU stations in the table's regions: same names.
        for station in NagoyaWave1PlateauStation.wave1 where Self.regions.contains(station.region) {
            let stationKey = "\(station.region.rawValue):\(station.nameJA)"
            guard let entry = byKey[stationKey] else {
                found.append(.plateauMismatch(stationKey))
                continue
            }
            if entry.zhName != station.nameZH || entry.enName != station.nameEN { found.append(.plateauMismatch(stationKey)) }
        }

        // The cab announcer's table may only map a name to itself, its
        // Japanese name, the reading or the Chinese homophone.
        for entry in entries {
            for name in [entry.jaName, entry.zhName] {
                let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
                if ![name, entry.jaName, entry.jaHiragana].contains(spoken) { found.append(.announcerConflict("ja|\(entry.stationKey)")) }
            }
            let spokenZh = CabAnnouncerPronunciation.spoken(entry.zhName, for: .traditionalChinese)
            if ![entry.zhName, entry.zhOverride].contains(spokenZh) { found.append(.announcerConflict("zh|\(entry.stationKey)")) }
            let spokenEn = CabAnnouncerPronunciation.spoken(entry.enName, for: .english)
            if ![entry.enName, entry.enDisplay].contains(spokenEn) { found.append(.announcerConflict("en|\(entry.stationKey)")) }
        }

        var unique: [JapanCorridorAnnouncementProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    static func risk(_ risk: NagoyaWave1TTSRisk) -> JapanCorridorTTSRisk {
        switch risk {
        case .high: .high
        case .medium: .medium
        case .low: .low
        }
    }

    // MARK: - The table

    /// `tools/japan-corridor/tts_announcement_spec.json`'s `entries`, in its
    /// order: the Shinkansen Tokyo to Hakata, Nagoya Wave 1's and Tokyo Wave
    /// 1 and 2's medium- and high-risk keys in line order, then the names
    /// outside the waves.
    static let standardEntries: [JapanCorridorPronunciation] = [
        .init(.jpTokyo, .shinkansen, zh: "東京", ja: "東京", en: "Tokyo", kana: "とうきょう", .low, reason: "東海道新幹線起點；決策 1478 東京 Wave 1＋2 列低風險，照用"),
        .init(.jpTokyo, .shinkansen, zh: "品川", ja: "品川", en: "Shinagawa", kana: "しながわ", .low, reason: "決策 1478 列低風險（樞紐 shinagawa），本表照用以免兩邊讀稿分歧"),
        .init(.jpTokyo, .shinkansen, zh: "新橫濱", ja: "新横浜", en: "Shin-Yokohama", kana: "しんよこはま", .low, reason: "一般讀法，日文語音不會念錯"),
        .init(.jpTokyo, .shinkansen, zh: "小田原", ja: "小田原", en: "Odawara", kana: "おだわら", .medium, reason: "原讀わら（不是はら）：おだわら"),
        .init(.jpTokyo, .shinkansen, zh: "熱海", ja: "熱海", en: "Atami", kana: "あたみ", .high, reason: "熱讀あた（不是ねつ）：熟字訓あたみ"),
        .init(.jpNagoya, .shinkansen, zh: "三島", ja: "三島", en: "Mishima", kana: "みしま", .low, reason: "一般讀法"),
        .init(.jpNagoya, .shinkansen, zh: "新富士", ja: "新富士", en: "Shin-Fuji", kana: "しんふじ", .low, reason: "一般讀法"),
        .init(.jpNagoya, .shinkansen, zh: "靜岡", ja: "静岡", en: "Shizuoka", kana: "しずおか", .low, reason: "一般讀法"),
        .init(.jpNagoya, .shinkansen, zh: "掛川", ja: "掛川", en: "Kakegawa", kana: "かけがわ", .low, reason: "一般讀法"),
        .init(.jpNagoya, .shinkansen, zh: "濱松", ja: "浜松", en: "Hamamatsu", kana: "はままつ", .low, reason: "一般讀法；和東京的浜松町（はままつちょう）不同站"),
        .init(.jpNagoya, .shinkansen, zh: "豐橋", ja: "豊橋", en: "Toyohashi", kana: "とよはし", .low, reason: "決策 1476 名古屋 Wave 1 列低風險（樞紐 toyohashi），本表照用"),
        .init(.jpNagoya, .shinkansen, zh: "三河安城", ja: "三河安城", en: "Mikawa-Anjo", kana: "みかわあんじょう", .medium, reason: "安城讀あんじょう（城不讀しろ）"),
        .init(.jpNagoya, .shinkansen, zh: "名古屋", ja: "名古屋", en: "Nagoya", kana: "なごや", .low, reason: "決策 1476 名古屋 Wave 1 列低風險（樞紐 nagoya），本表照用"),
        .init(.jpNagoya, .shinkansen, zh: "岐阜羽島", ja: "岐阜羽島", en: "Gifu-Hashima", kana: "ぎふはしま", .medium, reason: "羽島讀はしま（不濁成はじま）"),
        .init(.jpKansai, .shinkansen, zh: "米原", ja: "米原", en: "Maibara", kana: "まいばら", .high, reason: "米讀まい、原濁成ばら：まいばら；町名讀まいはら，也常被念成よねはら"),
        .init(.jpKansai, .shinkansen, zh: "京都", ja: "京都", en: "Kyoto", kana: "きょうと", .low, reason: "一般讀法"),
        .init(.jpKansai, .shinkansen, zh: "新大阪", ja: "新大阪", en: "Shin-Osaka", kana: "しんおおさか", .low, reason: "一般讀法；東海道與山陽新幹線的接點"),
        .init(.jpKansai, .shinkansen, zh: "新神戶", ja: "新神戸", en: "Shin-Kobe", kana: "しんこうべ", .medium, reason: "神戸讀こうべ（熟字訓，不是かんべ）"),
        .init(.jpSanyo, .shinkansen, zh: "西明石", ja: "西明石", en: "Nishi-Akashi", kana: "にしあかし", .medium, reason: "明石讀あかし（不是めいせき）"),
        .init(.jpSanyo, .shinkansen, zh: "姬路", ja: "姫路", en: "Himeji", kana: "ひめじ", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "相生", ja: "相生", en: "Aioi", kana: "あいおい", .high, zhOverride: "香生", reason: "相生讀あいおい（不是そうせい、あいしょう）；中文語音的「相」可能念成去聲，改送同音的「香生」"),
        .init(.jpSanyo, .shinkansen, zh: "岡山", ja: "岡山", en: "Okayama", kana: "おかやま", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "新倉敷", ja: "新倉敷", en: "Shin-Kurashiki", kana: "しんくらしき", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "福山", ja: "福山", en: "Fukuyama", kana: "ふくやま", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "新尾道", ja: "新尾道", en: "Shin-Onomichi", kana: "しんおのみち", .high, reason: "尾道讀おのみち：字面沒有的「の」要補上"),
        .init(.jpSanyo, .shinkansen, zh: "三原", ja: "三原", en: "Mihara", kana: "みはら", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "東廣島", ja: "東広島", en: "Higashi-Hiroshima", kana: "ひがしひろしま", .low, reason: "一般讀法"),
        .init(.jpSanyo, .shinkansen, zh: "廣島", ja: "広島", en: "Hiroshima", kana: "ひろしま", .low, reason: "一般讀法"),
        .init(.fukuoka, .shinkansen, zh: "新岩國", ja: "新岩国", en: "Shin-Iwakuni", kana: "しんいわくに", .medium, reason: "岩国讀いわくに（国讀くに，不是こく）"),
        .init(.fukuoka, .shinkansen, zh: "德山", ja: "徳山", en: "Tokuyama", kana: "とくやま", .low, reason: "一般讀法；播報表已把中文寫法「德山」轉成日文「徳山」"),
        .init(.fukuoka, .shinkansen, zh: "新山口", ja: "新山口", en: "Shin-Yamaguchi", kana: "しんやまぐち", .low, reason: "一般讀法"),
        .init(.fukuoka, .shinkansen, zh: "厚狹", ja: "厚狭", en: "Asa", kana: "あさ", .high, reason: "厚讀あ、狭讀さ：あさ，兩字都不是常用讀法"),
        .init(.fukuoka, .shinkansen, zh: "新下關", ja: "新下関", en: "Shin-Shimonoseki", kana: "しんしものせき", .medium, reason: "下関讀しものせき：字面沒有的「の」要補上"),
        .init(.fukuoka, .shinkansen, zh: "小倉", ja: "小倉", en: "Kokura", kana: "こくら", .medium, reason: "北九州的小倉讀こくら，京都的小倉讀おぐら（同字異音）；播報表（決策 1201）已讀こくら"),
        .init(.fukuoka, .shinkansen, zh: "博多", ja: "博多", en: "Hakata", kana: "はかた", .low, reason: "一般讀法；播報表（決策 1201）註明日文語音念得對"),
        .init(.jpNagoya, .nagoyaWave1, zh: "聚樂園", ja: "聚楽園", en: "Shūrakuen", kana: "しゅうらくえん", .high, enDisplay: "Shurakuen", rows: ["TA07"], reason: "聚楽讀しゅうらく（不是じゅらく）：しゅうらくえん"),
        .init(.jpNagoya, .nagoyaWave1, zh: "常滑", ja: "常滑", en: "Tokoname", kana: "とこなめ", .high, rows: ["TA22"], reason: "滑讀なめ：とこなめ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "中部國際機場", ja: "中部国際空港", en: "Central Japan International Airport", kana: "ちゅうぶこくさいくうこう", .medium, rows: ["TA24"], reason: "中文另寫「中部國際空港」（決策 1405 的 zhAlt）；日文讀稿用平假名"),
        .init(.jpNagoya, .nagoyaWave1, zh: "蒲郡", ja: "蒲郡", en: "Gamagōri", kana: "がまごおり", .high, enDisplay: "Gamagori", rows: ["CA47"], reason: "郡讀ごおり：がまごおり"),
        .init(.jpNagoya, .nagoyaWave1, zh: "大府", ja: "大府", en: "Ōbu", kana: "おおぶ", .high, enDisplay: "Obu", rows: ["CA60"], reason: "府濁成ぶ：おおぶ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "鶴舞", ja: "鶴舞", en: "Tsurumai", kana: "つるまい", .high, rows: ["CF02"], reason: "站名讀つるまい；同名的鶴舞公園讀つるま"),
        .init(.jpNagoya, .nagoyaWave1, zh: "勝川", ja: "勝川", en: "Kachigawa", kana: "かちがわ", .high, rows: ["CF06"], reason: "勝讀かち：かちがわ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "神領", ja: "神領", en: "Jinryō", kana: "じんりょう", .high, enDisplay: "Jinryo", rows: ["CF08"], reason: "じんりょう，不是かみりょう"),
        .init(.jpNagoya, .nagoyaWave1, zh: "近鐵富田", ja: "近鉄富田", en: "Kintetsu-Tomida", kana: "きんてつとみだ", .high, rows: ["E17"], reason: "富田讀とみだ（濁），不是とみた"),
        .init(.jpNagoya, .nagoyaWave1, zh: "白子", ja: "白子", en: "Shiroko", kana: "しろこ", .high, rows: ["E31"], reason: "しろこ，不是しらこ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "高畑", ja: "高畑", en: "Takabata", kana: "たかばた", .high, zhOverride: "高田", rows: ["H01"], reason: "畑是和製漢字，讀たかばた（濁）；中文語音改送「高田」，照決策 1201 花畑町的做法"),
        .init(.jpNagoya, .nagoyaWave1, zh: "星丘", ja: "星ヶ丘", en: "Hoshigaoka", kana: "ほしがおか", .medium, rows: ["H18"], reason: "ヶ讀が：ほしがおか；中文另寫「星ヶ丘」（zhAlt）"),
        .init(.jpNagoya, .nagoyaWave1, zh: "上社", ja: "上社", en: "Kamiyashiro", kana: "かみやしろ", .high, rows: ["H20"], reason: "社讀やしろ：かみやしろ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "藤丘", ja: "藤が丘", en: "Fujigaoka", kana: "ふじがおか", .medium, rows: ["H22"], reason: "2004 年起站名寫作「藤が丘」（原「藤ヶ丘」）"),
        .init(.jpNagoya, .nagoyaWave1, zh: "上前津", ja: "上前津", en: "Kami-Maezu", kana: "かみまえづ", .high, rows: ["M03"], reason: "津濁成づ：かみまえづ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "名古屋城", ja: "名古屋城", en: "Nagoya-jō", kana: "なごやじょう", .medium, enDisplay: "Nagoyajo", rows: ["M07"], reason: "2023-01-04 由「市役所」改名"),
        .init(.jpNagoya, .nagoyaWave1, zh: "八事", ja: "八事", en: "Yagoto", kana: "やごと", .high, rows: ["M20"], reason: "やごと，不是はちじ"),
        .init(.jpNagoya, .nagoyaWave1, zh: "新瑞橋", ja: "新瑞橋", en: "Aratamabashi", kana: "あらたまばし", .high, rows: ["M23"], reason: "瑞讀あらたま（熟字訓）：あらたまばし"),
        .init(.jpNagoya, .nagoyaWave1, zh: "笹島演奏廳", ja: "ささしまライブ", en: "Sasashima-raibu", kana: "ささしまらいぶ", .medium, zhOverride: "替島演奏廳", rows: ["AN02"], reason: "官方英文採羅馬字 Sasashima-raibu；笹是和製漢字，中文語音改送「替島演奏廳」，照決策 1201 笹貫的做法"),
        .init(.jpNagoya, .nagoyaWave1, zh: "港北", ja: "港北", en: "Kōhoku", kana: "こうほく", .medium, enDisplay: "Kohoku", rows: ["AN07"], reason: "2022-03-12 由「名古屋競馬場前」改名"),
        .init(.jpNagoya, .nagoyaWave1, zh: "稻永", ja: "稲永", en: "Inaei", kana: "いなえい", .high, rows: ["AN09"], reason: "永讀えい：いなえい"),
        .init(.jpNagoya, .nagoyaWave1, zh: "金城埠頭", ja: "金城ふ頭", en: "Kinjō-futō", kana: "きんじょうふとう", .medium, enDisplay: "Kinjo-futo", rows: ["AN11"], reason: "ふ頭讀ふとう；中文另寫「金城ふ頭」（zhAlt）"),
        .init(.jpTokyo, .tokyoWave12, zh: "御徒町", ja: "御徒町", en: "Okachimachi", kana: "おかちまち", .high, rows: ["jreast:JY|JY04", "jreast:JK|JK29"], reason: "御徒讀おかち，不是ごと"),
        .init(.jpTokyo, .tokyoWave12, zh: "鶯谷", ja: "鶯谷", en: "Uguisudani", kana: "うぐいすだに", .high, rows: ["jreast:JY|JY06", "jreast:JK|JK31"], reason: "うぐいすだに，谷讀だに"),
        .init(.jpTokyo, .tokyoWave12, zh: "日暮里", ja: "日暮里", en: "Nippori", kana: "にっぽり", .high, rows: ["jreast:JY|JY07", "jreast:JK|JK32"], reason: "熟字訓にっぽり"),
        .init(.jpTokyo, .tokyoWave12, zh: "西日暮里", ja: "西日暮里", en: "Nishi-Nippori", kana: "にしにっぽり", .high, rows: ["jreast:JY|JY08", "jreast:JK|JK33"], reason: "熟字訓にしにっぽり"),
        .init(.jpTokyo, .tokyoWave12, zh: "駒込", ja: "駒込", en: "Komagome", kana: "こまごめ", .medium, zhOverride: "駒入", rows: ["jreast:JY|JY10"], reason: "和別站讀音相套（決策 1477 的規則）；込是和製漢字，中文語音改送「駒入」"),
        .init(.jpTokyo, .tokyoWave12, zh: "高田馬場", ja: "高田馬場", en: "Takadanobaba", kana: "たかだのばば", .high, rows: ["jreast:JY|JY15"], reason: "たかだのばば：田不濁、中間多一個の；和新馬場的「ばんば」不同"),
        .init(.jpTokyo, .tokyoWave12, zh: "高輪Gateway", ja: "高輪ゲートウェイ", en: "Takanawa Gateway", kana: "たかなわげーとうぇい", .high, rows: ["jreast:JY|JY26", "jreast:JK|JK21"], reason: "漢字加外來語，讀稿用平假名たかなわげーとうぇい"),
        .init(.jpTokyo, .tokyoWave12, zh: "田町", ja: "田町", en: "Tamachi", kana: "たまち", .medium, rows: ["jreast:JY|JY27", "jreast:JK|JK22"], reason: "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "濱松町", ja: "浜松町", en: "Hamamatsucho", kana: "はままつちょう", .medium, rows: ["jreast:JY|JY28", "jreast:JK|JK23"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "新橋", ja: "新橋", en: "Shimbashi", kana: "しんばし", .high, rows: ["jreast:JY|JY29", "jreast:JK|JK24", "jreast:JT|JT02", "metro:G|G08", "toei:A|A10", "jreast:JO|JO18"], reason: "しんばし，橋連濁；和中野新橋同字串，不可共用語音"),
        .init(.jpTokyo, .tokyoWave12, zh: "有樂町", ja: "有楽町", en: "Yurakucho", kana: "ゆうらくちょう", .medium, rows: ["jreast:JY|JY30", "jreast:JK|JK25"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "磯子", ja: "磯子", en: "Isogo", kana: "いそご", .high, rows: ["jreast:JK|JK06"], reason: "子濁成ご：いそご"),
        .init(.jpTokyo, .tokyoWave12, zh: "山手", ja: "山手", en: "Yamate", kana: "やまて", .high, rows: ["jreast:JK|JK08"], reason: "根岸線的山手讀やまて，不是山手線的やまのて"),
        .init(.jpTokyo, .tokyoWave12, zh: "石川町", ja: "石川町", en: "Ishikawacho", kana: "いしかわちょう", .medium, rows: ["jreast:JK|JK09"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "櫻木町", ja: "桜木町", en: "Sakuragicho", kana: "さくらぎちょう", .medium, rows: ["jreast:JK|JK11"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "大井町", ja: "大井町", en: "Oimachi", kana: "おおいまち", .medium, rows: ["jreast:JK|JK19"], reason: "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "上中里", ja: "上中里", en: "Kami-Nakazato", kana: "かみなかざと", .high, rows: ["jreast:JK|JK35"], reason: "かみなかざと，里讀ざと"),
        .init(.jpTokyo, .tokyoWave12, zh: "蕨", ja: "蕨", en: "Warabi", kana: "わらび", .high, rows: ["jreast:JK|JK41"], reason: "單字罕用字：わらび"),
        .init(.jpTokyo, .tokyoWave12, zh: "與野", ja: "与野", en: "Yono", kana: "よの", .high, rows: ["jreast:JK|JK45"], reason: "よの，野讀の"),
        .init(.jpTokyo, .tokyoWave12, zh: "御茶之水", ja: "御茶ノ水", en: "Ochanomizu", kana: "おちゃのみず", .high, rows: ["jreast:JC|JC03", "metro:M|M20"], reason: "御讀お、ノ讀の：おちゃのみず"),
        .init(.jpTokyo, .tokyoWave12, zh: "四谷", ja: "四ツ谷", en: "Yotsuya", kana: "よつや", .high, rows: ["jreast:JC|JC04", "metro:M|M12"], reason: "JR 和丸ノ内線寫「四ツ谷」，丸ノ内線四谷三丁目寫「四谷」：同音異寫，讀稿核對"),
        .init(.jpTokyo, .tokyoWave12, zh: "中野", ja: "中野", en: "Nakano", kana: "なかの", .medium, rows: ["jreast:JC|JC06"], reason: "和別站讀音相套（決策 1477 的規則）"),
        .init(.jpTokyo, .tokyoWave12, zh: "阿佐谷", ja: "阿佐ケ谷", en: "Asagaya", kana: "あさがや", .medium, rows: ["jreast:JC|JC08"], reason: "ケ讀が（決策 1477 的規則）"),
        .init(.jpTokyo, .tokyoWave12, zh: "吉祥寺", ja: "吉祥寺", en: "Kichijoji", kana: "きちじょうじ", .high, rows: ["jreast:JC|JC11"], reason: "きちじょうじ，不是きっしょうじ"),
        .init(.jpTokyo, .tokyoWave12, zh: "國立", ja: "国立", en: "Kunitachi", kana: "くにたち", .high, rows: ["jreast:JC|JC18"], reason: "くにたち，不是こくりつ"),
        .init(.jpTokyo, .tokyoWave12, zh: "豐田", ja: "豊田", en: "Toyoda", kana: "とよだ", .high, rows: ["jreast:JC|JC21"], reason: "中央線的豊田讀とよだ，愛知的豊田讀とよた"),
        .init(.jpTokyo, .tokyoWave12, zh: "日本橋", ja: "日本橋", en: "Nihombashi", kana: "にほんばし", .high, rows: ["metro:G|G11", "toei:A|A13"], reason: "東京讀にほんばし，大阪的日本橋讀にっぽんばし（同字異音）"),
        .init(.jpTokyo, .tokyoWave12, zh: "末廣町", ja: "末広町", en: "Suehirocho", kana: "すえひろちょう", .medium, rows: ["metro:G|G14"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "稻荷町", ja: "稲荷町", en: "Inaricho", kana: "いなりちょう", .medium, rows: ["metro:G|G17"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "田原町", ja: "田原町", en: "Tawaramachi", kana: "たわらまち", .high, rows: ["metro:G|G18"], reason: "たわらまち，不是たはらちょう"),
        .init(.jpTokyo, .tokyoWave12, zh: "南阿佐谷", ja: "南阿佐ケ谷", en: "Minami-Asagaya", kana: "みなみあさがや", .medium, rows: ["metro:M|M02"], reason: "ケ讀が（決策 1477 的規則）"),
        .init(.jpTokyo, .tokyoWave12, zh: "中野坂上", ja: "中野坂上", en: "Nakano-Sakaue", kana: "なかのさかうえ", .medium, rows: ["metro:M|M06", "metro:M|m06"], reason: "丸ノ内線本線 M06 與方南町支線 m06 的接點：一個語音鍵、兩個站碼"),
        .init(.jpTokyo, .tokyoWave12, zh: "新宿御苑前", ja: "新宿御苑前", en: "Shinjuku-Gyoemmae", kana: "しんじゅくぎょえんまえ", .high, rows: ["metro:M|M10"], reason: "御苑讀ぎょえん"),
        .init(.jpTokyo, .tokyoWave12, zh: "四谷三丁目", ja: "四谷三丁目", en: "Yotsuya-Sanchome", kana: "よつやさんちょうめ", .high, rows: ["metro:M|M11"], reason: "寫「四谷」不帶ツ，和四ツ谷同音異寫；丁目讀ちょうめ"),
        .init(.jpTokyo, .tokyoWave12, zh: "霞關", ja: "霞ケ関", en: "Kasumigaseki", kana: "かすみがせき", .medium, rows: ["metro:M|M15"], reason: "ケ讀が（決策 1477 的規則）"),
        .init(.jpTokyo, .tokyoWave12, zh: "大手町", ja: "大手町", en: "Otemachi", kana: "おおてまち", .medium, rows: ["metro:M|M18"], reason: "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "淡路町", ja: "淡路町", en: "Awajicho", kana: "あわじちょう", .medium, rows: ["metro:M|M19"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "茗荷谷", ja: "茗荷谷", en: "Myogadani", kana: "みょうがだに", .high, rows: ["metro:M|M23"], reason: "みょうがだに，谷讀だに"),
        .init(.jpTokyo, .tokyoWave12, zh: "方南町", ja: "方南町", en: "Honancho", kana: "ほうなんちょう", .medium, rows: ["metro:M|m03"], reason: "方南町支線終點，站碼小寫 m03"),
        .init(.jpTokyo, .tokyoWave12, zh: "中野富士見町", ja: "中野富士見町", en: "Nakano-Fujimicho", kana: "なかのふじみちょう", .medium, rows: ["metro:M|m04"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "中野新橋", ja: "中野新橋", en: "Nakano-Shimbashi", kana: "なかのしんばし", .medium, rows: ["metro:M|m05"], reason: "含「新橋」兩字，播報不可截成新橋"),
        .init(.jpTokyo, .tokyoWave12, zh: "馬込", ja: "馬込", en: "Magome", kana: "まごめ", .medium, zhOverride: "馬入", rows: ["toei:A|A02"], reason: "和別站讀音相套（決策 1477 的規則）；込是和製漢字，中文語音改送「馬入」"),
        .init(.jpTokyo, .tokyoWave12, zh: "中延", ja: "中延", en: "Nakanobu", kana: "なかのぶ", .high, rows: ["toei:A|A03"], reason: "なかのぶ；和中野（なかの）讀音相套"),
        .init(.jpTokyo, .tokyoWave12, zh: "戶越", ja: "戸越", en: "Togoshi", kana: "とごし", .high, rows: ["toei:A|A04"], reason: "とごし，越濁成ごし"),
        .init(.jpTokyo, .tokyoWave12, zh: "三田", ja: "三田", en: "Mita", kana: "みた", .high, rows: ["toei:A|A08"], reason: "東京讀みた，京阪神三田讀さんだ（同字異音）；和三鷹（みたか）只差一音"),
        .init(.jpTokyo, .tokyoWave12, zh: "大門", ja: "大門", en: "Daimon", kana: "だいもん", .high, rows: ["toei:A|A09"], reason: "だいもん，不是おおもん"),
        .init(.jpTokyo, .tokyoWave12, zh: "寶町", ja: "宝町", en: "Takaracho", kana: "たからちょう", .medium, rows: ["toei:A|A12"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "人形町", ja: "人形町", en: "Ningyocho", kana: "にんぎょうちょう", .medium, rows: ["toei:A|A14"], reason: "町讀ちょう（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "東日本橋", ja: "東日本橋", en: "Higashi-Nihombashi", kana: "ひがしにほんばし", .high, rows: ["toei:A|A15"], reason: "ひがしにほんばし，日本橋同字異音"),
        .init(.jpTokyo, .tokyoWave12, zh: "淺草橋", ja: "浅草橋", en: "Asakusabashi", kana: "あさくさばし", .high, rows: ["toei:A|A16"], reason: "あさくさばし，橋連濁；和浅草不同站"),
        .init(.jpTokyo, .tokyoWave12, zh: "本所吾妻橋", ja: "本所吾妻橋", en: "Honjo-Azumabashi", kana: "ほんじょあづまばし", .high, rows: ["toei:A|A19"], reason: "吾妻讀あづま（づ不是ず）"),
        .init(.jpTokyo, .tokyoWave12, zh: "押上", ja: "押上", en: "Oshiage", kana: "おしあげ", .high, rows: ["toei:A|A20"], reason: "おしあげ，上讀あげ"),
        .init(.jpTokyo, .tokyoWave12, zh: "北品川", ja: "北品川", en: "Kitashinagawa", kana: "きたしながわ", .medium, rows: ["keikyu:KK|KK02"], reason: "在品川站的南邊，播報方向容易說錯"),
        .init(.jpTokyo, .tokyoWave12, zh: "新馬場", ja: "新馬場", en: "Shimbamba", kana: "しんばんば", .high, rows: ["keikyu:KK|KK03"], reason: "しんばんば；和高田馬場的「ばば」不同"),
        .init(.jpTokyo, .tokyoWave12, zh: "鮫洲", ja: "鮫洲", en: "Samezu", kana: "さめず", .high, rows: ["keikyu:KK|KK05"], reason: "さめず，洲讀ず"),
        .init(.jpTokyo, .tokyoWave12, zh: "立會川", ja: "立会川", en: "Tachiaigawa", kana: "たちあいがわ", .high, rows: ["keikyu:KK|KK06"], reason: "会讀あい：たちあいがわ"),
        .init(.jpTokyo, .tokyoWave12, zh: "大森町", ja: "大森町", en: "Omorimachi", kana: "おおもりまち", .medium, rows: ["keikyu:KK|KK09"], reason: "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "京急蒲田", ja: "京急蒲田", en: "Keikyu Kamata", kana: "けいきゅうかまた", .medium, rows: ["keikyu:KK|KK11"], reason: "和 JR 蒲田不同站"),
        .init(.jpTokyo, .tokyoWave12, zh: "雜色", ja: "雑色", en: "Zoshiki", kana: "ぞうしき", .high, rows: ["keikyu:KK|KK18"], reason: "ぞうしき，不是ざっしょく"),
        .init(.jpTokyo, .tokyoWave12, zh: "京急川崎", ja: "京急川崎", en: "Keikyu Kawasaki", kana: "けいきゅうかわさき", .medium, rows: ["keikyu:KK|KK20"], reason: "和 JR 川崎不同站"),
        .init(.jpTokyo, .tokyoWave12, zh: "八丁畷", ja: "八丁畷", en: "Hatchonawate", kana: "はっちょうなわて", .high, rows: ["keikyu:KK|KK21"], reason: "畷為罕用字：はっちょうなわて"),
        .init(.jpTokyo, .tokyoWave12, zh: "花月總持寺", ja: "花月総持寺", en: "Kagetsu-Sojiji", kana: "かげつそうじじ", .high, rows: ["keikyu:KK|KK24"], reason: "持讀じ：かげつそうじじ"),
        .init(.jpTokyo, .tokyoWave12, zh: "生麥", ja: "生麦", en: "Namamugi", kana: "なまむぎ", .high, rows: ["keikyu:KK|KK25"], reason: "なまむぎ"),
        .init(.jpTokyo, .tokyoWave12, zh: "神奈川新町", ja: "神奈川新町", en: "Kanagawa-Shimmachi", kana: "かながわしんまち", .medium, rows: ["keikyu:KK|KK28"], reason: "町讀まち（決策 1477 的規則：町讀まち或ちょう）"),
        .init(.jpTokyo, .tokyoWave12, zh: "糀谷", ja: "糀谷", en: "Kojiya", kana: "こうじや", .high, zhOverride: "麴谷", rows: ["keikyu:KK-airport|KK12"], reason: "糀為和製漢字：こうじや；和麹町（こうじまち）同音異字；中文語音改送「麴谷」"),
        .init(.jpTokyo, .tokyoWave12, zh: "天空橋", ja: "天空橋", en: "Tenkubashi", kana: "てんくうばし", .high, rows: ["keikyu:KK-airport|KK15"], reason: "てんくうばし，橋連濁"),
        .init(.jpTokyo, .tokyoWave12, zh: "羽田機場第3航廈", ja: "羽田空港第3ターミナル", en: "Haneda Airport Terminal 3", kana: "はねだくうこうだいさんたーみなる", .high, rows: ["keikyu:KK-airport|KK16"], reason: "數字念成だいさん；和第1・第2ターミナル只差一個數字"),
        .init(.jpTokyo, .tokyoWave12, zh: "羽田機場第1、第2航廈", ja: "羽田空港第1・第2ターミナル", en: "Haneda Airport Terminal 1 and 2", kana: "はねだくうこうだいいち・だいにたーみなる", .high, rows: ["keikyu:KK-airport|KK17"], reason: "數字念成だいいち・だいに；和第3ターミナル只差一個數字"),
        .init(.jpTokyo, .tokyoWave12, zh: "保土谷", ja: "保土ケ谷", en: "Hodogaya", kana: "ほどがや", .high, rows: ["jreast:JO|JO12"], reason: "ケ讀が：ほどがや"),
        .init(.jpTokyo, .tokyoWave12, zh: "祐天寺", ja: "祐天寺", en: "Yutenji", kana: "ゆうてんじ", .high, rows: ["tokyu:TY|TY04"], reason: "ゆうてんじ"),
        .init(.jpTokyo, .tokyoWave12, zh: "妙蓮寺", ja: "妙蓮寺", en: "Myorenji", kana: "みょうれんじ", .high, rows: ["tokyu:TY|TY17"], reason: "みょうれんじ"),
        .init(.jpTokyo, .tokyoWave12, zh: "白樂", ja: "白楽", en: "Hakuraku", kana: "はくらく", .high, rows: ["tokyu:TY|TY18"], reason: "はくらく，不是しらく"),
        .init(.jpTokyo, .tokyoWave12, zh: "東白樂", ja: "東白楽", en: "Higashi-Hakuraku", kana: "ひがしはくらく", .high, rows: ["tokyu:TY|TY19"], reason: "ひがしはくらく"),
        .init(.jpTokyo, .tokyoWave12, zh: "反町", ja: "反町", en: "Tammachi", kana: "たんまち", .high, rows: ["tokyu:TY|TY20"], reason: "たんまち，不是そりまち"),
        .init(.jpTokyo, .outsideWave, zh: "馬喰町", ja: "馬喰町", en: "Bakurocho", kana: "ばくろちょう", .high, reason: "東京 Wave 1＋2 以外，決策 1477 已記讀音（namedOutOfScope）：馬喰讀ばくろ"),
        .init(.jpTokyo, .outsideWave, zh: "麴町", ja: "麹町", en: "Kojimachi", kana: "こうじまち", .high, reason: "東京 Wave 1＋2 以外，決策 1477 已記讀音（namedOutOfScope）：和糀谷（こうじや）同音異字"),
        .init(.jpNagoya, .outsideWave, zh: "大須觀音", ja: "大須観音", en: "Osu Kannon", kana: "おおすかんのん", .medium, reason: "名古屋 Wave 1 以外（鶴舞線）：大須讀おおす，観音讀かんのん"),
        .init(.jpNagoya, .outsideWave, zh: "御器所", ja: "御器所", en: "Gokiso", kana: "ごきそ", .high, reason: "名古屋 Wave 1 以外（鶴舞線、櫻通線）：御讀ご、器讀き、所讀そ，三字都不是常用讀法"),
        .init(.jpNagoya, .outsideWave, zh: "吹上", ja: "吹上", en: "Fukiage", kana: "ふきあげ", .medium, reason: "名古屋 Wave 1 以外（櫻通線）：上讀あげ（不是うえ、かみ）"),
    ]

    static let standardLanguages: [JapanCorridorLanguageRules] = [
        .init(language: .ja, voice: "ja-JP", leftDoor: "左側", rightDoor: "右側", listSeparator: "、", listFinalSeparator: "、", sentenceSeparator: ""),
        .init(language: .zhHant, voice: "zh-TW", leftDoor: "左", rightDoor: "右", listSeparator: "、", listFinalSeparator: "、", sentenceSeparator: ""),
        .init(language: .en, voice: "en-US", leftDoor: "left", rightDoor: "right", listSeparator: ", ", listFinalSeparator: " and ", sentenceSeparator: " "),
    ]

    static let standardTemplates: [JapanCorridorTemplate] = [
        .init(.approachingStation, .ja, body: "まもなく、{station}です。", doorSentence: "お出口は{door}です。"),
        .init(.approachingStation, .zhHant, body: "列車即將抵達{station}。", doorSentence: "請由{door}側車門下車。"),
        .init(.approachingStation, .en, body: "We will soon arrive at {station}.", doorSentence: "The doors on the {door} side will open."),
        .init(.approachingInterchange, .ja, body: "まもなく、{station}です。{transfers}は、お乗り換えです。", doorSentence: "お出口は{door}です。"),
        .init(.approachingInterchange, .zhHant, body: "列車即將抵達{station}，要轉乘{transfers}的旅客，請在本站下車。", doorSentence: "請由{door}側車門下車。"),
        .init(.approachingInterchange, .en, body: "We will soon arrive at {station}. Please change here for {transfers}.", doorSentence: "The doors on the {door} side will open."),
        .init(.shinkansenThroughBorder, .ja, body: "この列車は、まもなく{corridor}に入ります。次は、{station}に停まります。", bodyWithTunnel: "この列車は、まもなく{tunnel}を通過し、{corridor}に入ります。次は、{station}に停まります。", doorSentence: nil),
        .init(.shinkansenThroughBorder, .zhHant, body: "本列車即將進入{corridor}。下一停靠站，{station}。", bodyWithTunnel: "本列車即將通過{tunnel}，進入{corridor}。下一停靠站，{station}。", doorSentence: nil),
        .init(.shinkansenThroughBorder, .en, body: "This train will soon enter the {corridor}. The next stop is {station}.", bodyWithTunnel: "This train will soon pass through the {tunnel} and enter the {corridor}. The next stop is {station}.", doorSentence: nil),
        .init(.terminatingStation, .ja, body: "まもなく、終点、{station}です。お忘れ物のないよう、ご注意ください。", doorSentence: "お出口は{door}です。"),
        .init(.terminatingStation, .zhHant, body: "列車即將抵達終點站{station}，請記得攜帶您的隨身物品。", doorSentence: "請由{door}側車門下車。"),
        .init(.terminatingStation, .en, body: "We will soon make our final stop at {station}. Please make sure you have all your belongings with you.", doorSentence: "The doors on the {door} side will open."),
    ]

    static let standardCorridors: [JapanCorridorLine] = [
        .init(id: "tokaido-shinkansen", systemID: "tokaidoshinkansen", name: .init(ja: "東海道新幹線", zhHant: "東海道新幹線", en: "Tokaido Shinkansen line")),
        .init(id: "sanyo-shinkansen", systemID: "sanyoshinkansen", name: .init(ja: "山陽新幹線", zhHant: "山陽新幹線", en: "Sanyo Shinkansen line")),
        .init(id: "kyushu-shinkansen", systemID: "kyushushinkansen", name: .init(ja: "九州新幹線", zhHant: "九州新幹線", en: "Kyushu Shinkansen line")),
    ]

    static let standardAreas: [JapanCorridorArea] = [
        .init(regionID: .jpTokyo, name: .init(ja: "首都圏", zhHant: "首都圈", en: "Tokyo area")),
        .init(regionID: .jpNagoya, name: .init(ja: "東海地方", zhHant: "東海地區", en: "Tokai area")),
        .init(regionID: .jpKansai, name: .init(ja: "関西地方", zhHant: "關西地區", en: "Kansai area")),
        .init(regionID: .jpSanyo, name: .init(ja: "山陽地方", zhHant: "山陽地區", en: "Sanyo area")),
        .init(regionID: .fukuoka, name: .init(ja: "九州・山口地方", zhHant: "九州與山口地區", en: "Kyushu and Yamaguchi area")),
    ]

    static let standardTunnels: [JapanCorridorTunnel] = [
        .init(id: "tokaido-shin-tanna-tunnel", portalID: "portal-tokaido-east", jaName: "新丹那トンネル", jaSpoken: "しんたんなトンネル", zhName: "新丹那隧道", enName: "Shin-Tanna Tunnel"),
        .init(id: "sanyo-rokko-tunnel", portalID: nil, jaName: "六甲トンネル", jaSpoken: "ろっこうトンネル", zhName: "六甲隧道", enName: "Rokko Tunnel"),
        .init(id: "sanyo-kobe-tunnel", portalID: "portal-sanyo-kansai", jaName: "神戸トンネル", jaSpoken: "こうべトンネル", zhName: "神戶隧道", enName: "Kobe Tunnel"),
        .init(id: "sanyo-iwakuni-tunnel", portalID: "portal-kanmon", jaName: "岩国トンネル", jaSpoken: "いわくにトンネル", zhName: "岩國隧道", enName: "Iwakuni Tunnel"),
        .init(id: "sanyo-shin-kanmon-tunnel", portalID: nil, jaName: "新関門トンネル", jaSpoken: "しんかんもんトンネル", zhName: "新關門隧道", enName: "Shin-Kanmon Tunnel"),
    ]

    static let standardScriptMarkers = JapanCorridorScriptMarkers(
        zhOnly: "國鐵點廣濱戶櫻樂關轉乘將靜豐會總與寶淺稻雜麥觀區圈攜帶隨廳驛狹德姬橫號您",
        jaOnly: "国鉄点広浜戸桜楽関転乗将静豊会総与宝浅稲雑麦観区圏携帯随庁駅狭徳姫横号込畑糀笹栄"
    )

    static let standardBorders: [JapanCorridorBorder] = [
        .init(portalID: "portal-kanmon", fromRegion: .fukuoka, toRegion: .jpSanyo, tunnelID: "sanyo-iwakuni-tunnel", corridorID: "sanyo-shinkansen"),
        .init(portalID: "portal-sanyo-kansai", fromRegion: .jpSanyo, toRegion: .jpKansai, tunnelID: "sanyo-kobe-tunnel", corridorID: "sanyo-shinkansen"),
        .init(portalID: "portal-tokaido-central", fromRegion: .jpKansai, toRegion: .jpNagoya, tunnelID: nil, corridorID: "tokaido-shinkansen"),
        .init(portalID: "portal-tokaido-east", fromRegion: .jpNagoya, toRegion: .jpTokyo, tunnelID: "tokaido-shin-tanna-tunnel", corridorID: "tokaido-shinkansen"),
    ]
}
