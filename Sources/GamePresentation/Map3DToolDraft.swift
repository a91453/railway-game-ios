import GameCore

/// Decision 1859 (UI-D2): what the 3D map's building bar says of a tool
/// from its More menu, and what its ✕, ↶ and ✓ do: what to tap first, then
/// what was picked, its price or why it cannot be built. The words, the
/// price and the commands are the 2D map's own.
public struct Map3DToolDraft: Hashable, Sendable {
    /// What to tap, what is picked, or why it cannot be built.
    public var text: String
    public var isProblem = false
    /// Whether something is picked, to let go of or to confirm.
    public var isBegun = false
    /// Whether what was picked last can be taken back alone.
    public var canStepBack = false
    public var price: Money?
    public var canConfirm = false
    /// The ✓'s words; `nil` for a tool that needs no ✓.
    public var confirmTitle: String?
    /// Whether the ✓ takes something down.
    public var isRemoval = false
}

extension GameSession {
    /// The bar's draft for the tool chosen, or `nil` for one with a banner
    /// of its own (track, stations, the city, removing, trains).
    public var map3DToolDraft: Map3DToolDraft? {
        switch map3DQuickBuildTool {
        case .passingLoop:
            let loop = networkLoopPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: loop?.problem != nil, isBegun: networkEdgePoint != nil, price: loop?.cost,
                canConfirm: loop.map { $0.problem == nil } ?? false, confirmTitle: language.text("Add Passing Loop", "加待避線")
            )
        case .depot:
            let yard = networkDepotPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: yard?.problem != nil, isBegun: networkDepotEnd != nil, price: yard?.cost,
                canConfirm: yard.map { $0.problem == nil } ?? false, confirmTitle: language.text("Lay Depot Sidings", "鋪機廠停車線")
            )
        case .cableway:
            let cable = cablewayPreview
            return Map3DToolDraft(
                text: networkDraftText(), isProblem: cable?.problem != nil, isBegun: !cablewayDraft.isEmpty, canStepBack: !cablewayDraft.isEmpty,
                price: cable?.price, canConfirm: cable.map { $0.problem == nil } ?? false, confirmTitle: language.text("Build Cable Car", "蓋纜車")
            )
        case .bus:
            return transitDraft
        case .zoning:
            return Map3DToolDraft(text: zoningText)
        case .sell:
            guard let sale = salePreview else {
                return Map3DToolDraft(text: language.text("Tap one of your buildings to sell it.", "請點選要出售的建物。"))
            }
            return Map3DToolDraft(
                text: [sale.building.kind.title(in: language), saleGainText].compactMap(\.self).joined(separator: "\n"), isBegun: true,
                price: sale.quote.price, canConfirm: true, confirmTitle: language.text("Sell", "出售")
            )
        case .expandMap:
            return landDraft
        case .track, .station, .city, .remove, .train, nil:
            return nil
        }
    }

    /// Buying land: the tile chosen, or how to choose one.
    private var landDraft: Map3DToolDraft {
        guard let quote = chosenMapTileQuote else {
            return Map3DToolDraft(text: world.mapTilesForSale().isEmpty
                ? language.text("You own the whole map.", "整張地圖都是你的了。")
                : language.text("Tap a tile next to your land to see its price.", "點選和你的土地相鄰的一塊，看看價格。"))
        }
        let shortfall = quote.isUnlocked && !world.economy.canAfford(quote.price)
            ? GameError.insufficientFunds(required: quote.price, available: world.economy.balance).playerMessage(in: language) : nil
        return Map3DToolDraft(
            text: shortfall ?? chosenMapTileCaption ?? mapExpansionText ?? "", isProblem: !canBuyChosenMapTile, isBegun: true,
            price: quote.price, canConfirm: canBuyChosenMapTile, confirmTitle: language.text("Buy tile", "購買地塊")
        )
    }

    /// The transit tool's, for what it draws (``busMode``).
    private var transitDraft: Map3DToolDraft {
        // Decision 428: a game without roads turns them on in the options.
        if busMode != .ferries, let offer = roadsOffer { return Map3DToolDraft(text: offer.text(in: language)) }
        switch busMode {
        case .routes:
            let route = busPreview
            // The first two lines say how long it is and how often it runs;
            // the options list the rest.
            let lines = route.map { $0.lines(for: busDraft, in: language).prefix(2).joined(separator: "\n") } ?? ""
            return Map3DToolDraft(
                text: route?.problem ?? (lines.isEmpty ? busHintText : lines), isProblem: route?.problem != nil, isBegun: busDraft.isBegun,
                canStepBack: !busDraft.stops.isEmpty, price: route?.price, canConfirm: route?.canOpen ?? false,
                confirmTitle: busDraft.route == nil ? language.text("Open Bus Route", "開公車路線") : language.text("Save Bus Route", "儲存公車路線")
            )
        case .ferries:
            let ferry = ferryPreview
            return Map3DToolDraft(
                text: ferryDraftText(), isProblem: ferry?.problem != nil, isBegun: !ferryDraft.isEmpty, canStepBack: !ferryDraft.isEmpty,
                price: ferry?.price, canConfirm: ferry.map { $0.problem == nil } ?? false,
                confirmTitle: language.text("Open Ferry Route", "開渡輪航線")
            )
        case .roads:
            if let removal = roadRemoval {
                let cells = language.text("\(removal.cells.count) cells of your road", "自己鋪的路 \(removal.cells.count) 格")
                return Map3DToolDraft(
                    text: removal.problem ?? cells, isProblem: removal.problem != nil, isBegun: true,
                    canConfirm: removal.canRemove, confirmTitle: language.text("Take Up Road", "拆掉這段路"), isRemoval: true
                )
            }
            let road = roadPreview
            return Map3DToolDraft(
                text: road?.problem ?? road?.line(in: language) ?? drawingText(or: language.text(
                    "Choose Draw to lay a road. Tap one of your roads to take it up.",
                    "切到「畫」就能鋪路。點自己鋪的路可以拆掉。"
                )),
                isProblem: road?.problem != nil, isBegun: !roadDraft.isEmpty, canStepBack: !roadDraft.isEmpty,
                price: road?.price, canConfirm: road?.canBuild ?? false, confirmTitle: language.text("Build Road", "鋪路")
            )
        }
    }

    /// The zoning tool's: how many cells the drag has, or what a finger
    /// does, and what the city is short of (decision 139).
    private var zoningText: String {
        if let cells = zoneDrag?.count {
            return cells == 1 ? language.text("1 cell", "1 格") : language.text("\(cells) cells", "\(cells) 格")
        }
        let how = drawingText(or: language.text(
            "Tap a cell to zone it, or choose Draw to zone many at once.", "點一格劃設；切到「畫」可以一次劃一大片。"
        ))
        return [how, cityDemandText].compactMap(\.self).joined(separator: "\n")
    }

    /// What one finger does while it draws, or `moving` while it moves the
    /// map.
    private func drawingText(or moving: String) -> String {
        map3DFingerDraws ? language.text("Drag one finger to draw. Use two to zoom and turn the map.", "單指拖曳就能畫，雙指縮放與旋轉地圖。") : moving
    }

    /// What the bus tool waits for: a station or a road, then its stops.
    public var busHintText: String {
        if busDraft.city {
            return language.text(
                "Tap roads for its other stops, in the order the bus calls. Tap a stop again to take it away.",
                "照公車停靠的順序點路面放其他站牌。再點一次站牌就拿掉。"
            )
        }
        guard let id = busDraft.station, let station = world.station(id: id) else {
            return language.text(
                "Tap a station for a bus that brings riders to your trains, or a road to start a city bus route between stops.",
                "點車站開公車把人載來坐車，或點路面開一條在站牌之間跑的市區公車。"
            )
        }
        return language.text(
            "Tap roads for its stops, out from \(station.name). Tap a stop again to take it away.",
            "從\(station.name)往外，點路面放站牌。再點一次站牌就拿掉。"
        )
    }

    /// How a road is laid and taken up.
    public var roadHintText: String {
        language.text(
            "Drag across the map to lay a road where buses can run. Tap one of your roads to take it up.",
            "在地圖上拖過要鋪路的地方，公車就能走。點自己鋪的路可以拆掉。"
        )
    }

    /// The bar's ✓: builds what the tool has picked, as the 2D map's does.
    public func confirmMap3DTool() {
        switch map3DQuickBuildTool {
        case .passingLoop: addPassingLoop()
        case .depot: addDepotYard()
        case .cableway: buildCableway()
        case .bus:
            switch busMode {
            case .routes: confirmBusRoute()
            case .roads: confirmRoad()
            case .ferries: _ = buildFerryRoute()
            }
        case .sell: confirmSale()
        case .expandMap: buyChosenMapTile()
        case .track, .station, .city, .remove, .train, .zoning, nil: break
        }
    }

    /// The bar's ✕: lets go of what the tool has picked, the tool kept.
    public func cancelMap3DTool() {
        switch map3DQuickBuildTool {
        case .passingLoop, .depot, .cableway: clearNetworkDraft()
        case .bus:
            clearBusDraft()
            clearRoadDraft()
        case .sell: clearSaleCandidate()
        case .expandMap: clearChosenMapTile()
        case .track, .station, .city, .remove, .train, .zoning, nil: break
        }
    }

    /// The bar's ↶: takes back what was picked last.
    public func stepBackMap3DTool() {
        switch map3DQuickBuildTool {
        case .cableway: undoCablewayStop()
        case .bus:
            switch busMode {
            case .routes: removeLastBusStop()
            case .roads: removeLastRoadCell()
            case .ferries: undoFerryPier()
            }
        case .passingLoop, .depot, .track, .station, .city, .remove, .train, .zoning, .sell, .expandMap, nil: break
        }
    }

    /// Where a tap on the 3D map aims with the tool chosen (decision 1859).
    public var map3DToolAim: Map3DToolAim {
        guard tool == .network, networkMode != .cableway else { return .ground }
        return .track
    }

    /// The place a tap at `point` on the 3D map gives the tool. The bus
    /// tool's first tap picks a station: anywhere along the platforms drawn
    /// here is the station, as it is with no tool out.
    public func map3DToolPlace(at point: PlanPoint, reach: Int64) -> PlanPoint {
        guard tool == .bus, busMode == .routes, !busDraft.isBegun,
              let station = stationOnMap3D(at: point, reach: reach).flatMap({ world.station(id: $0) }) else { return point }
        return station.location
    }
}

/// Decision 1859: what a finger on the 3D map is taken to point at: the
/// track drawn under it, which stands higher than the ground behind it, or
/// the ground itself, past any track beside it.
public enum Map3DToolAim: Hashable, Sendable {
    case track
    case ground
}
