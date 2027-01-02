import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2318: ``PostcardCatalogue``, ``RailPassportStampCatalogue``
/// and ``RailPassportEngine``.
final class RailPassportEngineTests: XCTestCase {
    private typealias Engine = RailPassportEngine
    private typealias Stamps = RailPassportStampCatalogue
    private typealias Sight = PhotoPostcardSightline

    // MARK: - The tables

    func testEveryPostcardIsOnceAndCountsForAStampOfItsRegion() {
        let spots = PostcardCatalogue.spots
        XCTAssertEqual(spots.count, 49)
        XCTAssertEqual(Set(spots.map(\.id)).count, 49)
        XCTAssertEqual(Stamps.stamps.count, 15)
        XCTAssertEqual(Stamps.problems(), [])
        XCTAssertTrue(Stamps.isValid)
        XCTAssertEqual(StationPassportRegion.allCases.map { Stamps.stamps(in: $0).count }, [4, 2, 5, 3, 1])
        XCTAssertEqual(StationPassportRegion.allCases.map { PostcardCatalogue.spots(in: $0).count }, [10, 10, 10, 10, 9])
        // East Taiwan's stamp asks for stations alone; every other city has a postcard.
        XCTAssertEqual(Stamps.stamps.filter { PostcardCatalogue.spots(stampID: $0.id).isEmpty }.map(\.id), ["tw:city:east"])
        XCTAssertEqual(Stamps.stamps.filter { $0.requiredPostcards == 0 }.map(\.id), ["tw:city:east"])
    }

    func testTheCatalogueFindsByLandmarkRegionAndStamp() {
        for spot in PostcardCatalogue.spots {
            XCTAssertEqual(PostcardCatalogue.spot(landmarkID: spot.landmarkID), spot)
            XCTAssertTrue(PostcardCatalogue.spots(in: spot.region).contains(spot))
            XCTAssertTrue(PostcardCatalogue.spots(stampID: spot.stampID).contains(spot))
        }
        XCTAssertEqual(Stamps.stamps.flatMap { PostcardCatalogue.spots(stampID: $0.id) }.count, 49)
        for stamp in Stamps.stamps { XCTAssertEqual(Stamps.stamp(id: stamp.id), stamp) }
        XCTAssertNil(PostcardCatalogue.spot(landmarkID: "nowhere"))
        XCTAssertEqual(PostcardCatalogue.spots(stampID: "nowhere"), [])
        XCTAssertNil(Stamps.stamp(id: "nowhere"))
    }

    func testEveryPostcardsLandmarkStandsOnItsRegionsMap() {
        let maps: [StationPassportRegion: String] = [
            .taiwan: "taiwan", .hongKong: "hongkong", .kyushuYamaguchi: "fukuoka", .kansai: "kansai", .rovaniemi: "rovaniemi",
        ]
        let landmarks = Dictionary(Map3DLandmarkRegistry.landmarks.map { ($0.id, $0.map) }, uniquingKeysWith: { first, _ in first })
        var unregistered: [String] = []
        for spot in PostcardCatalogue.spots {
            guard let map = landmarks[spot.id] else {
                unregistered.append(spot.id)
                continue
            }
            XCTAssertEqual(map, maps[spot.region], spot.id)
        }
        // ``Map3DTaipeiLandmark/taipei101`` and `kaohsiung85SkyTower`, from before the registry.
        XCTAssertEqual(unregistered, ["taipei-101", "kaohsiung-85-sky-tower"])
    }

    func testTheTextsFitTheirCards() {
        func check(_ text: RailPassportText, _ most: (english: Int, chinese: Int, japanese: Int), _ id: String) {
            for (language, limit) in [(DisplayLanguage.english, most.english), (.traditionalChinese, most.chinese), (.japanese, most.japanese)] {
                let line = text.text(in: language)
                XCTAssertFalse(line.isEmpty, id)
                XCTAssertEqual(line, line.trimmingCharacters(in: .whitespacesAndNewlines), id)
                XCTAssertLessThanOrEqual(line.count, limit, "\(id): \(line)")
            }
            XCTAssertTrue(text.english.unicodeScalars.allSatisfy { $0.value < 0x2E80 }, id)
            XCTAssertFalse(text.chinese.unicodeScalars.contains { (0x3041...0x30FA).contains($0.value) }, id)
        }
        for spot in PostcardCatalogue.spots {
            check(spot.title, (40, 14, 20), spot.id)
            check(spot.tip, (76, 32, 32), spot.id)
        }
        for stamp in Stamps.stamps {
            check(stamp.name, (36, 12, 14), stamp.id)
            check(stamp.unlockHint, (90, 34, 36), stamp.id)
            check(stamp.rewardText, (68, 24, 28), stamp.id)
            // The hint gives the figures the stamp asks for.
            for language in DisplayLanguage.allCases {
                XCTAssertTrue(stamp.unlockHint.text(in: language).contains("\(stamp.requiredStationStops)"), stamp.id)
            }
        }
    }

    func testNoTextNamesABusinessOrBrand() {
        let brands = ["101", "85", "Miramar", "美麗華", "Harukas", "ハルカス", "Umeda Sky", "スカイビル", "Tsutenkaku", "通天閣", "Nidec", "ニデック",
                      "PayPay", "ペイペイ", "Mizuho", "みずほ", "Huis Ten Bosch", "豪斯登堡", "ハウステンボス", "M+", "Santa", "聖誕老人", "サンタ",
                      "Disney", "迪士尼", "Hitachi", "Shinkong", "Shin Kong", "Yume Tower", "ゆめタワー", "Peak Tower", "凌霄閣", "Arktikum", "SkyWheel"]
        let texts = PostcardCatalogue.spots.flatMap { [$0.title, $0.tip] } + Stamps.stamps.flatMap { [$0.name, $0.unlockHint, $0.rewardText] }
        for line in texts.flatMap({ [$0.english, $0.chinese, $0.japanese] }) {
            for brand in brands { XCTAssertNil(line.range(of: brand, options: .caseInsensitive), "\(brand): \(line)") }
        }
    }

    func testTheRecommendationsAreOnThePhotoModesDials() {
        for spot in PostcardCatalogue.spots {
            XCTAssertTrue(PhotoLensPreset.allCases.contains(spot.recommendedLens), spot.id)
            XCTAssertTrue(PhotoExposureBias.all.contains(spot.recommendedEV), spot.id)
        }
        XCTAssertEqual(Set(PostcardCatalogue.spots.map(\.recommendedEV.steps)), [-3, -2, -1, 0, 2, 3])
        XCTAssertEqual(PostcardTimeOfDay.allCases.map(\.lighting), [.dawn, .noon, .dusk, .night, .night])
    }

    func testTheCheckFindsWhatIsWrong() throws {
        let stamp = try XCTUnwrap(Stamps.stamp(id: "jp-kansai:city:kobe")), spot = try XCTUnwrap(PostcardCatalogue.spots(stampID: stamp.id).first)
        XCTAssertEqual(Stamps.problems(stamps: [stamp], postcards: [spot]), [])
        XCTAssertEqual(Stamps.problems(stamps: [stamp, stamp], postcards: [spot, spot]), [.repeatedStamp(stamp.id), .repeatedPostcard(spot.id)])
        XCTAssertEqual(Stamps.problems(stamps: [stamp], postcards: []), [.tooFewPostcards(stamp.id)])
        XCTAssertEqual(Stamps.problems(stamps: [], postcards: [spot]), [.strayPostcard(spot.id)])
        let blank = RailPassportStamp(id: "x", region: .kansai, frameShape: .circle, requiredStationStops: 0, requiredPostcards: 0,
                                      name: .init("X", " ", "X"), unlockHint: stamp.unlockHint, rewardText: stamp.rewardText)
        XCTAssertEqual(Stamps.problems(stamps: [blank], postcards: []), [.freeStamp("x"), .missingText("x")])
        let badVolumeStamp = RailPassportStamp(id: "v0", region: .kansai, frameShape: .circle, requiredStationStops: 1, requiredPostcards: 0,
                                               name: stamp.name, unlockHint: stamp.unlockHint, rewardText: stamp.rewardText, volume: 0)
        let badVolumeSpot = PostcardSpot(landmarkID: "p0", region: .kansai, stampID: "v0", vantage: spot.vantage,
                                         recommendedLens: spot.recommendedLens, recommendedTimeOfDay: spot.recommendedTimeOfDay,
                                         recommendedEV: spot.recommendedEV, title: spot.title, tip: spot.tip, volume: 0)
        XCTAssertEqual(Stamps.problems(stamps: [badVolumeStamp], postcards: [badVolumeSpot]), [.invalidVolume("v0"), .invalidVolume("p0")])
        // A postcard in Vol. 2 cannot satisfy or attach to a Vol. 1 stamp.
        let vol2SpotForVol1Stamp = PostcardSpot(landmarkID: "cross-vol", region: stamp.region, stampID: stamp.id, vantage: spot.vantage,
                                                recommendedLens: spot.recommendedLens, recommendedTimeOfDay: spot.recommendedTimeOfDay,
                                                recommendedEV: spot.recommendedEV, title: spot.title, tip: spot.tip, volume: 2)
        XCTAssertEqual(Stamps.problems(stamps: [stamp], postcards: [vol2SpotForVol1Stamp]),
                       [.tooFewPostcards(stamp.id), .strayPostcard("cross-vol")])
    }

    // MARK: - Volumes (Decision 2586)

    private func fullVol1Progress() -> RailPassportProgress {
        let stations = Dictionary(uniqueKeysWithValues: Stamps.stamps.map { ($0.id, Set((0..<$0.requiredStationStops).map { "S\($0)" })) })
        return RailPassportProgress(stations: stations, postcards: Set(PostcardCatalogue.spots.map(\.id)))
    }

    private func syntheticVol2Catalogue(withPostcards: Bool = true) -> (stamps: [RailPassportStamp], postcards: [PostcardSpot]) {
        // 15 Vol. 2 stamps across regions (leaving Rovaniemi empty when testing empty-region handling in a separate case).
        let regions: [StationPassportRegion] = [.taiwan, .taiwan, .taiwan, .taiwan,
                                                .hongKong, .hongKong,
                                                .kyushuYamaguchi, .kyushuYamaguchi, .kyushuYamaguchi, .kyushuYamaguchi, .kyushuYamaguchi,
                                                .kansai, .kansai, .kansai,
                                                .rovaniemi]
        let vol2Stamps: [RailPassportStamp] = regions.enumerated().map { index, region in
            let needsPostcard = withPostcards && index == 0 ? 1 : 0
            return RailPassportStamp(
                id: "vol2:hiking:\(index)", region: region, frameShape: .circle, requiredStationStops: 2, requiredPostcards: needsPostcard,
                name: .init("Trail \(index)", "遠足 \(index)", "ハイク \(index)"),
                unlockHint: .init("Call at 2 stations", "停靠 2 座車站", "2駅に停車"),
                rewardText: .init("Trail reward \(index)", "遠足獎勵 \(index)", "ハイク特典 \(index)"),
                volume: 2
            )
        }
        let vol2Postcards: [PostcardSpot] = withPostcards ? [
            PostcardSpot(
                landmarkID: "vol2-spot-0", region: .taiwan, stampID: "vol2:hiking:0", vantage: .freeCamera,
                recommendedLens: .standard, recommendedTimeOfDay: .day, recommendedEV: .init(steps: 0),
                title: .init("Trail Spot", "遠足打卡點", "ハイク名所"),
                tip: .init("Free camera", "自由鏡頭", "自由カメラ"),
                volume: 2
            ),
        ] : []
        return (vol2Stamps, vol2Postcards)
    }

    func testVol1CatalogueAndEastTaiwanZeroPostcardLock() throws {
        XCTAssertEqual(Stamps.defaultVolume, 1)
        XCTAssertEqual(PostcardCatalogue.defaultVolume, 1)
        XCTAssertEqual(Stamps.volumes, [1])
        XCTAssertEqual(PostcardCatalogue.volumes, [1])
        XCTAssertEqual(Engine.volumes, [1])
        XCTAssertTrue(Stamps.stamps.allSatisfy { $0.volume == 1 })
        XCTAssertTrue(PostcardCatalogue.spots.allSatisfy { $0.volume == 1 })
        XCTAssertEqual(Stamps.stamps(inVolume: 1), Stamps.stamps)
        XCTAssertEqual(Stamps.stamps(inVolume: 2), [])
        XCTAssertEqual(PostcardCatalogue.spots(inVolume: 1), PostcardCatalogue.spots)
        XCTAssertEqual(PostcardCatalogue.spots(inVolume: 2), [])
        for region in StationPassportRegion.allCases {
            XCTAssertEqual(Stamps.stamps(in: region, volume: 1), Stamps.stamps(in: region))
            XCTAssertEqual(Stamps.stamps(in: region, volume: 2), [])
            XCTAssertEqual(PostcardCatalogue.spots(in: region, volume: 1), PostcardCatalogue.spots(in: region))
            XCTAssertEqual(PostcardCatalogue.spots(in: region, volume: 2), [])
        }
        // Regression lock: East Taiwan must remain 0 required postcards so already-unlocked players never turn grey.
        let east = try XCTUnwrap(Stamps.stamp(id: "tw:city:east"))
        XCTAssertEqual(east.volume, 1)
        XCTAssertEqual(east.requiredStationStops, 3)
        XCTAssertEqual(east.requiredPostcards, 0)
        let eastUnlocked = visiting(["花蓮", "臺東", "玉里"], east.id)
        XCTAssertTrue(Engine.status(of: east, in: eastUnlocked).isUnlocked)
        XCTAssertEqual(Engine.status(of: east, in: eastUnlocked).postcards, 0)
        XCTAssertEqual(Engine.statuses(inVolume: 1, in: eastUnlocked).count, 15)
        XCTAssertEqual(Engine.statuses(inVolume: 2, in: eastUnlocked), [])
    }

    func testEmptyCompletionIsZeroAndNeverComplete() {
        let empty = RailPassportCompletion(unlockedStamps: 0, totalStamps: 0, postcards: 0, totalPostcards: 0)
        XCTAssertFalse(empty.isComplete)
        XCTAssertEqual(empty.percent, 0)
        XCTAssertEqual(empty.share, 0)

        let full = fullVol1Progress()
        let unpopulated = Engine.completion(inVolume: 2, in: full)
        XCTAssertEqual(unpopulated, empty)
        XCTAssertFalse(Engine.isVolumeCompleted(2, in: full))
        XCTAssertTrue(Engine.isVolumeCompleted(1, in: full))
        XCTAssertEqual(Engine.completion(inVolume: 1, in: full).share, 1.0)
    }

    func testSyntheticVol2DoesNotRegressVol1CompletionOrRetriggerCelebration() {
        let vol2 = syntheticVol2Catalogue(withPostcards: true)
        let allStamps = Stamps.stamps + vol2.stamps
        let allPostcards = PostcardCatalogue.spots + vol2.postcards
        XCTAssertEqual(Stamps.problems(stamps: allStamps, postcards: allPostcards), [])
        XCTAssertEqual(Engine.volumes(stamps: allStamps, postcards: allPostcards), [1, 2])

        let fullVol1 = fullVol1Progress()
        // Vol. 1 remains 100% (15/15 stamps, 49/49 postcards) even with 15 Vol. 2 stamps present.
        let vol1Completion = Engine.completion(inVolume: 1, in: fullVol1, stamps: allStamps, postcards: allPostcards)
        XCTAssertEqual(vol1Completion, .init(unlockedStamps: 15, totalStamps: 15, postcards: 49, totalPostcards: 49))
        XCTAssertTrue(vol1Completion.isComplete)
        XCTAssertEqual(vol1Completion.percent, 100)
        XCTAssertEqual(vol1Completion.share, 1.0)
        XCTAssertTrue(Engine.isVolumeCompleted(1, in: fullVol1, stamps: allStamps, postcards: allPostcards))

        // Vol. 2 starts at 0% and is incomplete.
        let vol2Completion = Engine.completion(inVolume: 2, in: fullVol1, stamps: allStamps, postcards: allPostcards)
        XCTAssertEqual(vol2Completion, .init(unlockedStamps: 0, totalStamps: 15, postcards: 0, totalPostcards: 1))
        XCTAssertFalse(vol2Completion.isComplete)
        XCTAssertEqual(vol2Completion.percent, 0)
        XCTAssertEqual(vol2Completion.share, 0.0)
        XCTAssertFalse(Engine.isVolumeCompleted(2, in: fullVol1, stamps: allStamps, postcards: allPostcards))

        // Extra Vol. 1 station does not retrigger Vol. 1 region or passport completion.
        let extraVol1Station = fullVol1.merging(.init(stations: ["tw:city:east": ["池上"]]))
        XCTAssertEqual(
            Engine.events(from: fullVol1, to: extraVol1Station, stamps: allStamps, postcards: allPostcards),
            [.stationVisited(stampID: "tw:city:east", station: "池上")]
        )

        // Unlocking one Vol. 2 stamp does not retrigger Vol. 1 completion or falsely complete Vol. 2.
        let oneVol2Stamp = fullVol1.merging(.init(stations: ["vol2:hiking:1": ["瑞芳", "十分"]]))
        XCTAssertEqual(
            Engine.events(from: fullVol1, to: oneVol2Stamp, stamps: allStamps, postcards: allPostcards),
            [.stationVisited(stampID: "vol2:hiking:1", station: "十分"),
             .stationVisited(stampID: "vol2:hiking:1", station: "瑞芳"),
             .stampUnlocked(stampID: "vol2:hiking:1")]
        )
        XCTAssertTrue(Engine.isVolumeCompleted(1, in: oneVol2Stamp, stamps: allStamps, postcards: allPostcards))
        XCTAssertFalse(Engine.isVolumeCompleted(2, in: oneVol2Stamp, stamps: allStamps, postcards: allPostcards))

        // A new player finishing Vol. 1 while Vol. 2 exists still gets Vol. 1 completion celebration.
        let almostVol1 = RailPassportProgress(stations: fullVol1.stations, postcards: fullVol1.postcards.subtracting(["fukuoka-tower"]))
        XCTAssertEqual(
            Engine.events(from: almostVol1, to: fullVol1, stamps: allStamps, postcards: allPostcards),
            [.postcardTaken(landmarkID: "fukuoka-tower"), .regionCompleted(.kyushuYamaguchi), .passportCompleted]
        )

        // Completing Vol. 2 later celebrates Vol. 2 once, and further Vol. 2 stations do not retrigger it.
        var vol2Stations = fullVol1.stations
        for stamp in vol2.stamps { vol2Stations[stamp.id] = ["V2A", "V2B"] }
        let fullBoth = RailPassportProgress(stations: vol2Stations, postcards: fullVol1.postcards.union(["vol2-spot-0"]))
        let almostBoth = RailPassportProgress(stations: vol2Stations, postcards: fullVol1.postcards)
        XCTAssertEqual(
            Engine.events(from: almostBoth, to: fullBoth, stamps: allStamps, postcards: allPostcards),
            [.postcardTaken(landmarkID: "vol2-spot-0"), .stampUnlocked(stampID: "vol2:hiking:0"),
             .regionCompleted(.taiwan), .passportCompleted]
        )
        XCTAssertTrue(Engine.isVolumeCompleted(2, in: fullBoth, stamps: allStamps, postcards: allPostcards))
        let afterBoth = fullBoth.merging(.init(stations: ["vol2:hiking:0": ["V2C"]]))
        XCTAssertEqual(
            Engine.events(from: fullBoth, to: afterBoth, stamps: allStamps, postcards: allPostcards),
            [.stationVisited(stampID: "vol2:hiking:0", station: "V2C")]
        )

        // Bulk jump completing both volumes emits every event once, ending with passportCompleted.
        let bulk = Engine.events(from: .init(), to: fullBoth, stamps: allStamps, postcards: allPostcards)
        XCTAssertEqual(Set(bulk).count, bulk.count)
        XCTAssertEqual(bulk.last, .passportCompleted)
    }

    func testSyntheticVol2WithEmptyRegionDoesNotCompleteEmptyRegion() {
        let taiwanOnlyVol2 = [
            RailPassportStamp(
                id: "vol2:hiking:only", region: .taiwan, frameShape: .circle, requiredStationStops: 1, requiredPostcards: 0,
                name: .init("Taiwan Trail", "台灣遠足", "台湾ハイク"),
                unlockHint: .init("Call at 1 station", "停靠 1 座車站", "1駅に停車"),
                rewardText: .init("Done", "完成", "完了"),
                volume: 2
            ),
        ]
        let allStamps = Stamps.stamps + taiwanOnlyVol2
        let fullVol1 = fullVol1Progress()
        let rovaVol2 = Engine.completion(of: .rovaniemi, inVolume: 2, in: fullVol1, stamps: allStamps, postcards: PostcardCatalogue.spots)
        XCTAssertEqual(rovaVol2, .init(unlockedStamps: 0, totalStamps: 0, postcards: 0, totalPostcards: 0))
        XCTAssertFalse(rovaVol2.isComplete)
        XCTAssertEqual(rovaVol2.percent, 0)
        XCTAssertEqual(rovaVol2.share, 0)
        let afterVol2 = fullVol1.merging(.init(stations: ["vol2:hiking:only": ["平溪"]]))
        XCTAssertEqual(
            Engine.events(from: fullVol1, to: afterVol2, stamps: allStamps, postcards: PostcardCatalogue.spots),
            [.stationVisited(stampID: "vol2:hiking:only", station: "平溪"),
             .stampUnlocked(stampID: "vol2:hiking:only"),
             .regionCompleted(.taiwan),
             .passportCompleted]
        )
    }

    func testStampAndPostcardDecodeWithoutVolumeDefaultsToVolume1() throws {
        let stamp = try XCTUnwrap(Stamps.stamp(id: "tw:city:east"))
        var stampObject = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(stamp)) as? [String: Any])
        stampObject.removeValue(forKey: "volume")
        let decodedStamp = try JSONDecoder().decode(RailPassportStamp.self, from: try JSONSerialization.data(withJSONObject: stampObject))
        XCTAssertEqual(decodedStamp, stamp)
        XCTAssertEqual(decodedStamp.volume, 1)

        let spot = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: "taipei-101"))
        var spotObject = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(spot)) as? [String: Any])
        spotObject.removeValue(forKey: "volume")
        let decodedSpot = try JSONDecoder().decode(PostcardSpot.self, from: try JSONSerialization.data(withJSONObject: spotObject))
        XCTAssertEqual(decodedSpot, spot)
        XCTAssertEqual(decodedSpot.volume, 1)
    }

    // MARK: - The stamps

    private func visiting(_ stations: [String], _ stampID: String, from progress: RailPassportProgress = .init()) -> RailPassportProgress {
        stations.reduce(progress) { Engine.recordStop(at: $1, stampID: stampID, carriesPassengers: true, in: $0).progress }
    }

    private func isUnlocked(_ stampID: String, _ progress: RailPassportProgress) throws -> Bool {
        Engine.status(of: try XCTUnwrap(Stamps.stamp(id: stampID)), in: progress).isUnlocked
    }

    func testAStampNeedsBothItsStationsAndItsPostcard() throws {
        let osaka = "jp-kansai:city:osaka"
        let twoStations = visiting(["大阪", "天王寺"], osaka, from: .init(postcards: ["kansai-osaka-castle-keep"]))
        XCTAssertFalse(try isUnlocked(osaka, twoStations), "a station short")
        let noPicture = visiting(["大阪", "天王寺", "京橋"], osaka)
        XCTAssertFalse(try isUnlocked(osaka, noPicture), "a postcard short")
        let elsewhere = visiting(["大阪", "天王寺", "京橋"], osaka, from: .init(postcards: ["kansai-kyoto-tower"]))
        XCTAssertFalse(try isUnlocked(osaka, elsewhere), "Kyoto's postcard is not Osaka's")

        let last = Engine.recordStop(at: "京橋", stampID: osaka, carriesPassengers: true, in: twoStations)
        XCTAssertTrue(try isUnlocked(osaka, last.progress))
        XCTAssertEqual(last.events, [.stationVisited(stampID: osaka, station: "京橋"), .stampUnlocked(stampID: osaka)])
        // The same the other way round: the picture last.
        let picture = Engine.recordPhoto(try shot("kansai-osaka-castle-keep", distance: 200, lens: .standard, height: 58, width: 40), in: noPicture)
        XCTAssertEqual(picture.verdict, .accepted)
        XCTAssertEqual(picture.update.progress, last.progress)
        XCTAssertEqual(picture.update.events, [.postcardTaken(landmarkID: "kansai-osaka-castle-keep"), .stampUnlocked(stampID: osaka)])
    }

    func testEachStampUnlocksAtExactlyWhatItAsksFor() throws {
        for stamp in Stamps.stamps {
            let stations = (0..<stamp.requiredStationStops).map { "S\($0)" }
            let postcards = Set(PostcardCatalogue.spots(stampID: stamp.id).prefix(stamp.requiredPostcards).map(\.id))
            XCTAssertTrue(try isUnlocked(stamp.id, visiting(stations, stamp.id, from: .init(postcards: postcards))), stamp.id)
            XCTAssertFalse(try isUnlocked(stamp.id, visiting(stations.dropLast(), stamp.id, from: .init(postcards: postcards))), stamp.id)
            if stamp.requiredPostcards > 0 { XCTAssertFalse(try isUnlocked(stamp.id, visiting(stations, stamp.id)), stamp.id) }
        }
    }

    func testDoingTheSameAgainChangesNothing() throws {
        let east = "tw:city:east"
        let once = visiting(["花蓮"], east), thrice = visiting(["花蓮", "花蓮", "花蓮"], east)
        XCTAssertEqual(once, thrice)
        XCTAssertFalse(try isUnlocked(east, thrice))
        let done = visiting(["花蓮", "臺東", "玉里"], east)
        XCTAssertTrue(try isUnlocked(east, done))
        XCTAssertEqual(Engine.recordStop(at: "玉里", stampID: east, carriesPassengers: true, in: done), .init(progress: done, events: []))
        // A fourth station counts, and does not unlock it a second time.
        XCTAssertEqual(Engine.recordStop(at: "池上", stampID: east, carriesPassengers: true, in: done).events,
                       [.stationVisited(stampID: east, station: "池上")])
        XCTAssertEqual(visiting(["玉里", "花蓮", "臺東"], east), done, "in any order")

        let tower = try shot("fukuoka-tower", distance: 810, lens: .standard, height: 234, width: 44)
        let taken = Engine.recordPhoto(tower, in: done).update.progress
        XCTAssertEqual(Engine.recordPhoto(tower, in: taken).update, .init(progress: taken, events: []))
    }

    func testWhatDoesNotCountIsNotRecorded() {
        let none = RailPassportProgress(), north = "tw:city:north"
        XCTAssertEqual(Engine.recordStop(at: "臺北", stampID: north, carriesPassengers: false, in: none), .init(progress: none, events: []))
        XCTAssertEqual(Engine.recordStop(at: "臺北", stampID: "nowhere", carriesPassengers: true, in: none), .init(progress: none, events: []))
        XCTAssertEqual(Engine.recordStop(at: " ", stampID: north, carriesPassengers: true, in: none), .init(progress: none, events: []))
    }

    // MARK: - The regions and the passport

    func testEachRegionCountsItsOwn() {
        var progress = visiting(["花蓮", "臺東", "玉里"], "tw:city:east")
        // One name in two cities is two stations.
        progress = visiting(["中央"], "hk:city:island-kowloon", from: visiting(["中央"], "jp-kansai:city:kobe", from: progress))
        progress = RailPassportProgress(stations: progress.stations, postcards: ["hk-m-plus", "hk-peak-tower", "from-a-later-version"])
        XCTAssertEqual(Engine.completion(of: .taiwan, in: progress), .init(unlockedStamps: 1, totalStamps: 4, postcards: 0, totalPostcards: 10))
        XCTAssertEqual(Engine.completion(of: .hongKong, in: progress), .init(unlockedStamps: 0, totalStamps: 2, postcards: 2, totalPostcards: 10))
        XCTAssertEqual(Engine.completion(of: .kansai, in: progress), .init(unlockedStamps: 0, totalStamps: 3, postcards: 0, totalPostcards: 10))
        let all = Engine.completion(in: progress)
        XCTAssertEqual(all, .init(unlockedStamps: 1, totalStamps: 15, postcards: 2, totalPostcards: 49))
        XCTAssertEqual(all.percent, 4)
        let regions = StationPassportRegion.allCases.map { Engine.completion(of: $0, in: progress) }
        XCTAssertEqual(regions.map(\.unlockedStamps).reduce(0, +), all.unlockedStamps)
        XCTAssertEqual(regions.map(\.postcards).reduce(0, +), all.postcards)
        XCTAssertEqual(regions.map(\.totalStamps).reduce(0, +), all.totalStamps)
        XCTAssertEqual(regions.map(\.totalPostcards).reduce(0, +), all.totalPostcards)
        XCTAssertEqual(Engine.statuses(in: progress).map(\.id), Stamps.stamps.map(\.id))
    }

    func testTheLastPostcardCompletesTheRegionAndThePassport() throws {
        let stations = Dictionary(uniqueKeysWithValues: Stamps.stamps.map { ($0.id, Set((0..<$0.requiredStationStops).map { "S\($0)" })) })
        let every = Set(PostcardCatalogue.spots.map(\.id))
        let before = RailPassportProgress(stations: stations, postcards: every.subtracting(["fukuoka-tower"]))
        XCTAssertEqual(Engine.completion(in: before), .init(unlockedStamps: 15, totalStamps: 15, postcards: 48, totalPostcards: 49))
        XCTAssertEqual(Engine.completion(in: before).percent, 98)
        let last = Engine.recordPhoto(try shot("fukuoka-tower", distance: 810, lens: .standard, height: 234, width: 44), in: before).update
        XCTAssertEqual(last.events, [.postcardTaken(landmarkID: "fukuoka-tower"), .regionCompleted(.kyushuYamaguchi), .passportCompleted])
        XCTAssertTrue(Engine.completion(in: last.progress).isComplete)
        XCTAssertEqual(Engine.completion(in: last.progress).percent, 100)
        // From nothing to everything at once: each thing once.
        let whole = Engine.events(from: .init(), to: last.progress)
        let visits: Int = Stamps.stamps.map(\.requiredStationStops).reduce(0, +)
        XCTAssertEqual(whole.count, visits + 70, "49 postcards, 15 stamps, 5 regions, the passport")
        XCTAssertEqual(Set(whole).count, whole.count)
        XCTAssertEqual(whole.last, .passportCompleted)
        XCTAssertEqual(Engine.events(from: last.progress, to: last.progress), [])
        XCTAssertEqual(Engine.events(from: last.progress, to: .init()), [], "nothing is new in having less")
    }

    // MARK: - Written down

    func testEverythingComesBackFromJSONAsItWas() throws {
        func roundTrip<T: Codable & Equatable>(_ value: T, line: UInt = #line) throws {
            XCTAssertEqual(try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value)), value, line: line)
        }
        let progress = RailPassportProgress(stations: ["tw:city:north": ["臺北", "淡水"], "from-a-later-version": ["X"]],
                                            postcards: ["taipei-101", "from-a-later-version"])
        try roundTrip(progress)
        try roundTrip(RailPassportProgress())
        try roundTrip(PostcardCatalogue.spots)
        try roundTrip(Stamps.stamps)
        try roundTrip(PhotoExposureBias.all)
        try roundTrip(Engine.statuses(in: progress))
        try roundTrip(Engine.completion(in: progress))
        try roundTrip(Engine.events(from: .init(), to: progress) + [.regionCompleted(.hongKong), .passportCompleted])
    }

    func testTheSameProgressIsWrittenTheSameWayAndAnOddFileIsReadSafely() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let written = String(decoding: try encoder.encode(RailPassportProgress(stations: ["b": ["2", "1", "3"], "a": ["9"]], postcards: ["y", "x"])), as: UTF8.self)
        XCTAssertEqual(written, #"{"postcards":["x","y"],"stations":{"a":["9"],"b":["1","2","3"]}}"#)
        func read(_ json: String) throws -> RailPassportProgress { try JSONDecoder().decode(RailPassportProgress.self, from: Data(json.utf8)) }
        XCTAssertEqual(try read("{}"), RailPassportProgress())
        XCTAssertEqual(try read(#"{"stations":{"a":["1","1"," "],"b":[]," ":["1"]},"postcards":["","x"]}"#),
                       RailPassportProgress(stations: ["a": ["1"]], postcards: ["x"]))
        XCTAssertThrowsError(try read(#"{"stations":3}"#))
        XCTAssertEqual(try JSONDecoder().decode([PhotoExposureBias].self, from: Data("[-99,99]".utf8)).map(\.steps), [-6, 6])
        XCTAssertThrowsError(try JSONDecoder().decode([Sight.Vantage].self, from: Data(#"["window"]"#.utf8)))
    }

    // MARK: - The picture

    /// A picture of a postcard's landmark from `distance` metres south of
    /// it, facing it (or `turned` degrees off).
    private func shot(_ id: String, distance: Float, lens: PhotoLensPreset, height: Float, width: Float, place: Sight.Viewpoint.Place = .free,
                      turned: Float = 0, aspect: Float = 1.5, occluders: [Sight.Occluder] = []) throws -> PostcardShot {
        _ = try XCTUnwrap(PostcardCatalogue.spot(landmarkID: id))
        return PostcardShot(of: Sight.Landmark(id: id, foot: .zero, height: height, width: width),
                            from: Sight.Viewpoint(eye: Map3DPoint(0, 20, distance), place: place), heading: turned, lens: lens,
                            aspect: aspect, occluders: occluders)
    }

    private func tower(_ distance: Float, _ lens: PhotoLensPreset = .standard, place: Sight.Viewpoint.Place = .free, turned: Float = 0,
                       occluders: [Sight.Occluder] = []) throws -> PostcardVerdict {
        Engine.verdict(on: try shot("fukuoka-tower", distance: distance, lens: lens, height: 234, width: 44, place: place, turned: turned,
                                    occluders: occluders))
    }

    func testAPictureNeedsTheLandmarkAtAGoodSize() throws {
        // 234 m through 50 mm on a picture 24 mm tall fills it from 487.5 m and a fifth of it from 2,437.5 m.
        XCTAssertEqual(try tower(810), .accepted)
        XCTAssertEqual(try tower(488), .accepted)
        XCTAssertEqual(try tower(487), .cutOff)
        XCTAssertEqual(try tower(487, .street), .accepted, "a wider lens takes it in")
        XCTAssertEqual(try tower(2_437), .accepted)
        XCTAssertEqual(try tower(2_438), .tooSmall)
        XCTAssertEqual(try tower(2_438, .telephoto), .accepted, "a longer lens brings it near")
        XCTAssertEqual(try tower(4_000, .superTelephoto), .accepted)
        XCTAssertEqual(try tower(4_001, .superTelephoto), .tooFar)
        XCTAssertEqual(try tower(810, place: .undergroundTrack), .underground)
        XCTAssertEqual(try tower(810, place: .track), .accepted, "from a train, though the free camera is advised")
        let other = PostcardShot(of: .init(id: "nowhere", foot: .zero, height: 100, width: 20),
                                 from: .init(eye: Map3DPoint(0, 2, 300), place: .free), heading: 0, lens: .standard)
        XCTAssertEqual(Engine.verdict(on: other), .noPostcard)
    }

    func testAPictureNeedsTheCameraToFaceTheLandmark() throws {
        // 50 mm on a picture 3 to 2 sees 39.6° across.
        for turned: Float in [0, 19, -19, 341, 360, 719] { XCTAssertEqual(try tower(810, turned: turned), .accepted, "\(turned)") }
        for turned: Float in [21, -21, 90, 180, .nan, .infinity] { XCTAssertEqual(try tower(810, turned: turned), .notInPicture, "\(turned)") }
    }

    func testBesideTheLineTheAdvisedLensIsEnough() throws {
        // Abeno Harukas from Tennoji's platforms: 300 m tall, 100 m away.
        func harukas(_ lens: PhotoLensPreset) throws -> PostcardVerdict {
            Engine.verdict(on: try shot("kansai-abeno-harukas", distance: 100, lens: lens, height: 300, width: 80, place: .track))
        }
        XCTAssertEqual(try harukas(.ultraWide), .accepted)
        XCTAssertEqual(try harukas(.wide), .cutOff)
        // Inside a station's hall, whichever way.
        XCTAssertEqual(Engine.verdict(on: try shot("jp-station-kyoto", distance: 30, lens: .ultraWide, height: 68, width: 470, place: .track, turned: 120)),
                       .accepted)
    }

    func testWhatStandsInTheWayIsSaidWithTheWayRound() throws {
        let slab = Sight.Occluder(id: "slab", Map3DPoint(-20, 0, 390), Map3DPoint(20, 200, 410))
        guard case .hidden(let obstruction) = try tower(810, occluders: [slab]) else { return XCTFail("not hidden") }
        XCTAssertEqual(obstruction.occluder, "slab")
        let way = try XCTUnwrap(obstruction.sidestep)
        // From there, facing the landmark, the picture counts.
        let landmark = Sight.Landmark(id: "fukuoka-tower", foot: .zero, height: 234, width: 44)
        let again = PostcardShot(of: landmark, from: .init(eye: way.eye, place: .free), heading: Sight.bearing(from: way.eye, to: landmark),
                                 lens: .standard, occluders: [slab])
        XCTAssertEqual(Engine.verdict(on: again), .accepted)
        let refused = Engine.recordPhoto(try shot("fukuoka-tower", distance: 810, lens: .standard, height: 234, width: 44, occluders: [slab]), in: .init())
        XCTAssertEqual(refused.update, .init(progress: .init(), events: []))
        // A low house hides its foot alone.
        XCTAssertEqual(try tower(810, occluders: [.init(id: "house", Map3DPoint(-20, 0, 390), Map3DPoint(20, 12, 410))]), .accepted)
    }

    /// The distances the tips give, with the lens they recommend, on the
    /// models as they are.
    func testThePicturesTheTipsDescribeCount() throws {
        var sizes = Dictionary(Map3DLandmarkRegistry.landmarks.map { ($0.id, $0.size) }, uniquingKeysWith: { first, _ in first })
        sizes["taipei-101"] = (70, 73, 508) // from before the registry
        var tried = 0
        for spot in PostcardCatalogue.spots where spot.vantage == .freeCamera {
            guard let advice = spot.tip.english.range(of: "ree camera").map({ spot.tip.english[$0.upperBound...] }),
                  let match = advice.firstMatch(of: #/([0-9.]+) (km|m)\b/#), let figure = Float(match.1) else { continue }
            let size = try XCTUnwrap(sizes[spot.id], spot.id)
            let picture = try shot(spot.id, distance: match.2 == "km" ? figure * 1_000 : figure, lens: spot.recommendedLens,
                                   height: size.z, width: max(size.x, size.y))
            XCTAssertEqual(Engine.verdict(on: picture), .accepted, spot.id)
            tried += 1
        }
        XCTAssertGreaterThanOrEqual(tried, 25)
    }
}
