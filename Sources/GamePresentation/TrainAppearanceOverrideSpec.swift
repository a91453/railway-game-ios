// Decision 1654 (docs/decisions/1654.md) & Decision 1796 (docs/decisions/1796.md):
// presentation-layer "Real Train Appearance Picker" pure-value specification
// and preference snapshot schema (D1). Aligns with Decision 1649 (IAP-0 options
// 1A/3A/4A/5A) and Decision 1673 (`AppStoreIAPCoordinator`):
// - Zero modifications to `GameCore` or save format v130.
// - Per-line appearance overrides (`lineID -> appearanceID`) live strictly in
//   the versioned presentation preference layer, never in `GameCore` saves.
// - Free single-region players may apply acquired real-line train appearances
//   from their entitled region onto custom lines in that same region.
// - All-regions unlock (`allRegionsBundle`, active Family Sharing, verified
//   legacy free access, or inactive paywall) enables every compatible real-train
//   appearance on any map (including cross-region, blank sandbox, and Rovaniemi)
//   without requiring per-world real-line acquisition.
// - Revocation or entitlement loss falls back to the system default at display
//   time without deleting stored preferences, so restoring access recovers every
//   override verbatim.
// - Trademark compliance (3A + 5A, Decision 1110 §7): all product titles, lock
//   prompts, appearance IDs, display keys, neutral titles and formation labels
//   avoid real railway operator, rolling-stock manufacturer, or entertainment
//   brand trademarks as commercial selling points.

import Foundation
import GameCore

/// Trilingual display text embedded directly in presentation specs so neutral
/// appearance labels and gate prompts stay self-contained and auditable.
public struct TrainAppearanceLocalizedText: Sendable, Equatable, Hashable, Codable {
    public var english: String
    public var traditionalChinese: String
    public var japanese: String

    public init(english: String, traditionalChinese: String, japanese: String) {
        self.english = english
        self.traditionalChinese = traditionalChinese
        self.japanese = japanese
    }

    public func text(in language: DisplayLanguage) -> String {
        switch language {
        case .english: return english
        case .traditionalChinese: return traditionalChinese
        case .japanese: return japanese
        }
    }

    public var allVariants: [String] {
        [english, traditionalChinese, japanese]
    }
}

/// Neutral propulsion / rolling-stock architecture category for formation metadata.
public enum TrainAppearancePropulsion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case highSpeedEMU
    case electricMultipleUnit
    case dieselRailcar
    case automatedGuideway
    case straddleMonorail
    case streetTram
    case mountainNarrowGauge

    public func label(in language: DisplayLanguage) -> String {
        switch self {
        case .highSpeedEMU:
            return TrainAppearanceLocalizedText(
                english: "High-Speed EMU",
                traditionalChinese: "高速電聯車",
                japanese: "高速電車"
            ).text(in: language)
        case .electricMultipleUnit:
            return TrainAppearanceLocalizedText(
                english: "Electric Multiple Unit",
                traditionalChinese: "電聯車",
                japanese: "電車"
            ).text(in: language)
        case .dieselRailcar:
            return TrainAppearanceLocalizedText(
                english: "Diesel Railcar",
                traditionalChinese: "柴油客車",
                japanese: "気動車"
            ).text(in: language)
        case .automatedGuideway:
            return TrainAppearanceLocalizedText(
                english: "Automated Guideway",
                traditionalChinese: "中運量自動導軌列車",
                japanese: "自動案内軌条列車"
            ).text(in: language)
        case .straddleMonorail:
            return TrainAppearanceLocalizedText(
                english: "Straddle Monorail",
                traditionalChinese: "跨座式單軌電車",
                japanese: "跨座式モノレール"
            ).text(in: language)
        case .streetTram:
            return TrainAppearanceLocalizedText(
                english: "Light Rail / Street Tram",
                traditionalChinese: "輕軌／路面電車",
                japanese: "ライトレール・路面電車"
            ).text(in: language)
        case .mountainNarrowGauge:
            return TrainAppearanceLocalizedText(
                english: "Narrow-Gauge Mountain Train",
                traditionalChinese: "窄軌登山列車",
                japanese: "狭軌登山列車"
            ).text(in: language)
        }
    }
}

/// Neutral technical formation metadata displayed in the appearance picker.
public struct TrainAppearanceFormation: Sendable, Equatable, Hashable, Codable {
    public var standardCarCount: Int
    public var minCars: Int
    public var maxCars: Int
    public var gaugeMillimeters: Int
    public var propulsion: TrainAppearancePropulsion

    public init(
        standardCarCount: Int,
        minCars: Int = 1,
        maxCars: Int? = nil,
        gaugeMillimeters: Int,
        propulsion: TrainAppearancePropulsion
    ) {
        let clampedStandard = max(1, standardCarCount)
        let clampedMin = max(1, min(minCars, clampedStandard))
        let clampedMax = max(clampedStandard, maxCars ?? clampedStandard)
        self.standardCarCount = clampedStandard
        self.minCars = clampedMin
        self.maxCars = clampedMax
        self.gaugeMillimeters = max(1, gaugeMillimeters)
        self.propulsion = propulsion
    }

    /// Formats an integer track gauge in millimetres with ASCII thousands commas
    /// (e.g. `1435` -> `"1,435 mm"`, `762` -> `"762 mm"`), independent of locale.
    public static func formattedGauge(_ millimeters: Int) -> String {
        let digits = String(max(0, millimeters))
        var grouped = ""
        grouped.reserveCapacity(digits.count + digits.count / 3)
        for (index, ch) in digits.enumerated() {
            let remaining = digits.count - index
            if index > 0 && remaining % 3 == 0 {
                grouped.append(",")
            }
            grouped.append(ch)
        }
        return "\(grouped) mm"
    }

    /// Concise, trademark-neutral formation badge text.
    /// - Straddle monorails and rubber-tyre automated guideways omit rail gauge.
    /// - Articulated street trams / light rail omit raw car count and show a
    ///   single-set label alongside the thousands-grouped gauge.
    public func summary(in language: DisplayLanguage) -> String {
        let unit = propulsion.label(in: language)
        switch propulsion {
        case .straddleMonorail, .automatedGuideway:
            switch language {
            case .english:
                return "\(standardCarCount)-car · \(unit)"
            case .traditionalChinese:
                return "\(standardCarCount) 節編組・\(unit)"
            case .japanese:
                return "\(standardCarCount)両編成・\(unit)"
            }
        case .streetTram:
            let gaugeText = Self.formattedGauge(gaugeMillimeters)
            switch language {
            case .english:
                return "Single Set · \(gaugeText) · \(unit)"
            case .traditionalChinese:
                return "單組・\(gaugeText)・\(unit)"
            case .japanese:
                return "1編成・\(gaugeText)・\(unit)"
            }
        case .highSpeedEMU, .electricMultipleUnit, .dieselRailcar, .mountainNarrowGauge:
            let gaugeText = Self.formattedGauge(gaugeMillimeters)
            switch language {
            case .english:
                return "\(standardCarCount)-car · \(gaugeText) · \(unit)"
            case .traditionalChinese:
                return "\(standardCarCount) 節編組・\(gaugeText)・\(unit)"
            case .japanese:
                return "\(standardCarCount)両編成・\(gaugeText)・\(unit)"
            }
        }
    }
}

/// Codable bridge over `GameCore.TrainFamily` plus the standard untyped car.
public enum TrainAppearanceTrainClass: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case metro
    case railway
    case highSpeed
    case special
    case standardCar

    public init(family: TrainFamily) {
        switch family {
        case .metro: self = .metro
        case .railway: self = .railway
        case .highSpeed: self = .highSpeed
        case .special: self = .special
        }
    }

    public init(trainType: TrainType?) {
        if let trainType {
            self.init(family: trainType.family)
        } else {
            self = .standardCar
        }
    }

    public var order: Int {
        switch self {
        case .metro: return 0
        case .railway: return 1
        case .highSpeed: return 2
        case .special: return 3
        case .standardCar: return 4
        }
    }
}

/// Pure-value description of a service line evaluated by the appearance picker.
public struct TrainAppearanceLineTarget: Sendable, Equatable, Hashable, Codable {
    public var lineID: LineID
    /// Launch real-world region of the active map (`nil` on Rovaniemi or sandbox).
    public var region: IAPRegion?
    /// `true` for player-built custom lines; `false` for acquired real lines
    /// that already render with their own authentic stock (`RealLineStock`).
    public var isCustomLine: Bool
    public var isFreightLine: Bool
    public var trainClass: TrainAppearanceTrainClass
    /// Optional `TrainType.rawValue` code (`nil` for standard untyped cars).
    public var trainTypeCode: String?

    public init(
        lineID: LineID,
        region: IAPRegion?,
        isCustomLine: Bool = true,
        isFreightLine: Bool = false,
        trainClass: TrainAppearanceTrainClass = .standardCar,
        trainTypeCode: String? = nil
    ) {
        self.lineID = lineID
        self.region = region
        self.isCustomLine = isCustomLine
        self.isFreightLine = isFreightLine
        self.trainClass = trainClass
        self.trainTypeCode = trainTypeCode
    }

    public init(
        lineID: LineID,
        region: IAPRegion?,
        isCustomLine: Bool = true,
        isFreightLine: Bool = false,
        trainType: TrainType?
    ) {
        self.init(
            lineID: lineID,
            region: region,
            isCustomLine: isCustomLine,
            isFreightLine: isFreightLine,
            trainClass: TrainAppearanceTrainClass(trainType: trainType),
            trainTypeCode: trainType?.rawValue
        )
    }
}

/// Compatibility rule restricting which custom lines and train classes may wear
/// a real-line appearance option.
public struct TrainAppearanceCompatibilityRule: Sendable, Equatable, Hashable, Codable {
    /// Allowed train classes in canonical order (deterministic JSON encoding).
    public var allowedClasses: [TrainAppearanceTrainClass]
    /// When non-empty, only lines whose `trainTypeCode` appears here qualify.
    public var allowedTrainTypeCodes: [String]
    /// Passenger train appearances never apply to freight lines.
    public var allowsFreightLine: Bool
    /// Picker applies to custom lines; acquired real lines keep their own
    /// stock, but the forest railway's (decision 2450).
    public var allowsAcquiredRealLineOverride: Bool

    public init(
        allowedClasses: [TrainAppearanceTrainClass],
        allowedTrainTypeCodes: [String] = [],
        allowsFreightLine: Bool = false,
        allowsAcquiredRealLineOverride: Bool = false
    ) {
        self.allowedClasses = Array(Set(allowedClasses)).sorted { $0.order < $1.order }
        self.allowedTrainTypeCodes = Array(Set(allowedTrainTypeCodes)).sorted()
        self.allowsFreightLine = allowsFreightLine
        self.allowsAcquiredRealLineOverride = allowsAcquiredRealLineOverride
    }

    public static let highSpeedOnly = TrainAppearanceCompatibilityRule(
        allowedClasses: [.highSpeed]
    )

    public static let metroAndLightRail = TrainAppearanceCompatibilityRule(
        allowedClasses: [.metro, .standardCar]
    )

    public static let railwayOnly = TrainAppearanceCompatibilityRule(
        allowedClasses: [.railway, .standardCar]
    )

    public static let commuterRailOrMetro = TrainAppearanceCompatibilityRule(
        allowedClasses: [.metro, .railway, .standardCar]
    )

    public static let monorailOnly = TrainAppearanceCompatibilityRule(
        allowedClasses: [.special],
        allowedTrainTypeCodes: [TrainType.monorail.rawValue]
    )

    /// Decision 2450: the forest railway's two trains, on a line laid by hand
    /// or on the railway itself once bought.
    public static let mountainNarrowGaugeOnly = TrainAppearanceCompatibilityRule(
        allowedClasses: [.railway],
        allowedTrainTypeCodes: [TrainType.alishan.rawValue],
        allowsAcquiredRealLineOverride: true
    )

    public func isCompatible(with target: TrainAppearanceLineTarget) -> Bool {
        if target.isFreightLine && !allowsFreightLine {
            return false
        }
        if !target.isCustomLine && !allowsAcquiredRealLineOverride {
            return false
        }
        if !allowedTrainTypeCodes.isEmpty {
            guard let code = target.trainTypeCode else { return false }
            return allowedTrainTypeCodes.contains(code)
        }
        return allowedClasses.contains(target.trainClass)
    }

    public func isCompatible(
        trainType: TrainType?,
        isFreightLine: Bool = false,
        isCustomLine: Bool = true
    ) -> Bool {
        isCompatible(
            with: TrainAppearanceLineTarget(
                lineID: LineID(rawValue: 0),
                region: nil,
                isCustomLine: isCustomLine,
                isFreightLine: isFreightLine,
                trainType: trainType
            )
        )
    }
}

/// One real-line train appearance option in the presentation-layer picker.
public struct TrainAppearanceOption: Sendable, Equatable, Hashable, Codable, Identifiable {
    /// Stable, trademark-neutral appearance identifier persisted in preferences.
    public var id: String
    /// Launch map region (`IAPRegion`) this real-line appearance belongs to.
    public var region: IAPRegion
    /// Primary `GameCore.LineAcquisition.realLine` key (e.g. `"tra:PINGXI"`).
    public var sourceRealLineID: String
    /// Additional same-region `LineAcquisition.realLine` keys running the same
    /// stock that also unlock this appearance when acquired.
    public var alternateSourceRealLineIDs: [String]
    /// Bridge key into `Map3DTrainSet` / `RealLineStock` (e.g. `"highSpeed"`).
    public var trainSetKey: String
    /// Neutral UI / localization identifier key.
    public var displayKey: String
    /// Trademark-neutral display name in EN / ZH-Hant / JA.
    public var title: TrainAppearanceLocalizedText
    /// Neutral technical formation metadata.
    public var formation: TrainAppearanceFormation
    /// Target line and train-class compatibility rule.
    public var compatibility: TrainAppearanceCompatibilityRule

    public init(
        id: String,
        region: IAPRegion,
        sourceRealLineID: String,
        alternateSourceRealLineIDs: [String] = [],
        trainSetKey: String,
        displayKey: String? = nil,
        title: TrainAppearanceLocalizedText,
        formation: TrainAppearanceFormation,
        compatibility: TrainAppearanceCompatibilityRule
    ) {
        self.id = id
        self.region = region
        self.sourceRealLineID = sourceRealLineID
        self.alternateSourceRealLineIDs = alternateSourceRealLineIDs
        self.trainSetKey = trainSetKey
        self.displayKey = displayKey ?? "trainAppearance.\(id)"
        self.title = title
        self.formation = formation
        self.compatibility = compatibility
    }

    /// Primary plus alternate source real-line IDs in deterministic order.
    public var allSourceRealLineIDs: [String] {
        var result: [String] = [sourceRealLineID]
        for alternate in alternateSourceRealLineIDs where !result.contains(alternate) {
            result.append(alternate)
        }
        return result
    }

    /// Whether acquiring any of this option's real lines satisfies acquisition gating.
    public func isUnlocked(by acquiredRealLineIDs: Set<String>) -> Bool {
        allSourceRealLineIDs.contains { acquiredRealLineIDs.contains($0) }
    }

    public func displayName(in language: DisplayLanguage) -> String {
        title.text(in: language)
    }

    public func formationSummary(in language: DisplayLanguage) -> String {
        formation.summary(in: language)
    }
}

/// Pure-value entitlement view consumed by `TrainAppearanceOverrideEngine`,
/// bridging Decision 1673 (`IAPCoordinatorSnapshot`), Decision 1522/1649
/// (`IAPEntitlementSnapshot`), and Decision 1569/1649
/// (`StoreKitFamilyRevocationSnapshot`).
public struct TrainAppearanceEntitlementContext: Sendable, Equatable, Hashable, Codable {
    /// `true` when `allRegionsBundle` (paid, active Family Sharing, verified
    /// legacy free access, or inactive paywall) unlocks all compatible
    /// appearances across maps without per-world acquisition gating.
    public var allRegionsBundleActive: Bool
    /// Currently entitled launch regions, ordered by `IAPRegion.order`.
    public var entitledRegions: [IAPRegion]
    /// The player's free starter region, if resolved.
    public var starterRegion: IAPRegion?
    /// `true` if a paid/family entitlement revocation is recorded on the ledger.
    public var hasRevocation: Bool

    public init(
        allRegionsBundleActive: Bool,
        entitledRegions: [IAPRegion],
        starterRegion: IAPRegion? = nil,
        hasRevocation: Bool = false
    ) {
        self.allRegionsBundleActive = allRegionsBundleActive
        let unique = Set(allRegionsBundleActive ? IAPRegion.allCases : entitledRegions)
        self.entitledRegions = IAPRegion.allCases.filter { unique.contains($0) }
        self.starterRegion = starterRegion
        self.hasRevocation = hasRevocation
    }

    /// Bridges Decision 1673 `IAPCoordinatorSnapshot` (StoreKit 2 coordinator).
    ///
    /// - When the paywall is inactive (`!snapshot.isPaywallActive`) or
    ///   `unlockOrigin` is `.purchased`, `.familyShared`, or `.legacyFreeAccess`,
    ///   all regions are open and cross-region appearance mixing is active.
    /// - Otherwise (`.locked`), only regions where `canStartNewGame == true`
    ///   count as entitled. Non-free existing saves (`canStartNewGame == false`
    ///   and `canOpenExistingSave == true`) are excluded so overrides fall back
    ///   to the default appearance without erasing saved preferences.
    public init(coordinator snapshot: IAPCoordinatorSnapshot) {
        let grantsAllRegions: Bool
        if !snapshot.isPaywallActive {
            grantsAllRegions = true
        } else {
            switch snapshot.unlockOrigin {
            case .purchased, .familyShared, .legacyFreeAccess:
                grantsAllRegions = true
            case .locked:
                grantsAllRegions = false
            }
        }

        let entitled: [IAPRegion] = grantsAllRegions
            ? IAPRegion.allCases
            : snapshot.regions.filter(\.canStartNewGame).map(\.region)

        self.init(
            allRegionsBundleActive: grantsAllRegions,
            entitledRegions: entitled,
            starterRegion: snapshot.starterRegion,
            hasRevocation: !snapshot.revokedRegions.isEmpty
        )
    }

    /// Bridges Decision 1522 / 1649 `IAPEntitlementSnapshot`.
    public init(snapshot: IAPEntitlementSnapshot) {
        self.init(
            allRegionsBundleActive: snapshot.bundleActive,
            entitledRegions: snapshot.ownedRegions,
            starterRegion: snapshot.starterRegion,
            hasRevocation: !snapshot.revokedProducts.isEmpty
        )
    }

    /// Bridges Decision 1569 / 1649 `StoreKitFamilyRevocationSnapshot`.
    public init(familyRevocationSnapshot snapshot: StoreKitFamilyRevocationSnapshot) {
        let playableRegions: [IAPRegion] = snapshot.regions.compactMap { state in
            guard state.status == .playable else { return nil }
            return Self.mapRegion(state.region)
        }
        let allRegionsActive = StoreKitFamilyRevocationRegion.allCases.allSatisfy { region in
            guard let state = snapshot.state(of: region), state.status == .playable else { return false }
            return state.origins.contains { origin in
                origin == .bundleAllRegions || origin == .familyShared || origin == .promoOrTestFlight
            }
        }
        self.init(
            allRegionsBundleActive: allRegionsActive,
            entitledRegions: playableRegions,
            starterRegion: snapshot.pickHolder.map(Self.mapRegion),
            hasRevocation: !snapshot.revoked.isEmpty
        )
    }

    public static func freeStarter(_ region: IAPRegion, hasRevocation: Bool = false) -> Self {
        TrainAppearanceEntitlementContext(
            allRegionsBundleActive: false,
            entitledRegions: [region],
            starterRegion: region,
            hasRevocation: hasRevocation
        )
    }

    public static func allRegionsUnlocked(starterRegion: IAPRegion? = nil) -> Self {
        TrainAppearanceEntitlementContext(
            allRegionsBundleActive: true,
            entitledRegions: IAPRegion.allCases,
            starterRegion: starterRegion,
            hasRevocation: false
        )
    }

    public static let unselectedFirstLaunch = TrainAppearanceEntitlementContext(
        allRegionsBundleActive: false,
        entitledRegions: [],
        starterRegion: nil,
        hasRevocation: false
    )

    public func entitles(_ region: IAPRegion) -> Bool {
        allRegionsBundleActive || entitledRegions.contains(region)
    }

    private static func mapRegion(_ region: StoreKitFamilyRevocationRegion) -> IAPRegion {
        switch region {
        case .taiwan: return .taiwan
        case .hongKong: return .hongKong
        case .kyushuYamaguchi: return .kyushuYamaguchi
        case .kansai: return .kansai
        }
    }
}

/// Gate verdict returned when evaluating, applying, or resolving a real-train
/// appearance override on a custom line.
public enum TrainAppearanceGateVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Allowed within the player's entitled region (free starter or full bundle).
    case allowedSameRegion
    /// Allowed across regions because `allRegionsBundle` is active.
    case allowedCrossRegionMix
    /// Locked: requires the single non-consumable `allRegionsBundle` ("Unlock All Maps").
    case lockedRequiresAllRegionsBundle
    /// Locked: source real line has not been acquired in this world yet.
    case lockedRequiresRealLineAcquisition
    /// Locked: incompatible with this line's train class, freight status, or non-custom status.
    case lockedIncompatibleLineOrTrainType
    /// Stored override automatically fell back to the system default appearance
    /// after entitlement revocation/downgrade, missing acquisition, or retired ID.
    case fallbackToSystemDefaultAfterRevocation

    public var isAllowed: Bool {
        self == .allowedSameRegion || self == .allowedCrossRegionMix
    }

    public var isLocked: Bool {
        switch self {
        case .lockedRequiresAllRegionsBundle,
             .lockedRequiresRealLineAcquisition,
             .lockedIncompatibleLineOrTrainType:
            return true
        case .allowedSameRegion,
             .allowedCrossRegionMix,
             .fallbackToSystemDefaultAfterRevocation:
            return false
        }
    }

    public var isFallback: Bool {
        self == .fallbackToSystemDefaultAfterRevocation
    }

    /// Only cross-region locks surface the single non-consumable bundle upsell.
    public var upsellProductKind: IAPProductKind? {
        self == .lockedRequiresAllRegionsBundle ? .allRegionsBundle : nil
    }

    /// Trademark-neutral, player-facing localized explanation for UI badges and sheets.
    public func message(in language: DisplayLanguage) -> String {
        switch self {
        case .allowedSameRegion:
            return TrainAppearanceLocalizedText(
                english: "Available for your custom lines in this region.",
                traditionalChinese: "可套用於這個地區的自建路線。",
                japanese: "この地域の自前路線で使えます。"
            ).text(in: language)
        case .allowedCrossRegionMix:
            return TrainAppearanceLocalizedText(
                english: "Available on any map with Unlock All Maps.",
                traditionalChinese: "已啟用「全地圖解鎖」，可用於任何地圖。",
                japanese: "「全地図解放」により、どのマップでも使えます。"
            ).text(in: language)
        case .lockedRequiresAllRegionsBundle:
            return TrainAppearanceLocalizedText(
                english: "With Unlock All Maps, you can use this appearance on any map.",
                traditionalChinese: "購買「全地圖解鎖」後，即可在任何地圖使用這個列車外觀。",
                japanese: "「全地図解放」を購入すると、どのマップでもこの車両外観を使えます。"
            ).text(in: language)
        case .lockedRequiresRealLineAcquisition:
            return TrainAppearanceLocalizedText(
                english: "Buy the matching real line on this map to use this appearance.",
                traditionalChinese: "在這張地圖買下對應的真實路線後就能使用這個外觀。",
                japanese: "このマップで対応する実在路線を買収すると使えます。"
            ).text(in: language)
        case .lockedIncompatibleLineOrTrainType:
            return TrainAppearanceLocalizedText(
                english: "This line's trains cannot use this appearance.",
                traditionalChinese: "這條路線的車種無法使用這個列車外觀。",
                japanese: "この路線の車種ではこの車両外観を使えません。"
            ).text(in: language)
        case .fallbackToSystemDefaultAfterRevocation:
            return TrainAppearanceLocalizedText(
                english: "Showing the default appearance for this line.",
                traditionalChinese: "目前顯示這條路線的預設外觀。",
                japanese: "現在は、この路線の標準外観を表示しています。"
            ).text(in: language)
        }
    }
}

/// Specific diagnostic reason when a stored preference safely falls back to the
/// system default appearance.
public enum TrainAppearanceFallbackReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case unknownOrRetiredAppearanceID
    case entitlementRevokedOrDowngraded
    case crossRegionRequiresAllRegionsBundle
    case sourceRealLineNotAcquired
    case incompatibleLineOrTrainType
    case lineNotFound
    case invalidLineKey
}

/// Versioned presentation-layer player preference snapshot (`lineID -> appearanceID`).
/// Stored purely in `UserDefaults` / JSON preference storage — completely
/// independent of `GameCore` and save format v130.
public struct TrainAppearancePreferenceSnapshot: Sendable, Equatable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    /// Schema version written into serialized payloads to guard future upgrades.
    public var schemaVersion: Int
    /// Canonical JSON dictionary mapping `String(lineID.rawValue)` to
    /// `TrainAppearanceOption.id`.
    public var overridesByLineKey: [String: String]

    public static let empty = TrainAppearancePreferenceSnapshot()

    public init(
        schemaVersion: Int = TrainAppearancePreferenceSnapshot.currentSchemaVersion,
        overridesByLineKey: [String: String] = [:]
    ) {
        self.schemaVersion = schemaVersion
        var cleaned: [String: String] = [:]
        for (rawKey, rawValue) in overridesByLineKey {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
            cleaned[key] = value
        }
        self.overridesByLineKey = cleaned
    }

    public init(
        schemaVersion: Int = TrainAppearancePreferenceSnapshot.currentSchemaVersion,
        overrides: [LineID: String]
    ) {
        var mapped: [String: String] = [:]
        mapped.reserveCapacity(overrides.count)
        for (lineID, appearanceID) in overrides {
            let trimmed = appearanceID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            mapped[String(lineID.rawValue)] = trimmed
        }
        self.init(schemaVersion: schemaVersion, overridesByLineKey: mapped)
    }

    public var isEmpty: Bool { overridesByLineKey.isEmpty }
    public var count: Int { overridesByLineKey.count }

    /// Typed `LineID` view of valid integer keys in `overridesByLineKey`.
    public var overridesByLineID: [LineID: String] {
        var mapped: [LineID: String] = [:]
        mapped.reserveCapacity(overridesByLineKey.count)
        for (key, value) in overridesByLineKey {
            guard let raw = Int(key) else { continue }
            mapped[LineID(rawValue: raw)] = value
        }
        return mapped
    }

    public subscript(lineID: LineID) -> String? {
        get { overridesByLineKey[String(lineID.rawValue)] }
        set { setOverride(newValue, for: lineID) }
    }

    public func overrideID(for lineID: LineID) -> String? {
        overridesByLineKey[String(lineID.rawValue)]
    }

    public mutating func setOverride(_ appearanceID: String?, for lineID: LineID) {
        let key = String(lineID.rawValue)
        guard let appearanceID else {
            overridesByLineKey.removeValue(forKey: key)
            return
        }
        let trimmed = appearanceID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            overridesByLineKey.removeValue(forKey: key)
        } else {
            overridesByLineKey[key] = trimmed
        }
    }

    public mutating func clearOverride(for lineID: LineID) {
        overridesByLineKey.removeValue(forKey: String(lineID.rawValue))
    }

    public mutating func clearAll() {
        overridesByLineKey.removeAll()
    }
}

/// Outcome of decoding or loading a `TrainAppearancePreferenceSnapshot`.
public enum TrainAppearancePreferenceLoadStatus: Sendable, Equatable, Hashable, Codable {
    case loaded
    case empty
    case recoveredCorruptPayload
    /// Older or invalid schema version (`< currentSchemaVersion`) recovered to empty.
    case recoveredUnsupportedSchemaVersion(Int)
    /// Newer schema version (`> currentSchemaVersion`) kept read-only so this
    /// build renders defaults without overwriting or clearing newer user data.
    case unsupportedFutureSchemaVersion(Int)
}

/// Decoded snapshot paired with recovery and write-protection metadata.
public struct TrainAppearancePreferenceLoadResult: Sendable, Equatable, Hashable, Codable {
    public var snapshot: TrainAppearancePreferenceSnapshot
    public var status: TrainAppearancePreferenceLoadStatus
    /// Original raw bytes retained when `isReadOnly == true` (future schema) so
    /// callers never silently lose or overwrite newer payloads.
    public var rawPayloadData: Data?

    public init(
        snapshot: TrainAppearancePreferenceSnapshot,
        status: TrainAppearancePreferenceLoadStatus,
        rawPayloadData: Data? = nil
    ) {
        self.snapshot = snapshot
        self.status = status
        self.rawPayloadData = rawPayloadData
    }

    /// `true` when the payload comes from an unsupported future schema version
    /// and MUST NOT be overwritten or cleared by this build.
    public var isReadOnly: Bool {
        if case .unsupportedFutureSchemaVersion = status {
            return true
        }
        return false
    }

    /// Convenience inverse of `isReadOnly`.
    public var allowsWriteBack: Bool {
        !isReadOnly
    }

    public var didRecoverWithFallback: Bool {
        switch status {
        case .recoveredCorruptPayload, .recoveredUnsupportedSchemaVersion:
            return true
        case .loaded, .empty, .unsupportedFutureSchemaVersion:
            return false
        }
    }
}

/// Central pure-value registry for Decision 1654 (`D1`): schema constants,
/// trademark guardrail terms, and the built-in 4-region real-line appearance
/// catalog bridging `LineAcquisition.realLine` to `Map3DTrainSet.key`.
public enum TrainAppearanceOverrideRegistry {
    public static let decisionNumber = 1654
    /// Explicit architectural boundary: `GameCore` and save v130 stay untouched.
    public static let touchesGameCore = false
    public static let saveFormatVersionImpacted: Int? = nil

    public static let preferencesSchemaVersion = TrainAppearancePreferenceSnapshot.currentSchemaVersion
    /// Versioned `UserDefaults` storage key prefix to prevent cross-version corruption.
    public static let userDefaultsKeyPrefix = "alongtheline.presentation.trainAppearanceOverrides.v1."
    public static let defaultStorageKey = "default"

    public static func userDefaultsKey(for storageKey: String = defaultStorageKey) -> String {
        let trimmed = storageKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.isEmpty ? defaultStorageKey : trimmed
        return userDefaultsKeyPrefix + normalized
    }

    /// Only the single non-consumable `allRegionsBundle` is sold (IAP-0 1A).
    public static let storeProductKind: IAPProductKind = .allRegionsBundle

    public static let storeProductTitle = TrainAppearanceLocalizedText(
        english: "Unlock All Maps",
        traditionalChinese: "全地圖解鎖",
        japanese: "全地図解放"
    )

    public static let defaultAppearanceTitle = TrainAppearanceLocalizedText(
        english: "System Default",
        traditionalChinese: "系統預設外觀",
        japanese: "システム標準外観"
    )

    public static let pickerSectionTitle = TrainAppearanceLocalizedText(
        english: "Train Appearance",
        traditionalChinese: "列車外觀",
        japanese: "車両外観"
    )

    /// Multi-character railway operator, train service brand, rolling-stock
    /// manufacturer product, and entertainment brand trademarks forbidden in
    /// product titles, lock prompts, display keys, appearance IDs, and
    /// player-facing appearance catalog labels (3A + 5A, Decision 1110 §7).
    public static let forbiddenTrademarkSubstrings: [String] = [
        // Taiwan operators & branded train services
        "taiwan railway", "taiwan railways", "taiwan high speed rail", "thsr",
        "taipei metro", "new taipei metro", "trtc", "kaohsiung metro", "krtc",
        "taichung metro", "tmrt", "taoyuan metro", "taoyuan airport mrt", "tymc",
        "alishan forest railway",
        "tze-chiang", "chu-kuang", "puyuma", "taroko", "formosa star", "ming-ri",
        "blue train", "hai-feng", "shan-lan", "midsummer formosa",
        "台鐵", "臺鐵", "台灣鐵路", "臺灣鐵路", "台灣高鐵", "臺灣高鐵", "台高鐵", "台湾高鉄",
        "北捷", "台北捷運", "臺北捷運", "高捷", "高雄捷運", "中捷", "台中捷運", "臺中捷運",
        "桃捷", "桃園捷運", "新北捷運", "機場捷運", "阿里山林鐵", "阿里山森林鉄道", "林鐵處",
        "台北mrt", "新北mrt", "台中mrt", "高雄mrt", "桃園空港mrt",
        "自強", "莒光", "普悠瑪", "太魯閣", "環島之星", "鳴日", "藍皮解憂",
        "海風號", "海風号", "山嵐號", "山嵐号", "仲夏寶島", "仲夏宝島",
        // Hong Kong operators, branded services & entertainment brands
        "mtr corporation", "hong kong mtr", "peak tram",
        "disney", "disneyland", "sanrio",
        "港鐵", "香港鐵路", "機場快綫", "機場快線", "山頂纜車", "迪士尼",
        "エアポート・エクスプレス", "ピークトラム", "ディズニー",
        // Japan operators (JR, Kansai, Kyushu, Tokyo, Nagoya) & trademarked train service brands
        "jr east", "jr west", "jr central", "jr kyushu", "jr shikoku", "jr hokkaido", "jr group",
        "hankyu", "hanshin", "kintetsu", "keihan", "nankai", "meitetsu",
        "osaka metro", "kita-osaka", "kyoto municipal subway", "fukuoka subway",
        "kagoshima city tram", "kumamoto city tram", "nagasaki electric tramway",
        "nishi-nippon railroad", "nishitetsu",
        "keio", "odakyu", "tokyu", "tokyo metro", "toei", "seibu", "tobu", "keisei", "sotetsu",
        "keikyu", "tokyo monorail", "yurikamome", "rinkai", "aonami",
        "nagoya municipal", "nagoya city transportation",
        "rapi:t", "hinotori", "haruka", "kamome", "sonic", "aso boy",
        "yufuin no mori", "ibusuki no tamatebako", "36 plus 3", "seven stars",
        "mu-sky", "μsky", "urban network",
        "jr九州", "jr西日本", "jr東海", "jr東日本", "jr四国", "jr四國", "jr北海道",
        "阪急", "阪神", "近鐵", "近鉄", "京阪", "南海", "名鐵", "名鉄",
        "大阪地鐵", "大阪メトロ", "北大阪急行", "京都市營", "京都市営",
        "福岡市地鐵", "福岡市地下鉄", "鹿兒島市電", "鹿児島市電", "熊本市電",
        "長崎電氣軌道", "長崎電気軌道", "西日本鐵道", "西日本鉄道", "西鐵", "西鉄",
        "京王", "小田急", "東急", "東京地下鐵", "東京メトロ", "都營", "都営",
        "西武", "東武", "京成", "相鐵", "相鉄", "京急",
        "名古屋市營", "名古屋市営", "あおなみ", "青波",
        "火之鳥", "指宿之玉手箱", "由布院之森",
        "かもめ", "ソニック", "あそぼーい", "ゆふいんの森", "たまて箱", "ななつ星",
        "ミュースカイ", "はるか", "ひのとり", "ラピート",
        // Rolling-stock manufacturer product trademarks
        "citadis", "urbos",
    ]

    /// Short ASCII operator acronyms checked with ASCII letter boundaries so
    /// words like "train" or "tram" are never misclassified.
    public static let forbiddenTrademarkAcronyms: [String] = [
        "tra", "mtr", "jr", "kcr",
    ]

    /// Curated real-line appearance catalog across the four launch `IAPRegion`s.
    /// Every `sourceRealLineID` matches `LineAcquisition.realLine`, and every
    /// `trainSetKey` matches `RealLineStock.setKey(ofRealLine:)` and `Map3DTrainSet`.
    public static let catalog: [TrainAppearanceOption] = [
        // MARK: Taiwan (.taiwan)
        TrainAppearanceOption(
            id: "tw.hsr.700t",
            region: .taiwan,
            sourceRealLineID: RealBranchLine.taiwanHighSpeedRail,
            trainSetKey: Map3DTHSR700T.key,
            title: TrainAppearanceLocalizedText(
                english: "700T High-Speed Set",
                traditionalChinese: "700T 高速列車",
                japanese: "700T 高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 12, minCars: 6, maxCars: 12,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        TrainAppearanceOption(
            id: "tw.commuter.emu800",
            region: .taiwan,
            sourceRealLineID: "tra:LIUJIA",
            alternateSourceRealLineIDs: [
                "tra:SHALUN",
                RealBranchLine.yilanLine,
                RealBranchLine.northLinkLine,
                RealBranchLine.taitungLine,
                RealBranchLine.southLinkLine,
                RealBranchLine.pingtungLine,
            ],
            trainSetKey: "emu800",
            title: TrainAppearanceLocalizedText(
                english: "EMU800 Commuter Set",
                traditionalChinese: "EMU800 通勤電聯車",
                japanese: "EMU800 通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 10,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "tw.branch.dr1000",
            region: .taiwan,
            sourceRealLineID: "tra:PINGXI",
            alternateSourceRealLineIDs: ["tra:JIJI", "tra:NEIWAN", "tra:SHENAO"],
            trainSetKey: "dieselRailcar",
            title: TrainAppearanceLocalizedText(
                english: "DR1000 Branch Diesel Railcar",
                traditionalChinese: "DR1000 支線柴油客車",
                japanese: "DR1000 支線気動車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 3, minCars: 1, maxCars: 6,
                gaugeMillimeters: 1067, propulsion: .dieselRailcar
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "tw.metro.c341",
            region: .taiwan,
            sourceRealLineID: "trtc:BL",
            trainSetKey: "metroC341",
            title: TrainAppearanceLocalizedText(
                english: "C341 Heavy Metro Set",
                traditionalChinese: "C341 高運量都會列車",
                japanese: "C341 高輸送量メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 3, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.c381",
            region: .taiwan,
            sourceRealLineID: "trtc:R",
            alternateSourceRealLineIDs: ["trtc:G"],
            trainSetKey: "metroC381",
            title: TrainAppearanceLocalizedText(
                english: "C381 Heavy Metro Set",
                traditionalChinese: "C381 高運量都會列車",
                japanese: "C381 高輸送量メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 3, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.c371",
            region: .taiwan,
            sourceRealLineID: "trtc:R_XBT",
            alternateSourceRealLineIDs: ["trtc:G_XBT"],
            trainSetKey: "metroC371",
            title: TrainAppearanceLocalizedText(
                english: "C371 Branch Metro Set",
                traditionalChinese: "C371 支線都會列車",
                japanese: "C371 支線メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 3, minCars: 3, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.type370",
            region: .taiwan,
            sourceRealLineID: "trtc:BR",
            trainSetKey: Map3DTrainSet.wenhu370Key,
            title: TrainAppearanceLocalizedText(
                english: "Type 370 Automated People Mover",
                traditionalChinese: "370 型膠輪中運量列車",
                japanese: "370型 自動案内軌条列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 2, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .automatedGuideway
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.circular610",
            region: .taiwan,
            sourceRealLineID: "trtc:Y",
            trainSetKey: "circular610",
            title: TrainAppearanceLocalizedText(
                english: "610 Medium-Capacity Metro",
                traditionalChinese: "610 環狀中運量列車",
                japanese: "610 環状中量メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 2, maxCars: 4,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.airport.type1000",
            region: .taiwan,
            sourceRealLineID: "tymc:A",
            trainSetKey: Map3DTrainSet.taoyuanAirport1000Key,
            title: TrainAppearanceLocalizedText(
                english: "Type 1000 Airport Commuter",
                traditionalChinese: "1000 型機場線通勤列車",
                japanese: "1000型 空港通勤列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 4, maxCars: 5,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "tw.metro.elevated2",
            region: .taiwan,
            sourceRealLineID: "sanying:LB",
            trainSetKey: Map3DTrainSet.sanyingKey,
            title: TrainAppearanceLocalizedText(
                english: "2-Car Elevated Medium Metro",
                traditionalChinese: "2 節高架中運量列車",
                japanese: "2両 高架中量メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 2, maxCars: 4,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.green2",
            region: .taiwan,
            sourceRealLineID: "tmrt:TG",
            trainSetKey: "taichungGreen",
            title: TrainAppearanceLocalizedText(
                english: "2-Car Green Corridor Metro",
                traditionalChinese: "2 節綠廊中運量列車",
                japanese: "2両 緑線中量メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 2, maxCars: 4,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.metro.southern3",
            region: .taiwan,
            sourceRealLineID: "krtc:KR",
            alternateSourceRealLineIDs: ["krtc:KO"],
            trainSetKey: "kaohsiung",
            title: TrainAppearanceLocalizedText(
                english: "3-Car Harbour Metro Set",
                traditionalChinese: "3 節港都都會列車",
                japanese: "3両 港湾都市メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 3, minCars: 3, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.lrt.coastal5",
            region: .taiwan,
            sourceRealLineID: "ntdlrt:V",
            alternateSourceRealLineIDs: ["ntdlrt:VB"],
            trainSetKey: "danhaiLRT",
            title: TrainAppearanceLocalizedText(
                english: "5-Module Coastal Light Rail",
                traditionalChinese: "五模組濱海輕軌列車",
                japanese: "5車体 沿岸ライトレール"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.lrt.valley5",
            region: .taiwan,
            sourceRealLineID: "ntalrt:K",
            trainSetKey: "ankengLRT",
            title: TrainAppearanceLocalizedText(
                english: "5-Module Valley Light Rail",
                traditionalChinese: "五模組河谷輕軌列車",
                japanese: "5車体 渓谷ライトレール"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.lrt.harbour5",
            region: .taiwan,
            sourceRealLineID: "krtc:C",
            trainSetKey: "klrtCitadis",
            title: TrainAppearanceLocalizedText(
                english: "Circular Low-Floor Light Rail",
                traditionalChinese: "環狀低地板輕軌列車",
                japanese: "環状低床ライトレール"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "tw.mountain.narrow762",
            region: .taiwan,
            sourceRealLineID: "afr:AFR_ALISHAN",
            trainSetKey: "ALISHAN",
            title: TrainAppearanceLocalizedText(
                english: "Classic Alishan (DL-38)",
                traditionalChinese: "經典阿里山號（DL-38）",
                japanese: "クラシック阿里山号（DL-38）"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 2, maxCars: 8,
                gaugeMillimeters: 762, propulsion: .mountainNarrowGauge
            ),
            compatibility: .mountainNarrowGaugeOnly
        ),
        // Decision 2450.
        TrainAppearanceOption(
            id: "tw.mountain.evi762",
            region: .taiwan,
            sourceRealLineID: "afr:AFR_ALISHAN",
            trainSetKey: Map3DAlishanEvi.key,
            title: TrainAppearanceLocalizedText(
                english: "Alishan Evi (Senli)",
                traditionalChinese: "森里號（Evi）",
                japanese: "森里号（Evi）"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 2, maxCars: 8,
                gaugeMillimeters: 762, propulsion: .mountainNarrowGauge
            ),
            compatibility: .mountainNarrowGaugeOnly
        ),

        // MARK: Hong Kong (.hongKong)
        // Decision 1755: the urban lines (Tsuen Wan, Island, Kwun Tong,
        // Tseung Kwan O), the Airport Express, Tung Chung and Disneyland
        // Resort Lines run on 1,432 mm track; the East Rail and Tuen Ma
        // Lines, once the KCR's, on 1,435 mm.
        TrainAppearanceOption(
            id: "hk.airport.express8",
            region: .hongKong,
            sourceRealLineID: "hkmtr:AEL",
            trainSetKey: Map3DMTRAirportLine.expressKey,
            title: TrainAppearanceLocalizedText(
                english: "Airport Rail Link 8-Car Set",
                traditionalChinese: "機場聯絡 8 節編組列車",
                japanese: "空港連絡 8両編成"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1432, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "hk.commuter.harbour8",
            region: .hongKong,
            sourceRealLineID: "hkmtr:TCL",
            trainSetKey: Map3DMTRAirportLine.tungChungKey,
            title: TrainAppearanceLocalizedText(
                english: "Harbour Commuter 8-Car Set",
                traditionalChinese: "濱海通勤 8 節編組列車",
                japanese: "臨海通勤 8両編成"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1432, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "hk.metro.urban8",
            region: .hongKong,
            sourceRealLineID: "hkmtr:TWL",
            alternateSourceRealLineIDs: ["hkmtr:ISL", "hkmtr:KTL", "hkmtr:TKL", "hkmtr:TKL_LHP"],
            trainSetKey: Map3DMTRUrbanLine.key,
            title: TrainAppearanceLocalizedText(
                english: "Urban Heavy Metro 8-Car Set",
                traditionalChinese: "市區高運量 8 節都會列車",
                japanese: "都市高輸送量 8両メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1432, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "hk.commuter.corridor8",
            region: .hongKong,
            sourceRealLineID: "hkmtr:TML",
            trainSetKey: Map3DMTRTuenMaLine.key,
            title: TrainAppearanceLocalizedText(
                english: "East-West Corridor 8-Car Set",
                traditionalChinese: "東西走廊 8 節通勤列車",
                japanese: "東西連絡 8両通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "hk.commuter.northsouth9",
            region: .hongKong,
            sourceRealLineID: "hkmtr:EAL",
            alternateSourceRealLineIDs: ["hkmtr:EAL_LMC"],
            trainSetKey: Map3DMTREastRailLine.key,
            title: TrainAppearanceLocalizedText(
                english: "North-South Trunk 9-Car Set",
                traditionalChinese: "南北幹線 9 節通勤列車",
                japanese: "南北幹線 9両通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 9, minCars: 6, maxCars: 12,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "hk.metro.automated3",
            region: .hongKong,
            sourceRealLineID: "hkmtr:SIL",
            trainSetKey: Map3DMTRSouthIslandLine.key,
            title: TrainAppearanceLocalizedText(
                english: "Automated Metro 3-Car Set",
                traditionalChinese: "無人駕駛 3 節都會列車",
                japanese: "自動運転 3両メトロ"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 3, minCars: 3, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "hk.resort.shuttle4",
            region: .hongKong,
            sourceRealLineID: "hkmtr:DRL",
            trainSetKey: Map3DMTRDisneylandLine.key,
            title: TrainAppearanceLocalizedText(
                english: "Bay Resort Shuttle 4-Car Set",
                traditionalChinese: "海灣樂園接駁 4 節列車",
                japanese: "ベイリゾート連絡 4両編成"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 3, maxCars: 4,
                gaugeMillimeters: 1432, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),

        // MARK: Kyushu-Yamaguchi (.kyushuYamaguchi)
        TrainAppearanceOption(
            id: "kyushu.hsr.n700_8",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kyushushinkansen:KS",
            alternateSourceRealLineIDs: [RealBranchLine.kyushuShinkansenToShinMinamata],
            trainSetKey: Map3DKyushuN700.key,
            title: TrainAppearanceLocalizedText(
                english: "N700 Series 8-Car High-Speed Set",
                traditionalChinese: "N700 系 8 節高速列車",
                japanese: "N700系 8両高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 6, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.hsr.n700s_6",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kyushushinkansen:NK",
            trainSetKey: Map3DN700SKamome.key,
            title: TrainAppearanceLocalizedText(
                english: "N700S Series 6-Car Coastal High-Speed Set",
                traditionalChinese: "N700S 系 6 節西岸高速列車",
                japanese: "N700S系 6両高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 6, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.hsr.n700s_16",
            region: .kyushuYamaguchi,
            sourceRealLineID: "sanyoshinkansen:SY",
            trainSetKey: Map3DN700S.key,
            title: TrainAppearanceLocalizedText(
                english: "N700S Series 16-Car Strait High-Speed Set",
                traditionalChinese: "N700S 系 16 節海峽高速列車",
                japanese: "N700S系 16両高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 16, minCars: 8, maxCars: 16,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        // Decision 1843: N700A 16-car set sharing Sanyo Shinkansen runs alongside N700S.
        TrainAppearanceOption(
            id: "kyushu.hsr.n700a_16",
            region: .kyushuYamaguchi,
            sourceRealLineID: "sanyoshinkansen:SY",
            trainSetKey: Map3DN700A.key,
            title: TrainAppearanceLocalizedText(
                english: "N700A Series 16-Car Strait High-Speed Set",
                traditionalChinese: "N700A 系 16 節海峽高速列車",
                japanese: "N700A系 16両高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 16, minCars: 8, maxCars: 16,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.express.series885",
            region: .kyushuYamaguchi,
            sourceRealLineID: "jrkyushu:RK",
            alternateSourceRealLineIDs: ["jrkyushu:NP"],
            trainSetKey: Map3DKyushu885.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 885 Tilting Limited Express",
                traditionalChinese: "885 系傾斜式特急列車",
                japanese: "885系 振り子特急電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.express.series787",
            region: .kyushuYamaguchi,
            sourceRealLineID: "jrkyushu:NS",
            trainSetKey: Map3DKyushu787.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 787 Coastal Limited Express",
                traditionalChinese: "787 系海岸特急列車",
                japanese: "787系 特急電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.mountain.kiha185",
            region: .kyushuYamaguchi,
            sourceRealLineID: "jrkyushu:HH",
            trainSetKey: Map3DKyushuKiha185.key,
            title: TrainAppearanceLocalizedText(
                english: "KiHa 185 Highland Diesel Express",
                traditionalChinese: "KiHa 185 系高原柴油特急",
                japanese: "キハ185系 高原気動車特急"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 2, minCars: 2, maxCars: 6,
                gaugeMillimeters: 1067, propulsion: .dieselRailcar
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "kyushu.subway.airport6",
            region: .kyushuYamaguchi,
            sourceRealLineID: "fksubway:K",
            alternateSourceRealLineIDs: ["fksubway:H"],
            trainSetKey: Map3DFukuokaAirportLine.key,
            title: TrainAppearanceLocalizedText(
                english: "6-Car Airport Subway Set",
                traditionalChinese: "6 節機場地下鐵列車",
                japanese: "6両 空港地下鉄電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 4, maxCars: 6,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        // Decision 1843: 305 series 6-car commuter set sharing Airport Line through runs.
        TrainAppearanceOption(
            id: "kyushu.commuter.series305",
            region: .kyushuYamaguchi,
            sourceRealLineID: "fksubway:K",
            trainSetKey: Map3DKyushu305.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 305 6-Car Airport Through Commuter",
                traditionalChinese: "305 系 6 節機場直通通勤車",
                japanese: "305系 6両空港直通通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 6, maxCars: 6,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kyushu.subway.linear4",
            region: .kyushuYamaguchi,
            sourceRealLineID: "fksubway:N",
            trainSetKey: Map3DFukuokaNanakumaLine.key,
            title: TrainAppearanceLocalizedText(
                english: "4-Car Linear-Motor Subway Set",
                traditionalChinese: "4 節線性馬達地下鐵列車",
                japanese: "4両 リニア地下鉄電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 4, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "kyushu.tram.lowfloor1",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kumamotocity:A",
            alternateSourceRealLineIDs: ["kumamotocity:B"],
            trainSetKey: Map3DKumamotoTram.key,
            title: TrainAppearanceLocalizedText(
                english: "Low-Floor Articulated Street Tram",
                traditionalChinese: "低地板鉸接路面電車",
                japanese: "超低床路面電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        // Decision 1843: classic high-floor 1200 / 1350 street tram.
        TrainAppearanceOption(
            id: "kyushu.tram.classic1200",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kumamotocity:A",
            alternateSourceRealLineIDs: ["kumamotocity:B"],
            trainSetKey: Map3DKumamotoTram1200.key,
            title: TrainAppearanceLocalizedText(
                english: "Classic High-Floor Street Tram (1200 / 1350)",
                traditionalChinese: "經典高地板路面電車（1200／1350 形）",
                japanese: "高床式路面電車（1200・1350形）"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "kyushu.tram.port1",
            region: .kyushuYamaguchi,
            sourceRealLineID: "nagasakitram:1",
            alternateSourceRealLineIDs: ["nagasakitram:3"],
            trainSetKey: Map3DNagasakiTram.lineKey,
            title: TrainAppearanceLocalizedText(
                english: "Port City Low-Floor Street Tram",
                traditionalChinese: "港都低地板路面電車",
                japanese: "港町超低床路面電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        // Decision 1843: classic high-floor 200 / 211 / 300 port city tram.
        TrainAppearanceOption(
            id: "kyushu.tram.classic300",
            region: .kyushuYamaguchi,
            sourceRealLineID: "nagasakitram:1",
            alternateSourceRealLineIDs: ["nagasakitram:3"],
            trainSetKey: Map3DNagasakiTram300.key,
            title: TrainAppearanceLocalizedText(
                english: "Port City Classic Street Tram (200 / 211 / 300)",
                traditionalChinese: "港都經典路面電車（200／211／300 形）",
                japanese: "港町クラシック路面電車（200・211・300形）"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "kyushu.tram.volcano1",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kagoshimatram:1",
            alternateSourceRealLineIDs: ["kagoshimatram:2"],
            trainSetKey: Map3DKagoshimaTram.lineKey,
            title: TrainAppearanceLocalizedText(
                english: "Bayfront Low-Floor Street Tram",
                traditionalChinese: "海灣低地板路面電車",
                japanese: "湾岸超低床路面電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        // Decision 1843: classic high-floor 9500 bayfront street tram.
        TrainAppearanceOption(
            id: "kyushu.tram.classic9500",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kagoshimatram:1",
            alternateSourceRealLineIDs: ["kagoshimatram:2"],
            trainSetKey: Map3DKagoshimaTram9500.key,
            title: TrainAppearanceLocalizedText(
                english: "Bayfront Classic Street Tram (9500)",
                traditionalChinese: "海灣經典路面電車（9500 形）",
                japanese: "湾岸クラシック路面電車（9500形）"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 1, minCars: 1, maxCars: 2,
                gaugeMillimeters: 1435, propulsion: .streetTram
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "kyushu.monorail.straddle4",
            region: .kyushuYamaguchi,
            sourceRealLineID: "kitakyushumonorail:KM",
            trainSetKey: Map3DGuidedMonorail.key,
            title: TrainAppearanceLocalizedText(
                english: "4-Car Straddle Monorail Set",
                traditionalChinese: "4 節跨座式單軌電車",
                japanese: "4両 跨座式モノレール"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 2, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .straddleMonorail
            ),
            compatibility: .monorailOnly
        ),

        // MARK: Kansai (.kansai)
        TrainAppearanceOption(
            id: "kansai.hsr.n700s_16",
            region: .kansai,
            sourceRealLineID: "sanyoshinkansen:SYK",
            alternateSourceRealLineIDs: ["tokaidoshinkansen:TK"],
            trainSetKey: Map3DN700S.key,
            title: TrainAppearanceLocalizedText(
                english: "N700S Series 16-Car Trunk High-Speed Set",
                traditionalChinese: "N700S 系 16 節幹線高速列車",
                japanese: "N700S系 16両幹線高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 16, minCars: 8, maxCars: 16,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        // Decision 1843: N700A 16-car set sharing Tokaido and Sanyo Shinkansen runs alongside N700S.
        TrainAppearanceOption(
            id: "kansai.hsr.n700a_16",
            region: .kansai,
            sourceRealLineID: "sanyoshinkansen:SYK",
            alternateSourceRealLineIDs: ["tokaidoshinkansen:TK"],
            trainSetKey: Map3DN700A.key,
            title: TrainAppearanceLocalizedText(
                english: "N700A Series 16-Car Trunk High-Speed Set",
                traditionalChinese: "N700A 系 16 節幹線高速列車",
                japanese: "N700A系 16両幹線高速列車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 16, minCars: 8, maxCars: 16,
                gaugeMillimeters: 1435, propulsion: .highSpeedEMU
            ),
            compatibility: .highSpeedOnly
        ),
        TrainAppearanceOption(
            id: "kansai.rapid.series223",
            region: .kansai,
            sourceRealLineID: "jrwest:A",
            alternateSourceRealLineIDs: ["jrwest:R", "jrwest:S"],
            trainSetKey: Map3DJRWest223.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 223-2000 Rapid Commuter",
                traditionalChinese: "223 系 2000 番台快速通勤車",
                japanese: "223系2000番台 快速電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 12,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kansai.loop.series323",
            region: .kansai,
            sourceRealLineID: "jrwest:O",
            trainSetKey: Map3DJRWest323.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 323 Urban Loop Commuter",
                traditionalChinese: "323 系都會環狀通勤車",
                japanese: "323系 環状通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kansai.airport.series281",
            region: .kansai,
            sourceRealLineID: "jrwest:HRK",
            trainSetKey: Map3DJRWest281.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 281 Airport Limited Express",
                traditionalChinese: "281 系機場特急列車",
                japanese: "281系 空港特急電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 6, maxCars: 9,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "kansai.subway.series30000",
            region: .kansai,
            sourceRealLineID: "osakametro:M",
            trainSetKey: Map3DOsakaMetro30000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 30000 Trunk Subway Set",
                traditionalChinese: "30000 系幹線地下鐵列車",
                japanese: "30000系 幹線地下鉄電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 10, minCars: 6, maxCars: 10,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .metroAndLightRail
        ),
        TrainAppearanceOption(
            id: "kansai.interurban.series2300",
            region: .kansai,
            sourceRealLineID: "hankyu:HK",
            trainSetKey: Map3DHankyu2300.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 2300 Interurban Express",
                traditionalChinese: "2300 系城際特急列車",
                japanese: "2300系 都市間特急"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 6, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kansai.commuter.series1000",
            region: .kansai,
            sourceRealLineID: "hanshin:HS",
            alternateSourceRealLineIDs: ["hanshin:HSN"],
            trainSetKey: Map3DHanshin1000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 1000 Through-Running Commuter",
                traditionalChinese: "1000 系直通城際通勤車",
                japanese: "1000系 直通通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        // Decision 1755: the Namba and Nara Lines' own 5820 series, no
        // longer drawn as the 1000 series above.
        TrainAppearanceOption(
            id: "kansai.commuter.series5820",
            region: .kansai,
            sourceRealLineID: "kintetsu:A",
            trainSetKey: Map3DKintetsu5820.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 5820 Dual-Seat Commuter",
                traditionalChinese: "5820 系雙向座椅通勤車",
                japanese: "5820系 デュアルシート通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 6, maxCars: 6,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kansai.express.series8000",
            region: .kansai,
            sourceRealLineID: "keihan:KH",
            trainSetKey: Map3DKeihan8000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 8000 Double-Deck Interurban",
                traditionalChinese: "8000 系雙層城際特急列車",
                japanese: "8000系 2階建都市間特急"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 6, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        // Decision 1810: the Nakanoshima Line's own 3000 series (2nd-gen), no
        // longer drawn as the 8000 series above.
        TrainAppearanceOption(
            id: "kansai.express.series3000",
            region: .kansai,
            sourceRealLineID: "keihan:KHN",
            trainSetKey: Map3DKeihan3000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 3000 Interurban Express",
                traditionalChinese: "3000 系城際特急列車",
                japanese: "3000系 都市間特急"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 8, minCars: 8, maxCars: 8,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        // Decision 1813: the seven-car 13000 series green-and-white commuter
        // fleet shared across the Main and Nakanoshima Lines.
        TrainAppearanceOption(
            id: "kansai.commuter.series13000",
            region: .kansai,
            sourceRealLineID: "keihan:KH",
            alternateSourceRealLineIDs: ["keihan:KHN"],
            trainSetKey: Map3DKeihan13000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 13000 Green Commuter",
                traditionalChinese: "13000 系綠白通勤列車",
                japanese: "13000系 緑白通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 7, minCars: 4, maxCars: 7,
                gaugeMillimeters: 1435, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        TrainAppearanceOption(
            id: "kansai.airport.series50000",
            region: .kansai,
            sourceRealLineID: "nankai:NKA",
            trainSetKey: Map3DNankai50000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 50000 Streamlined Airport Express",
                traditionalChinese: "50000 系流線型機場特急",
                japanese: "50000系 流線型空港特急"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 6, minCars: 6, maxCars: 6,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .railwayOnly
        ),
        TrainAppearanceOption(
            id: "kansai.commuter.series8300",
            region: .kansai,
            sourceRealLineID: "nankai:NK",
            trainSetKey: Map3DNankai8300.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 8300 Bay Commuter",
                traditionalChinese: "8300 系海灣通勤列車",
                japanese: "8300系 湾岸通勤電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .commuterRailOrMetro
        ),
        // Decision 1817: the four-car 12000 series blue-and-orange reserved-seat
        // express fleet sharing the Nankai Main Line alongside the 8300 series.
        TrainAppearanceOption(
            id: "kansai.express.series12000",
            region: .kansai,
            sourceRealLineID: "nankai:NK",
            trainSetKey: Map3DNankai12000.key,
            title: TrainAppearanceLocalizedText(
                english: "Series 12000 Bay Limited Express",
                traditionalChinese: "12000 系海灣特急列車",
                japanese: "12000系 湾岸特急電車"
            ),
            formation: TrainAppearanceFormation(
                standardCarCount: 4, minCars: 4, maxCars: 8,
                gaugeMillimeters: 1067, propulsion: .electricMultipleUnit
            ),
            compatibility: .railwayOnly
        ),
    ]

    public static let catalogByID: [String: TrainAppearanceOption] = Dictionary(
        uniqueKeysWithValues: catalog.map { ($0.id, $0) }
    )

    public static func option(id: String) -> TrainAppearanceOption? {
        catalogByID[id]
    }

    public static func options(in region: IAPRegion) -> [TrainAppearanceOption] {
        catalog.filter { $0.region == region }
    }
}
