// Decision 1522 (docs/decisions/1522.md): the App Store 1.0 region-unlock
// entitlement contract. Pure values only: the regions a player can unlock,
// the three non-consumable product kinds, the four transaction states, the
// offline grace constant, the gameDefault prices still waiting for the
// owner, twelve App Review / player scenarios and sixteen standard cases
// whose verbatim output `AppStoreIAPEntitlementEngine` and
// `tools/ui-checks/iap_entitlement_restore_audit.py` both recompute.
//
// Nothing here talks to StoreKit, and nothing reads it yet: the StoreKit 2
// adapter (Transaction.currentEntitlements, Transaction.updates,
// AppStore.sync) is a later step. Every quantity is an integer: seconds,
// days, minor currency units and permille.

import Foundation

/// One real-world map a player can own.
public enum IAPRegion: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case taiwan
    case japanKansai
    case japanTokyo
    case japanNagoya
    case hongKong

    /// Position in `allCases`; every list the engine prints follows it.
    public var order: Int {
        switch self {
        case .taiwan: return 0
        case .japanKansai: return 1
        case .japanTokyo: return 2
        case .japanNagoya: return 3
        case .hongKong: return 4
        }
    }
}

/// What a product grants.
public enum IAPProductKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The one region the player picks for free on first launch; locked once
    /// chosen (a free non-consumable, so a restore brings it back too).
    case starterFreeRegion
    /// One region, bought once (non-consumable).
    case regionPack
    /// Every region at once (non-consumable).
    case allRegionsBundle
}

/// A product: a kind and, for the per-region kinds, its region.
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

    public static func pack(_ region: IAPRegion) -> IAPProduct {
        IAPProduct(kind: .regionPack, region: region)
    }

    public static let bundle = IAPProduct(kind: .allRegionsBundle, region: nil)

    /// A per-region kind needs a region; the bundle must not have one.
    public var isWellFormed: Bool {
        switch kind {
        case .starterFreeRegion, .regionPack: return region != nil
        case .allRegionsBundle: return region == nil
        }
    }

    /// `regionPack.japanKansai`, `starterFreeRegion.taiwan`, `allRegionsBundle`.
    /// Not an App Store product identifier: those wait for the owner.
    public var key: String {
        if let region { return "\(kind.rawValue).\(region.rawValue)" }
        return kind.rawValue
    }

    /// Starters 0–4, packs 5–9, the bundle 10.
    public var sortIndex: Int {
        switch kind {
        case .starterFreeRegion: return region?.order ?? 0
        case .regionPack: return 5 + (region?.order ?? 0)
        case .allRegionsBundle: return 10
        }
    }

    /// Reads `key` back; `nil` for anything else.
    public init?(key: String) {
        if key == IAPProductKind.allRegionsBundle.rawValue {
            self = .bundle
            return
        }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let kind = IAPProductKind(rawValue: String(parts[0])),
              kind != .allRegionsBundle,
              let region = IAPRegion(rawValue: String(parts[1])) else { return nil }
        self.init(kind: kind, region: region)
    }
}

/// The state StoreKit 2 reports for one transaction, as the engine sees it.
public enum IAPTransactionState: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Signed by the App Store and not revoked: grants its product.
    case verifiedActive
    /// Ask to Buy: waiting for a parent. Grants nothing, charges nothing,
    /// and a second tap does not start a second request.
    case pendingAskToBuy
    /// Refunded or revoked by Apple: the grant is withdrawn, the region's
    /// save is kept and becomes read-only until bought again.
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
    /// Record the free starter region (no charge).
    case allowedFreeClaim
    /// The player already owns this (starter, pack or bundle): never charge twice.
    case alreadyOwnedBlocked
    /// The same product is waiting for a parent's approval.
    case awaitingApprovalBlocked
    /// The free starter region was already chosen once.
    case starterAlreadyLockedBlocked
    /// The product cannot be bought this way (a starter through the shop, a malformed product).
    case notPurchasable
}

/// What a region's save can do now.
public enum IAPSaveStatus: String, Sendable, Equatable, Codable, CaseIterable {
    case playable
    /// Its grant was refunded: the save opens read-only until the region is bought again.
    case readOnlyLockedUntilRepurchased
    case notOwned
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
    /// N verified purchases were found and their regions unlocked.
    case restoredCount(Int)
    /// The store answered and this Apple Account has none: a plain message, not an error.
    case noPurchasesFound
    /// No network: the regions already verified on this device stay unlocked.
    case networkUnavailableKeptLocalCache

    /// `restoredCount(2)`, `noPurchasesFound`, `networkUnavailableKeptLocalCache`.
    public var label: String {
        switch self {
        case .restoredCount(let count): return "restoredCount(\(count))"
        case .noPurchasesFound: return "noPurchasesFound"
        case .networkUnavailableKeptLocalCache: return "networkUnavailableKeptLocalCache"
        }
    }
}

/// The device's cache of transactions: the only thing stored. Everything
/// else (owned regions, saves, pending hints) is derived from it.
public struct IAPLedger: Sendable, Equatable, Codable {
    public var events: [IAPTransactionEvent]
    /// When the store last confirmed the cache (0: never).
    public var lastVerifiedAtUnixSec: Int64

    public init(events: [IAPTransactionEvent] = [], lastVerifiedAtUnixSec: Int64 = 0) {
        self.events = events
        self.lastVerifiedAtUnixSec = lastVerifiedAtUnixSec
    }
}

/// A value the owner has not decided; `gameDefault` is what the engine uses meanwhile.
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

    /// A bought non-consumable stays playable offline for a hundred years.
    public static let offlineGraceDays: Int64 = 36500
    public static let secondsPerDay: Int64 = 86400
    public static let offlineGraceSeconds: Int64 = offlineGraceDays * secondsPerDay
    public static let permilleScale: Int64 = 1000

    /// gameDefault (pending): one region pack, in minor currency units.
    public static let regionPackPriceMinorUnits: Int64 = 15000
    /// gameDefault (pending): the all-regions bundle, in minor currency units.
    public static let allRegionsBundlePriceMinorUnits: Int64 = 39000

    /// How many save files the engine deletes, in every case: none.
    public static let saveFilesDeletedByEngine = 0

    public static let regions: [IAPRegion] = IAPRegion.allCases
    public static let productKinds: [IAPProductKind] = IAPProductKind.allCases
    public static let transactionStates: [IAPTransactionState] = IAPTransactionState.allCases

    public static let pendingOwnerDecisions: [IAPPendingOwnerDecision] = [
        IAPPendingOwnerDecision(key: "regionPackPriceMinorUnits", gameDefault: "15000", note: "單區售價（最小貨幣單位），待作者定價"),
        IAPPendingOwnerDecision(key: "allRegionsBundlePriceMinorUnits", gameDefault: "39000", note: "全區包售價（最小貨幣單位），待作者定價"),
        IAPPendingOwnerDecision(key: "appStoreProductIdentifiers", gameDefault: "none", note: "App Store Connect 正式商品 ID，待作者在 App Store Connect 建立"),
        IAPPendingOwnerDecision(key: "starterRegionChoice", gameDefault: "anyOfFive", note: "免費首區可選範圍（五區任選），待作者拍板"),
        IAPPendingOwnerDecision(key: "productLineup", gameDefault: "fivePacksPlusBundle", note: "商品組合（五個單區＋一個全區包），待作者拍板"),
    ]

    public static let reviewScenarios: [IAPReviewScenario] = [
        IAPReviewScenario(id: "S01", title: "首次安裝任選台灣為免費首區並鎖定", caseID: "C01"),
        IAPReviewScenario(id: "S02", title: "重複點擊台灣遭 alreadyOwnedBlocked 攔截", caseID: "C02"),
        IAPReviewScenario(id: "S03", title: "買關西單區後升級買全區包解鎖全部 5 區", caseID: "C03"),
        IAPReviewScenario(id: "S04", title: "已擁全區包再點東京單區遭攔截", caseID: "C04"),
        IAPReviewScenario(id: "S05", title: "小孩帳號觸發 pendingAskToBuy", caseID: "C05"),
        IAPReviewScenario(id: "S06", title: "退款撤銷單區但保留玩家存檔設為唯讀鎖定", caseID: "C06"),
        IAPReviewScenario(id: "S07", title: "單區退款但全區包仍有效（聯集保護）", caseID: "C07"),
        IAPReviewScenario(id: "S08", title: "驗簽失敗遭拒", caseID: "C08"),
        IAPReviewScenario(id: "S09", title: "換新 iPhone 點恢復購買還原 2 區", caseID: "C09"),
        IAPReviewScenario(id: "S10", title: "無網路飛航模式玩已買區域不掉鎖", caseID: "C10"),
        IAPReviewScenario(id: "S11", title: "離線按恢復購買保留本機快取", caseID: "C11"),
        IAPReviewScenario(id: "S12", title: "交易事件重播冪等性", caseID: "C12"),
    ]

    public static let standardCases: [IAPStandardCase] = [
        IAPStandardCase(id: "C01", title: "首次安裝選台灣為免費首區", script: "claim taiwan 1001 1000; snap", expected: "C01|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C02", title: "重複買台灣、改選首區皆攔截", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; buy regionPack.taiwan; claim taiwan 1002 1100; claim japanKansai 1003 1200; snap", expected: "C02|buy regionPack.taiwan=alreadyOwnedBlocked charge=0|claim taiwan=alreadyOwnedBlocked|claim japanKansai=starterAlreadyLockedBlocked|snap owned=taiwan starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C03", title: "關西單區後升級全區包", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.japanKansai verifiedActive; buy allRegionsBundle; ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; snap", expected: "C03|buy allRegionsBundle=allowedPurchase charge=39000 permille=866|buy allRegionsBundle=alreadyOwnedBlocked charge=0|snap owned=taiwan,japanKansai,japanTokyo,japanNagoya,hongKong starter=taiwan locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,japanKansai:playable,japanTokyo:playable,japanNagoya:playable,hongKong:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C04", title: "已有全區包再點東京單區", script: "ev 3001 3000 allRegionsBundle verifiedActive; buy regionPack.japanTokyo; buy allRegionsBundle; claim hongKong 1001 3100; snap", expected: "C04|buy regionPack.japanTokyo=alreadyOwnedBlocked charge=0|buy allRegionsBundle=alreadyOwnedBlocked charge=0|claim hongKong=alreadyOwnedBlocked|snap owned=taiwan,japanKansai,japanTokyo,japanNagoya,hongKong starter=- locked=0 bundle=1 pending=- revoked=- saves=taiwan:playable,japanKansai:playable,japanTokyo:playable,japanNagoya:playable,hongKong:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C05", title: "小孩帳號等待家長同意", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.hongKong pendingAskToBuy; buy regionPack.hongKong; buy regionPack.japanTokyo; snap", expected: "C05|buy regionPack.hongKong=awaitingApprovalBlocked charge=0|buy regionPack.japanTokyo=allowedPurchase charge=15000|snap owned=taiwan starter=taiwan locked=1 bundle=0 pending=regionPack.hongKong revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C06", title: "單區退款，存檔轉唯讀並可重買", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.japanKansai verifiedActive; ev 2001 2000 regionPack.japanKansai revokedRefunded; snap; buy regionPack.japanKansai; ev 2002 5000 regionPack.japanKansai verifiedActive; snap", expected: "C06|snap owned=taiwan starter=taiwan locked=1 bundle=0 pending=- revoked=regionPack.japanKansai saves=taiwan:playable,japanKansai:readOnlyLockedUntilRepurchased rejected=0 conflicts=0|buy regionPack.japanKansai=allowedPurchase charge=15000|snap owned=taiwan,japanKansai starter=taiwan locked=1 bundle=0 pending=- revoked=regionPack.japanKansai saves=taiwan:playable,japanKansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C07", title: "單區退款但全區包仍有效", script: "ev 2001 2000 regionPack.japanTokyo verifiedActive; ev 3001 3000 allRegionsBundle verifiedActive; ev 2001 2000 regionPack.japanTokyo revokedRefunded; snap", expected: "C07|snap owned=taiwan,japanKansai,japanTokyo,japanNagoya,hongKong starter=- locked=0 bundle=1 pending=- revoked=regionPack.japanTokyo saves=taiwan:playable,japanKansai:playable,japanTokyo:playable,japanNagoya:playable,hongKong:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C08", title: "驗簽失敗不授信也不撤銷", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.japanNagoya unverifiedSignatureRejected; ev 1001 1000 starterFreeRegion.taiwan unverifiedSignatureRejected; buy regionPack.japanNagoya; snap", expected: "C08|buy regionPack.japanNagoya=allowedPurchase charge=15000|snap owned=taiwan starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=1 conflicts=0"),
        IAPStandardCase(id: "C09", title: "換新 iPhone 恢復購買還原 2 區", script: "fetch 1001 1000 starterFreeRegion.taiwan verifiedActive; fetch 2001 2000 regionPack.japanKansai verifiedActive; restore online 90000; snap; claim japanTokyo 1002 90100", expected: "C09|restore=restoredCount(2)|snap owned=taiwan,japanKansai starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable,japanKansai:playable rejected=0 conflicts=0|claim japanTokyo=starterAlreadyLockedBlocked"),
        IAPStandardCase(id: "C10", title: "飛航模式玩已買區域", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.japanTokyo verifiedActive; verified 10000; access offline 269205; snap", expected: "C10|offline=cachedPlayable days=3 regions=taiwan,japanTokyo|snap owned=taiwan,japanTokyo starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable,japanTokyo:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C11", title: "離線按恢復購買保留快取", script: "ev 1001 1000 starterFreeRegion.taiwan verifiedActive; ev 2001 2000 regionPack.hongKong verifiedActive; verified 10000; fetch 3001 3000 allRegionsBundle verifiedActive; restore offline 20000; snap; access offline 20000", expected: "C11|restore=networkUnavailableKeptLocalCache|snap owned=taiwan,hongKong starter=taiwan locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable,hongKong:playable rejected=0 conflicts=0|offline=cachedPlayable days=0 regions=taiwan,hongKong"),
        IAPStandardCase(id: "C12", title: "交易亂序重播冪等", script: "ev 2001 2000 regionPack.japanKansai verifiedActive; ev 2001 2000 regionPack.japanKansai pendingAskToBuy; ev 2002 2100 regionPack.hongKong revokedRefunded; ev 2002 2100 regionPack.hongKong verifiedActive; ev 2001 2000 regionPack.japanKansai verifiedActive; snap; replay; snap", expected: "C12|snap owned=japanKansai starter=- locked=0 bundle=0 pending=- revoked=regionPack.hongKong saves=japanKansai:playable,hongKong:readOnlyLockedUntilRepurchased rejected=0 conflicts=0|replay=stable|snap owned=japanKansai starter=- locked=0 bundle=0 pending=- revoked=regionPack.hongKong saves=japanKansai:playable,hongKong:readOnlyLockedUntilRepurchased rejected=0 conflicts=0"),
        IAPStandardCase(id: "C13", title: "買齊五個單區後全區包攔截", script: "ev 2001 2000 regionPack.taiwan verifiedActive; ev 2002 2000 regionPack.japanKansai verifiedActive; ev 2003 2000 regionPack.japanTokyo verifiedActive; ev 2004 2000 regionPack.japanNagoya verifiedActive; buy allRegionsBundle; ev 2005 2000 regionPack.hongKong verifiedActive; buy allRegionsBundle; snap", expected: "C13|buy allRegionsBundle=allowedPurchase charge=39000 permille=2600|buy allRegionsBundle=alreadyOwnedBlocked charge=0|snap owned=taiwan,japanKansai,japanTokyo,japanNagoya,hongKong starter=- locked=0 bundle=0 pending=- revoked=- saves=taiwan:playable,japanKansai:playable,japanTokyo:playable,japanNagoya:playable,hongKong:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C14", title: "恢復購買查無紀錄", script: "restore online 50000; snap; claim japanKansai 1001 50100; buy allRegionsBundle; snap", expected: "C14|restore=noPurchasesFound|snap owned=- starter=- locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0|claim japanKansai=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=39000 permille=650|snap owned=japanKansai starter=japanKansai locked=1 bundle=0 pending=- revoked=- saves=japanKansai:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C15", title: "全區包退款後唯讀、重買恢復", script: "ev 1001 1000 starterFreeRegion.hongKong verifiedActive; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; buy regionPack.hongKong; ev 3002 8000 allRegionsBundle verifiedActive; snap", expected: "C15|snap owned=hongKong starter=hongKong locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:readOnlyLockedUntilRepurchased,japanKansai:readOnlyLockedUntilRepurchased,japanTokyo:readOnlyLockedUntilRepurchased,japanNagoya:readOnlyLockedUntilRepurchased,hongKong:playable rejected=0 conflicts=0|buy regionPack.hongKong=alreadyOwnedBlocked charge=0|snap owned=taiwan,japanKansai,japanTokyo,japanNagoya,hongKong starter=hongKong locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,japanKansai:playable,japanTokyo:playable,japanNagoya:playable,hongKong:playable rejected=0 conflicts=0"),
        IAPStandardCase(id: "C16", title: "兩筆首區取最早、時鐘倒退與寬限期外仍可玩、同鍵異品拒收", script: "ev 1002 1100 starterFreeRegion.taiwan verifiedActive; ev 1001 1050 starterFreeRegion.japanTokyo verifiedActive; ev 4001 4000 regionPack.japanNagoya verifiedActive; ev 4001 4000 regionPack.hongKong verifiedActive; verified 10000; access offline 5000; access offline 3153610001; access online 3153620000; snap", expected: "C16|offline=cachedPlayable days=0 regions=japanTokyo|offline=cachedPlayableReverifyWhenOnline days=36500 regions=japanTokyo|online=verifiedOnline days=36500 regions=japanTokyo|snap owned=japanTokyo starter=japanTokyo locked=1 bundle=0 pending=- revoked=- saves=japanTokyo:playable rejected=0 conflicts=1"),
    ]

    /// FNV-1a 64 of every `expected` line joined by "\n" (UTF-8). The audit
    /// script recomputes the lines in Python and checks the same number.
    public static let standardCasesDigestFNV1a64: UInt64 = 0x3615_a153_0267_89bc
}
