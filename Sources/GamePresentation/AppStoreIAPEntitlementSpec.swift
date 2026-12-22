// Decision 1522, aligned by Decision 1649 (docs/decisions/1649.md) and
// Decision 1656 (docs/decisions/1656.md): the App Store 1.0 region-unlock
// entitlement contract (IAP-0 options 1A/2A/4A and 5-layer local/Keychain
// free-starter fallback). Pure values only: the four launch real-world
// 4-pick-1 regions, the single non-consumable `allRegionsBundle` plus
// non-StoreKit `starterFreeRegion` record, the five-layer starter fallback,
// the four transaction states, the offline grace constant, the early-bird and
// future expansion step-up pricing constants, twelve App Review / player
// scenarios and sixteen standard cases whose verbatim output
// `AppStoreIAPEntitlementEngine` and
// `tools/ui-checks/iap_entitlement_restore_audit.py` both recompute.
//
// Nothing here talks to StoreKit, and nothing reads it yet: the StoreKit 2
// adapter (Transaction.currentEntitlements, Transaction.updates,
// AppStore.sync) is a later step. Every quantity is an integer: seconds,
// days, and minor currency units.

import Foundation

/// One launch real-world 4-pick-1 map region. Rovaniemi is always playable and
/// excluded; unlaunched expansion regions are added only when their map packs
/// ship (Apple Guideline 2.3.1(a)).
public enum IAPRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case hongKong
    case kyushuYamaguchi
    case kansai

    /// Position in `allCases`; every list the engine prints follows it.
    public var order: Int {
        switch self {
        case .taiwan: return 0
        case .hongKong: return 1
        case .kyushuYamaguchi: return 2
        case .kansai: return 3
        }
    }
}

/// Product kinds recognized by the entitlement contract (IAP-0 option 1A:
/// single non-consumable bundle; no single-region packs, no company-branded
/// train packs).
public enum IAPProductKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The one real-world region the player picks for free on first launch.
    /// Persisted via the five-layer local/Keychain fallback, NOT registered as
    /// a Price Tier 0 App Store non-consumable (avoids Apple 3.1.1 trial risk).
    case starterFreeRegion
    /// The single non-consumable App Store product ("Unlock All Maps"):
    /// unlocks all current and future real-world regions plus cross-region
    /// train appearance mix.
    case allRegionsBundle

    /// Only `allRegionsBundle` is registered and sold on the App Store.
    public var isStoreKitProduct: Bool { self == .allRegionsBundle }
}

/// A product: a kind and, for `starterFreeRegion`, its region.
public struct IAPProduct: Sendable, Equatable, Hashable, Codable {
    public var kind: IAPProductKind
    public var region: IAPRegion?

    public init(kind: IAPProductKind, region: IAPRegion?) {
        self.kind = kind
        self.region = region
    }

    public static func starter(_ region: IAPRegion) -> IAPProduct {
        IAPProduct(kind: .starterFreeRegion, region: region)
    }

    public static let bundle = IAPProduct(kind: .allRegionsBundle, region: nil)

    /// A starter record needs a region; the bundle must not have one.
    public var isWellFormed: Bool {
        switch kind {
        case .starterFreeRegion: return region != nil
        case .allRegionsBundle: return region == nil
        }
    }

    /// Whether this product belongs to StoreKit 2 (paid non-consumable).
    public var isStoreKitProduct: Bool { kind.isStoreKitProduct }

    /// `starterFreeRegion.taiwan` or `allRegionsBundle`.
    /// Not an App Store product identifier: that waits for App Store Connect setup.
    public var key: String {
        if let region { return "\(kind.rawValue).\(region.rawValue)" }
        return kind.rawValue
    }

    /// Starters 0–3, the bundle 4.
    public var sortIndex: Int {
        switch kind {
        case .starterFreeRegion: return region?.order ?? 0
        case .allRegionsBundle: return IAPRegion.allCases.count
        }
    }

    /// Reads `key` back; `nil` for anything else (including retired single-region packs).
    public init?(key: String) {
        if key == IAPProductKind.allRegionsBundle.rawValue {
            self = .bundle
            return
        }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0] == IAPProductKind.starterFreeRegion.rawValue,
              let region = IAPRegion(rawValue: String(parts[1])) else { return nil }
        self.init(kind: .starterFreeRegion, region: region)
    }
}

/// Five-layer fallback source order for resolving the player's free starter
/// region without relying on a Price Tier 0 App Store non-consumable.
public enum IAPStarterRegionSource: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Layer 1: device-local LauncherPreferences.freeMap (not iCloud-synced).
    case launcherPreferencesFreeMap
    /// Layer 2: Keychain FreeMapKeychain (survives reinstall; syncs via iCloud Keychain if enabled).
    case keychainFreeMap
    /// Layer 3: first eligible launch region in LauncherPreferences.airRoutesOpened (pre-IAP upgrade).
    case airRoutesOpenedFirst
    /// Layer 4: earliest real-world save by creation row timestamp (first 3 saves scanned).
    case earliestRealWorldSave
    /// Layer 5: none found yet; player picks freely on first real-world new game.
    case unselectedFirstLaunch
}

/// Pure-value inputs for the five-layer free starter region fallback.
/// Callers map Rovaniemi, sandbox, or unknown map identifiers to `nil`.
public struct IAPStarterFallbackInput: Sendable, Equatable, Hashable, Codable {
    public var launcherPreferencesFreeMap: IAPRegion?
    public var keychainFreeMap: IAPRegion?
    public var airRoutesOpenedFirst: IAPRegion?
    public var earliestRealWorldSave: IAPRegion?

    public init(
        launcherPreferencesFreeMap: IAPRegion? = nil,
        keychainFreeMap: IAPRegion? = nil,
        airRoutesOpenedFirst: IAPRegion? = nil,
        earliestRealWorldSave: IAPRegion? = nil
    ) {
        self.launcherPreferencesFreeMap = launcherPreferencesFreeMap
        self.keychainFreeMap = keychainFreeMap
        self.airRoutesOpenedFirst = airRoutesOpenedFirst
        self.earliestRealWorldSave = earliestRealWorldSave
    }
}

/// Resolved free starter region and the fallback layer that provided it.
public struct IAPStarterResolution: Sendable, Equatable, Hashable, Codable {
    public var region: IAPRegion?
    public var source: IAPStarterRegionSource

    public init(region: IAPRegion?, source: IAPStarterRegionSource) {
        self.region = region
        self.source = source
    }

    public var isLocked: Bool { region != nil }
}

/// The state StoreKit 2 reports for one transaction, as the engine sees it.
public enum IAPTransactionState: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Signed by the App Store and not revoked: grants its product.
    case verifiedActive
    /// Ask to Buy: waiting for a parent. Grants nothing, charges nothing,
    /// and a second tap does not start a second request.
    case pendingAskToBuy
    /// Refunded or revoked by Apple: the paid grant is withdrawn; existing
    /// saves stay readable, playable and saveable, while new games in non-free
    /// regions are locked until repurchased (IAP-0 option 4A).
    case revokedRefunded
    /// Failed JWS verification: never trusted, neither to grant nor to revoke.
    case unverifiedSignatureRejected
}

/// The identity a replayed transaction is merged by.
public struct IAPTransactionKey: Sendable, Equatable, Hashable, Codable, Comparable {
    public var originalTransactionID: Int64
    public var purchaseTimestampSec: Int64

    public init(originalTransactionID: Int64, purchaseTimestampSec: Int64) {
        self.originalTransactionID = originalTransactionID
        self.purchaseTimestampSec = purchaseTimestampSec
    }

    /// A positive ID and a timestamp not before 1970.
    public var isWellFormed: Bool { originalTransactionID > 0 && purchaseTimestampSec >= 0 }

    public static func < (lhs: IAPTransactionKey, rhs: IAPTransactionKey) -> Bool {
        if lhs.originalTransactionID != rhs.originalTransactionID {
            return lhs.originalTransactionID < rhs.originalTransactionID
        }
        return lhs.purchaseTimestampSec < rhs.purchaseTimestampSec
    }
}

/// One delivery of a transaction (a purchase, an update, a restore, a replay).
public struct IAPTransactionEvent: Sendable, Equatable, Hashable, Codable {
    public var key: IAPTransactionKey
    public var product: IAPProduct
    public var state: IAPTransactionState

    public init(key: IAPTransactionKey, product: IAPProduct, state: IAPTransactionState) {
        self.key = key
        self.product = product
        self.state = state
    }

    public init(id: Int64, at purchaseTimestampSec: Int64, _ product: IAPProduct, _ state: IAPTransactionState) {
        self.init(
            key: IAPTransactionKey(originalTransactionID: id, purchaseTimestampSec: purchaseTimestampSec),
            product: product,
            state: state
        )
    }
}

/// The verdict before a purchase or a free claim is started.
public enum IAPPurchaseVerdict: String, Sendable, Equatable, Codable, CaseIterable {
    /// Go ahead and charge.
    case allowedPurchase
    /// Record the free starter region locally and in Keychain (no charge).
    case allowedFreeClaim
    /// The player already owns this: never charge twice.
    case alreadyOwnedBlocked
    /// The same product is waiting for a parent's approval.
    case awaitingApprovalBlocked
    /// The region was covered by a refunded/revoked grant and cannot be claimed for free (Decision 1649 §5 / 1656).
    case refundedRegionNotEligible
    /// The free starter region was already chosen once.
    case starterAlreadyLockedBlocked
    /// The product cannot be bought through the store (starter pick, malformed product).
    case notPurchasable
}

/// What a region's existing saves and new-game entry can do now (IAP-0 option 4A).
public enum IAPSaveStatus: String, Sendable, Equatable, Codable, CaseIterable {
    /// Entitled (free starter or active bundle): existing saves and new games both allowed.
    case playable
    /// Paid grant was revoked/refunded: existing saves stay readable, playable
    /// and saveable (never read-only, never deleted); only starting a new game
    /// in this non-free region is locked until allRegionsBundle is repurchased.
    case existingSavePlayableNewGameLocked
    /// Not currently owned and no revoked grant on record: new games locked.
    case notOwned

    public var canLoadAndPlayExistingSave: Bool { self != .notOwned }
    public var canSaveExistingGame: Bool { self != .notOwned }
    public var canStartNewGame: Bool { self == .playable }
}

/// What the entitlement engine may do to a save file. There is one case on
/// purpose: no entitlement change ever deletes or rewrites a player's save.
public enum IAPSaveFileAction: String, Sendable, Equatable, Codable, CaseIterable {
    case keepUntouched
}

/// Whether the store can be reached.
public enum IAPNetwork: String, Sendable, Equatable, Codable, CaseIterable {
    case online
    case offline
}

/// What the regions the player owns can do when the game starts.
public enum IAPOfflineAccess: String, Sendable, Equatable, Codable, CaseIterable {
    /// Online: the cache is confirmed in the background, silently.
    case verifiedOnline
    /// Offline inside the grace: play the cached regions.
    case cachedPlayable
    /// Offline past the grace: still playable (a bought non-consumable is
    /// never locked again offline); confirm quietly when online next.
    case cachedPlayableReverifyWhenOnline
}

/// The result of the Restore Purchases button.
public enum IAPRestoreOutcome: Sendable, Equatable, Codable {
    /// N verified StoreKit purchases were found and unlocked.
    case restoredCount(Int)
    /// The store answered and this Apple Account has no paid purchases: a plain message, not an error.
    case noPurchasesFound
    /// No network: the regions already verified on this device stay unlocked.
    case networkUnavailableKeptLocalCache

    /// `restoredCount(1)`, `noPurchasesFound`, `networkUnavailableKeptLocalCache`.
    public var label: String {
        switch self {
        case .restoredCount(let count): return "restoredCount(\(count))"
        case .noPurchasesFound: return "noPurchasesFound"
        case .networkUnavailableKeptLocalCache: return "networkUnavailableKeptLocalCache"
        }
    }
}

/// The device's cache of StoreKit transactions plus five-layer local/Keychain
/// starter inputs. Everything else (owned regions, saves, pending hints) is
/// derived from it.
public struct IAPLedger: Sendable, Equatable, Codable {
    public var events: [IAPTransactionEvent]
    /// Five-layer local/Keychain inputs for the free starter region.
    public var starterFallback: IAPStarterFallbackInput
    /// When the store last confirmed the cache (0: never).
    public var lastVerifiedAtUnixSec: Int64
    /// The original transactions a family member shared rather than this
    /// Apple Account bought (decision 1856): a revoked one of these is a
    /// family share that ended, not a refund. A transaction not named here
    /// counts as this account's own purchase.
    public var familySharedOriginalIDs: Set<Int64>

    public init(
        events: [IAPTransactionEvent] = [],
        starterFallback: IAPStarterFallbackInput = IAPStarterFallbackInput(),
        lastVerifiedAtUnixSec: Int64 = 0,
        familySharedOriginalIDs: Set<Int64> = []
    ) {
        self.events = events
        self.starterFallback = starterFallback
        self.lastVerifiedAtUnixSec = lastVerifiedAtUnixSec
        self.familySharedOriginalIDs = familySharedOriginalIDs
    }

    private enum CodingKeys: String, CodingKey {
        case events, starterFallback, lastVerifiedAtUnixSec, familySharedOriginalIDs
    }

    /// Ledgers written before decision 1856 have no `familySharedOriginalIDs`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        events = try container.decode([IAPTransactionEvent].self, forKey: .events)
        starterFallback = try container.decode(IAPStarterFallbackInput.self, forKey: .starterFallback)
        lastVerifiedAtUnixSec = try container.decode(Int64.self, forKey: .lastVerifiedAtUnixSec)
        familySharedOriginalIDs = try container.decodeIfPresent(Set<Int64>.self, forKey: .familySharedOriginalIDs) ?? []
    }

    /// Written only when there is one, so other ledgers' bytes stay as before.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(events, forKey: .events)
        try container.encode(starterFallback, forKey: .starterFallback)
        try container.encode(lastVerifiedAtUnixSec, forKey: .lastVerifiedAtUnixSec)
        if !familySharedOriginalIDs.isEmpty {
            try container.encode(familySharedOriginalIDs.sorted(), forKey: .familySharedOriginalIDs)
        }
    }
}

/// An owner decision ratified in Decision 1649 (IAP-0).
public struct IAPResolvedOwnerDecision: Sendable, Equatable, Codable {
    public var key: String
    public var option: String
    public var value: String
    public var note: String

    public init(key: String, option: String, value: String, note: String) {
        self.key = key
        self.option = option
        self.value = value
        self.note = note
    }
}

/// A value still waiting for App Store Connect / release setup; `gameDefault`
/// is what the engine uses meanwhile.
public struct IAPPendingOwnerDecision: Sendable, Equatable, Codable {
    public var key: String
    public var gameDefault: String
    public var note: String

    public init(key: String, gameDefault: String, note: String) {
        self.key = key
        self.gameDefault = gameDefault
        self.note = note
    }
}

/// An App Review or real-player situation and the standard case that plays it.
public struct IAPReviewScenario: Sendable, Equatable, Codable {
    public var id: String
    public var title: String
    public var caseID: String

    public init(id: String, title: String, caseID: String) {
        self.id = id
        self.title = title
        self.caseID = caseID
    }
}

/// A script and the one line it must print, verbatim.
public struct IAPStandardCase: Sendable, Equatable, Codable {
    public var id: String
    public var title: String
    public var script: String
    public var expected: String

    public init(id: String, title: String, script: String, expected: String) {
        self.id = id
        self.title = title
        self.script = script
        self.expected = expected
    }
}

public enum AppStoreIAPEntitlementRegistry {
    public static let decisionNumber = 1522
    public static let alignedDecisionNumber = 1649

    /// A bought non-consumable stays playable offline for a hundred years.
    public static let offlineGraceDays: Int64 = 36500
    public static let secondsPerDay: Int64 = 86400
    public static let offlineGraceSeconds: Int64 = offlineGraceDays * secondsPerDay

    /// Ratified IAP-0 (2A) 1.0 launch early-bird price tier: USD 4.99 / TWD 150
    /// (15000 minor TWD units). Existing buyers receive all future regions free.
    public static let allRegionsBundleEarlyBirdPriceMinorUnits: Int64 = 15000
    /// Ratified IAP-0 (2A) future step-up tier for new buyers only when the
    /// first major expansion region launches: USD 6.99 / TWD 220 (22000 minor TWD units).
    public static let allRegionsBundleExpansionPriceMinorUnits: Int64 = 22000
    /// Active 1.0 launch price constant used by the purchase engine.
    public static let allRegionsBundlePriceMinorUnits: Int64 = 15000

    /// How many save files the engine deletes, in every case: none.
    public static let saveFilesDeletedByEngine = 0

    public static let regions: [IAPRegion] = IAPRegion.allCases
    public static let productKinds: [IAPProductKind] = IAPProductKind.allCases
    public static let storeKitProductKinds: [IAPProductKind] = IAPProductKind.allCases.filter(\.isStoreKitProduct)
    public static let starterRegionSources: [IAPStarterRegionSource] = IAPStarterRegionSource.allCases
    public static let transactionStates: [IAPTransactionState] = IAPTransactionState.allCases

    public static let resolvedOwnerDecisions: [IAPResolvedOwnerDecision] = [
        IAPResolvedOwnerDecision(key: "productLineup", option: "1A", value: "singleAllRegionsBundle", note: "單一非消耗性全地圖解鎖，不賣五個單區包或消耗性貨幣"),
        IAPResolvedOwnerDecision(key: "allRegionsBundlePriceMinorUnits", option: "2A", value: "15000", note: "1.0 早鳥價 TWD 150／USD 4.99 級距（15000 最小單位）；未來首個新大區上架僅對新買家調升至 22000，已買者免費取得所有新區"),
        IAPResolvedOwnerDecision(key: "trainCatalogAndTrademarkPolicy", option: "3A+5A", value: "presentationAppearanceMenuNoCompanyPacks", note: "不動 GameCore 與存檔，於表現層提供外觀選單；不賣任何公司名列車包"),
        IAPResolvedOwnerDecision(key: "revokedSavePolicy", option: "4A", value: "existingSavePlayableNewGameLocked", note: "退款或離開家人共享後舊存檔照讀照玩照存、絕不刪檔，僅鎖定非免費區開新局並顯示一次提示"),
        IAPResolvedOwnerDecision(key: "starterRegionChoice", option: "1A+107", value: "anyOfFourLocalKeychainFallback", note: "台灣／香港／九州山口／京阪神四選一免費鎖定（羅瓦涅米隨時可玩不列），採五層本機偏好與鑰匙圈回推，不依賴 0 元內購商品"),
    ]

    public static let pendingOwnerDecisions: [IAPPendingOwnerDecision] = [
        IAPPendingOwnerDecision(key: "appStoreProductIdentifiers", gameDefault: "none", note: "App Store Connect 正式單一非消耗性商品 ID，待作者在 App Store Connect 建立"),
        IAPPendingOwnerDecision(key: "familySharingEnrollment", gameDefault: "ownerConfirmInASC", note: "是否於 App Store Connect 開啟全地圖解鎖家人共享（開啟後不可關閉），待作者設定"),
        IAPPendingOwnerDecision(key: "legacyFreeUpgradeFirstLockedBuild", gameDefault: "unassigned", note: "早期正式版老玩家免費升級截止 build 號，待發版前確認是否有既有公開版本"),
    ]

    public static let reviewScenarios: [IAPReviewScenario] = [
        IAPReviewScenario(id: "S01", title: "首次安裝任選台灣為免費首區（寫入本機與鑰匙圈，不依賴 0 元內購）", caseID: "C01"),
        IAPReviewScenario(id: "S02", title: "重複領取台灣、改選他區與購買首區皆遭攔截", caseID: "C02"),
        IAPReviewScenario(id: "S03", title: "選完首區後以早鳥價購買單一全地圖解鎖全部 4 區並擋重複購買", caseID: "C03"),
        IAPReviewScenario(id: "S04", title: "已擁全地圖解鎖再點購買與領首區皆攔截", caseID: "C04"),
        IAPReviewScenario(id: "S05", title: "小孩帳號購買全地圖解鎖觸發 pendingAskToBuy 與核准解鎖", caseID: "C05"),
        IAPReviewScenario(id: "S06", title: "全地圖解鎖退款依 4A 維持舊存檔可玩可存僅鎖開新局、禁轉免費並可重買恢復", caseID: "C06"),
        IAPReviewScenario(id: "S07", title: "未選首區買斷全地圖退款不可轉免費領回，新交易仍受聯集保護", caseID: "C07"),
        IAPReviewScenario(id: "S08", title: "驗簽失敗不授信也不撤銷有效全地圖解鎖", caseID: "C08"),
        IAPReviewScenario(id: "S09", title: "換新裝置恢復全地圖解鎖並以鑰匙圈回推免費首區", caseID: "C09"),
        IAPReviewScenario(id: "S10", title: "無網路飛航模式玩已買 4 區不掉鎖", caseID: "C10"),
        IAPReviewScenario(id: "S11", title: "離線按恢復購買保留本機快取與免費首區", caseID: "C11"),
        IAPReviewScenario(id: "S12", title: "交易事件亂序重播冪等性與 4A 狀態穩定", caseID: "C12"),
    ]

    public static let standardCases: [IAPStandardCase] = [
        IAPStandardCase(id: "C01", title: "首次安裝選台灣為免費首區（本機偏好與鑰匙圈）", script: "claim taiwan; snap", expected: "C01|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C02", title: "重複領取台灣、改選京阪神與買首區皆攔截", script: "claim taiwan; claim taiwan; claim kansai; buy starterFreeRegion.taiwan; snap", expected: "C02|claim taiwan=allowedFreeClaim|claim taiwan=alreadyOwnedBlocked|claim kansai=starterAlreadyLockedBlocked|buy starterFreeRegion.taiwan=notPurchasable charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C03", title: "首區後以早鳥價買單一全地圖解鎖全部 4 區", script: "claim taiwan; buy allRegionsBundle; ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; snap", expected: "C03|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|buy allRegionsBundle=alreadyOwnedBlocked charge=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C04", title: "已有全地圖解鎖再點購買與領首區皆攔截", script: "ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; claim hongKong; snap", expected: "C04|buy allRegionsBundle=alreadyOwnedBlocked charge=0|claim hongKong=alreadyOwnedBlocked|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C05", title: "小孩帳號購買全地圖解鎖等待家長同意並核准", script: "claim taiwan; ev 2001 2000 allRegionsBundle pendingAskToBuy; buy allRegionsBundle; snap; ev 2001 2000 allRegionsBundle verifiedActive; snap", expected: "C05|claim taiwan=allowedFreeClaim|buy allRegionsBundle=awaitingApprovalBlocked charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=- saves=taiwan:playable rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C06", title: "4A 全地圖退款：舊存檔照玩照存僅鎖非免費區開新局、他區禁免費領回，重買恢復", script: "claim taiwan; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; claim hongKong; buy allRegionsBundle; ev 3002 5000 allRegionsBundle verifiedActive; snap", expected: "C06|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|claim hongKong=refundedRegionNotEligible|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C07", title: "未選首區全地圖退款禁轉免費首區，新交易聯集保護仍有效", script: "ev 3001 2000 allRegionsBundle verifiedActive; ev 3001 2000 allRegionsBundle revokedRefunded; claim kansai; ev 3002 3000 allRegionsBundle verifiedActive; snap", expected: "C07|claim kansai=refundedRegionNotEligible|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C08", title: "驗簽失敗不授信也不撤銷有效全地圖解鎖", script: "claim taiwan; ev 3001 2000 allRegionsBundle unverifiedSignatureRejected; buy allRegionsBundle; ev 3002 3000 allRegionsBundle verifiedActive; ev 3002 3000 allRegionsBundle unverifiedSignatureRejected; snap", expected: "C08|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=1 conflicts=0"),
        IAPStandardCase(id: "C09", title: "換新裝置恢復購買還原全地圖解鎖並以鑰匙圈回推首區", script: "fallback keychain hongKong; fetch 3001 3000 allRegionsBundle verifiedActive; restore online 90000; snap; claim kansai", expected: "C09|restore=restoredCount(1)|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0|claim kansai=alreadyOwnedBlocked"),
        IAPStandardCase(id: "C10", title: "飛航模式玩已買 4 區不掉鎖", script: "claim taiwan; ev 3001 2000 allRegionsBundle verifiedActive; verified 10000; access offline 269205; snap", expected: "C10|claim taiwan=allowedFreeClaim|offline=cachedPlayable days=3 regions=taiwan,hongKong,kyushuYamaguchi,kansai|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C11", title: "離線按恢復購買保留快取與免費首區", script: "claim hongKong; verified 10000; fetch 3001 3000 allRegionsBundle verifiedActive; restore offline 20000; snap; access offline 20000", expected: "C11|claim hongKong=allowedFreeClaim|restore=networkUnavailableKeptLocalCache|snap owned=hongKong starter=hongKong source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|offline=cachedPlayable days=0 regions=hongKong"),
        IAPStandardCase(id: "C12", title: "交易亂序重播冪等與 4A 狀態穩定", script: "claim kyushuYamaguchi; ev 3001 2000 allRegionsBundle revokedRefunded; ev 3001 2000 allRegionsBundle verifiedActive; ev 3002 2100 allRegionsBundle pendingAskToBuy; ev 3001 2000 allRegionsBundle pendingAskToBuy; snap; replay; snap", expected: "C12|claim kyushuYamaguchi=allowedFreeClaim|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|replay=stable|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0"),
        IAPStandardCase(id: "C13", title: "五層免費首區回推優先序與鎖定驗證", script: "fallback save kansai; snap; fallback airroute kyushuYamaguchi; snap; fallback keychain hongKong; snap; fallback prefs taiwan; snap; claim kansai", expected: "C13|snap owned=kansai starter=kansai source=earliestRealWorldSave locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=airRoutesOpenedFirst locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=0|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0|claim kansai=starterAlreadyLockedBlocked"),
        IAPStandardCase(id: "C14", title: "恢復購買查無紀錄後選京阪神首區並查全地圖早鳥價", script: "restore online 50000; snap; claim kansai; buy allRegionsBundle; snap", expected: "C14|restore=noPurchasesFound|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0|claim kansai=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=kansai starter=kansai source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C15", title: "全地圖退款 4A 保留、恢復購買不計 0 元首區紀錄、重買恢復", script: "fallback keychain hongKong; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; fetch 1001 1000 starterFreeRegion.hongKong verifiedActive; restore online 6000; snap; ev 3002 8000 allRegionsBundle verifiedActive; snap", expected: "C15|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|restore=noPurchasesFound|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C16", title: "兩筆首區取最早、時鐘倒退與寬限期外仍可玩、同鍵異品拒收", script: "ev 1002 1100 starterFreeRegion.taiwan verifiedActive; ev 1001 1050 starterFreeRegion.kyushuYamaguchi verifiedActive; ev 4001 4000 allRegionsBundle verifiedActive; ev 4001 4000 starterFreeRegion.hongKong verifiedActive; verified 10000; access offline 5000; access offline 3153610001; access online 3153620000; snap", expected: "C16|offline=cachedPlayable days=0 regions=kyushuYamaguchi|offline=cachedPlayableReverifyWhenOnline days=36500 regions=kyushuYamaguchi|online=verifiedOnline days=36500 regions=kyushuYamaguchi|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=1"),
    ]

    /// FNV-1a 64 of every `expected` line joined by "\n" (UTF-8). The audit
    /// script recomputes the lines in Python and checks the same number.
    public static let standardCasesDigestFNV1a64: UInt64 = 0x1f79_ddca_b9e3_6764
}
