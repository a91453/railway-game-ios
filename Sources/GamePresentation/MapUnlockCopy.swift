import Foundation
import GameCore

// Decision 1791: centralized player-facing copy for the 0.8.0 single
// non-consumable "Unlock All Maps" flow and four-pick-one free starter flow.
//
// Rules:
// - The product name lives in one place (`productName(in:)`).
// - Region lists are built dynamically from `IAPRegion.allCases`.
// - No hardcoded prices (always use StoreKit `Product.displayPrice`).
// - No railway operator or airline names/trademarks.
// - No subscription or trial wording.
// - All Japanese copy is looked up via `TranslationTable.japanese`.

public enum MapUnlockCopy {
    /// Single constant for the one non-consumable product name.
    public static func productName(in language: DisplayLanguage) -> String {
        language.text("Unlock All Maps", "全地圖解鎖")
    }

    /// Region name using the game's existing translations.
    public static func regionName(_ region: IAPRegion, in language: DisplayLanguage) -> String {
        switch region {
        case .taiwan:
            return AirMap.taiwan.regionName(in: language)
        case .hongKong:
            return OverseasMap.hongKong.name(in: language)
        case .kyushuYamaguchi:
            return AirMap(.fukuoka).regionName(in: language)
        case .kansai:
            return OverseasMap.kansai.name(in: language)
        }
    }

    /// Dynamic comma/ideographic-comma list of all launch regions in `IAPRegion.allCases` order.
    public static func regionList(in language: DisplayLanguage) -> String {
        IAPRegion.allCases
            .map { regionName($0, in: language) }
            .joined(separator: language == .english ? ", " : "、")
    }

    // MARK: - Paywall sheet

    public static func paywallLead(in language: DisplayLanguage) -> String {
        language.text(
            "One purchase opens every region, including regions added later.",
            "一次購買，開放所有地區，之後新增的地區也包含在內。"
        )
    }

    public static func paywallList(in language: DisplayLanguage) -> String {
        let regions = regionList(in: language)
        return language.text(
            "Now includes: \(regions). Rovaniemi is always free.",
            "目前包含：\(regions)。羅瓦涅米隨時免費。"
        )
    }

    public static func paywallOneTime(in language: DisplayLanguage) -> String {
        language.text(
            "You pay once. There are no further charges.",
            "只需付款一次，之後不會再收費。"
        )
    }

    public static func paywallSaves(in language: DisplayLanguage) -> String {
        language.text(
            "Without it, your saved games still open, play and save.",
            "不購買也能繼續讀取、遊玩與儲存已存的遊戲。"
        )
    }

    public static func paywallDownload(in language: DisplayLanguage) -> String {
        language.text(
            "Overseas map data downloads separately. Wi-Fi is recommended.",
            "海外地區的地圖資料需另外下載，建議使用 Wi-Fi。"
        )
    }

    public static func paywallBuy(price: String, in language: DisplayLanguage) -> String {
        language.text("Purchase for \(price)", "購買 \(price)")
    }

    public static func paywallBuyLoading(in language: DisplayLanguage) -> String {
        language.text("Getting the price…", "正在取得價格…")
    }

    public static func paywallRetry(in language: DisplayLanguage) -> String {
        language.text("Reload Price", "重新取得價格")
    }

    public static func paywallRestore(in language: DisplayLanguage) -> String {
        language.text("Restore Purchases", "恢復購買")
    }

    public static func paywallClose(in language: DisplayLanguage) -> String {
        language.text("Not Now", "先不用")
    }

    public static func paywallPlay(in language: DisplayLanguage) -> String {
        language.text("Start Playing", "開始遊玩")
    }

    public static func seeDetails(in language: DisplayLanguage) -> String {
        language.text("See Details", "查看")
    }

    public static func lockedRow(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "You need \(product) to start a new game here. Tap to see.",
            "需要「\(product)」才能在這裡開新局。點一下查看。"
        )
    }

    public static func airLocked(region: IAPRegion, in language: DisplayLanguage) -> String {
        let name = regionName(region, in: language)
        let product = productName(in: language)
        return language.text(
            "Flights to \(name) carry passengers and earn money as usual. To start a new game on the \(name) map, you need \(product).",
            "飛往\(name)的航班照常載客、照常有收入。要在\(name)的地圖開新局，需要「\(product)」。"
        )
    }

    // MARK: - Free starter region & confirmation

    public static func freeHintPicker(in language: DisplayLanguage) -> String {
        let regions = regionList(in: language)
        return language.text(
            "Pick one of \(regions) to play free, with no time limit. The region of your first new real-world game becomes your free region and can't be changed later. Rovaniemi is always available.",
            "從\(regions)選一區免費玩，沒有時間限制。第一次在實景地圖開新局的地區就是你的免費地區，之後不能更換。羅瓦涅米隨時可玩。"
        )
    }

    public static func freeRow(region: IAPRegion, in language: DisplayLanguage) -> String {
        let name = regionName(region, in: language)
        let product = productName(in: language)
        return language.text(
            "Your free region: \(name). \(product) opens every other region at once.",
            "你的免費地區：\(name)。其他地區可用「\(product)」一次開放。"
        )
    }

    public static func freeConfirmTitle(region: IAPRegion, in language: DisplayLanguage) -> String {
        let name = regionName(region, in: language)
        return language.text(
            "Make \(name) your free region?",
            "要把\(name)設為你的免費地區嗎？"
        )
    }

    public static func freeConfirmBody(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "You can't change it later. New games in other regions need \(product). Your saved games aren't affected.",
            "選定後不能更換。之後在其他地區開新局需要「\(product)」。已存的遊戲不受影響。"
        )
    }

    public static func freeConfirmOK(region: IAPRegion, in language: DisplayLanguage) -> String {
        let name = regionName(region, in: language)
        return language.text("Choose \(name)", "選\(name)")
    }

    public static func freeConfirmCancel(in language: DisplayLanguage) -> String {
        language.text("Not Now", "再想想")
    }

    public static func freeNoneRefunded(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "Because \(product) was refunded, there's no free region to choose right now. Rovaniemi, blank maps, the tutorial and challenges stay free, and your saved games still open, play and save.",
            "因為「\(product)」已退款，目前沒有可選的免費地區。羅瓦涅米、空白地圖、教學與挑戰仍可免費玩，已存的遊戲照常能讀、能玩、能存。"
        )
    }

    public static func resultStorage(in language: DisplayLanguage) -> String {
        language.text(
            "Your free region couldn't be saved just now. Please try again shortly.",
            "暫時無法記錄你的免費地區，請稍後再試。"
        )
    }

    // MARK: - Purchase, restore & revocation results

    public static func resultBought(in language: DisplayLanguage) -> String {
        language.text(
            "Every region is open. Enjoy the trip!",
            "所有地區已開放，祝旅途愉快！"
        )
    }

    public static func resultAskToBuy(in language: DisplayLanguage) -> String {
        language.text(
            "Your request was sent. Regions open automatically once it's approved. Until then, play as usual.",
            "已送出購買請求。核准後地區會自動開放，在那之前可以照常遊玩。"
        )
    }

    public static func resultTimeout(in language: DisplayLanguage) -> String {
        language.text(
            "The App Store is still working on it. Regions open automatically when it's done, so there's no need to buy again.",
            "App Store 還在處理。完成後地區會自動開放，不需要再買一次。"
        )
    }

    public static func resultOffline(in language: DisplayLanguage) -> String {
        language.text(
            "Can't reach the App Store. Please try again later.",
            "目前連不上 App Store，請稍後再試。"
        )
    }

    public static func resultFailed(in language: DisplayLanguage) -> String {
        language.text(
            "The purchase didn't finish and no region was opened. Try again later, or tap Restore Purchases.",
            "購買沒有完成，地區沒有開放。請稍後再試，或按「恢復購買」。"
        )
    }

    public static func resultUnverified(in language: DisplayLanguage) -> String {
        language.text(
            "This purchase couldn't be confirmed yet. Connect to the internet, then tap Restore Purchases.",
            "暫時無法確認這筆購買。請連上網路後按「恢復購買」。"
        )
    }

    public static func resultRestricted(in language: DisplayLanguage) -> String {
        language.text(
            "In-app purchases are turned off on this device. You can change this in Screen Time.",
            "這台裝置不允許 App 內購買（可在「螢幕使用時間」更改）。"
        )
    }

    public static func resultUnavailable(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "\(product) can't be bought right now. Please try again later.",
            "目前無法購買「\(product)」，請稍後再試。"
        )
    }

    public static func resultRestored(in language: DisplayLanguage) -> String {
        language.text(
            "Purchase restored. Every region is open.",
            "已恢復購買，所有地區已開放。"
        )
    }

    public static func resultNone(in language: DisplayLanguage) -> String {
        language.text(
            "There's no purchase to restore for this Apple Account.",
            "這個 Apple 帳號沒有可恢復的購買。"
        )
    }

    public static func resultOfflineRestore(in language: DisplayLanguage) -> String {
        language.text(
            "Can't reach the App Store. Regions already open on this device stay open.",
            "目前連不上 App Store。這台裝置上已開放的地區照常可玩。"
        )
    }

    public static func noticeRevokedRefund(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "\(product) was refunded. Your saved games still open, play and save. New games in other regions need it again.",
            "「\(product)」已退款。已存的遊戲照常能讀、能玩、能存；在其他地區開新局需要再次購買。"
        )
    }

    public static func noticeRevokedFamily(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "Family Sharing for \(product) has ended. Your saved games still open, play and save. New games in other regions need a purchase.",
            "家人共享的「\(product)」已結束。已存的遊戲照常能讀、能玩、能存；在其他地區開新局需要購買。"
        )
    }

    public static func noticeRevokedNotOwned(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "No purchase of \(product) was found for this Apple Account. Your saved games still open, play and save.",
            "這個 Apple 帳號查不到「\(product)」的購買。已存的遊戲照常能讀、能玩、能存。"
        )
    }

    public static func revocationNotice(for cause: IAPEntitlementLossCause, in language: DisplayLanguage) -> String {
        switch cause {
        case .refunded: return noticeRevokedRefund(in: language)
        case .familySharingExited: return noticeRevokedFamily(in: language)
        case .notOwnedConfirmed: return noticeRevokedNotOwned(in: language)
        }
    }

    public static func noticeOK(in language: DisplayLanguage) -> String {
        language.text("OK", "知道了")
    }

    // MARK: - Settings & legacy welcome

    public static func settingsSection(in language: DisplayLanguage) -> String {
        language.text("Purchases", "購買")
    }

    public static func settingsStatusLocked(starterRegion: IAPRegion, in language: DisplayLanguage) -> String {
        let name = regionName(starterRegion, in: language)
        let product = productName(in: language)
        return language.text(
            "Free region: \(name). Other regions need \(product).",
            "免費地區：\(name)。其他地區需要「\(product)」。"
        )
    }

    public static func settingsStatusLockedUnselected(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "You haven't chosen a free region yet. Other regions need \(product).",
            "還沒選免費地區。其他地區需要「\(product)」。"
        )
    }

    public static func settingsStatusOwn(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "\(product) is purchased and every region is open. Thank you!",
            "已購買「\(product)」，所有地區已開放。謝謝支持！"
        )
    }

    public static func settingsStatusFamily(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "\(product) is shared with you through Family Sharing, and every region is open.",
            "透過家人共享開放了「\(product)」，所有地區已開放。"
        )
    }

    public static func settingsStatusLegacy(in language: DisplayLanguage) -> String {
        language.text(
            "Thanks for playing since the early versions! Every region is open for you, no purchase needed.",
            "感謝你從早期版本就開始玩！所有地區已為你開放，不需要購買。"
        )
    }

    public static func legacyWelcomeTitle(in language: DisplayLanguage) -> String {
        language.text("Thank you for playing", "謝謝你一路陪伴")
    }

    public static func legacyWelcomeBody(in language: DisplayLanguage) -> String {
        let product = productName(in: language)
        return language.text(
            "Starting with this version, new players pick one region to play free and open the rest with \(product). You've played since the early versions, so every region is already open for you. No purchase is needed.",
            "從這一版起，新玩家可以免費選一個地區，其他地區用「\(product)」開放。你從早期版本就開始玩，所以所有地區都已為你開放，不需要購買。"
        )
    }

    public static func aboutDisclaimer(in language: DisplayLanguage) -> String {
        language.text(
            "Developed independently; not affiliated with, authorized by, or endorsed by any railway company, airline, or government agency.",
            "本作為獨立開發的模擬遊戲，與畫面中出現的鐵道業者、航空公司或政府機關無關，亦未獲其授權或背書。"
        )
    }

    // MARK: - Snapshot-derived helpers

    /// Picker hint derived directly from a coordinator snapshot.
    public static func pickerHint(for snapshot: IAPCoordinatorSnapshot, in language: DisplayLanguage) -> String? {
        guard snapshot.isPaywallActive else { return nil }
        guard snapshot.unlockOrigin == .locked else { return nil }
        if snapshot.needsStarterSelection {
            return freeHintPicker(in: language)
        }
        if let starter = snapshot.starterRegion {
            return freeRow(region: starter, in: language)
        }
        return freeNoneRefunded(in: language)
    }

    /// Compact row status in `SettingsView`.
    public static func settingsStatus(for snapshot: IAPCoordinatorSnapshot, in language: DisplayLanguage) -> String {
        switch snapshot.unlockOrigin {
        case .purchased:
            return settingsStatusOwn(in: language)
        case .familyShared:
            return settingsStatusFamily(in: language)
        case .legacyFreeAccess:
            return settingsStatusLegacy(in: language)
        case .locked:
            if let starter = snapshot.starterRegion {
                return settingsStatusLocked(starterRegion: starter, in: language)
            }
            if !snapshot.needsStarterSelection {
                return freeNoneRefunded(in: language)
            }
            return settingsStatusLockedUnselected(in: language)
        }
    }

    /// Compact row status at the top of `RealWorldPicker`.
    public static func pickerRowStatus(for snapshot: IAPCoordinatorSnapshot, in language: DisplayLanguage) -> String {
        switch snapshot.unlockOrigin {
        case .purchased:
            return settingsStatusOwn(in: language)
        case .familyShared:
            return settingsStatusFamily(in: language)
        case .legacyFreeAccess:
            return settingsStatusLegacy(in: language)
        case .locked:
            if let starter = snapshot.starterRegion {
                return freeRow(region: starter, in: language)
            }
            if !snapshot.needsStarterSelection {
                return freeNoneRefunded(in: language)
            }
            return paywallLead(in: language)
        }
    }
}
