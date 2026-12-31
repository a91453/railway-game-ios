@testable import GamePresentation
import XCTest

/// Decision 1420: `-screenshot-overseas`, the Debug launch argument that
/// opens a map outside Taiwan for its screenshots, and decision 712's
/// `-screenshot-hong-kong`, still read as before.
final class OverseasScreenshotLaunchTests: XCTestCase {
    func testFukuokaWithTheHohiLine() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(overseas: "fukuoka;jrkyushu:HH"))
        XCTAssertEqual(launch.map, .fukuoka)
        XCTAssertEqual(launch.lines, ["jrkyushu:HH"])
        XCTAssertNil(launch.place)
    }

    func testKansaiWithTwoCompaniesLines() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(overseas: "kansai;jrwest:A,osakametro:M"))
        XCTAssertEqual(launch.map, .kansai)
        XCTAssertEqual(launch.lines, ["jrwest:A", "osakametro:M"], "In the order given")
        XCTAssertNil(launch.place)
    }

    func testEveryKyushuAndKansaiSystemIsAccepted() {
        for system in OverseasMap.fukuoka.systems {
            XCTAssertEqual(OverseasScreenshotLaunch(overseas: "fukuoka;\(system):X1")?.lines, ["\(system):X1"], system)
        }
        for system in OverseasMap.kansai.systems {
            XCTAssertEqual(OverseasScreenshotLaunch(overseas: "kansai;\(system):X_1")?.lines, ["\(system):X_1"], system)
        }
    }

    func testAPlaceFollowsTheFirstLine() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(overseas: "kansai;jrwest:A,osakametro:M;34.7025,135.4959"))
        XCTAssertEqual(launch.lines, ["jrwest:A", "osakametro:M"])
        XCTAssertEqual(launch.place, OverseasScreenshotLaunch.Place(latitude: 34.7025, longitude: 135.4959))
    }

    func testTheRegionIsReadInAnyCase() {
        for name in ["hongKong", "hongkong", "HONGKONG", "hong-kong", "hong_kong", " hongKong "] {
            XCTAssertEqual(OverseasScreenshotLaunch(overseas: "\(name);hkmtr:AEL")?.map, .hongKong, name)
        }
        XCTAssertEqual(OverseasScreenshotLaunch(overseas: "Rovaniemi")?.map, .rovaniemi)
    }

    func testAMapAloneOpensWithNoLines() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(overseas: "fukuoka"))
        XCTAssertEqual(launch.map, .fukuoka)
        XCTAssertEqual(launch.lines, [])
        XCTAssertNil(launch.place)
    }

    func testARepeatedLineIsBoughtOnce() {
        XCTAssertEqual(OverseasScreenshotLaunch(overseas: "kansai;jrwest:A, osakametro:M ,jrwest:A")?.lines, ["jrwest:A", "osakametro:M"])
    }

    func testAPlaceIsClampedToTheGlobe() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(overseas: "fukuoka;jrkyushu:HH;95,-200"))
        XCTAssertEqual(launch.place?.latitude, 90)
        XCTAssertEqual(launch.place?.longitude, -180)
        let south = try XCTUnwrap(OverseasScreenshotLaunch.Place(latitude: -91, longitude: 181))
        XCTAssertEqual(south.latitude, -90)
        XCTAssertEqual(south.longitude, 180)
        XCTAssertNil(OverseasScreenshotLaunch.Place(latitude: .nan, longitude: 0))
        XCTAssertNil(OverseasScreenshotLaunch.Place(latitude: 0, longitude: .infinity))
    }

    func testWhatIsNotALaunch() {
        for value in [
            "",                                      // no region
            ";jrkyushu:HH",                          // no region
            "taipei;trtc:BR",                        // Taiwan's map is not one of these
            "osaka;jrwest:A",                        // not a map's name
            "fukuoka;jrwest:A",                      // JR West's conventional lines are Kansai's
            "kansai;jrkyushu:HH",                    // JR Kyushu's are Fukuoka's
            "hongKong;fksubway:K",                   // another map's system
            "fukuoka;HH",                            // a line without its system
            "fukuoka;jrkyushu:",                     // a system without its line
            "fukuoka;jrkyushu:H-H",                  // not a line's code
            "fukuoka;jrkyushu:HH:1",                 // two colons
            "fukuoka;jrkyushu:HH,",                  // an empty line
            "fukuoka;",                              // an empty part
            "fukuoka;;33.59,130.42",                 // an empty part
            "fukuoka;33.59,130.42",                  // a place with no line to follow
            "fukuoka;33.59,130.42;jrkyushu:HH",      // the place before the lines
            "fukuoka;jrkyushu:HH;33.59",             // one number
            "fukuoka;jrkyushu:HH;33.59,130.42,1",    // three numbers
            "fukuoka;jrkyushu:HH;nan,130.42",        // not finite
            "fukuoka;jrkyushu:HH;33.59,inf",         // not finite
            "fukuoka;jrkyushu:HH;north,east",        // not numbers
            "fukuoka;jrkyushu:HH;33.59,130.42;1,2",  // four parts
        ] {
            XCTAssertNil(OverseasScreenshotLaunch(overseas: value), value)
        }
    }

    /// Decision 712's argument means what it always did.
    func testHongKongsOldArgumentStillWorks() throws {
        let launch = try XCTUnwrap(OverseasScreenshotLaunch(hongKong: "hkmtr:AEL,22.3049,114.1615"))
        XCTAssertEqual(launch.map, .hongKong)
        XCTAssertEqual(launch.lines, ["hkmtr:AEL"])
        XCTAssertEqual(launch.place, OverseasScreenshotLaunch.Place(latitude: 22.3049, longitude: 114.1615))
        // The same as the new argument's way of writing it.
        XCTAssertEqual(launch, OverseasScreenshotLaunch(overseas: "hongKong;hkmtr:AEL;22.3049,114.1615"))
        // Both of WebsiteScreenshotTests' values.
        XCTAssertEqual(OverseasScreenshotLaunch(hongKong: "hkmtr:SIL,22.2422,114.1497")?.lines, ["hkmtr:SIL"])
    }

    func testWhatHongKongsOldArgumentRefuses() {
        for value in [
            "", "hkmtr:AEL", "hkmtr:AEL,22.3049", "hkmtr:AEL,22.3049,114.1615,1",
            "AEL,22.3049,114.1615", "fksubway:K,22.3049,114.1615", "hkmtr:AEL,north,114.1615",
            "hkmtr:AEL,nan,114.1615",
        ] {
            XCTAssertNil(OverseasScreenshotLaunch(hongKong: value), value)
        }
    }

    func testTheNewArgumentComesFirst() {
        let both = OverseasScreenshotLaunch.resolve(overseas: "kansai;jrwest:A", hongKong: "hkmtr:AEL,22.3049,114.1615")
        XCTAssertEqual(both?.map, .kansai)
        let old = OverseasScreenshotLaunch.resolve(overseas: nil, hongKong: "hkmtr:AEL,22.3049,114.1615")
        XCTAssertEqual(old?.map, .hongKong)
        // A wrong new value falls back to the old one rather than to nothing.
        let wrong = OverseasScreenshotLaunch.resolve(overseas: "osaka;jrwest:A", hongKong: "hkmtr:AEL,22.3049,114.1615")
        XCTAssertEqual(wrong?.map, .hongKong)
        XCTAssertNil(OverseasScreenshotLaunch.resolve(overseas: nil, hongKong: nil))
        XCTAssertNil(OverseasScreenshotLaunch.resolve(overseas: "osaka", hongKong: "hkmtr:AEL"))
    }

    func testTheArgumentsAndTheMorning() {
        XCTAssertEqual(OverseasScreenshotLaunch.argument, "-screenshot-overseas")
        XCTAssertEqual(OverseasScreenshotLaunch.hongKongArgument, "-screenshot-hong-kong")
        XCTAssertEqual(OverseasScreenshotLaunch.morning, 27_600, "07:40, decision 712's morning")
    }

    /// The Japanese screenshot run launches with `-AppleLanguages (ja)
    /// -AppleLocale ja_JP`: both identifiers pick Japanese.
    func testTheJapaneseRunsLocalePicksJapanese() {
        XCTAssertEqual(DisplayLanguage(localization: "ja"), .japanese)
        XCTAssertEqual(DisplayLanguage(localization: "ja_JP"), .japanese)
    }
}
