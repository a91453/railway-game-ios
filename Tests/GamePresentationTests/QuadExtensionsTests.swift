import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1382. ``QuadExtensionCorridor`` against the two tables it is
/// written from (the core of decision 1358 and the candidate ends of
/// decision 1370), ``QuadExtensionBoundaryGuard`` at the shipped map's
/// west edge, and ``QuadExtensionRolloutValidator`` at the seams. Every
/// surveyed point here is made up for the test: the ends have none.
final class QuadExtensionsTests: XCTestCase {
    typealias Guard = QuadExtensionBoundaryGuard
    typealias Validator = QuadExtensionRolloutValidator
    typealias Point = QuadExtensionSurvey.Point

    // MARK: The tables as their files hold them

    private struct Spec: Decodable {
        struct Station: Decodable {
            let code, ja, zh, form, evidenceLevel: String
            let stopPairs, calls: [String]
        }
        struct Section: Decodable {
            let fromCode, toCode, evidenceLevel: String
        }
        struct End: Decodable {
            let stations: [Station]
            let sections: [Section]
        }
        struct Layout: Decodable {
            let layoutVersion, mapRevision: String
            let onSale: Bool
        }
        struct Versions: Decodable {
            let crossVersionKey: String
            let resolveWithinVersion: [String]
            let maxPurchasesPerRealLine: Int
            let legacy, core, full: Layout
        }
        struct Assembly: Decodable {
            let stations, sections: Int
            let down, up, throughAt, mainTracks: [String]
        }
        struct Extent: Decodable {
            let north, south, west, east: Double
        }
        struct Portal: Decodable {
            let id, system, lineID: String
        }
        struct MapContract: Decodable {
            let legacyExtent: Extent
            let newWest: Double?
            let newGamesOnly, constructionBufferRequired: Bool
            let minTerrainSamples: Int
            let outsideExtent, oldGames, westRule: String
            let requiredEnvelopes, requiredPacks: [String]
            let reservedPortal: Portal
        }
        struct Constraints: Decodable {
            struct Kusatsu: Decodable {
                let separateEntries: [String]
                let turnback: Bool
            }
            struct Seta: Decodable {
                let expressFaces: String
            }
            struct Zeze: Decodable {
                let isolatedBranch: Bool
            }
            struct Yamashina: Decodable {
                let separatePaths: [String]
                let inferByProximity: Bool
            }
            struct Hyogo: Decodable {
                struct Chainage: Decodable {
                    let down, up: Double?
                    enum CodingKeys: String, CodingKey {
                        case down = "D"
                        case up = "U"
                    }
                }
                struct Track: Decodable {
                    let electrification, bridgeTunnel: String?
                }
                let fromArrangement, toArrangement: String
                let separateDepotAndBranch, useStationCenter, gradeSeparated, sharedNode: Bool
                let crossingExits: [String]
                let overTracks, underTracks: [String]?
                let startChainageM, transitionLengthM: Double?
                let changeoverChainageM: Chainage
                let trackSurvey: [String: Track]
            }
            struct Takatori: Decodable {
                let separateFreightBranch, freightPassengerFaces: Bool
            }
            struct Suma: Decodable {
                let shortTurnPair: String
                let occupiesExpressMain: Bool
                let turnbackLocation: String?
            }
            struct Shioya: Decodable {
                let independentPairAlignments: Bool
            }
            struct Akashi: Decodable {
                let transfer, assumeSameDirectionIsland: Bool
            }
            struct NishiAkashi: Decodable {
                let arrivalMainTracks: Int
                let separateRoutes: [String]
                let shinkansenShared: Bool
                let portalID: String?
            }
            let kusatsu: Kusatsu
            let seta: Seta
            let zeze: Zeze
            let yamashina: Yamashina
            let hyogo: Hyogo
            let takatori: Takatori
            let suma: Suma
            let shioya: Shioya
            let akashi: Akashi
            let nishiAkashi: NishiAkashi

            enum CodingKeys: String, CodingKey {
                case kusatsu = "JR-A24"
                case seta = "JR-A26"
                case zeze = "JR-A28"
                case yamashina = "JR-A30"
                case hyogo = "JR-A64"
                case takatori = "JR-A66"
                case suma = "JR-A68"
                case shioya = "JR-A69"
                case akashi = "JR-A73"
                case nishiAkashi = "JR-A74"
            }
        }
        struct Keys: Decodable {
            struct Anything: Decodable {}
            let constraints: [String: Anything]
        }
        let decision: Int
        let region, realLineID, evidenceLevel: String
        let testDataOnly, candidateWorkingAssumptions, onSale: Bool
        let verifiedSurvey: Keys.Anything?
        let versions: Versions
        let assembly: Assembly
        let east, west: End
        let constraints: Constraints
        let mapContract: MapContract
    }

    private struct Core: Decodable {
        struct Face: Decodable {
            let trackKey, islandID: String
        }
        struct Station: Decodable {
            let index: Int
            let code, ja, zh, sectionCode, swiftForm, swiftExpressUse: String
            let changeover: Bool
            let daytimeCalls, trackKeys: [String]
            let faces: [Face]
        }
        struct Speed: Decodable {
            let express, local: Int
            enum CodingKeys: String, CodingKey {
                case express = "E"
                case local = "L"
            }
        }
        struct Section: Decodable {
            let fromCode, toCode, arrangement, expressSide, order: String
            let slotOrder: [String]
            let maxSpeedKmh: Speed
        }
        struct Role: Decodable {
            let lane: RunLane
            let up: Bool
        }
        let region, realLineID, layoutVersion, mapRevision: String
        let testDataOnly: Bool
        let defaultSlotOrder, orderedStopCodes: [String]
        let trackRoles: [String: Role]
        let stations: [Station]
        let sections: [Section]
    }

    private struct ShippedPack: Decodable {
        let extent: Spec.Extent
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func load<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: Self.root.appendingPathComponent(path)))
    }

    private func spec() throws -> Spec { try load(Spec.self, "tools/kansai-map/quad_jrwest_a_extensions.json") }
    private func core() throws -> Core { try load(Core.self, "tools/kansai-map/quad_jrwest_a.json") }

    private let corridor = QuadExtensionCorridor.jrwestA

    // MARK: Station by station, section by section

    func testTheCorridorIsTheContractsFiftyOneStations() throws {
        let spec = try spec(), core = try core()
        XCTAssertEqual(spec.decision, 1370)
        XCTAssertEqual(corridor.stations.count, 51)
        XCTAssertEqual(corridor.stations.count, spec.assembly.stations)
        XCTAssertEqual(corridor.line, spec.realLineID)
        XCTAssertEqual(corridor.line, core.realLineID)
        XCTAssertEqual(corridor.region, spec.region)
        XCTAssertEqual(corridor.region, core.region)
        XCTAssertEqual(corridor.testDataOnly, spec.testDataOnly)
        XCTAssertTrue(core.testDataOnly)
        XCTAssertEqual(corridor.onSale, spec.onSale)
        XCTAssertFalse(corridor.onSale)
        // Candidates throughout: nothing of the file is a verified survey.
        XCTAssertTrue(spec.candidateWorkingAssumptions)
        XCTAssertNil(spec.verifiedSurvey)
        XCTAssertEqual(corridor.throughAt, spec.assembly.throughAt)
        XCTAssertEqual(corridor.stations.first?.code, spec.assembly.down.first)
        XCTAssertEqual(corridor.stations.last?.code, spec.assembly.down.last)
        XCTAssertEqual(spec.assembly.up, Array(spec.assembly.down.reversed()))
        XCTAssertEqual(corridor.stations.map(\.code), (24...74).map { "JR-A\($0)" })
        XCTAssertEqual(corridor.stations.compactMap(\.number), Array(24...74))
        XCTAssertEqual(corridor.stations(of: .core).map(\.code), core.orderedStopCodes)

        let ends: [(QuadExtensionPart, [Spec.Station])] = [(.east, spec.east.stations), (.west, spec.west.stations)]
        for (part, rows) in ends {
            let stations = corridor.stations(of: part)
            XCTAssertEqual(stations.count, rows.count, "\(part)")
            for (station, row) in zip(stations, rows) {
                XCTAssertEqual(station.code, row.code)
                XCTAssertEqual(station.ja, row.ja, row.code)
                XCTAssertEqual(station.zh, row.zh, row.code)
                XCTAssertEqual(station.form.rawValue, row.form, row.code)
                XCTAssertEqual(station.stopPairs.map(\.rawValue), row.stopPairs, row.code)
                XCTAssertEqual(station.calls.map(\.rawValue), row.calls, row.code)
                XCTAssertEqual(station.evidence.rawValue, row.evidenceLevel, row.code)
                XCTAssertEqual(station.evidence.rawValue, spec.evidenceLevel, row.code)
                XCTAssertEqual(station.trackKeys, spec.assembly.mainTracks, row.code)
                XCTAssertFalse(station.changeover, row.code)
            }
        }
        XCTAssertEqual(spec.east.stations.count, 7)
        XCTAssertEqual(spec.west.stations.count, 11)

        let swiftForms: [QuadExtensionForm: String] = [.singleIsland: "localIsland", .twinIslands: "twinIslands", .perStation: "perStation"]
        let uses: [ExpressPlatformUse: String] = [.open: "open", .closed: "closed", .peakOnly: "peakOnly"]
        let stations = corridor.stations(of: .core)
        XCTAssertEqual(stations.count, 33)
        XCTAssertEqual(stations.count, core.stations.count)
        for (station, row) in zip(stations, core.stations) {
            XCTAssertEqual(station.code, row.code)
            XCTAssertEqual(station.ja, row.ja, row.code)
            XCTAssertEqual(station.zh, row.zh, row.code)
            XCTAssertEqual(station.form.rawValue, row.sectionCode, row.code)
            XCTAssertEqual(swiftForms[station.form], row.swiftForm, row.code)
            XCTAssertEqual(uses[station.expressPlatforms], row.swiftExpressUse, row.code)
            XCTAssertEqual(station.calls.map(\.rawValue), row.daytimeCalls, row.code)
            XCTAssertEqual(station.trackKeys, row.trackKeys, row.code)
            XCTAssertEqual(station.changeover, row.changeover, row.code)
            XCTAssertEqual(station.evidence, .coreTable, row.code)
            XCTAssertTrue(station.constraints.isEmpty, row.code)
        }
        // Every station keeps the four main tracks; some have more of
        // their own (loops, stopping branches, a turnback).
        for station in corridor.stations { XCTAssertEqual(station.mains, QuadMainTrack.allCases, station.code) }
        XCTAssertEqual(corridor.stations.filter { $0.trackKeys.count > 4 }.map(\.zh), ["高槻", "甲子園口", "蘆屋", "神戶"])
        XCTAssertEqual(corridor.stations.filter(\.changeover).map(\.zh), ["高槻", "蘆屋"])
    }

    func testTheCorridorIsTheContractsFiftySections() throws {
        let spec = try spec(), core = try core()
        XCTAssertEqual(corridor.sections.count, 50)
        XCTAssertEqual(corridor.sections.count, spec.assembly.sections)
        for (index, section) in corridor.sections.enumerated() {
            XCTAssertEqual(section.from, corridor.stations[index].code)
            XCTAssertEqual(section.to, corridor.stations[index + 1].code)
            XCTAssertEqual(section.mainTracks, spec.assembly.mainTracks.count, section.from)
        }

        let ends: [(QuadExtensionPart, [Spec.Section])] = [(.east, spec.east.sections), (.west, spec.west.sections)]
        for (part, rows) in ends {
            let sections = corridor.sections(of: part)
            XCTAssertEqual(sections.count, rows.count, "\(part)")
            for (section, row) in zip(sections, rows) {
                XCTAssertEqual(section.from, row.fromCode)
                XCTAssertEqual(section.to, row.toCode, row.fromCode)
                XCTAssertEqual(section.evidence.rawValue, row.evidenceLevel, row.fromCode)
                // Nothing surveyed: no limit is written for an end.
                XCTAssertNil(section.speed, row.fromCode)
            }
        }
        XCTAssertEqual(corridor.sections(of: .east).count, 7)
        XCTAssertEqual(corridor.sections(of: .west).count, 11)
        XCTAssertEqual(corridor.sections(of: .east).last?.to, "JR-A31")
        XCTAssertEqual(corridor.sections(of: .west).first?.from, "JR-A63")

        let sections = corridor.sections(of: .core)
        XCTAssertEqual(sections.count, 32)
        XCTAssertEqual(sections.count, core.sections.count)
        let arrangements: [TrackArrangement: String] = [.directional: "directional", .byLine: "byLine"]
        for (section, row) in zip(sections, core.sections) {
            XCTAssertEqual(section.from, row.fromCode)
            XCTAssertEqual(section.to, row.toCode, row.fromCode)
            XCTAssertEqual(arrangements[section.arrangement], row.arrangement, row.fromCode)
            XCTAssertEqual(row.expressSide, "outer", row.fromCode)
            XCTAssertEqual(row.order, "directional_outer", row.fromCode)
            XCTAssertEqual(section.slotOrder?.map(\.rawValue), row.slotOrder, row.fromCode)
            XCTAssertEqual(section.speed, QuadExtensionSpeed(expressKmh: row.maxSpeedKmh.express, localKmh: row.maxSpeedKmh.local), row.fromCode)
            XCTAssertEqual(section.evidence, .coreTable, row.fromCode)
        }

        // The four main tracks are the engine's own, in its own order.
        let outer = QuadMainTrack.slots(of: .directional(.outer))
        XCTAssertEqual(outer.map(\.rawValue), spec.assembly.mainTracks)
        XCTAssertEqual(outer.map(\.rawValue), core.defaultSlotOrder)
        XCTAssertEqual(QuadMainTrack.slots(of: .byLine(left: .express)), [.expressDown, .expressUp, .localDown, .localUp])
        for track in QuadMainTrack.allCases {
            let role = try XCTUnwrap(core.trackRoles[track.rawValue], track.rawValue)
            XCTAssertEqual(track.track.lane, role.lane, track.rawValue)
            XCTAssertEqual(track.track.up, role.up, track.rawValue)
            XCTAssertEqual(QuadMainTrack(track.track), track)
        }
        XCTAssertEqual(QuadExtensionPair.allCases.map(\.lane), [.express, .local])

        // By direction as far as Hyogo, by line beyond it, where the
        // order across the way is not yet known.
        XCTAssertEqual(arrangements[.directional], spec.constraints.hyogo.fromArrangement)
        XCTAssertEqual(arrangements[.byLine], spec.constraints.hyogo.toArrangement)
        for section in corridor.sections {
            let number = try XCTUnwrap(corridor.station(section.from)?.number)
            XCTAssertEqual(section.arrangement, number >= 64 ? .byLine : .directional, section.from)
            XCTAssertEqual(section.slotOrder, number >= 64 ? nil : outer, section.from)
        }
        XCTAssertEqual(corridor.arrangement(at: "JR-A63"), .directional)
        XCTAssertEqual(corridor.arrangement(at: "JR-A64"), .byLine)
        XCTAssertEqual(corridor.arrangement(at: "JR-A74"), .byLine)
        XCTAssertNil(corridor.arrangement(at: "JR-A75"))
    }

    func testEveryConstraintIsTheContracts() throws {
        let rules = try spec().constraints
        let keys = try load(Spec.Keys.self, "tools/kansai-map/quad_jrwest_a_extensions.json").constraints.keys
        XCTAssertEqual(corridor.stations.filter { !$0.constraints.isEmpty }.map(\.code), keys.sorted())
        func only(_ code: String) throws -> QuadExtensionConstraint {
            let constraints = try XCTUnwrap(corridor.station(code)?.constraints, code)
            XCTAssertEqual(constraints.count, 1, code)
            return try XCTUnwrap(constraints.first, code)
        }
        XCTAssertEqual(try only("JR-A24"), .separateEntries(rules.kusatsu.separateEntries, turnback: rules.kusatsu.turnback))
        XCTAssertEqual(try only("JR-A26"), .expressFacesClosed)
        XCTAssertEqual(rules.seta.expressFaces, "closed")
        XCTAssertEqual(corridor.station("JR-A26")?.expressPlatforms, .closed)
        XCTAssertEqual(try only("JR-A28"), .isolatedBranch)
        XCTAssertTrue(rules.zeze.isolatedBranch)
        XCTAssertEqual(try only("JR-A30"), .separatePaths(rules.yamashina.separatePaths, inferByProximity: rules.yamashina.inferByProximity))
        XCTAssertFalse(rules.yamashina.inferByProximity)
        XCTAssertEqual(try only("JR-A66"), .separateFreightBranch(freightPassengerFaces: rules.takatori.freightPassengerFaces))
        XCTAssertTrue(rules.takatori.separateFreightBranch)
        let pair = try XCTUnwrap(QuadExtensionPair(rawValue: rules.suma.shortTurnPair))
        XCTAssertEqual(
            try only("JR-A68"),
            .shortTurn(pair: pair, occupiesExpressMain: rules.suma.occupiesExpressMain, turnbackLocation: rules.suma.turnbackLocation)
        )
        XCTAssertEqual(pair, .local)
        XCTAssertFalse(rules.suma.occupiesExpressMain)
        XCTAssertNil(rules.suma.turnbackLocation)
        XCTAssertEqual(try only("JR-A69"), .independentPairAlignments)
        XCTAssertTrue(rules.shioya.independentPairAlignments)
        XCTAssertEqual(try only("JR-A73"), .transfer(assumeSameDirectionIsland: rules.akashi.assumeSameDirectionIsland))
        XCTAssertTrue(rules.akashi.transfer)
        XCTAssertEqual(
            try only("JR-A74"),
            .terminus(
                arrivalMainTracks: rules.nishiAkashi.arrivalMainTracks, separateRoutes: rules.nishiAkashi.separateRoutes,
                shinkansenShared: rules.nishiAkashi.shinkansenShared, portalID: rules.nishiAkashi.portalID
            )
        )
        XCTAssertEqual(rules.nishiAkashi.arrivalMainTracks, QuadMainTrack.allCases.count)
        XCTAssertNil(rules.nishiAkashi.portalID)

        guard case .arrangementExchange(let exchange) = try only("JR-A64") else { return XCTFail("Hyogo has no exchange") }
        let hyogo = rules.hyogo
        XCTAssertEqual(exchange.from, .directional)
        XCTAssertEqual(exchange.to, .byLine)
        XCTAssertEqual(exchange.gradeSeparated, hyogo.gradeSeparated)
        XCTAssertEqual(exchange.sharedNode, hyogo.sharedNode)
        XCTAssertEqual(exchange.useStationCenter, hyogo.useStationCenter)
        XCTAssertEqual(exchange.separateDepotAndBranch, hyogo.separateDepotAndBranch)
        XCTAssertEqual(exchange.crossingExits, hyogo.crossingExits)
        XCTAssertEqual(exchange.overTracks?.map(\.rawValue), hyogo.overTracks)
        XCTAssertEqual(exchange.underTracks?.map(\.rawValue), hyogo.underTracks)
        XCTAssertEqual(exchange.startChainageM, hyogo.startChainageM)
        XCTAssertEqual(exchange.transitionLengthM, hyogo.transitionLengthM)
        XCTAssertEqual(exchange.changeoverChainageDownM, hyogo.changeoverChainageM.down)
        XCTAssertEqual(exchange.changeoverChainageUpM, hyogo.changeoverChainageM.up)
        XCTAssertEqual(Set(exchange.trackSurvey.keys.map(\.rawValue)), Set(hyogo.trackSurvey.keys))
        for (track, survey) in exchange.trackSurvey {
            let row = try XCTUnwrap(hyogo.trackSurvey[track.rawValue], track.rawValue)
            XCTAssertEqual(survey.electrification, row.electrification, track.rawValue)
            XCTAssertEqual(survey.bridgeTunnel, row.bridgeTunnel, track.rawValue)
        }
        // Nothing of it is surveyed yet, in the file or here.
        XCTAssertNil(exchange.overTracks)
        XCTAssertNil(exchange.startChainageM)
        XCTAssertFalse(exchange.surveyed)
    }

    func testIslandsStandWhereTheCoreTablesFacesDo() throws {
        let core = try core()
        for row in core.stations {
            let station = try XCTUnwrap(corridor.station(row.code), row.code)
            var islands: [String: Set<String>] = [:]
            for face in row.faces { islands[face.islandID, default: []].insert(face.trackKey) }
            let expected = station.islands(in: .directional).map { Set($0.map { Set($0.map(\.rawValue)) }) }
            if station.form == .perStation {
                XCTAssertNil(expected, row.code)
            } else {
                XCTAssertEqual(expected, Set(islands.values), row.code)
            }
        }
        XCTAssertEqual(QuadExtensionForm.singleIsland.section, .singleIsland)
        XCTAssertEqual(QuadExtensionForm.twinIslands.section, .twinIslands)
        XCTAssertNil(QuadExtensionForm.perStation.section)
        // West of the exchange a single island still serves the local
        // pair; Akashi's two are not assumed to pair a direction's tracks.
        let asagiri = try XCTUnwrap(corridor.station("JR-A72"))
        XCTAssertEqual(asagiri.islands(in: .byLine), [[.localDown, .localUp]])
        let akashi = try XCTUnwrap(corridor.station("JR-A73"))
        XCTAssertEqual(akashi.form, .twinIslands)
        XCTAssertNil(akashi.islands(in: try XCTUnwrap(corridor.arrangement(at: "JR-A73"))))
    }

    func testLayoutsShareTheLineAndOnlyTheStationCodeHoldsAcrossThem() throws {
        let spec = try spec(), core = try core()
        let layouts: [(QuadExtensionLayout, Spec.Layout)] = [(.legacy, spec.versions.legacy), (.core, spec.versions.core), (.full, spec.versions.full)]
        for (layout, row) in layouts {
            XCTAssertEqual(layout.layoutVersion, row.layoutVersion)
            XCTAssertEqual(layout.mapRevision, row.mapRevision, row.layoutVersion)
            XCTAssertEqual(layout.onSale, row.onSale, row.layoutVersion)
        }
        XCTAssertEqual(QuadExtensionLayout.core.layoutVersion, core.layoutVersion)
        XCTAssertEqual(QuadExtensionLayout.core.mapRevision, core.mapRevision)
        XCTAssertEqual(spec.versions.crossVersionKey, "stationCode")
        XCTAssertEqual(spec.versions.resolveWithinVersion, ["packName", "stopIndex", "StationID"])
        XCTAssertEqual(spec.versions.maxPurchasesPerRealLine, 1)

        XCTAssertEqual(corridor.stopIndex(of: "JR-A31", opening: .core), 0)
        XCTAssertEqual(corridor.stopIndex(of: "JR-A31", opening: .full), 7)
        XCTAssertEqual(corridor.stopIndex(of: "JR-A63", opening: .core), 32)
        XCTAssertEqual(corridor.stopIndex(of: "JR-A63", opening: .full), 39)
        XCTAssertEqual(corridor.stopIndex(of: "JR-A63", opening: .w1), 32)
        XCTAssertNil(corridor.stopIndex(of: "JR-A24", opening: .w1))
        for row in core.stations {
            XCTAssertEqual(corridor.stopIndex(of: row.code, opening: .core), row.index, row.code)
            XCTAssertEqual(corridor.stopIndex(of: row.code, opening: .e1), row.index + spec.east.stations.count, row.code)
        }
    }

    // MARK: The shipped map's west edge, 135.00° E

    /// A made-up extended map: the shipped one with its west edge moved
    /// out. The real edge is not surveyed
    /// (``QuadExtensionMapContract/newWest`` is `nil`).
    private let extended = QuadExtensionMapPack(
        revision: QuadExtensionLayout.full.mapRevision, extent: QuadExtensionMapExtent(north: 35.80, south: 34.15, west: 134.90, east: 136.46),
        folders: Set(QuadExtensionMapContract.requiredPacks)
    )

    /// Made-up points for every outline the contract asks, all within
    /// ``extended`` and west of the shipped edge.
    private func westSurvey() -> QuadExtensionSurvey {
        var samples: [String: [Point]] = [:]
        for (offset, key) in QuadExtensionMapContract.requiredEnvelopes.enumerated() {
            samples[key] = [Point(longitude: 134.95 + Double(offset) * 0.002, latitude: 34.66), Point(longitude: 134.99, latitude: 34.65)]
        }
        return QuadExtensionSurvey(samples: samples)
    }

    func testTheMapContractIsTheContracts() throws {
        let contract = try spec().mapContract
        let shipped = try load(ShippedPack.self, "RailwayGameApp/Resources/MapPacks/kansai/pack.json").extent
        let legacy = QuadExtensionMapExtent.legacy
        for row in [contract.legacyExtent, shipped] {
            XCTAssertEqual(legacy.north, row.north, accuracy: 1e-12)
            XCTAssertEqual(legacy.south, row.south, accuracy: 1e-12)
            XCTAssertEqual(legacy.west, row.west, accuracy: 1e-12)
            XCTAssertEqual(legacy.east, row.east, accuracy: 1e-12)
        }
        XCTAssertEqual(legacy.west, 135.00)
        XCTAssertTrue(legacy.isValid)
        XCTAssertEqual(QuadExtensionMapContract.requiredEnvelopes, contract.requiredEnvelopes)
        XCTAssertEqual(QuadExtensionMapContract.westEdgeStations, ["JR-A73", "JR-A74"])
        XCTAssertEqual(QuadExtensionMapContract.requiredPacks, contract.requiredPacks)
        XCTAssertEqual(QuadExtensionMapContract.reservedPortal, contract.reservedPortal.id)
        XCTAssertEqual(QuadExtensionMapContract.reservedPortalSystem, contract.reservedPortal.system)
        XCTAssertEqual(QuadExtensionMapContract.reservedPortalLine, contract.reservedPortal.lineID)
        XCTAssertEqual(QuadExtensionMapContract.newGamesOnly, contract.newGamesOnly)
        XCTAssertEqual(QuadExtensionMapContract.minTerrainSamples, contract.minTerrainSamples)
        XCTAssertEqual(QuadExtensionMapContract.constructionBufferRequired, contract.constructionBufferRequired)
        XCTAssertEqual(contract.oldGames, "retainLayoutAndAnchor")
        XCTAssertEqual(contract.westRule, "floorToTileAfterBuffers")
        XCTAssertNil(contract.newWest)
        XCTAssertNil(QuadExtensionMapContract.newWest)
        XCTAssertEqual(contract.outsideExtent, "reject")
        XCTAssertTrue(contract.newGamesOnly)
        XCTAssertEqual(QuadExtensionMapPack.legacy.revision, try spec().versions.legacy.mapRevision)
        XCTAssertFalse(QuadExtensionMapPack.legacy.reachesWestOfLegacy)
        XCTAssertTrue(extended.reachesWestOfLegacy)
    }

    func testTheShippedMapRefusesAkashiAndNishiAkashi() {
        // Marked without any survey: the contract names them.
        XCTAssertEqual(Guard.stationsRequiringExtendedPack(), ["JR-A73", "JR-A74"])
        XCTAssertEqual(Guard.sectionsRequiringExtendedPack(), [48, 49])
        XCTAssertEqual(corridor.sections[48].from, "JR-A72")
        XCTAssertEqual(corridor.sections[49].to, "JR-A74")
        XCTAssertEqual(Guard.requirement(of: "JR-A73"), .requiresExtendedPack)
        XCTAssertEqual(Guard.requirement(of: "JR-A74"), .requiresExtendedPack)
        XCTAssertEqual(Guard.requirement(of: "JR-A72"), .legacyPack)
        XCTAssertEqual(Guard.requirement(ofSection: 47), .legacyPack)
        XCTAssertEqual(Guard.requirement(ofSection: 48), .requiresExtendedPack)

        XCTAssertEqual(Guard.verdict(laying: "JR-A72", to: "JR-A73", on: .legacy), .refused([.requiresExtendedPack(stations: ["JR-A73"])]))
        XCTAssertEqual(Guard.verdict(laying: "JR-A73", to: "JR-A74", on: .legacy), .refused([.requiresExtendedPack(stations: ["JR-A73", "JR-A74"])]))
        // The whole line, either way round: refused whole, not cut short.
        let whole = Guard.Verdict.refused([.requiresExtendedPack(stations: ["JR-A73", "JR-A74"])])
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: .legacy), whole)
        XCTAssertEqual(Guard.verdict(laying: "JR-A74", to: "JR-A24", on: .legacy), whole)
        // A survey does not talk the shipped map into it.
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: .legacy, survey: westSurvey()), whole)
        // Nor does the new map's name on a map with the old edge.
        var renamed = QuadExtensionMapPack.legacy
        renamed.revision = QuadExtensionLayout.full.mapRevision
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: renamed, survey: westSurvey()), whole)
    }

    func testTheShippedMapStillTakesKusatsuToSuma() {
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: .legacy), .allowed)
        XCTAssertEqual(Guard.verdict(laying: "JR-A68", to: "JR-A24", on: .legacy), .allowed)
        XCTAssertTrue(Guard.verdict(laying: "JR-A24", to: "JR-A31", on: .legacy).isAllowed)
        XCTAssertTrue(Guard.verdict(laying: "JR-A31", to: "JR-A63", on: .legacy).isAllowed)
        XCTAssertTrue(Guard.verdict(laying: "JR-A63", to: "JR-A72", on: .legacy).isAllowed)
        for index in 0..<48 { XCTAssertEqual(Guard.requirement(ofSection: index), .legacyPack, "\(index)") }
        for station in corridor.stations.prefix(49) { XCTAssertEqual(Guard.requirement(of: station.code), .legacyPack, station.code) }

        // A point on the edge is within the map; one a hair west is not,
        // and its station then needs the extended map too.
        let onEdge = QuadExtensionSurvey(samples: ["JR-A72": [Point(longitude: 135.00, latitude: 34.66)]])
        XCTAssertEqual(Guard.requirement(of: "JR-A72", survey: onEdge), .legacyPack)
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A72", on: .legacy, survey: onEdge), .allowed)
        let past = QuadExtensionSurvey(samples: ["JR-A72": [Point(longitude: 135.01, latitude: 34.66), Point(longitude: 134.9999, latitude: 34.66)]])
        XCTAssertEqual(Guard.requirement(of: "JR-A72", survey: past), .requiresExtendedPack)
        XCTAssertEqual(Guard.sectionsRequiringExtendedPack(survey: past), [47, 48, 49])
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A72", on: .legacy, survey: past), .refused([.requiresExtendedPack(stations: ["JR-A72"])]))
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: .legacy, survey: past), .allowed)
        // Beyond another edge there is no map to ask for: refused as it is.
        let north = QuadExtensionSurvey(samples: ["JR-A24": [Point(longitude: 135.96, latitude: 35.81)]])
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: .legacy, survey: north), .refused([.outsideExtent("JR-A24")]))
        XCTAssertEqual(Guard.verdict(laying: "JR-A25", to: "JR-A68", on: .legacy, survey: north), .allowed)
    }

    func testTheGuardAnswersAnythingWithoutTrapping() {
        XCTAssertEqual(Guard.verdict(laying: "JR-A23", to: "JR-A68", on: .legacy), .refused([.unknownStation("JR-A23")]))
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A75", on: .legacy), .refused([.unknownStation("JR-A75")]))
        XCTAssertEqual(Guard.verdict(laying: "", to: "明石", on: extended), .refused([.unknownStation("")]))
        XCTAssertEqual(Guard.verdict(laying: "JR-A68", to: "JR-A68", on: .legacy), .allowed)
        XCTAssertNil(Guard.requirement(ofSection: -1))
        XCTAssertNil(Guard.requirement(ofSection: 50))
        XCTAssertNil(Guard.requirement(ofSection: .max))
        XCTAssertEqual(Guard.requirement(of: "nowhere"), .legacyPack)

        var broken = QuadExtensionMapPack.legacy
        broken.extent.west = .nan
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: broken), .refused([.invalidExtent]))
        broken.extent.west = 137
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: broken), .refused([.invalidExtent]))
        var bare = QuadExtensionMapPack.legacy
        bare.folders = ["kansai", "kansai-kyoto"]
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: bare), .refused([.missingPacks(["kansai-shiga", "kansai-hyogo"])]))
        XCTAssertEqual(
            Guard.verdict(laying: "JR-A24", to: "JR-A74", on: bare),
            .refused([.missingPacks(["kansai-shiga", "kansai-hyogo"]), .requiresExtendedPack(stations: ["JR-A73", "JR-A74"])])
        )
        let nan = QuadExtensionSurvey(samples: ["JR-A24": [Point(longitude: .nan, latitude: 35.0)]])
        XCTAssertEqual(Guard.requirement(of: "JR-A24", survey: nan), .requiresExtendedPack)
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: extended, survey: nan), .refused([.invalidSample("JR-A24")]))
        let empty = QuadExtensionCorridor(line: "", region: "", stations: [], sections: [], throughAt: [], testDataOnly: true, onSale: false)
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", of: empty, on: .legacy), .refused([.unknownStation("JR-A24")]))
        XCTAssertEqual(Guard.sectionsRequiringExtendedPack(in: empty), [])
    }

    func testTheExtendedMapTakesTheWestEndOnceEveryOutlineIsWithinIt() {
        let survey = westSurvey()
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: survey), .allowed)
        XCTAssertEqual(Guard.verdict(laying: "JR-A74", to: "JR-A63", on: extended, survey: survey), .allowed)
        XCTAssertEqual(Guard.verdict(laying: "JR-A72", to: "JR-A73", on: extended, survey: survey), .allowed)
        // Short of the west end it needs no survey.
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A68", on: extended), .allowed)

        // Unsurveyed: every outline is asked for, in the contract's order.
        XCTAssertEqual(
            Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended),
            .refused(QuadExtensionMapContract.requiredEnvelopes.map { .missingEnvelope($0) })
        )
        for key in QuadExtensionMapContract.requiredEnvelopes {
            var partial = survey
            partial.samples[key] = nil
            XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: partial), .refused([.missingEnvelope(key)]), key)
            partial.samples[key] = []
            XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: partial), .refused([.missingEnvelope(key)]), key)
        }
        // A train's tail past the new edge: refused, not drawn back in.
        var tail = survey
        tail.samples["trainTail"]?.append(Point(longitude: 134.8999, latitude: 34.66))
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: tail), .refused([.outsideExtent("trainTail")]))
        var depot = survey
        depot.samples["depot"] = [Point(longitude: 134.95, latitude: 34.14)]
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: depot), .refused([.outsideExtent("depot")]))
        var unreadable = survey
        unreadable.samples["roadbed"] = [Point(longitude: 134.95, latitude: .infinity)]
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: unreadable), .refused([.invalidSample("roadbed")]))
        // On the new edge itself is within.
        var edge = survey
        edge.samples["throat"] = [Point(longitude: 134.90, latitude: 34.66)]
        XCTAssertEqual(Guard.verdict(laying: "JR-A24", to: "JR-A74", on: extended, survey: edge), .allowed)
    }

    // MARK: Opening E1 and W1 in stages

    private func station(_ code: String, of corridor: QuadExtensionCorridor) throws -> Int {
        try XCTUnwrap(corridor.index(of: code), code)
    }

    private func section(from code: String, of corridor: QuadExtensionCorridor) throws -> Int {
        try XCTUnwrap(corridor.sections.firstIndex { $0.from == code }, code)
    }

    func testEachStageIsOneUnbrokenFourTrackLine() throws {
        let spec = try spec()
        for rollout in [QuadExtensionRollout.core, .e1, .w1, .full] {
            XCTAssertEqual(Validator.issues(opening: rollout), [], "\(rollout.parts.map(\.rawValue).sorted())")
        }
        XCTAssertEqual(Validator.seams(opening: .core), [])
        XCTAssertEqual(Validator.seams(opening: .e1), ["JR-A31"])
        XCTAssertEqual(Validator.seams(opening: .w1), ["JR-A63"])
        XCTAssertEqual(Validator.seams(opening: .full), spec.assembly.throughAt)
        XCTAssertEqual(corridor.station("JR-A31")?.zh, "京都")
        XCTAssertEqual(corridor.station("JR-A63")?.zh, "神戶")
        XCTAssertEqual(corridor.opening(.e1).stations.count, 40)
        XCTAssertEqual(corridor.opening(.e1).sections.count, 39)
        XCTAssertEqual(corridor.opening(.w1).stations.count, 44)
        XCTAssertEqual(corridor.opening(.w1).sections.count, 43)

        // At both seams: four main tracks, by direction, the express pair
        // outside, on either side; every service calls, so none turns back.
        for code in spec.assembly.throughAt {
            XCTAssertEqual(Validator.continuityIssues(at: code, seam: true), [], code)
            let station = try XCTUnwrap(corridor.station(code))
            let before = try XCTUnwrap(corridor.sections.first { $0.to == code })
            let after = try XCTUnwrap(corridor.sections.first { $0.from == code })
            XCTAssertNotEqual(before.part, after.part, code)
            XCTAssertEqual(before.mainTracks, 4, code)
            XCTAssertEqual(after.mainTracks, 4, code)
            XCTAssertEqual(before.arrangement, .directional, code)
            XCTAssertEqual(after.arrangement, .directional, code)
            XCTAssertEqual(before.slotOrder, QuadMainTrack.slots(of: .directional(.outer)), code)
            XCTAssertEqual(after.slotOrder, before.slotOrder, code)
            XCTAssertEqual(station.stopPairs, [.express, .local], code)
            XCTAssertEqual(station.calls, QuadExtensionService.allCases, code)
            XCTAssertEqual(corridor.stations.filter { $0.code == code }.count, 1, code)
        }
        // Hyogo's change of arrangement is the declared exchange, not a
        // break; as a seam it would be one.
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A64"), [])
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A64", seam: true), [.arrangementBreak(at: "JR-A64")])
        // An end of the line carries nothing on, and cannot be a seam.
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A24"), [])
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A24", seam: true), [.brokenSection(from: "JR-A24", to: "JR-A24")])
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A99"), [.stationOrder("JR-A99")])
    }

    func testAnEndDoesNotOpenWithoutTheCore() {
        XCTAssertEqual(Validator.issues(opening: QuadExtensionRollout(parts: [.east])), [.withoutCore])
        XCTAssertEqual(Validator.issues(opening: QuadExtensionRollout(parts: [.west])), [.withoutCore])
        XCTAssertEqual(Validator.issues(opening: QuadExtensionRollout(parts: [.east, .west])), [.withoutCore])
        XCTAssertEqual(Validator.issues(opening: QuadExtensionRollout(parts: [])), [.withoutCore])
    }

    func testABreakAtKyotoIsRefused() throws {
        // Kyoto without one of its four main tracks.
        var corridor = QuadExtensionCorridor.jrwestA
        let kyoto = try station("JR-A31", of: corridor)
        corridor.stations[kyoto].trackKeys.removeAll { $0 == "LU" }
        XCTAssertEqual(Validator.issues(opening: .e1, of: corridor), [.missingMain("JR-A31", .localUp)])
        XCTAssertEqual(Validator.issues(opening: .full, of: corridor), [.missingMain("JR-A31", .localUp)])

        // Two tracks from Yamashina into a four-track Kyoto.
        corridor = .jrwestA
        let approach = try section(from: "JR-A30", of: corridor)
        corridor.sections[approach].mainTracks = 2
        XCTAssertEqual(
            Validator.issues(opening: .e1, of: corridor),
            [.trackCount(at: "JR-A30", before: 4, after: 2), .trackCount(at: "JR-A31", before: 2, after: 4)]
        )
        // The core alone does not read the east end's sections.
        XCTAssertEqual(Validator.issues(opening: .core, of: corridor), [])
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [])

        // The express pair inside east of Kyoto, outside west of it: every
        // train would have to change tracks there.
        corridor = .jrwestA
        corridor.sections[approach].slotOrder = QuadMainTrack.slots(of: .directional(.inner))
        XCTAssertEqual(Validator.issues(opening: .e1, of: corridor), [.slotOrderBreak(at: "JR-A30"), .slotOrderBreak(at: "JR-A31")])

        // By line into Kyoto with no exchange declared.
        corridor = .jrwestA
        corridor.sections[approach].arrangement = .byLine
        corridor.sections[approach].slotOrder = nil
        XCTAssertEqual(Validator.issues(opening: .e1, of: corridor), [.arrangementBreak(at: "JR-A30"), .arrangementBreak(at: "JR-A31")])

        // No section from Yamashina to Kyoto at all.
        corridor = .jrwestA
        corridor.sections.remove(at: approach)
        let gap = Validator.issues(opening: .e1, of: corridor)
        XCTAssertTrue(gap.contains(.brokenSection(from: "JR-A30", to: "JR-A31")), "\(gap)")

        // Yamashina left out: Kyoto no longer follows the station before.
        corridor = .jrwestA
        corridor.stations.remove(at: try station("JR-A30", of: corridor))
        let skipped = Validator.issues(opening: .e1, of: corridor)
        XCTAssertTrue(skipped.contains(.stationOrder("JR-A31")), "\(skipped)")
        XCTAssertTrue(skipped.contains(.brokenSection(from: "JR-A29", to: "JR-A31")), "\(skipped)")

        // Kyoto twice.
        corridor = .jrwestA
        corridor.stations.insert(corridor.stations[kyoto], at: kyoto)
        XCTAssertTrue(Validator.issues(opening: .e1, of: corridor).contains(.stationOrder("JR-A31")))
    }

    func testABreakAtKobeOrHyogoIsRefused() throws {
        // By line straight out of Kobe: the exchange belongs to Hyogo.
        var corridor = QuadExtensionCorridor.jrwestA
        let beyondKobe = try section(from: "JR-A63", of: corridor)
        corridor.sections[beyondKobe].arrangement = .byLine
        corridor.sections[beyondKobe].slotOrder = nil
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.arrangementBreak(at: "JR-A63")])
        XCTAssertEqual(Validator.issues(opening: .e1, of: corridor), [])

        // The order across the way unknown on both sides of Kobe: a break
        // where it is lost (Motomachi) and at the seam, which needs it
        // known. Hyogo's exchange reorders the tracks anyway.
        corridor = .jrwestA
        let intoKobe = try section(from: "JR-A62", of: corridor)
        corridor.sections[intoKobe].slotOrder = nil
        corridor.sections[beyondKobe].slotOrder = nil
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.slotOrderBreak(at: "JR-A62"), .slotOrderBreak(at: "JR-A63")])

        // Kobe's own loop does not count for a main track.
        corridor = .jrwestA
        let kobe = try station("JR-A63", of: corridor)
        corridor.stations[kobe].trackKeys = ["ED", "LD", "LU", "EU_LOOP"]
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.missingMain("JR-A63", .expressUp)])

        // Hyogo with no exchange declared, or one whose pairs share a node.
        corridor = .jrwestA
        let hyogo = try station("JR-A64", of: corridor)
        guard case .arrangementExchange(var exchange) = try XCTUnwrap(corridor.stations[hyogo].constraints.first) else {
            return XCTFail("Hyogo has no exchange")
        }
        corridor.stations[hyogo].constraints = []
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.arrangementBreak(at: "JR-A64")])
        exchange.sharedNode = true
        corridor.stations[hyogo].constraints = [.arrangementExchange(exchange)]
        XCTAssertEqual(Validator.issues(opening: .full, of: corridor), [.arrangementBreak(at: "JR-A64")])
        exchange.sharedNode = false
        exchange.gradeSeparated = false
        corridor.stations[hyogo].constraints = [.arrangementExchange(exchange)]
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.arrangementBreak(at: "JR-A64")])
        // And one declared the wrong way round.
        exchange.gradeSeparated = true
        exchange.from = .byLine
        exchange.to = .directional
        corridor.stations[hyogo].constraints = [.arrangementExchange(exchange)]
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.arrangementBreak(at: "JR-A64")])

        // Three tracks into Nishi-Akashi.
        corridor = .jrwestA
        corridor.sections[try section(from: "JR-A73", of: corridor)].mainTracks = 3
        XCTAssertEqual(Validator.issues(opening: .w1, of: corridor), [.trackCount(at: "JR-A73", before: 4, after: 3)])
    }

    func testTheWestEndJoinsAtKobeNotAtNishinomiya() throws {
        // Nishinomiya is a station of the core: its four tracks carry on
        // on both sides like any other's.
        XCTAssertEqual(corridor.station("JR-A52")?.zh, "西宮")
        XCTAssertEqual(corridor.station("JR-A52")?.part, .core)
        XCTAssertEqual(Validator.continuityIssues(at: "JR-A52", seam: true), [])
        XCTAssertEqual(corridor.station("JR-A52")?.expressPlatforms, .peakOnly)

        // The same line cut at Nishinomiya instead: the tracks still
        // carry on, but the contract names Kobe as the seam.
        var recut = QuadExtensionCorridor.jrwestA
        for index in recut.stations.indices where (recut.stations[index].number ?? 0) > 52 { recut.stations[index].part = .west }
        for index in recut.sections.indices where (recut.station(recut.sections[index].from)?.number ?? 0) >= 52 { recut.sections[index].part = .west }
        XCTAssertEqual(Validator.seams(opening: .w1, of: recut), ["JR-A52"])
        XCTAssertEqual(Validator.issues(opening: .w1, of: recut), [.undeclaredSeam("JR-A52")])
        XCTAssertEqual(Validator.issues(opening: .full, of: recut), [.undeclaredSeam("JR-A52")])
        XCTAssertEqual(Validator.issues(opening: .e1, of: recut), [])
        recut.throughAt = ["JR-A31", "JR-A52"]
        XCTAssertEqual(Validator.issues(opening: .w1, of: recut), [])
        // And a break there is found there.
        recut.sections[try section(from: "JR-A52", of: recut)].mainTracks = 2
        XCTAssertEqual(
            Validator.issues(opening: .w1, of: recut),
            [.trackCount(at: "JR-A52", before: 4, after: 2), .trackCount(at: "JR-A53", before: 2, after: 4)]
        )
    }

    func testNoIssueIsNotYetReadyToSell() {
        XCTAssertEqual(Validator.pending(opening: .core), [.offSale])
        XCTAssertEqual(Validator.pending(opening: .e1), [.offSale, .hypothesis(.east), .speedLimits(.east)])
        let west = Validator.pending(opening: .w1)
        XCTAssertEqual(
            Array(west.prefix(5)),
            [.offSale, .hypothesis(.west), .speedLimits(.west), .exchangeSurvey("JR-A64"), .turnbackSurvey("JR-A68")]
        )
        XCTAssertEqual(west.last, .westEdge)
        let unordered = corridor.sections(of: .west).dropFirst().map { Validator.Pending.slotOrder(from: $0.from, to: $0.to) }
        XCTAssertEqual(unordered.count, 10)
        XCTAssertEqual(Array(west.dropFirst(5).dropLast()), unordered)
        XCTAssertFalse(Validator.pending(opening: .e1).contains(.turnbackSurvey("JR-A68")))
        XCTAssertFalse(Validator.pending(opening: .e1).contains(.westEdge))
        XCTAssertTrue(Validator.pending(opening: .full).contains(.hypothesis(.east)))
        XCTAssertTrue(Validator.pending(opening: .full).contains(.westEdge))
    }
}
