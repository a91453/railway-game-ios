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
