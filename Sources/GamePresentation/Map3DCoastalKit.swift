import Foundation

/// Optional static scenery. Nothing here registers assets in the live map.
public enum Map3DCoastalKit {
    public enum Category: String, CaseIterable, Sendable { case coast, harbor, camp }
    public enum Mount: String, Sendable { case ground }
    public enum Part: String, CaseIterable, Sendable {
        case beaconTower, coastShelter, lifeguardTower, boatWorkshop, auctionShelter, slipway, seawallStairs, floatingPontoon
        case rowingSkiff, motorDinghy, boatTrailer, mooringBollard, lifeRingStand, netDryingRack, fishSortingTable, insulatedFishCrate
        case domeTent, ridgeTent, hammockStand, campKitchen, foldingChair, campTable, firePit, kayakRack
        public var id: String { "coastal-"+rawValue }
        public var name: String { switch self {
        case .beaconTower: "港口燈塔"
        case .coastShelter: "海岸候憩亭"
        case .lifeguardTower: "海灘救生瞭望台"
        case .boatWorkshop: "小船修理屋"
        case .auctionShelter: "漁港拍賣棚"
        case .slipway: "小船下水斜台"
        case .seawallStairs: "海堤階梯"
        case .floatingPontoon: "浮筒登船台"
        case .rowingSkiff: "岸置划槳小艇"
        case .motorDinghy: "舷外機漁艇"
        case .boatTrailer: "小艇拖架"
        case .mooringBollard: "雙耳繫船柱"
        case .lifeRingStand: "救生圈架"
        case .netDryingRack: "漁網晾曬架"
        case .fishSortingTable: "漁獲分揀桌"
        case .insulatedFishCrate: "保冷魚箱"
        case .domeTent: "圓拱露營帳"
        case .ridgeTent: "前庭屋脊帳"
        case .hammockStand: "自立吊床"
        case .campKitchen: "營地炊事台"
        case .foldingChair: "折疊露營椅"
        case .campTable: "折腳露營桌"
        case .firePit: "架高焚火台"
        case .kayakRack: "獨木舟存放架"
        } }
        public var category: Category { switch self {
        case .beaconTower,.coastShelter,.lifeguardTower,.boatWorkshop,.auctionShelter,.slipway,.seawallStairs,.floatingPontoon: .coast
        case .rowingSkiff,.motorDinghy,.boatTrailer,.mooringBollard,.lifeRingStand,.netDryingRack,.fishSortingTable,.insulatedFishCrate: .harbor
        default: .camp
        } }
        /// All standalone assets rest on z=0. For boats/pontoon on water,
        /// translate by water height minus the separate waterline connector.
        public var mount: Mount { .ground }
        public var connectors: [Connector] {
            var result=[Connector(name:"mount",position:.zero,normal:Map3DPoint(0,0,-1))]
            switch self {
            case .rowingSkiff: result.append(.init(name:"waterline",position:Map3DPoint(0,0,0.24),normal:Map3DPoint(0,0,1)))
            case .motorDinghy: result.append(.init(name:"waterline",position:Map3DPoint(0,0,0.32),normal:Map3DPoint(0,0,1)))
            case .floatingPontoon:
                result += [.init(name:"waterline",position:Map3DPoint(0,0,0.22),normal:Map3DPoint(0,0,1)),.init(name:"deck",position:Map3DPoint(0,0,0.52),normal:Map3DPoint(0,0,1))]
            case .fishSortingTable: result.append(.init(name:"worktop",position:Map3DPoint(0,0,0.9),normal:Map3DPoint(0,0,1)))
            case .campTable: result.append(.init(name:"tabletop",position:Map3DPoint(0,0,0.7),normal:Map3DPoint(0,0,1)))
            case .boatTrailer: result.append(.init(name:"keelRest",position:Map3DPoint(0,0,0.62),normal:Map3DPoint(0,0,1)))
            case .slipway:
                result += [.init(name:"lowEnd",position:Map3DPoint(3,0,0.12),normal:Map3DPoint(1,0,0)),.init(name:"highEnd",position:Map3DPoint(-3,0,1.2),normal:Map3DPoint(-1,0,0))]
            default: break
            }
            return result
        }
    }
    public struct Connector: Sendable {
        public let name: String
        /// Native coordinates: +x front, +y left, +z up, metres.
        public let position: Map3DPoint
        public let normal: Map3DPoint
    }
    public static func model(for part: Part) -> Map3DModelPack.Model {
        // Decision 1172: the auction shelter and the beacon tower are the studio's.
        // Decision 1667: Wave B2-A motor dinghy and Wave B2-B coastal camp quartet.
        switch part {
        case .auctionShelter: if let m=Map3DCoastalRedesign.model(Map3DCoastalRedesign.shelterName,named:part.id) { return m }
        case .beaconTower: if let m=Map3DCoastalRedesign.model(Map3DCoastalRedesign.towerName,named:part.id) { return m }
        case .motorDinghy: if let m=Map3DHarborWaveB2.model(Map3DHarborWaveB2.motorDinghyName,named:part.id) { return m }
        case .domeTent: if let m=Map3DHarborWaveB2.model(Map3DHarborWaveB2.campDomeTentName,named:part.id) { return m }
        case .ridgeTent: if let m=Map3DHarborWaveB2.model(Map3DHarborWaveB2.campRidgeTentName,named:part.id) { return m }
        case .firePit: if let m=Map3DHarborWaveB2.model(Map3DHarborWaveB2.campFirepitName,named:part.id) { return m }
        case .campTable: if let m=Map3DHarborWaveB2.model(Map3DHarborWaveB2.campTableSetName,named:part.id) { return m }
        default: break
        }
        var b=StationKitBuilder();b.coastal(part)
        return .flat(named:part.id,from:b.mesh)
    }

    /// Far-LOD studio model for parts that ship a `-far` mesh (`nil` otherwise).
    public static func farModel(for part: Part) -> Map3DModelPack.Model? {
        switch part {
        case .auctionShelter:
            Map3DCoastalRedesign.model(Map3DCoastalRedesign.shelterName+Map3DCoastalRedesign.farSuffix,named:part.id+Map3DCoastalRedesign.farSuffix)
        case .beaconTower:
            Map3DCoastalRedesign.model(Map3DCoastalRedesign.towerName+Map3DCoastalRedesign.farSuffix,named:part.id+Map3DCoastalRedesign.farSuffix)
        case .motorDinghy:
            Map3DHarborWaveB2.model(Map3DHarborWaveB2.motorDinghyName,far:true,named:part.id+Map3DHarborWaveB2.farSuffix)
        default: nil
        }
    }

    /// Decision 1667: Wave B2 harbor working-fleet vessels and modular cargo-terminal
    /// structures that complement the 24 standalone ``Part`` pieces without altering
    /// the 24-part catalog contract.
    public enum HarborAsset: String, CaseIterable, Sendable {
        case offshoreTrawler, workboat, gantryCrane, pierModule

        public var id: String {
            switch self {
            case .offshoreTrawler, .workboat: "coastal-"+rawValue
            case .gantryCrane, .pierModule: "harbor-"+rawValue
            }
        }

        public var name: String {
            switch self {
            case .offshoreTrawler: "近海拖網船"
            case .workboat: "港勤作業艇"
            case .gantryCrane: "海港橋式龍門吊"
            case .pierModule: "模組化靠泊棧橋"
            }
        }

        public var studioBaseName: String {
            switch self {
            case .offshoreTrawler: Map3DHarborWaveB2.offshoreTrawlerName
            case .workboat: Map3DHarborWaveB2.workboatName
            case .gantryCrane: Map3DHarborWaveB2.gantryCraneName
            case .pierModule: Map3DHarborWaveB2.pierModuleName
            }
        }

        public var connectors: [Connector] {
            var result = [Connector(name: "mount", position: .zero, normal: Map3DPoint(0, 0, -1))]
            switch self {
            case .offshoreTrawler:
                result.append(.init(name: "waterline", position: Map3DPoint(0, 0, Map3DHarborWaveB2.offshoreTrawlerWaterline), normal: Map3DPoint(0, 0, 1)))
            case .workboat:
                result.append(.init(name: "waterline", position: Map3DPoint(0, 0, Map3DHarborWaveB2.workboatWaterline), normal: Map3DPoint(0, 0, 1)))
            case .gantryCrane:
                let rail = Map3DHarborWaveB2.gantryCraneRailHalfGaugeX
                result += [
                    .init(name: "landRail", position: Map3DPoint(-rail, 0, 0), normal: Map3DPoint(0, 0, -1)),
                    .init(name: "seaRail", position: Map3DPoint(rail, 0, 0), normal: Map3DPoint(0, 0, -1)),
                ]
            case .pierModule:
                let deck = Map3DHarborWaveB2.pierModuleDeckHeight
                let rail = Map3DHarborWaveB2.gantryCraneRailHalfGaugeX
                result += [
                    .init(name: "deck", position: Map3DPoint(0, 0, deck), normal: Map3DPoint(0, 0, 1)),
                    .init(name: "landRail", position: Map3DPoint(-rail, 0, deck), normal: Map3DPoint(0, 0, 1)),
                    .init(name: "seaRail", position: Map3DPoint(rail, 0, deck), normal: Map3DPoint(0, 0, 1)),
                ]
            }
            return result
        }
    }

    public static func model(for asset: HarborAsset, far: Bool = false) -> Map3DModelPack.Model? {
        let modelID = far ? asset.id + Map3DHarborWaveB2.farSuffix : asset.id
        return Map3DHarborWaveB2.model(asset.studioBaseName, far: far, named: modelID)
    }
}

extension Map3DModelPack {
    public init(coastalKit parts: [Map3DCoastalKit.Part],includeStandard: Bool = false) {
        models=(includeStandard ? Self.standard.models : [])+parts.map(Map3DCoastalKit.model(for:))
    }
}
