import Foundation
import GameCore

/// Decision 1228: the five spoken PA languages supported by the shared
/// pre-recorded cabin announcement audio library.
public enum CabSpeechLanguage: String, CaseIterable, Codable, Hashable, Sendable {
    case jaJP = "ja-JP"
    case zhTW = "zh-TW"
    case zhHK = "zh-HK"
    case fiFI = "fi-FI"
    case enUS = "en-US"

    /// BCP-47 locale tag matching both bundle subdirectories and system TTS voices.
    public var bcp47: String { rawValue }

    /// Single-language mapping from the app's UI display language (used on
    /// generated/custom maps that have no real-world regional anchor).
    public init(displayLanguage: DisplayLanguage) {
        switch displayLanguage {
        case .traditionalChinese: self = .zhTW
        case .english: self = .enUS
        case .japanese: self = .jaJP
        }
    }

    /// Primary local PA language for a real-world map region, or the player's
    /// display language on blank/custom maps.
    public static func primary(
        for region: RailDiscoveryRegion?,
        fallback language: DisplayLanguage
    ) -> CabSpeechLanguage {
        switch region {
        case .kyushu, .kansai: return .jaJP
        case .taiwan: return .zhTW
        case .hongKong: return .zhHK
        case .rovaniemi: return .fiFI
        case nil: return CabSpeechLanguage(displayLanguage: language)
        }
    }

    /// Ordered PA broadcast languages for a map region:
    /// - Real-world regions broadcast bilingually (`local + en-US`):
    ///   Kyushu and Kansai (`ja-JP` + `en-US`), Taiwan (`zh-TW` + `en-US`),
    ///   Hong Kong (`zh-HK` + `en-US`), Rovaniemi (`fi-FI` + `en-US`).
    /// - Blank/custom maps broadcast in single-language mode matching `displayLanguage`.
    public static func languagePair(
        for region: RailDiscoveryRegion?,
        displayLanguage: DisplayLanguage
    ) -> [CabSpeechLanguage] {
        switch region {
        case .kyushu, .kansai: return [.jaJP, .enUS]
        case .taiwan: return [.zhTW, .enUS]
        case .hongKong: return [.zhHK, .enUS]
        case .rovaniemi: return [.fiFI, .enUS]
        case nil: return [CabSpeechLanguage(displayLanguage: displayLanguage)]
        }
    }

    /// TTS-friendly spoken form of a station or destination name in this PA language.
    ///
    /// - `zh-TW`, `ja-JP`, `en-US`: applies Decision 1201's pronunciation overrides.
    /// - `zh-HK`: preserves Hong Kong Cantonese glyphs (only normalizing the Kangxi
    ///   variant `茘` → `荔`) without applying Mandarin phonetic substitutions.
    /// - `fi-FI`: preserves native Finnish orthography without English phonetic hints.
    public func spokenName(_ rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        switch self {
        case .zhTW:
            return CabAnnouncerPronunciation.spoken(trimmed, for: .traditionalChinese)
        case .jaJP:
            return CabAnnouncerPronunciation.spoken(trimmed, for: .japanese)
        case .enUS:
            return CabAnnouncerPronunciation.spoken(trimmed, for: .english)
        case .zhHK:
            return trimmed.replacingOccurrences(of: "茘", with: "荔")
        case .fiFI:
            return trimmed
        }
    }
}

/// Decision 1228: deterministic splice silence timings (in milliseconds)
/// between sequential PA phrase clips, station names, clauses, and languages.
public enum CabSpeechTiming: Sendable {
    /// Short breath between a phrase prefix/suffix and an inserted station/line name (`40–60 ms`).
    public static let prefixToStationMs = 50
    /// Natural pause between distinct clauses in the same language (`180–220 ms`).
    public static let clausePauseMs = 200
    /// Clear breath before switching from the local PA language to `en-US` (`300–350 ms`).
    public static let languageSwitchMs = 320
}

/// Decision 1228: shared cabin PA speaker acoustic shaping constants applied by
/// `CabAnnouncerSpeaker` through `AVAudioUnitEQ` and `AVAudioUnitReverb`.
public enum CabPAFilterSpec: Sendable {
    /// High-pass cutoff removing low-end rumble and boominess (`280 Hz`).
    public static let highPassHz: Float = 280
    /// Low-pass cutoff modelling cabin ceiling PA speaker roll-off (`3.6 kHz`).
    public static let lowPassHz: Float = 3_600
    /// Filter bandwidth in octaves for both EQ bands.
    public static let filterBandwidthOctaves: Float = 0.7
    /// Small-room cabin micro-reverb wet/dry mix (`10–14%`).
    public static let reverbWetDryMixPercent: Float = 12
    /// Internal stereo float32 PA bus sample rate (`48 kHz`, exact 2× of `24 kHz` source clips).
    public static let busSampleRateHz: Double = 48_000
}

/// Decision 1228: all 87 pre-recorded common PA phrase slots bundled across
/// `ja-JP` (23), `zh-TW` (17), `zh-HK` (17), `fi-FI` (14), and `en-US` (16).
public enum CabSpeechPhrase: String, CaseIterable, Codable, Hashable, Sendable {
    // MARK: ja-JP (23)
    case jaWelcome = "ja_welcome"
    case jaBoundPrefix = "ja_bound_prefix"
    case jaBoundSuffix = "ja_bound_suffix"
    case jaNext = "ja_next"
    case jaApproaching = "ja_approaching"
    case jaTerminus = "ja_terminus"
    case jaTransfer = "ja_transfer"
    case jaBelongings = "ja_belongings"
    case jaMindStep = "ja_mind_step"
    case jaHoldOn = "ja_hold_on"
    case jaHoldDepart = "ja_hold_depart"
    case jaDoorClosing = "ja_door_closing"
    case jaDoorRight = "ja_door_right"
    case jaSwayWarn = "ja_sway_warn"
    case jaPlatformIn = "ja_platform_in"
    case jaPlatformBoard = "ja_platform_board"
    case jaPause = "ja_pause"
    case jaDesu = "ja_desu"
    case jaNextTerminus = "ja_next_terminus"
    case jaApproachingTerminus = "ja_approaching_terminus"
    case jaArrivingAt = "ja_arriving_at"
    case jaTransferOther = "ja_transfer_other"
    case jaThankYou = "ja_thank_you"

    // MARK: zh-TW (17)
    case zhTwGreeting = "zh_tw_greeting"
    case zhTwWelcomeAboard = "zh_tw_welcome_aboard"
    case zhTwTrainBoundFor = "zh_tw_train_bound_for"
    case zhTwBoundFor = "zh_tw_bound_for"
    case zhTwNext = "zh_tw_next"
    case zhTwNextTerminus = "zh_tw_next_terminus"
    case zhTwTransferCan = "zh_tw_transfer_can"
    case zhTwTransferOther = "zh_tw_transfer_other"
    case zhTwApproaching = "zh_tw_approaching"
    case zhTwApproachingTerminus = "zh_tw_approaching_terminus"
    case zhTwTerminusThanks = "zh_tw_terminus_thanks"
    case zhTwTransferPrefix = "zh_tw_transfer_prefix"
    case zhTwTransferPrepareExit = "zh_tw_transfer_prepare_exit"
    case zhTwTransferOtherPrepareExit = "zh_tw_transfer_other_prepare_exit"
    case zhTwPrepareExit = "zh_tw_prepare_exit"
    case zhTwMindGap = "zh_tw_mind_gap"
    case zhTwDoorClosing = "zh_tw_door_closing"

    // MARK: zh-HK (17)
    case zhHkGreeting = "zh_hk_greeting"
    case zhHkWelcomeAboard = "zh_hk_welcome_aboard"
    case zhHkTrainBoundFor = "zh_hk_train_bound_for"
    case zhHkBoundFor = "zh_hk_bound_for"
    case zhHkNext = "zh_hk_next"
    case zhHkNextTerminus = "zh_hk_next_terminus"
    case zhHkTransferCan = "zh_hk_transfer_can"
    case zhHkTransferOther = "zh_hk_transfer_other"
    case zhHkApproaching = "zh_hk_approaching"
    case zhHkApproachingTerminus = "zh_hk_approaching_terminus"
    case zhHkTerminusThanks = "zh_hk_terminus_thanks"
    case zhHkTransferPrefix = "zh_hk_transfer_prefix"
    case zhHkTransferPrepareExit = "zh_hk_transfer_prepare_exit"
    case zhHkTransferOtherPrepareExit = "zh_hk_transfer_other_prepare_exit"
    case zhHkPrepareExit = "zh_hk_prepare_exit"
    case zhHkMindGap = "zh_hk_mind_gap"
    case zhHkDoorClosing = "zh_hk_door_closing"

    // MARK: fi-FI (14)
    case fiWelcome = "fi_welcome"
    case fiDestinationIs = "fi_destination_is"
    case fiNext = "fi_next"
    case fiNextTerminus = "fi_next_terminus"
    case fiTerminus = "fi_terminus"
    case fiApproaching = "fi_approaching"
    case fiApproachingTerminus = "fi_approaching_terminus"
    case fiTransferLine = "fi_transfer_line"
    case fiTransferOther = "fi_transfer_other"
    case fiTransferPrepareExit = "fi_transfer_prepare_exit"
    case fiPrepareExit = "fi_prepare_exit"
    case fiThankYou = "fi_thank_you"
    case fiBelongings = "fi_belongings"
    case fiMindStep = "fi_mind_step"

    // MARK: en-US (16)
    case enWelcomeAboard = "en_welcome_aboard"
    case enThisTrainBoundFor = "en_this_train_bound_for"
    case enBoundFor = "en_bound_for"
    case enNext = "en_next"
    case enNextIs = "en_next_is"
    case enTerminalStation = "en_terminal_station"
    case enApproaching = "en_approaching"
    case enChangeHereFor = "en_change_here_for"
    case enAnd = "en_and"
    case enTransferStation = "en_transfer_station"
    case enTransferHere = "en_transfer_here"
    case enThankYou = "en_thank_you"
    case enBelongings = "en_belongings"
    case enMindGap = "en_mind_gap"
    case enPrepareExit = "en_prepare_exit"
    case enDoorClosing = "en_door_closing"

    /// Language directory and voice locale owning this phrase slot.
    public var language: CabSpeechLanguage {
        switch self {
        case .jaWelcome, .jaBoundPrefix, .jaBoundSuffix, .jaNext, .jaApproaching,
             .jaTerminus, .jaTransfer, .jaBelongings, .jaMindStep, .jaHoldOn,
             .jaHoldDepart, .jaDoorClosing, .jaDoorRight, .jaSwayWarn,
             .jaPlatformIn, .jaPlatformBoard, .jaPause, .jaDesu,
             .jaNextTerminus, .jaApproachingTerminus, .jaArrivingAt,
             .jaTransferOther, .jaThankYou:
            return .jaJP
        case .zhTwGreeting, .zhTwWelcomeAboard, .zhTwTrainBoundFor, .zhTwBoundFor,
             .zhTwNext, .zhTwNextTerminus, .zhTwTransferCan, .zhTwTransferOther,
             .zhTwApproaching, .zhTwApproachingTerminus, .zhTwTerminusThanks,
             .zhTwTransferPrefix, .zhTwTransferPrepareExit,
             .zhTwTransferOtherPrepareExit, .zhTwPrepareExit, .zhTwMindGap,
             .zhTwDoorClosing:
            return .zhTW
        case .zhHkGreeting, .zhHkWelcomeAboard, .zhHkTrainBoundFor, .zhHkBoundFor,
             .zhHkNext, .zhHkNextTerminus, .zhHkTransferCan, .zhHkTransferOther,
             .zhHkApproaching, .zhHkApproachingTerminus, .zhHkTerminusThanks,
             .zhHkTransferPrefix, .zhHkTransferPrepareExit,
             .zhHkTransferOtherPrepareExit, .zhHkPrepareExit, .zhHkMindGap,
             .zhHkDoorClosing:
            return .zhHK
        case .fiWelcome, .fiDestinationIs, .fiNext, .fiNextTerminus, .fiTerminus,
             .fiApproaching, .fiApproachingTerminus, .fiTransferLine,
             .fiTransferOther, .fiTransferPrepareExit, .fiPrepareExit,
             .fiThankYou, .fiBelongings, .fiMindStep:
            return .fiFI
        case .enWelcomeAboard, .enThisTrainBoundFor, .enBoundFor, .enNext,
             .enNextIs, .enTerminalStation, .enApproaching, .enChangeHereFor,
             .enAnd, .enTransferStation, .enTransferHere, .enThankYou,
             .enBelongings, .enMindGap, .enPrepareExit, .enDoorClosing:
            return .enUS
        }
    }

    /// Bundle subdirectory under `CabAnnouncer/` (e.g. `"CabAnnouncer/ja-JP"`).
    public var resourceSubdirectory: String {
        "\(CabAnnouncerAudio.resourceRootDirectory)/\(language.bcp47)"
    }

    /// Audio filename including `.m4a` extension.
    public var fileName: String {
        "\(rawValue).m4a"
    }

    /// Relative path inside the `CabAnnouncer/` bundle tree (e.g. `"ja-JP/ja_welcome.m4a"`).
    public var relativePath: String {
        "\(language.bcp47)/\(fileName)"
    }

    /// Graceful TTS fallback text if the pre-recorded `.m4a` cannot be loaded at runtime.
    public var fallbackText: String {
        switch self {
        case .jaWelcome: "ご乗車ありがとうございます。"
        case .jaBoundPrefix: "この電車は、"
        case .jaBoundSuffix: "行きです。"
        case .jaNext: "次は、"
        case .jaApproaching: "まもなく、"
        case .jaTerminus: "終点です。"
        case .jaTransfer: "は、お乗り換えです。"
        case .jaBelongings: "お忘れ物のないよう、ご注意ください。"
        case .jaMindStep: "お降りの際は、足元にご注意ください。"
        case .jaHoldOn: "車内では、つり革や手すりにおつかまりください。"
        case .jaHoldDepart: "発車の際は、手すりなどにおつかまりください。"
        case .jaDoorClosing: "ドアが閉まります。ご注意ください。"
        case .jaDoorRight: "お出口は右側です。"
        case .jaSwayWarn: "この先大きく揺れますのでご注意ください。"
        case .jaPlatformIn: "まもなく、電車がまいります。危ないですから、黄色い線の内側までお下がりください。"
        case .jaPlatformBoard: "ご乗車の際は、足元にご注意ください。"
        case .jaPause: "、"
        case .jaDesu: "です。"
        case .jaNextTerminus: "次は、終点、"
        case .jaApproachingTerminus: "まもなく、終点、"
        case .jaArrivingAt: "に到着します。"
        case .jaTransferOther: "他路線はお乗り換えです。"
        case .jaThankYou: "ご乗車ありがとうございました。"

        case .zhTwGreeting: "各位旅客您好，"
        case .zhTwWelcomeAboard: "歡迎搭乘"
        case .zhTwTrainBoundFor: "本列車開往"
        case .zhTwBoundFor: "開往"
        case .zhTwNext: "下一站，"
        case .zhTwNextTerminus: "下一站是終點站，"
        case .zhTwTransferCan: "可轉乘"
        case .zhTwTransferOther: "本站可轉乘其他路線。"
        case .zhTwApproaching: "即將抵達，"
        case .zhTwApproachingTerminus: "即將抵達終點站，"
        case .zhTwTerminusThanks: "感謝您的搭乘，下車時請記得隨身行李。"
        case .zhTwTransferPrefix: "轉乘"
        case .zhTwTransferPrepareExit: "的旅客，請準備下車。"
        case .zhTwTransferOtherPrepareExit: "轉乘其他路線的旅客，請準備下車。"
        case .zhTwPrepareExit: "請準備下車。"
        case .zhTwMindGap: "下車時請注意月台與車廂間隙。"
        case .zhTwDoorClosing: "車門即將關閉，請注意。"

        case .zhHkGreeting: "各位乘客，"
        case .zhHkWelcomeAboard: "歡迎乘搭，"
        case .zhHkTrainBoundFor: "本列車前往，"
        case .zhHkBoundFor: "前往，"
        case .zhHkNext: "下一站，"
        case .zhHkNextTerminus: "下一站係終點站，"
        case .zhHkTransferCan: "乘客可以轉乘，"
        case .zhHkTransferOther: "乘客可以轉乘其他路線。"
        case .zhHkApproaching: "列車即將到達，"
        case .zhHkApproachingTerminus: "列車即將到達終點站，"
        case .zhHkTerminusThanks: "多謝乘搭，落車時請記得帶齊隨身物品。"
        case .zhHkTransferPrefix: "轉乘"
        case .zhHkTransferPrepareExit: "嘅乘客，請準備落車。"
        case .zhHkTransferOtherPrepareExit: "轉乘其他路線嘅乘客，請準備落車。"
        case .zhHkPrepareExit: "請準備落車。"
        case .zhHkMindGap: "落車請小心月台空隙。"
        case .zhHkDoorClosing: "車門即將關閉，請勿靠近車門。"

        case .fiWelcome: "Tervetuloa tähän junaan."
        case .fiDestinationIs: "Junan määränpää on,"
        case .fiNext: "Seuraava asema,"
        case .fiNextTerminus: "Seuraava asema on pääteasema,"
        case .fiTerminus: "Pääteasema."
        case .fiApproaching: "Saavumme pian asemalle,"
        case .fiApproachingTerminus: "Saavumme pian pääteasemalle,"
        case .fiTransferLine: "Vaihtoyhteys linjalle,"
        case .fiTransferOther: "Tällä asemalla on vaihtoyhteyksiä muille linjoille."
        case .fiTransferPrepareExit: "Vaihtavat matkustajat, valmistautukaa poistumaan junasta."
        case .fiPrepareExit: "Olkaa hyvä ja valmistautukaa poistumaan junasta."
        case .fiThankYou: "Kiitos matkasta."
        case .fiBelongings: "Muistathan ottaa kaikki matkatavarasi mukaan."
        case .fiMindStep: "Ole varovainen poistuessasi junasta."

        case .enWelcomeAboard: "Welcome aboard"
        case .enThisTrainBoundFor: "This train is bound for"
        case .enBoundFor: "bound for"
        case .enNext: "Next stop,"
        case .enNextIs: "The next stop is"
        case .enTerminalStation: "the terminal station."
        case .enApproaching: "Now approaching"
        case .enChangeHereFor: "Change here for"
        case .enAnd: "and"
        case .enTransferStation: "Transfer is available at this station."
        case .enTransferHere: "Transfer is available here."
        case .enThankYou: "Thank you for riding with us."
        case .enBelongings: "Please remember to take all your personal belongings with you."
        case .enMindGap: "Please mind the platform gap when leaving the train."
        case .enPrepareExit: "Please prepare to leave the train."
        case .enDoorClosing: "The doors are closing. Please stand clear."
        }
    }

    /// All phrase slots belonging to `language`.
    public static func phrases(for language: CabSpeechLanguage) -> [CabSpeechPhrase] {
        allCases.filter { $0.language == language }
    }
}

/// Decision 1228: pure value-type unit of a sequential cabin PA broadcast.
public enum CabSpeechSegment: Hashable, Sendable {
    /// A pre-recorded common `.m4a` phrase from the shared 5-language audio library.
    case phrase(CabSpeechPhrase)
    /// A station or destination name slot.
    ///
    /// Resolves to a pre-recorded per-MapPack station `.m4a` when a
    /// ``CabStationAudioResolver`` provides one (PR-A0b hook); otherwise falls
    /// back solely for this name segment to ranked `AVSpeechSynthesizer` while
    /// keeping all surrounding phrases on pre-recorded `.m4a`.
    case stationName(rawName: String, spokenText: String, language: CabSpeechLanguage)
    /// Dynamic spoken text (player-named line, service label, or transfer line)
    /// rendered by ranked `AVSpeechSynthesizer`.
    case spokenText(String, language: CabSpeechLanguage)
    /// Deterministic silence pause in milliseconds.
    case pause(milliseconds: Int)

    /// The spoken language associated with this segment, or `nil` for pauses.
    public var language: CabSpeechLanguage? {
        switch self {
        case .phrase(let phrase): phrase.language
        case .stationName(_, _, let language): language
        case .spokenText(_, let language): language
        case .pause: nil
        }
    }
}

/// Optional safety/utility broadcast categories backed by the shared phrase library.
public enum CabSafetyAnnouncementKind: String, CaseIterable, Hashable, Sendable {
    case doorClosing
    case mindStepOrGap
}

/// Extension point for per-MapPack pre-recorded station-name `.m4a` lookups
/// (PR-A0b). Returning `nil` falls back cleanly to system TTS for that station only.
public typealias CabStationAudioResolver = @Sendable (
    _ rawStationName: String,
    _ language: CabSpeechLanguage
) -> URL?

/// Decision 1240 (PR-A0b): contextual hints attached to a ``CabAnnouncement``
/// so ``CabStationAudioLibrary`` restricts lookups to the active map region and
/// disambiguates same-name stations across different railway systems (such as
/// Taiwan `市政府` Taipei Metro vs. Taichung Metro, `美術館` Kaohsiung LRT vs.
/// TRA, and Kyushu `別府` Fukuoka Subway Befu vs. JR Kyushu Beppu).
public struct CabStationAudioContext: Hashable, Sendable {
    /// WGS-84 coordinate used to break same-name station ties on custom lines.
    public struct Coordinate: Hashable, Sendable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public let region: RailDiscoveryRegion?
    public let systemID: String?
    public let stationCoordinates: [String: Coordinate]

    public init(
        region: RailDiscoveryRegion? = nil,
        systemID: String? = nil,
        stationCoordinates: [String: Coordinate] = [:]
    ) {
        self.region = region
        self.systemID = systemID
        self.stationCoordinates = stationCoordinates
    }
}

/// Context-aware station-name audio resolver (Decision 1240 / PR-A0b).
public typealias CabContextualStationAudioResolver = @Sendable (
    _ rawStationName: String,
    _ language: CabSpeechLanguage,
    _ context: CabStationAudioContext
) -> URL?

/// Resource lookup utilities for the bundled 5-language cabin PA phrase library.
public enum CabAnnouncerAudio: Sendable {
    /// Root folder copied into `GamePresentation`'s SwiftPM resource bundle.
    public static let resourceRootDirectory = "CabAnnouncer"

    /// Target resource bundle containing `CabAnnouncer/<language>/<slot>.m4a`.
    public static var resourceBundle: Bundle { .module }

    /// Resolves the bundled `.m4a` URL for `phrase`, or `nil` if absent.
    public static func url(
        for phrase: CabSpeechPhrase,
        in bundle: Bundle = CabAnnouncerAudio.resourceBundle
    ) -> URL? {
        bundle.url(
            forResource: phrase.rawValue,
            withExtension: "m4a",
            subdirectory: phrase.resourceSubdirectory
        )
    }

    /// Resolves the bundled `.m4a` URL by raw slot ID and language, or `nil` if absent.
    public static func url(
        forSlot slotID: String,
        language: CabSpeechLanguage,
        in bundle: Bundle = CabAnnouncerAudio.resourceBundle
    ) -> URL? {
        bundle.url(
            forResource: slotID,
            withExtension: "m4a",
            subdirectory: "\(resourceRootDirectory)/\(language.bcp47)"
        )
    }

    /// Lists all bundled `.m4a` relative paths (`"<lang>/<slot>.m4a"`) under `CabAnnouncer/`.
    public static func allBundledRelativePaths(
        in bundle: Bundle = CabAnnouncerAudio.resourceBundle
    ) -> [String] {
        guard let rootURL = bundle.url(forResource: resourceRootDirectory, withExtension: nil) else {
            return []
        }
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let basePath = rootURL.standardizedFileURL.path
        let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
        var paths: [String] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension.lowercased() == "m4a" else { continue }
            let fullPath = fileURL.standardizedFileURL.path
            if fullPath.hasPrefix(prefix) {
                paths.append(String(fullPath.dropFirst(prefix.count)))
            }
        }
        return paths.sorted()
    }
}

/// Platform-independent TTS voice descriptor enabling deterministic,
/// Linux-testable voice quality ranking (Decisions 1228, 1237).
public struct CabVoiceCandidate: Hashable, Sendable {
    /// Quality tier mirrored from `AVSpeechSynthesisVoiceQuality`.
    public enum Quality: Int, Comparable, CaseIterable, Hashable, Sendable {
        case `default` = 0
        case enhanced = 1
        case premium = 2

        public static func < (lhs: Quality, rhs: Quality) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Gender metadata mirrored from `AVSpeechSynthesisVoiceGender`.
    public enum Gender: Int, CaseIterable, Hashable, Sendable {
        case unspecified = 0
        case male = 1
        case female = 2
    }

    /// Synthesizer naturalness tier used to prevent legacy 1990s robotic voices
    /// (`com.apple.eloquence.*`, `com.apple.speech.synthesis.voice.*`) and
    /// novelty voices from overriding modern Apple standard/neural voices
    /// (Decision 1237).
    public enum SynthesizerTier: Int, Comparable, CaseIterable, Hashable, Sendable {
        case novelty = 0
        case robotic = 1
        case standard = 2

        public static func < (lhs: SynthesizerTier, rhs: SynthesizerTier) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public let identifier: String
    public let language: String
    public let quality: Quality
    public let isNovelty: Bool
    public let gender: Gender
    public let name: String

    public init(
        identifier: String,
        language: String,
        quality: Quality,
        isNovelty: Bool = false,
        gender: Gender = .unspecified,
        name: String = ""
    ) {
        self.identifier = identifier
        self.language = language
        self.quality = quality
        self.isNovelty = isNovelty
        self.gender = gender
        self.name = name
    }
}

/// Pure voice-selection and script-safety helper for `AVSpeechSynthesizer` fallback.
public enum CabVoiceSelection: Sendable {
    /// Normalizes a BCP-47 locale tag (`"zh_TW"` → `"zh-tw"`).
    public static func normalizedTag(_ tag: String) -> String {
        tag.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    /// Extracts the primary language subtag (`"zh-TW"` → `"zh"`).
    public static func primarySubtag(_ tag: String) -> String {
        let normalized = normalizedTag(tag)
        return normalized.split(separator: "-").first.map(String.init) ?? normalized
    }

    /// Classifies `candidate` into modern natural `.standard`, legacy `.robotic`
    /// (`com.apple.eloquence.*`, `com.apple.speech.synthesis.voice.*`), or `.novelty`.
    public static func synthesizerTier(for candidate: CabVoiceCandidate) -> CabVoiceCandidate.SynthesizerTier {
        let id = candidate.identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if candidate.isNovelty || id.hasPrefix("com.apple.voice.novelty.") {
            return .novelty
        }
        if id.hasPrefix("com.apple.eloquence.") || id.hasPrefix("com.apple.speech.synthesis.voice.") {
            return .robotic
        }
        return .standard
    }

    /// Ranks installed TTS voice candidates for `targetLanguage` (Decisions 1228, 1237):
    /// 1. Exact locale match (e.g. `zh-TW` == `zh-TW`; `yue-HK` / `zh-Hant-HK`
    ///    treated as exact equivalents for `zh-HK`) beats primary-subtag fallback.
    /// 2. Only natural `.standard` voices are selected; legacy robotic voices
    ///    (`com.apple.eloquence.*`, `com.apple.speech.synthesis.voice.*`) and
    ///    novelty voices are excluded. If exact-locale candidates exist but all
    ///    are robotic/novelty, returns `nil` so the caller falls back to
    ///    `AVSpeechSynthesisVoice(language:)` rather than picking Eloquence or a
    ///    mismatched regional variant.
    /// 3. Strictly ranks `.premium` > `.enhanced` > `.default`.
    /// 4. Within the same quality tier, prefers female PA voices matching the
    ///    pre-recorded common phrase library (`.female` > `.unspecified` > `.male`),
    ///    then modern neural/Siri/compact identifier families, then preferred
    ///    locale default voice names (`Meijia`, `Kyoko`, `Sinji`, `Satu`,
    ///    `Zoe`/`Ava`/`Samantha`), and finally deterministic identifier order.
    public static func bestVoice(
        for targetLanguage: String,
        from candidates: [CabVoiceCandidate]
    ) -> CabVoiceCandidate? {
        let target = normalizedTag(targetLanguage)
        guard !target.isEmpty else { return nil }
        let targetPrimary = primarySubtag(target)

        var exactAll: [CabVoiceCandidate] = []
        var primaryStandard: [CabVoiceCandidate] = []

        for candidate in candidates {
            let cand = normalizedTag(candidate.language)
            let rank = localeMatchRank(candidateTag: cand, targetTag: target, targetPrimary: targetPrimary)
            if rank == 2 {
                exactAll.append(candidate)
            } else if rank == 1 && synthesizerTier(for: candidate) == .standard {
                primaryStandard.append(candidate)
            }
        }

        let eligible: [CabVoiceCandidate]
        if !exactAll.isEmpty {
            let exactStandard = exactAll.filter { synthesizerTier(for: $0) == .standard }
            // Never pick Eloquence/robotic/novelty or downgrade to a different region
            // when exact-locale candidates exist; let AVSpeechSynthesisVoice(language:)
            // resolve the system default voice instead.
            guard !exactStandard.isEmpty else { return nil }
            eligible = exactStandard
        } else {
            eligible = primaryStandard
        }

        return eligible.max { lhs, rhs in
            if lhs.quality != rhs.quality {
                return lhs.quality < rhs.quality
            }
            let lhsGender = genderRank(lhs.gender)
            let rhsGender = genderRank(rhs.gender)
            if lhsGender != rhsGender {
                return lhsGender < rhsGender
            }
            let lhsFamily = identifierFamilyRank(for: lhs.identifier)
            let rhsFamily = identifierFamilyRank(for: rhs.identifier)
            if lhsFamily != rhsFamily {
                return lhsFamily < rhsFamily
            }
            let lhsPreferred = preferredNameRank(for: lhs, normalizedTarget: target)
            let rhsPreferred = preferredNameRank(for: rhs, normalizedTarget: target)
            if lhsPreferred != rhsPreferred {
                return lhsPreferred < rhsPreferred
            }
            // Deterministic tie-breaker: lexicographically earlier identifier wins.
            return lhs.identifier > rhs.identifier
        }
    }

    /// Chooses the TTS voice language for a dynamic token (`stationName` or `spokenText`).
    ///
    /// When an `en-US` secondary announcement carries a CJK-script station or line
    /// name (e.g. `"桃園"` or `"博多"` before per-MapPack English station clips
    /// exist), speaking it with the announcement's primary local voice avoids
    /// `en-US` TTS dropping or garbling CJK characters.
    public static func effectiveSpeechLanguage(
        for requested: CabSpeechLanguage,
        text: String,
        primaryLanguage: CabSpeechLanguage?
    ) -> CabSpeechLanguage {
        guard requested == .enUS,
              let primary = primaryLanguage,
              primary != .enUS,
              containsCJKScript(text)
        else {
            return requested
        }
        return primary
    }

    /// Returns `true` if `text` contains Han ideographs, Hiragana, or Katakana.
    public static func containsCJKScript(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x309F).contains(v)      // Hiragana
                || (0x30A0...0x30FF).contains(v)  // Katakana
                || (0x3400...0x4DBF).contains(v)  // CJK Unified Ideographs Ext A
                || (0x4E00...0x9FFF).contains(v)  // CJK Unified Ideographs
                || (0xF900...0xFAFF).contains(v)  // CJK Compatibility Ideographs
                || (0x20000...0x2A6DF).contains(v) // CJK Ext B
            {
                return true
            }
        }
        return false
    }

    private static func genderRank(_ gender: CabVoiceCandidate.Gender) -> Int {
        switch gender {
        case .female: return 2
        case .unspecified: return 1
        case .male: return 0
        }
    }

    private static func identifierFamilyRank(for identifier: String) -> Int {
        let id = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if id.hasPrefix("com.apple.voice.premium.") { return 6 }
        if id.hasPrefix("com.apple.voice.enhanced.") { return 5 }
        if id.hasPrefix("com.apple.ttsbundle.gryphon-neural") || id.hasPrefix("com.apple.ttsbundle.siri") {
            return 4
        }
        if id.hasPrefix("com.apple.voice.compact.") { return 3 }
        if id.hasPrefix("com.apple.voice.super-compact.")
            || id.hasPrefix("com.apple.ttsbundle.")
            || id.hasPrefix("com.apple.voice.")
        {
            return 2
        }
        return 1
    }

    private static func preferredVoiceNames(for normalizedTarget: String) -> [String] {
        switch normalizedTarget {
        case "zh-tw", "zh-hant-tw":
            return ["meijia", "shufen", "yu-shu"]
        case "zh-hk", "yue-hk", "yue", "zh-hant-hk":
            return ["sinji", "sin-ji"]
        case "ja-jp":
            return ["kyoko", "o-ren", "haruka"]
        case "fi-fi":
            return ["satu"]
        case "en-us":
            return ["zoe", "ava", "samantha", "allison", "nicky"]
        default:
            return []
        }
    }

    private static func preferredNameRank(
        for candidate: CabVoiceCandidate,
        normalizedTarget: String
    ) -> Int {
        let preferred = preferredVoiceNames(for: normalizedTarget)
        guard !preferred.isEmpty else { return 0 }
        let tokens = candidateNameTokens(for: candidate)
        for (index, preferredName) in preferred.enumerated() where tokens.contains(preferredName) {
            return preferred.count - index
        }
        return 0
    }

    private static func candidateNameTokens(for candidate: CabVoiceCandidate) -> Set<String> {
        var tokens: Set<String> = []
        let loweredName = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !loweredName.isEmpty {
            tokens.insert(loweredName)
            for part in loweredName.split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == ")" }) {
                tokens.insert(String(part))
            }
        }
        let loweredID = candidate.identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let trailing = loweredID.split(separator: ".").last.map(String.init), !trailing.isEmpty {
            tokens.insert(trailing)
            for suffix in ["-compact", "-premium", "-enhanced", "-super-compact"] where trailing.hasSuffix(suffix) {
                tokens.insert(String(trailing.dropLast(suffix.count)))
            }
            for part in trailing.split(separator: "_") {
                tokens.insert(String(part))
            }
        }
        return tokens
    }

    private static func localeMatchRank(
        candidateTag: String,
        targetTag: String,
        targetPrimary: String
    ) -> Int {
        if candidateTag == targetTag {
            return 2
        }
        if targetTag == "zh-hk" && (candidateTag == "yue-hk" || candidateTag == "yue" || candidateTag == "zh-hant-hk") {
            return 2
        }
        if targetTag == "zh-tw" && candidateTag == "zh-hant-tw" {
            return 2
        }
        if primarySubtag(candidateTag) == targetPrimary {
            return 1
        }
        return 0
    }
}
