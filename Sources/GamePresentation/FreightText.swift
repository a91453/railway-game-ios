import GameCore

// What the station panel, the line panel and the economy panel show of
// freight (ARCHITECTURE decision 155), and the session's commands for it,
// in English or Traditional Chinese (see ``DisplayLanguage``). All of it is
// read from the world; nothing here is kept.

extension GameWorld {
    /// Whether this game has freight, so that its controls are shown.
    public var hasFreight: Bool {
        freight != nil
    }

    /// What a freight yard at `station` holds and makes, for the station
    /// panel, or `nil` while it has none or freight is off.
    public func freightYardText(at station: StationID, in language: DisplayLanguage) -> String? {
        guard let yard = freightFacility(at: station) else { return nil }
        let supply = freightSupply(at: station)
        let waiting = language.text(
            "\(yard.stock) t waiting (up to \(Freight.stockLimit) t)",
            "待運 \(yard.stock) 噸（最多 \(Freight.stockLimit) 噸）"
        )
        let makes = supply > 0
            ? language.text("The industry round it makes about \(supply) t a day.", "周圍的工業每天約產出 \(supply) 噸。")
            : language.text(
                "No industry within \(Freight.catchmentRadius / WorldCoordinate.unitsPerMetre) m makes cargo for it.",
                "周圍 \(Freight.catchmentRadius / WorldCoordinate.unitsPerMetre) 公尺內沒有工業供貨。"
            )
        var result = waiting + "\n" + makes
        // Decision 1351: surface fill-up / next-delivery ETA once cargo waits
        // or a scheduled freight line serves this yard (leaving empty
        // unserved yards' two-line copy unchanged).
        if let forecast = freightYardForecast(at: station),
           yard.stock > 0 || forecast.nextDeliveryMinutes != nil
        {
            result += "\n" + forecast.summaryText(in: language)
        }
        return result
    }

    /// What station `station` holds of building materials and gets a day
    /// without a train (decision 156), for the station panel; `nil` while
    /// building materials are off.
    public func materialsText(at station: StationID, in language: DisplayLanguage) -> String? {
        guard freight?.buildingMaterials == true else { return nil }
        let stock = materialsStock(at: station), daily = materialsSuppliedPerDay(at: station)
        let held = language.text(
            "Building materials: \(stock) t (up to \(Freight.materialsLimit) t); \(daily) t a day arrive by road.",
            "建材置場：\(stock) 噸（最多 \(Freight.materialsLimit) 噸）；每天由公路運來 \(daily) 噸。"
        )
        // Decision 158: and whether the town ran short last night.
        if isShortOfMaterials(station) {
            return held + "\n" + language.text(
                "Short last night: the town grew at a quarter. A raise takes 31 to 169 t, a new block 16 t.",
                "昨晚缺建材：城市只長了四分之一。升級一棟要 31 到 169 噸，新的一格 16 噸。"
            ) + "\n" + materialsNextStep(at: station, in: language)
        }
        // Decision 1090: ample materials speed up growth round this station;
        // decision 1105: only those that came by train count.
        let bonus = materialsGrowthBonusPercent(at: station)
        if bonus > 0 {
            return held + "\n" + language.text(
                "Ample materials (\(Freight.ampleMaterialsThreshold) t+ by train): the town round this station grows \(bonus)% faster.",
                "建材充足（火車運來達 \(Freight.ampleMaterialsThreshold) 噸）：這站周邊城市成長加快 \(bonus)%。"
            )
        }
        // Decision 1105: how far a station with a yard is from it.
        if freightFacility(at: station) != nil {
            let more = Freight.ampleMaterialsThreshold - materialsByTrain(at: station)
            return held + "\n" + language.text(
                "Bring \(more) t more by train and the town round this station grows \(Freight.ampleGrowthBonusPercent)% faster.",
                "火車再運來 \(more) 噸建材，這站周邊城市成長加快 \(Freight.ampleGrowthBonusPercent)%。"
            )
        }
        return held
    }

    /// Decision 1151: what the yard of an outside connection sells, for the
    /// station panel: the price a ton, and how much more the outside buys
    /// today; `nil` at any other station.
    public func freightExportText(at station: StationID, in language: DisplayLanguage) -> String? {
        guard sellsCargoOutside(at: station) else { return nil }
        let price = Freight.exportPricePerTon.wholeText, left = exportTonsLeftToday, limit = Freight.exportTonsPerDay
        let sells = language.text(
            "Cargo that trains bring here is sold outside: \(price) a ton on top of its fare. Cargo from another outside connection is not bought.",
            "火車運到這站的貨會賣到外地：運費之外，每噸再收 \(price)。從別的外地連絡站運來的不收。"
        )
        let today = left > 0
            ? language.text(
                "The outside buys \(left) t more today (\(limit) t a day from the whole company).",
                "外地今天還收 \(left) 噸（全公司每天 \(limit) 噸）。"
            )
            : language.text(
                "The outside has bought its \(limit) t for today; more earns only its fare until midnight.",
                "外地今天的 \(limit) 噸收滿了；午夜前再運來的只算運費。"
            )
        return sells + "\n" + today
    }

    /// Decision 1151: why station `station` pays storage rent, for the
    /// station panel, or `nil` while it pays none: how much a day, for
    /// what, and what to do about materials nobody is using.
    public func storageRentText(at station: StationID, in language: DisplayLanguage) -> String? {
        let rent = storageRentPerDay(at: station)
        guard rent > .zero else { return nil }
        let held = materialsByTrain(at: station), free = Freight.storageFreeTons
        let why = language.text(
            "Storage rent \(rent.wholeText) a day: trains have brought \(held) t of building materials that lie here, and each ton beyond \(free) t pays rent.",
            "倉租每天 \(rent.wholeText)：火車運來的建材還有 \(held) 噸放在這裡，超過 \(free) 噸的部分要付倉租。"
        )
        let fix = outsideConnections
            ? language.text(
                "The town is not using them as fast as they come: send fewer here, or send them to an outside connection's yard to sell.",
                "這裡的城市用得沒有運得快：少送一點來，或改送到外地連絡站的貨運場賣掉。"
            )
            : language.text(
                "The town is not using them as fast as they come: send fewer here.",
                "這裡的城市用得沒有運得快：少送一點來。"
            )
        return why + "\n" + fix
    }

    /// Decision 519: the next thing the player does to bring station
    /// `station` building materials by train, read from what is built: its
    /// yard, a yard sending materials, a freight line calling at both.
    func materialsNextStep(at station: StationID, in language: DisplayLanguage) -> String {
        let name = self.station(id: station)?.name ?? ""
        guard freightFacility(at: station) != nil else {
            return language.text(
                "Next: build a freight yard here (the button below); trains let materials off only at a yard.",
                "下一步：在這站蓋一座貨運場（下方的按鈕）；列車只在貨運場卸建材。"
            )
        }
        let senders = (freight?.facilities ?? []).filter { $0.product == .materials && $0.station != station }.map(\.station)
        guard !senders.isEmpty else {
            return language.text(
                "Next: have another station's freight yard send building materials (in its Freight section).",
                "下一步：讓另一站的貨運場改出建材（在那站的「貨運」）。"
            )
        }
        let carried = lines.contains { line in
            line.isFreight && line.stops.contains(station) && line.stops.contains { senders.contains($0) }
        }
        guard carried else {
            return language.text(
                "Next: in Lines, make a line calling here and at a yard sending materials a freight line. A freight track of your own needs a platform of \(name): tap it with the network tool's Station mode and choose \(name).",
                "下一步：到「路線」把停靠這站和出建材那站的路線設成貨運路線。自己拉的貨運軌道要有「\(name)」的月台：用路網工具的「車站」點那條軌道，車站選「\(name)」。"
            )
        }
        return language.text(
            "A freight line already brings materials here; more trains on it bring more.",
            "已有貨運路線送建材來這站；加開列車就送得更多。"
        )
    }

    /// Whether this game has building materials, so a yard can send them.
    public var hasBuildingMaterials: Bool {
        freight?.buildingMaterials == true
    }

    /// Whether station `id`'s yard may send express cargo (decision 2257):
    /// in a world with the deeper economy, a yard that sends goods.
    public func offersFreightExpress(at id: StationID) -> Bool {
        economyDepth && freightFacility(at: id)?.product == .goods
    }

    /// What express cargo does, under its switch.
    public static func freightExpressHelp(in language: DisplayLanguage) -> String {
        language.text(
            "The yard makes \(ExpressCargo.supplyPercent)% as much, but each ton pays up to \(ExpressCargo.priceFactor) times the usual when it arrives soon. A late one never pays less than ordinary goods. Turned on, \(ExpressCargo.supplyPercent)% of what is waiting stays.",
            "產量只有平常的 \(ExpressCargo.supplyPercent)%，但越快送達運費越高，每噸最多 \(ExpressCargo.priceFactor) 倍；再慢也不會低於一般貨物。打開時，待運的貨只留下 \(ExpressCargo.supplyPercent)%。"
        )
    }

    /// What building a yard costs now (decision 2257: by the world's rules).
    public var freightYardPrice: Money {
        ruleModifiers.constructionCost(Freight.facilityCost)
    }

    /// What building a yard costs and does, for the button's footer.
    public func freightYardHelp(in language: DisplayLanguage) -> String {
        let help = language.text(
            "A freight yard takes the cargo the industrial land within \(Freight.catchmentRadius / WorldCoordinate.unitsPerMetre) m makes, and holds it until a train of a freight line loads it. Trains let their cargo off at the next yard and are paid by the ton and the kilometre.",
            "貨運場收下周圍 \(Freight.catchmentRadius / WorldCoordinate.unitsPerMetre) 公尺內工業區產出的貨物，存放到貨運路線的列車來裝。列車在下一個貨運場卸貨，依噸數與公里數計運費。"
        )
        // Decision 1151: and where it sells besides.
        guard outsideConnections, accounts.mode == .management else { return help }
        return help + " " + language.text(
            "Cargo let off at the yard of an outside connection is also sold outside, up to \(Freight.exportTonsPerDay) t a day.",
            "在外地連絡站的貨運場卸下的貨還會賣到外地，每天最多 \(Freight.exportTonsPerDay) 噸。"
        )
    }

    /// The freight line's cargo, for the line panel: the tons its trains
    /// carry now, or `nil` for a line that carries passengers.
    public func freightLineText(_ id: LineID, in language: DisplayLanguage) -> String? {
        guard let line = line(id: id), line.isFreight else { return nil }
        let trains = line.assignedTrains
        let tons = trains.reduce(Int64(0)) { $0 + cargoOnBoard(of: $1) }
        let capacity = trains.reduce(Int64(0)) { $0 + Self.freightCapacity(cars: train(id: $1)?.cars ?? 0) }
        var text = language.text(
            "Carrying \(tons) t of \(capacity) t on \(trains.count) train\(trains.count == 1 ? "" : "s").",
            "\(trains.count) 列列車載運中：\(tons) 噸／\(capacity) 噸。"
        )
        // Decision 1151: what it sells outside, and the rent its stations'
        // stored materials pay.
        if line.stops.contains(where: { sellsCargoOutside(at: $0) }) {
            text += "\n" + language.text(
                "It calls at an outside connection's yard: cargo let off there also sells for \(Freight.exportPricePerTon.wholeText) a ton; the outside buys \(exportTonsLeftToday) t more today.",
                "這條線停靠外地連絡站的貨運場：在那裡卸下的貨每噸再賣 \(Freight.exportPricePerTon.wholeText)；外地今天還收 \(exportTonsLeftToday) 噸。"
            )
        }
        let rent = Set(line.stops).reduce(Money.zero) { $0 + storageRentPerDay(at: $1) }
        if rent > .zero {
            text += "\n" + language.text(
                "Its stations pay \(rent.wholeText) a day in storage rent for building materials nobody is using.",
                "沿線車站放著沒用的建材，每天付倉租 \(rent.wholeText)。"
            )
        }
        // Decision 1351: show concise next-delivery / yard fill-up ETA once
        // the freight line has scheduled service between freight yards.
        if let forecast = freightLineForecast(id), forecast.nextDeliveryMinutes != nil {
            text += "\n" + forecast.summaryText(in: language)
        }
        return text
    }

    /// What making a line a freight line means, for the toggle's footer.
    public func freightLineHelp(in language: DisplayLanguage) -> String {
        language.text(
            "Nobody rides a freight line: its trains, \(Freight.tonsPerCar) t a car, load and unload at the stations with a freight yard. Take its trains off first to change it.",
            "貨運路線不載客：列車（每節車廂 \(Freight.tonsPerCar) 噸）只在有貨運場的車站裝卸貨。要改變類型，先把列車從路線上拿下來。"
        )
    }

    /// The text under line `id`'s freight toggle: a freight line's cargo,
    /// or what a freight line is; and, while the line has trains (so the
    /// toggle is greyed out), that they come off first.
    public func freightLineFooter(_ id: LineID, in language: DisplayLanguage) -> String {
        guard let cargo = freightLineText(id, in: language) else { return freightLineHelp(in: language) }
        guard line(id: id)?.assignedTrains.isEmpty == false else { return cargo }
        return cargo + "\n" + language.text(
            "Take this line's trains off first to change it back to passengers.",
            "要改回客運，先把這條線的列車拿下來。"
        )
    }

    /// What the line panel says in place of the freight toggle before the
    /// first freight yard, or `nil` once there is one or freight is off.
    public func freightYardFirstText(in language: DisplayLanguage) -> String? {
        guard freight?.facilities.isEmpty == true else { return nil }
        return language.text(
            "To make a line carry freight, build a freight yard at one of its stations first.",
            "先在車站蓋貨運場，才能把路線改成貨運。"
        )
    }

    /// The freight totals for the economy panel, or `nil` while there is
    /// nothing to say.
    public func freightTotalsText(in language: DisplayLanguage) -> String? {
        guard let state = freight, !state.facilities.isEmpty || state.produced > 0 else { return nil }
        let totals = language.text(
            "Freight: \(state.produced) t made, \(state.delivered) t delivered, \(state.waiting) t waiting, \(state.onBoard) t on board, \(state.spilled + state.lost) t spilled or lost.",
            "貨運：累計產出 \(state.produced) 噸、送達 \(state.delivered) 噸；待運 \(state.waiting) 噸、車上 \(state.onBoard) 噸；溢出或損失 \(state.spilled + state.lost) 噸。"
        )
        // Decision 1151: of what was delivered, the tons sold outside.
        guard state.exported > 0 else { return totals }
        return totals + " " + language.text(
            "Sold outside: \(state.exported) t (\(state.exportedToday) t today).",
            "賣到外地：累計 \(state.exported) 噸（今天 \(state.exportedToday) 噸）。"
        )
    }
}

extension GameSession {
    /// Builds a freight yard at the selected station (decision 155).
    public func buildFreightYardAtSelectedStation() {
        guard let station = selectedStation else {
            message = StatusMessage(kind: .failure, text: language.text("Select a station on the map first.", "請先在地圖上選擇車站。"))
            return
        }
        let price = world.freightYardPrice
        let built = perform(.buildFreightYard(station.id)) { _, _, _ in
            language.text(
                "\(station.name) has a freight yard for \(price.moneyText).",
                "\(station.name) 蓋了貨運場，花費 \(price.moneyText)。"
            )
        }
        if built != nil {
            playSound?(.heavyWorks)
        }
    }

    /// Takes the selected station's freight yard away, and the cargo
    /// waiting in it (decision 155).
    public func removeFreightYardAtSelectedStation() {
        guard let station = selectedStation else {
            message = StatusMessage(kind: .failure, text: language.text("Select a station on the map first.", "請先在地圖上選擇車站。"))
            return
        }
        let removed = perform(.removeFreightYard(station.id)) { _, _, _ in
            language.text("\(station.name)'s freight yard is gone.", "\(station.name) 的貨運場已拆除。")
        }
        if removed != nil {
            playSound?(.demolished)
        }
    }

    /// Sets what the selected station's freight yard sends (decision 156).
    public func setFreightProductAtSelectedStation(_ kind: CargoKind) {
        guard let station = selectedStation, world.freightFacility(at: station.id)?.product != kind else { return }
        perform(.setFreightProduct(station.id, kind)) { _, _, _ in
            language.text(
                "\(station.name)'s yard sends \(kind.title(in: language).lowercased()).",
                "\(station.name) 的貨運場改出\(kind.title(in: .traditionalChinese))。"
            )
        }
    }

    /// Sets whether the selected station's freight yard sends express cargo
    /// (decision 2257).
    public func setFreightExpressAtSelectedStation(_ isExpress: Bool) {
        guard let station = selectedStation, world.offersFreightExpress(at: station.id), world.sendsExpress(at: station.id) != isExpress else { return }
        perform(.setFreightExpress(station.id, isExpress)) { _, _, _ in
            isExpress
                ? language.text("\(station.name)'s yard sends express cargo.", "\(station.name) 的貨運場改送快遞。")
                : language.text("\(station.name)'s yard sends ordinary goods again.", "\(station.name) 的貨運場改回一般貨物。")
        }
    }

    /// Makes the selected line a freight line, or a passenger line again
    /// (decision 155).
    public func setSelectedLineFreight(_ isFreight: Bool) {
        guard let line = requireSelectedLine(), line.isFreight != isFreight else { return }
        perform(.setLineFreight(line.id, isFreight)) { _, _, _ in
            isFreight
                ? language.text("\(line.name) now carries freight.", "\(line.name) 改為貨運路線。")
                : language.text("\(line.name) carries passengers again.", "\(line.name) 改回客運路線。")
        }
    }
}

extension CargoKind {
    /// Goods or building materials.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .goods: language.text("Goods", "一般貨物")
        case .materials: language.text("Building materials", "建材")
        }
    }
}
