import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1079 (LOCAL-CURRENCY, stage 1): display-layer currency conversion
/// across Taiwan (NT$), Hong Kong (HK$), Japan (¥) and Finland (€), plus the
/// Settings switch between automatic map currency and always NT$.
final class LocalCurrencyTests: XCTestCase {
    override func tearDown() {
        DisplayCurrency.resetToDefault()
        super.tearDown()
    }

    func testDefaultActiveCurrencyIsTWDAndPreservesLegacyFormatting() {
        let twd = DisplayCurrency.twd.symbol
        XCTAssertEqual(DisplayCurrency.active, .twd)
        XCTAssertEqual(Money.currencySymbol, twd)
        XCTAssertEqual(Money(1_500).moneyText, "\(twd) 15")
        XCTAssertEqual(Money(1_500).centsText, "\(twd) 15.00")
        XCTAssertEqual(Money(900_000_000).compactText(in: .traditionalChinese), "\(twd) 900 萬")
        XCTAssertEqual(Money(900_000_000).usDollarReferenceText(in: .english), "≈\u{00A0}US$300,000")
    }

    func testMapRegionDetectionForAllFourCountries() {
        // Generated / Taiwan maps default to TWD.
        XCTAssertEqual(DisplayCurrency.forMap(of: GameWorld.newGame()), .twd)
        let taipei = GeoAnchor(latitude: 250_478_000, longitude: 1_215_170_000, metersPerUnit: 1)
        XCTAssertEqual(DisplayCurrency.forAnchor(taipei), .twd)

        // Hong Kong (Central).
        let hongKong = GeoAnchor(latitude: 222_819_000, longitude: 1_141_581_000, metersPerUnit: 1)
        XCTAssertEqual(DisplayCurrency.forAnchor(hongKong), .hkd)

        // Japan (Fukuoka / Hakata and Tokyo).
        let fukuoka = GeoAnchor(latitude: 335_900_000, longitude: 1_304_206_000, metersPerUnit: 1)
        let tokyo = GeoAnchor(latitude: 356_812_000, longitude: 1_397_671_000, metersPerUnit: 1)
        XCTAssertEqual(DisplayCurrency.forAnchor(fukuoka), .jpy)
        XCTAssertEqual(DisplayCurrency.forAnchor(tokyo), .jpy)

        // Finland (Rovaniemi and Helsinki).
        let rovaniemi = GeoAnchor(latitude: 665_039_000, longitude: 257_294_000, metersPerUnit: 1)
        let helsinki = GeoAnchor(latitude: 601_699_000, longitude: 249_384_000, metersPerUnit: 1)
        XCTAssertEqual(DisplayCurrency.forAnchor(rovaniemi), .eur)
        XCTAssertEqual(DisplayCurrency.forAnchor(helsinki), .eur)

        // OverseasMap mapping.
        XCTAssertEqual(DisplayCurrency.forOverseasMap(.hongKong), .hkd)
        XCTAssertEqual(DisplayCurrency.forOverseasMap(.fukuoka), .jpy)
        XCTAssertEqual(DisplayCurrency.forOverseasMap(.rovaniemi), .eur)

        // Map identifier mapping.
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("taiwan"), .twd)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("hongkong"), .hkd)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("hong_kong"), .hkd)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("japan"), .jpy)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("fukuoka"), .jpy)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("kyushu"), .jpy)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("finland"), .eur)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("helsinki"), .eur)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("rovaniemi"), .eur)
    }

    func testHongKongDollarFormattingSmallDecimalsAndLargeAmounts() {
        let hkd = DisplayCurrency.hkd.symbol
        // 1 HKD = 4.0 TWD (TWD / 4)
        // Small non-integer amounts show 1–2 decimals.
        XCTAssertEqual(Money(1_500).moneyText(in: .hkd), "\(hkd) 3.75")
        XCTAssertEqual(Money(1_500).wholeText(in: .hkd), "\(hkd)3.75")
        XCTAssertEqual(Money(1_500).signedText(in: .hkd), "+\(hkd) 3.75")
        XCTAssertEqual(Money(1_500).centsText(in: .hkd), "\(hkd) 3.75")

        XCTAssertEqual(Money(1_000).moneyText(in: .hkd), "\(hkd) 2.5")
        XCTAssertEqual(Money(1_000).centsText(in: .hkd), "\(hkd) 2.50")

        // Small exact integer amounts omit trailing zeros in standard text.
        XCTAssertEqual(Money(10_000).moneyText(in: .hkd), "\(hkd) 25")
        XCTAssertEqual(Money(10_000).centsText(in: .hkd), "\(hkd) 25.00")

        // Negative small amounts keep symmetry.
        XCTAssertEqual(Money(-1_500).moneyText(in: .hkd), "\(hkd) -3.75")
        XCTAssertEqual(Money(-1_500).signedText(in: .hkd), "-\(hkd) 3.75")
        XCTAssertEqual(Money(-1_500).centsText(in: .hkd), "\(hkd) -3.75")

        // Large amounts (>= 100 HKD) display as whole units or compact 萬/億.
        XCTAssertEqual(Money(40_500).moneyText(in: .hkd), "\(hkd) 101")
        XCTAssertEqual(Money(40_500).centsText(in: .hkd), "\(hkd) 101.25")
        XCTAssertEqual(Money(900_000_000).moneyText(in: .hkd), "\(hkd) 2,250,000")
        XCTAssertEqual(Money(900_000_000).compactText(in: .traditionalChinese, currency: .hkd), "\(hkd) 225 萬")
        XCTAssertEqual(Money(-900_000_000).compactText(in: .traditionalChinese, currency: .hkd), "\(hkd) -225 萬")

        // Short money and income pulse.
        XCTAssertEqual(TrainRoster.shortMoney(Money(1_500), in: .english, currency: .hkd), "\(hkd)3.75")
        XCTAssertEqual(TrainRoster.shortMoney(Money(900_000_000), in: .english, currency: .hkd), "\(hkd)2.3M")
        XCTAssertEqual(TrainRoster.shortMoney(Money(900_000_000), in: .traditionalChinese, currency: .hkd), "\(hkd)225萬")
        XCTAssertEqual(IncomePulse(amount: Money(-4_000_000), serial: 1).text(in: .hkd), "\u{2212}\(hkd)10k")
    }

    func testJapaneseYenFormattingAlwaysWholeUnits() {
        let jpy = DisplayCurrency.jpy.symbol
        // 1 TWD = 4.8 JPY (TWD * 4.8)
        XCTAssertEqual(Money(1_500).moneyText(in: .jpy), "\(jpy) 72")
        XCTAssertEqual(Money(1_500).wholeText(in: .jpy), "\(jpy)72")
        XCTAssertEqual(Money(1_500).signedText(in: .jpy), "+\(jpy) 72")
        XCTAssertEqual(Money(1_500).centsText(in: .jpy), "\(jpy) 72", "yen never shows decimals")

        // Fractional yen rounds to whole yen even in centsText.
        XCTAssertEqual(Money(100).moneyText(in: .jpy), "\(jpy) 5")
        XCTAssertEqual(Money(100).centsText(in: .jpy), "\(jpy) 5")

        // Negative amounts.
        XCTAssertEqual(Money(-1_500).moneyText(in: .jpy), "\(jpy) -72")
        XCTAssertEqual(Money(-1_500).signedText(in: .jpy), "-\(jpy) 72")
        XCTAssertEqual(Money(-1_500).centsText(in: .jpy), "\(jpy) -72")

        // Large amounts and Chinese compact 萬/億.
        XCTAssertEqual(Money(900_000_000).moneyText(in: .jpy), "\(jpy) 43,200,000")
        XCTAssertEqual(Money(900_000_000).compactText(in: .traditionalChinese, currency: .jpy), "\(jpy) 4,320 萬")
        XCTAssertEqual(Money(3_000_000_000).compactText(in: .traditionalChinese, currency: .jpy), "\(jpy) 1.44 億")

        // Short money and income pulse.
        XCTAssertEqual(TrainRoster.shortMoney(Money(10_000), in: .english, currency: .jpy), "\(jpy)480")
        XCTAssertEqual(TrainRoster.shortMoney(Money(1_000_000), in: .english, currency: .jpy), "\(jpy)48k")
        XCTAssertEqual(TrainRoster.shortMoney(Money(900_000_000), in: .english, currency: .jpy), "\(jpy)43M")
        XCTAssertEqual(IncomePulse(amount: Money(1_500), serial: 1).text(in: .jpy), "+\(jpy) 72")
        XCTAssertEqual(IncomePulse(amount: Money(-1_000_000), serial: 2).text(in: .jpy), "\u{2212}\(jpy)48k")
    }

    func testEuroFormattingSmallDecimalsAndLargeAmounts() {
        let eur = DisplayCurrency.eur.symbol
        // 1 EUR = 35.0 TWD (TWD / 35)
        XCTAssertEqual(Money(1_500).moneyText(in: .eur), "\(eur) 0.43")
        XCTAssertEqual(Money(1_500).wholeText(in: .eur), "\(eur)0.43")
        XCTAssertEqual(Money(1_500).signedText(in: .eur), "+\(eur) 0.43")
        XCTAssertEqual(Money(1_500).centsText(in: .eur), "\(eur) 0.43")

        XCTAssertEqual(Money(10_000).moneyText(in: .eur), "\(eur) 2.86")
        XCTAssertEqual(Money(10_500).moneyText(in: .eur), "\(eur) 3")
        XCTAssertEqual(Money(10_500).centsText(in: .eur), "\(eur) 3.00")

        // Negative small amounts and sub-cent negative rounding to 0.
        XCTAssertEqual(Money(-1_500).moneyText(in: .eur), "\(eur) -0.43")
        XCTAssertEqual(Money(-1_500).signedText(in: .eur), "-\(eur) 0.43")
        XCTAssertEqual(Money(-10).moneyText(in: .eur), "\(eur) 0")
        XCTAssertEqual(Money(-10).signedText(in: .eur), "-\(eur) 0")

        // Large amounts (>= 100 EUR) show whole units or compact 萬/億.
        XCTAssertEqual(Money(900_000_000).moneyText(in: .eur), "\(eur) 257,143")
        XCTAssertEqual(Money(900_000_000).compactText(in: .traditionalChinese, currency: .eur), "\(eur) 25.7 萬")
        XCTAssertEqual(Money(-900_000_000).compactText(in: .traditionalChinese, currency: .eur), "\(eur) -25.7 萬")

        // Short money and income pulse.
        XCTAssertEqual(TrainRoster.shortMoney(Money(10_000), in: .english, currency: .eur), "\(eur)2.86")
        XCTAssertEqual(TrainRoster.shortMoney(Money(900_000_000), in: .english, currency: .eur), "\(eur)257k")
        XCTAssertEqual(IncomePulse(amount: Money(-1_500), serial: 1).text(in: .eur), "\u{2212}\(eur)0.43")
    }

    func testExtremeInt64ValuesNeverOverflow() {
        for currency in DisplayCurrency.allCases {
            XCTAssertTrue(Money(Int64.max).moneyText(in: currency).hasPrefix(currency.symbol + " "))
            XCTAssertTrue(Money(Int64.min).moneyText(in: currency).hasPrefix(currency.symbol + " -"))
            XCTAssertTrue(Money(Int64.max).centsText(in: currency).hasPrefix(currency.symbol + " "))
            XCTAssertTrue(Money(Int64.min).centsText(in: currency).hasPrefix(currency.symbol + " -"))
        }
    }

    func testCurrencyDisplayModePersistenceAndSwitchBackToTWD() throws {
        let suite = "LocalCurrencyTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(CurrencyDisplayMode.saved(in: defaults), .automatic)
        CurrencyDisplayMode.alwaysTWD.save(to: defaults)
        XCTAssertEqual(CurrencyDisplayMode.saved(in: defaults), .alwaysTWD)
        CurrencyDisplayMode.automatic.save(to: defaults)
        XCTAssertEqual(CurrencyDisplayMode.saved(in: defaults), .automatic)

        for mapCurrency in DisplayCurrency.allCases {
            XCTAssertEqual(CurrencyDisplayMode.automatic.resolved(for: mapCurrency), mapCurrency)
            XCTAssertEqual(CurrencyDisplayMode.alwaysTWD.resolved(for: mapCurrency), .twd)
        }
    }

    @MainActor
    func testGameSessionApplyCurrencyDisplayModeSwitchesImmediately() {
        let twd = DisplayCurrency.twd.symbol
        let jpy = DisplayCurrency.jpy.symbol
        var world = GameWorld.newGame()
        world.setGeoAnchor(GeoAnchor(latitude: 335_900_000, longitude: 1_304_206_000, metersPerUnit: 1))
        let session = GameSession(world: world, language: .traditionalChinese)

        XCTAssertEqual(session.mapCurrency, .jpy)

        session.applyCurrencyDisplayMode(.automatic, persist: false)
        XCTAssertEqual(session.displayCurrency, .jpy)
        XCTAssertEqual(DisplayCurrency.active, .jpy)
        XCTAssertEqual(Money(1_500).moneyText, "\(jpy) 72")

        session.applyCurrencyDisplayMode(.alwaysTWD, persist: false)
        XCTAssertEqual(session.displayCurrency, .twd)
        XCTAssertEqual(DisplayCurrency.active, .twd)
        XCTAssertEqual(Money(1_500).moneyText, "\(twd) 15")
    }

    func testCurrencyNoteAndUSDReferenceBehavior() {
        // TWD keeps the US dollar reference in English and nil note in Chinese.
        XCTAssertNotNil(Money(900_000_000).usDollarReferenceText(in: .english, currency: .twd))
        XCTAssertNotNil(Money.currencyNoteText(in: .english, currency: .twd))
        XCTAssertNil(Money.currencyNoteText(in: .traditionalChinese, currency: .twd))

        // Local currencies omit the secondary US dollar reference and show a reference-rate note.
        for currency in [DisplayCurrency.hkd, .jpy, .eur] {
            XCTAssertNil(Money(900_000_000).usDollarReferenceText(in: .english, currency: currency))
            let englishNote = Money.currencyNoteText(in: .english, currency: currency)
            let chineseNote = Money.currencyNoteText(in: .traditionalChinese, currency: currency)
            XCTAssertNotNil(englishNote)
            XCTAssertNotNil(chineseNote)
            XCTAssertTrue(englishNote?.contains(currency.symbol) == true)
            XCTAssertTrue(chineseNote?.contains(currency.symbol) == true)
        }
    }

    func testStatusBarWidthsReservesCurrencySymbol() {
        let balance = Money(900_000_000)
        for currency in DisplayCurrency.allCases {
            XCTAssertTrue(StatusBarWidths.moneyText(balance, in: .english, currency: currency).hasPrefix(currency.symbol + " "))
            XCTAssertTrue(StatusBarWidths.moneyText(balance, in: .traditionalChinese, currency: currency).hasPrefix(currency.symbol + " "))
        }
        // JPY multiplies by 4.8, so 30,000,000 TWD becomes 144,000,000 JPY (>= 1 億).
        XCTAssertTrue(StatusBarWidths.moneyText(Money(3_000_000_000), in: .traditionalChinese, currency: .jpy).hasSuffix(" 億"))
    }
}
