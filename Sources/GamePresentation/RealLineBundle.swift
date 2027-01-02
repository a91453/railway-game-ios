import GameCore

// Decision 862 (the owner, 2026-11-18): the real lines for sale that share
// a station are sold together, in one purchase. Bought one at a time, the
// one bought later was laid round whatever the first had left at the
// station they share, in whichever order the player happened to buy them:
// platforms on two levels (decisions 809, 848, 863), runs not sent and
// trains locked at the shared platforms (the checkup's worlds of decision
// 844). Sold together, a map's lines that meet are always laid in one
// order, the one the nightly checkup plays.
//
// Which lines go together is worked out from the lines' own stops, not
// from a list: two lines of one railway system with a stop of the same
// name, or joined by a third (``RealLineBundle/groups(of:)``, the rule
// `TimetableCheckupAllBoughtTests` grouped its worlds by). On the maps the
// game has: the two Danhai light rails, the Liujia and Neiwan lines,
// Hong Kong's three lines to the airport, Rovaniemi's two and Fukuoka's
// three. They are laid in the order the game lists them
// (``RealBranchLine/urbanLines``, ``RealBranchLine/overseasLines``), each
// on the world with those before it bought, exactly as buying them one
// after another in that order laid them.
//
// A save that already holds one line of a group is sold the rest of it
// together; nothing it has is changed.
//
// Neither reference sells lines (decision 315's reference table): native.

/// The real lines for sale that are bought together (decision 862): one
/// line that shares no station with another, or every line of a group that
/// does, in the order they are laid.
public struct RealLineBundle: Hashable, Sendable {
    /// Its lines, in the order they are laid; never empty.
    public let lines: [RealBranchLine]

    public init(_ lines: [RealBranchLine]) {
        precondition(!lines.isEmpty, "A bundle of real lines has a line.")
        self.lines = lines
    }

    /// Its lines' ids, joined: `hkmtr:AEL+hkmtr:TCL+hkmtr:DRL`.
    public var id: String { lines.map(\.id).joined(separator: "+") }

    /// The line laid first, which names the bundle.
    public var first: RealBranchLine { lines[0] }

    /// Whether it is one line, sold as before decision 862.
    public var isSingle: Bool { lines.count == 1 }

    /// The line's name, or "Airport Express and 2 more".
    public func title(in language: DisplayLanguage) -> String {
        let name = first.name(in: language)
        guard !isSingle else { return name }
        return language.text("\(name) and \(lines.count - 1) more", "\(name)等 \(lines.count) 條路線")
    }

    /// Its lines' names in a row.
    public func names(in language: DisplayLanguage) -> String {
        lines.map { $0.name(in: language) }.joined(separator: language.text(", ", "、"))
    }

    /// What the list and the card say of lines sold together; `nil` for
    /// one line.
    public func togetherText(in language: DisplayLanguage) -> String? {
        guard !isSingle else { return nil }
        return language.text(
            "These lines share stations and are bought together: \(names(in: language)).",
            "這幾條線共用車站，一起收購：\(names(in: language))。"
        )
    }

    /// Decision 1351: concise shared-corridor note for Hong Kong's Airport
    /// Express (`hkmtr:AEL`), stating honestly how it behaves under realistic
    /// signalling versus simple rules; `nil` for bundles without it.
    public func corridorNoteText(blockSections: Bool, in language: DisplayLanguage) -> String? {
        guard lines.contains(where: { $0.id == SharedCorridorSpec.airportExpressOnTungChung.line }) else {
            return nil
        }
        return RealBranchLine.airportExpressCorridorNoteText(blockSections: blockSections, in: language)
    }

    /// Decision 1403: the one-line reminder the list of lines for sale
    /// shows under a bundle holding Hong Kong's Airport Express
    /// (`hkmtr:AEL`), whichever rules are set: under simple rules it keeps
    /// to its own track, under realistic signalling it shares the Tung
    /// Chung Line's west of Tsing Yi (decision 1289). The card says which
    /// applies now (``corridorNoteText(blockSections:in:)``). `nil` for
    /// bundles without it.
    public func sharedTrackNote(in language: DisplayLanguage) -> String? {
        guard lines.contains(where: { $0.id == SharedCorridorSpec.airportExpressOnTungChung.line }) else {
            return nil
        }
        return language.text(
            "Shares tracks with the Tung Chung Line west of Tsing Yi under signalling rules",
            "號誌規則下青衣以西與東涌綫共軌"
        )
    }

    /// Decision 1058 (BUNDLE-SHARED-TRACK, the owner on 2026-11-29: 「福岡
    /// 三條其實沒共線 應該能拆開買 有共線的在一起買」): the lines that only
    /// meet another of their system at an interchange, on track and
    /// platforms of their own, so sold by themselves: the Nanakuma Line,
    /// whose Hakata is its own end beside the Kuko Line's, and the
    /// Disneyland Resort Line, in its own lane at Sunny Bay (decision
    /// 753). The lines whose trains run on another's track, or on from
    /// its end, stay together (the Danhai light rails, the Kumamoto
    /// trams, Liujia and Neiwan, the Kyushu Shinkansen and its line
    /// south, Rovaniemi's two, the Kuko and Hakozaki Lines, the Airport
    /// Express and the Tung Chung Line). Each was bought before and
    /// after the lines it meets and played a whole day both ways before
    /// it was put here (`TimetableCheckupAllBoughtTests`).
    /// Decision 1093: and the Yilan Line (`tra:宜蘭線`), which meets the
    /// Pingxi Line at Sandiaoling and the Shenao Line at Ruifang on
    /// separate tracks and platforms, so each of the three stays
    /// buyable on its own.
    /// Decision 1147: and the Hohi Line (`jrkyushu:HH`), which meets the
    /// Nippo Line at Oita on platforms of its own, so it stays buyable on
    /// its own as before.
    /// Decision 1300: and the Osaka Loop Line (`jrwest:O`), which meets
    /// the JR Kyoto and Kobe Lines (`jrwest:A`) at Osaka on platforms of
    /// its own, so each stays buyable on its own.
    /// Decision 1360: and the North-Link Line (`tra:北迴線`), which meets
    /// the Yilan Line at Su'aoxin, its end, on platforms of its own beside
    /// the Yilan Line's, so each is bought on its own, in either order.
    /// Decision 1363: and the Taitung Line (`tra:臺東線`), which meets the
    /// North-Link Line at Hualien, the end of both, on platforms of its own
    /// beside the North-Link Line's, so each is bought on its own, in
    /// either order.
    /// Decision 1617: and the Kaohsiung Metro Orange Line (`krtc:KO`),
    /// which meets the Circular Light Rail only at Hamasen, its end: its
    /// own platforms underground below the light rail's street stop, no
    /// track between them, so each is bought on its own, in either order.
    /// Decision 1601: and the South-Link Line (`tra:南迴線`), which meets
    /// the Taitung Line at Taitung, the end of both, on platforms of its
    /// own beside the Taitung Line's, so each is bought on its own, in
    /// either order.
    /// Decision 1640: neither the Red Line nor the Circular Line runs
    /// through onto the lines it meets.
    static let interchangeOnly: Set<String> = [
        "fksubway:N", "hkmtr:DRL", RealBranchLine.yilanLine, "jrkyushu:HH", "jrwest:O", RealBranchLine.northLinkLine, RealBranchLine.taitungLine,
        "krtc:KO", "krtc:KR", "trtc:Y", RealBranchLine.southLinkLine, RealBranchLine.pingtungLine,
    ]

    /// Decision 1301: lines of two different railway operators that run
    /// through a shared junction station and are sold together as one bundle:
    /// Kansai's Sanyo Shinkansen (`sanyoshinkansen:SYK`, JR West) and Tokaido
    /// Shinkansen (`tokaidoshinkansen:TK`, JR Central), meeting at Shin-Osaka.
    static let crossSystemGroup: [String: String] = [
        "sanyoshinkansen:SYK": "kansaiShinkansen",
        "tokaidoshinkansen:TK": "kansaiShinkansen",
        "jrwest:R": "kansaiHanwaAirport",
        "jrwest:S": "kansaiHanwaAirport",
        "jrwest:HRK": "kansaiHanwaAirport",
        "hanshin:HS": "hanshinKintetsu",
        "hanshin:HSN": "hanshinKintetsu",
        "kintetsu:A": "hanshinKintetsu",
    ]

    /// What ``groups(of:)`` takes as the system of the line `id` of
    /// `system`: its cross-system through group where declared (decision
    /// 1301), its own id for a line of ``interchangeOnly`` (which so goes
    /// with no other), otherwise `system`.
    static func groupingSystem(of id: String, system: String) -> String {
        if let group = crossSystemGroup[id] { return group }
        return interchangeOnly.contains(id) ? id : system
    }

    /// Which of `lines` go together: the index of each line's group, the
    /// groups numbered as their first line comes. Two lines are in one
    /// group when they are of the same railway system and a stop of one
    /// has the name of a stop of the other, or a third line joins them.
    static func groups(of lines: [(system: String, stops: [String])]) -> [Int] {
        var parent = Array(lines.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index { index = parent[index] }
            return index
        }
        for a in lines.indices {
            let stops = Set(lines[a].stops)
            for b in lines.indices.dropFirst(a + 1) where lines[a].system == lines[b].system && !stops.isDisjoint(with: lines[b].stops) {
                // The earlier line stays the group's root.
                let (low, high) = (min(root(a), root(b)), max(root(a), root(b)))
                parent[high] = low
            }
        }
        return lines.indices.map(root)
    }
}

/// The offer of a bundle (decision 862): each of its lines laid out and
/// priced on the world with those before it bought, or why the bundle
/// cannot be bought here.
public struct RealLineBundleOffer: Sendable {
    public let bundle: RealLineBundle
    /// Its lines' offers in the order they are laid, each line as it is
    /// sold once those before it are bought (a line sharing its first
    /// stations with one of them, from where they part: decision 400).
    /// Where a line cannot be bought, its offer is the last and holds the
    /// reason.
    public let offers: [RealLineOffer]

    /// Every line's purchase, in the order they are built; `nil` where one
    /// cannot be bought.
    public var acquisitions: [RealLineAcquisition]? {
        let laid = offers.compactMap(\.acquisition)
        return laid.count == bundle.lines.count ? laid : nil
    }

    /// What the whole bundle costs; `nil` where a line cannot be bought.
    public var price: RealLineAcquisitionPrice? {
        let prices = offers.compactMap(\.price)
        guard prices.count == bundle.lines.count else { return nil }
        return RealLineAcquisitionPrice(
            land: prices.reduce(.zero) { $0 + $1.land }, building: prices.reduce(.zero) { $0 + $1.building },
            trains: prices.reduce(.zero) { $0 + $1.trains }, riders: prices.reduce(.zero) { $0 + $1.riders }
        )
    }

    /// Why it cannot be bought: the reason of the line that cannot be.
    public var problem: String? { offers.last?.problem }

    /// ``problem`` as the card says it: of lines sold together, with the
    /// name of the line that cannot be bought.
    public func problemText(in language: DisplayLanguage) -> String? {
        guard let refused = offers.last, let problem = refused.problem else { return nil }
        guard !bundle.isSingle else { return problem }
        return refused.line.name(in: language) + language.text(": ", "：") + problem
    }

    /// The card's first section: each line, what its purchase brings and,
    /// where the bundle has more than one, its own price.
    public func lineRows(in language: DisplayLanguage) -> [(name: String, summary: String, price: Money?)] {
        offers.map { offer in
            (offer.line.name(in: language), offer.summaryText(in: language), bundle.isSingle ? nil : offer.price?.total)
        }
    }

    /// The card's price rows, the bundle's as a whole, and the total last
    /// (``RealLineOffer/priceRows(in:)``).
    public func priceRows(in language: DisplayLanguage) -> [(label: String, amount: Money)] {
        if bundle.isSingle, let offer = offers.first { return offer.priceRows(in: language) }
        guard let price, let acquisitions else { return [] }
        let tiles = acquisitions.reduce(0) { $0 + ($1.tiles?.count ?? 0) }
        let trains = acquisitions.reduce(0) { $0 + $1.trainsBought }
        let land = tiles == 0 ? [] : [
            (label: language.text("\(tiles) \(tiles == 1 ? "tile" : "tiles") of land along them", "沿線的 \(tiles) 塊地"), amount: price.land),
        ]
        return land + [
            (language.text("Track, stations and platforms", "軌道、車站與月台"), price.building),
            (language.text("\(trains) trains", "\(trains) 列車"), price.trains),
            (language.text("Their regulars along the lines", "沿線的常客"), price.riders),
            (language.text("Total", "合計"), price.total),
        ]
    }

    /// Decision 993: what the card says under the price of the lines that
    /// pay a monthly fee once bought, one sentence each; `nil` for none.
    public func monthlyFeeText(in language: DisplayLanguage) -> String? {
        let texts = offers.compactMap { $0.monthlyFeeText(in: language) }
        return texts.isEmpty ? nil : texts.joined(separator: language.text(" ", ""))
    }

    /// What the card's foot says of lines sold together, above Buy: the
    /// price of them all, whose rows are further down the card than a
    /// phone on its side shows at once. `nil` for one line (its card is
    /// as it was), or where a line cannot be bought.
    public func totalText(in language: DisplayLanguage) -> String? {
        guard !bundle.isSingle, let total = price?.total else { return nil }
        return language.text("\(bundle.lines.count) lines, \(total.moneyText) in all", "\(bundle.lines.count) 條路線合計 \(total.moneyText)")
    }

    /// What the company still lacks to buy it with `balance`, or `nil`
    /// when it has enough (or there is nothing to buy).
    public func shortfallText(balance: Money, in language: DisplayLanguage) -> String? {
        guard let total = price?.total else { return nil }
        return RealLineLoanPlan.shortfallText(total: total, balance: balance, availableLoan: nil, in: language)
    }

    /// What the company still lacks to buy it with `balance`, accounting for
    /// `availableLoan` in management mode (decision 1782), or `nil` when it
    /// already has enough (or there is nothing to buy).
    public func shortfallText(balance: Money, availableLoan: Money, in language: DisplayLanguage) -> String? {
        guard let total = price?.total else { return nil }
        return RealLineLoanPlan.shortfallText(total: total, balance: balance, availableLoan: availableLoan, in: language)
    }

    /// Financing plan to borrow the shortfall and buy this bundle in `world`,
    /// or `nil` when the offer has a problem, cash already covers it, or
    /// borrowing cannot cover the shortfall (decision 1782).
    public func loanPlan(in world: GameWorld) -> RealLineLoanPlan? {
        guard acquisitions != nil, problem == nil, let total = price?.total else { return nil }
        return RealLineLoanPlan.plan(price: total, in: world)
    }

    /// Decision 1351: shared-corridor reminder for bundles containing Hong
    /// Kong's Airport Express (`hkmtr:AEL`).
    public func corridorNoteText(blockSections: Bool, in language: DisplayLanguage) -> String? {
        bundle.corridorNoteText(blockSections: blockSections, in: language)
    }
}

extension RealLineOffer {
    /// Decision 1351: shared-corridor reminder for Hong Kong's Airport Express
    /// (`hkmtr:AEL`), or `nil` for other lines.
    public func corridorNoteText(blockSections: Bool, in language: DisplayLanguage) -> String? {
        guard line.id == SharedCorridorSpec.airportExpressOnTungChung.line else { return nil }
        return RealBranchLine.airportExpressCorridorNoteText(blockSections: blockSections, in: language)
    }
}

extension RealBranchLine {
    /// Decision 1351: concise shared-track notice for Hong Kong's Airport
    /// Express. Under realistic signalling (`blockSections == true`), west of
    /// Tsing Yi shares track with the Tung Chung Line across the Tsing Ma
    /// Bridge when the Tung Chung Line is owned; under simple rules, the
    /// Airport Express stays on independent tracks.
    public static func airportExpressCorridorNoteText(blockSections: Bool, in language: DisplayLanguage) -> String {
        if blockSections {
            return language.text(
                "Under realistic signalling, if you own the Tung Chung Line, trains west of Tsing Yi share its tracks across the Tsing Ma Bridge.",
                "寫實號誌規則下，若已擁有東涌綫，青衣以西會與東涌綫共用軌道過青馬大橋。"
            )
        }
        return language.text(
            "Under simple rules, the Airport Express stays on its own tracks and does not share track with the Tung Chung Line.",
            "簡單規則下，機場快綫維持獨立軌道，不與東涌綫共軌。"
        )
    }
}

extension RealBranchLine {
    /// Decision 2565: whether `world` sells the lines of
    /// ``onSaleInBlockSectionsOnly``: with block sections, but not in a
    /// simple game where a line it bought turned them on, whose trains cost
    /// nothing like a realistic game's.
    static func sellsHighSpeedRail(_ world: GameWorld) -> Bool {
        world.blockSections && NewGameRules(of: world) == .realistic
    }

    /// The light rail or metro of ``urbanLines`` or ``overseasLines`` as
    /// it is sold in `world` (decision 400): from where it parts from the
    /// line it shares its first stations with when that is bought, the
    /// whole line otherwise; `nil` where the railways have no runs for it.
    static func onSale(
        _ rail: (system: String, network: String, english: String, chinese: String, shares: String?, tier: LineAcquisition.Tier, leavesALine: Bool),
        in world: GameWorld, railways: RealRailways
    ) -> RealBranchLine? {
        let id = "\(dataSystem(of: rail.system)):\(rail.network)"
        // THSR-SALE (decision 993): the High Speed Rail only where trains
        // run in block sections (realistic rules). Without them a train
        // sets off only when no train stands, or follows another, on its
        // way to its next stop, and the expresses' way spans several
        // stations: a whole day under simple rules left 44 of its 202
        // runs not sent, under realistic none. Decision 1029: the Sanyo
        // Shinkansen too (``onSaleInBlockSectionsOnly``).
        guard !onSaleInBlockSectionsOnly.contains(id) || sellsHighSpeedRail(world) else { return nil }
        // KS-OLD-SAVE-SOUTH (decision 1082's later note): Kumamoto to
        // Shin-Minamata only where the map does not hold the whole Kyushu
        // Shinkansen.
        if let whole = soldOnlyWhereShort[id] {
            guard let wholeRuns = railways.metroRuns[whole], !holds(wholeRuns.stops, system: rail.system, in: world, railways: railways) else { return nil }
        }
        let after = rail.shares.flatMap { isLaidAlong(sharedBy: id, system: rail.system, $0, in: world, railways: railways) ? $0 : nil }
        guard var runs = metroRuns(of: id, after: after, in: railways) else { return nil }
        // KS-OLD-SAVE-SOUTH: a line the map does not hold whole is sold as
        // far as an entry of `metro_runs.json` for it ends that the map
        // holds (`kyushushinkansen:KS to 熊本`): a game on Japan's map laid
        // before decision 1070 keeps the Kyushu Shinkansen it could buy.
        // Decision 1120: so too the Sanyo Shinkansen, which runs on from
        // the Kyushu Shinkansen's Hakata with its own whole timetable (no
        // `after` entry): `sanyoshinkansen:SY to 小倉` before Yamaguchi.
        var endsAt: String?
        let ownWholeRuns = after.map { railways.metroRuns["\(id) after \($0)"] == nil } ?? true
        if ownWholeRuns, !holds(runs.stops, system: rail.system, in: world, railways: railways) {
            let prefix = "\(id) to "
            for key in railways.metroRuns.keys.filter({ $0.hasPrefix(prefix) }).sorted() {
                guard let short = railways.metroRuns[key], holds(short.stops, system: rail.system, in: world, railways: railways) else { continue }
                runs = short
                endsAt = String(key.dropFirst(prefix.count))
                break
            }
        }
        return RealBranchLine(
            network: rail.network, english: rail.english, chinese: rail.chinese, stops: runs.stops, system: rail.system, after: after,
            tier: rail.tier, leavesALine: rail.leavesALine, ring: runs.ring, endsAt: endsAt
        )
    }

    /// KS-OLD-SAVE-SOUTH: whether `world`'s map holds every one of real
    /// stations `stops` of `system`, as the list of lines on sale asks
    /// (decision 336).
    static func holds(_ stops: [String], system: String, in world: GameWorld, railways: RealRailways) -> Bool {
        guard let frame = RealWorldFrame(world: world) else { return false }
        return stops.allSatisfy { name in
            RealLineLaying.realPoint(of: name, system: system, railways: railways, frame: frame).map { world.bounds.contains($0.plan) } ?? false
        }
    }

    /// Whether `other`, the line `id` shares its first stations with, is
    /// the company's in `world` and lies where `id` is laid after it
    /// (``after``): from where they part, for a line with runs of its own
    /// from there (the Blue Coast Line after the Green Mountain Line);
    /// along the whole stretch they share, for one laid whole beside it
    /// (decision 493, the Green Mountain Line after the Blue Coast Line).
    ///
    /// DANHAI-REBUY-PLACE: the Blue Coast Line bought after the Green
    /// Mountain Line (as the two are sold together, decision 862) starts
    /// at Binhai Shalun, and none of its track lies from Hongshulin to
    /// there. The Green Mountain Line removed and bought again was laid
    /// 30 m beside its own real way all the same, beside nothing, off its
    /// real viaduct and 10 to 17 m lower at nine stations. It is then
    /// sold whole on its real way, where the first purchase stood it.
    /// A purchase that kept no line or no real station to tell by counts
    /// as before.
    static func isLaidAlong(sharedBy id: String, system: String, _ other: String, in world: GameWorld, railways: RealRailways) -> Bool {
        guard let bought = world.acquisition(of: other) else { return false }
        guard railways.metroRuns["\(id) after \(other)"] == nil, let first = railways.metroRuns[id]?.stops.first,
              let line = bought.line.flatMap({ world.line(id: $0) }), let frame = RealWorldFrame(world: world),
              let point = RealLineLaying.realPoint(of: first, system: system, railways: railways, frame: frame) else { return true }
        return line.stops.contains { stop in
            world.station(id: stop).map { (WorldVector($0.location) - point).length <= RealLineAcquisition.junctionReach } ?? false
        }
    }

    /// This line as it is sold in `world`: itself, but a light rail or
    /// metro once more from the list (``onSale(_:in:railways:)``), so one
    /// sharing its first stations with a line `world` has bought since is
    /// sold from where they part.
    func sold(in world: GameWorld, railways: RealRailways) -> RealBranchLine {
        guard isUrban, let rail = (Self.urbanLines + Self.overseasLines).first(where: { $0.system == system && $0.network == network }) else {
            return self
        }
        return Self.onSale(rail, in: world, railways: railways) ?? self
    }
}

extension RealLineLaying {
    /// The same laying on `world`.
    func on(_ world: GameWorld) -> RealLineLaying {
        var laying = RealLineLaying(
            world: world, railways: railways, traces: traces, language: language, population: population, places: places, water: water,
            coverage: coverage, heights: heights
        )
        laying.sharesCorridors = sharesCorridors
        laying.depotsOnRealTracks = depotsOnRealTracks
        laying.gradedSystems = gradedSystems
        laying.gradesClearance = gradesClearance
        laying.terminalThroats = terminalThroats
        laying.trackProfiles = trackProfiles
        laying.lanes = lanes
        laying.trackLevels = trackLevels
        laying.waivesMonthlyFee = waivesMonthlyFee
        return laying
    }

    /// Lays out and prices `bundle` (decision 862): its lines one after
    /// another, each on a copy of the world with those before it built,
    /// as buying them one at a time in that order laid them. The first
    /// laid is the first of the bundle the company's land reaches (on a
    /// map bought tile by tile; the others' land then touches it). A line
    /// that cannot be laid ends the offer with its reason.
    func offer(for bundle: RealLineBundle) -> RealLineBundleOffer {
        guard !bundle.isSingle, let railways else {
            return RealLineBundleOffer(bundle: bundle, offers: [offer(for: bundle.first)])
        }
        let landProblem = GameSession.landProblem(in: language)
        var built = world.pricingCopy()
        // SHARED-CORRIDOR-AEL-WIRING (decision 1281): a line that runs on
        // the track of another of the bundle is laid after it, onto its
        // track (the Airport Express after the Tung Chung Line), where
        // lines are laid so (``RealLineLaying/corridorPlan``).
        let ids = Set(bundle.lines.map(\.id))
        func runsOnAnother(_ line: RealBranchLine) -> Bool {
            sharesCorridors && built.blockSections && SharedCorridorSpec.declared(of: line.id).contains { ids.contains($0.host) }
        }
        var left = bundle.lines.filter { !runsOnAnother($0) } + bundle.lines.filter(runsOnAnother)
        var offers: [RealLineOffer] = []
        while !left.isEmpty {
            let laying = on(built)
            var next: (index: Int, offer: RealLineOffer)?
            var outOfReach: RealLineOffer?
            for (index, listed) in left.enumerated() {
                let offer = laying.offer(for: listed.sold(in: built, railways: railways))
                if offer.acquisition == nil, offer.problem == landProblem {
                    outOfReach = outOfReach ?? offer
                    continue
                }
                next = (index, offer)
                break
            }
            guard let next, let acquisition = next.offer.acquisition else {
                return RealLineBundleOffer(bundle: bundle, offers: offers + [next?.offer ?? outOfReach].compactMap { $0 })
            }
            offers.append(next.offer)
            left.remove(at: next.index)
            guard !left.isEmpty else { break }
            // Its offer built it on the same world (decision 1919: taken
            // over from there where it can be).
            if let laid = next.offer.trial?.built(on: built) {
                built = laid
            } else {
                do throws(GameError) {
                    _ = try build(acquisition, in: &built)
                } catch {
                    let refused = RealLineOffer(line: next.offer.line, acquisition: nil, price: nil, problem: error.playerMessage(in: language))
                    return RealLineBundleOffer(bundle: bundle, offers: offers.dropLast() + [refused])
                }
            }
            // As a purchase of its own is followed by its stations' land
            // (decision 88) before the next line is laid out.
            GameSession.readLand(roundStationsOf: &built, population: population, places: places, water: water, coverage: coverage)
        }
        return RealLineBundleOffer(bundle: bundle, offers: offers)
    }
}

extension GameSession {
    // MARK: - Sold together

    /// The real lines for sale as they are sold (decision 862): each line
    /// with those it shares a station with, in the order the lines are
    /// listed (``buyableRealLines``).
    public var realLineBundles: [RealLineBundle] { realLineSale.bundles }

    /// The bundle `line` is sold in; `line` alone where it is not for sale.
    public func realLineBundle(of line: RealBranchLine) -> RealLineBundle {
        realLineBundles.first { $0.lines.contains { $0.id == line.id } } ?? RealLineBundle([line])
    }

    /// ``RealLineLaying/offer(for:)-(RealLineBundle)`` on the world as it
    /// is now, on the main actor.
    public func realLineBundleOffer(for bundle: RealLineBundle) -> RealLineBundleOffer {
        realLineLaying.offer(for: bundle)
    }

    /// Buys the bundle `offer` laid out (decision 862), as one command:
    /// every line's track, stations, trains and real timetable, or none of
    /// them. One line is bought as before (``acquireRealLine(_:)``). The
    /// card it opens (``lastLineAcquired``) says what was bought; a
    /// refusal says why.
    @discardableResult
    public func acquireRealLines(_ offer: RealLineBundleOffer) -> Bool {
        // Decision 1451: timed, so a stall it causes is named.
        FrameCostMeter.shared.measure(.purchase) { buyRealLines(offer) }
    }

    /// Decision 1782: borrows the exact whole-step shortfall through the
    /// existing `.borrow` command (if still short of cash) and immediately
    /// acquires `offer`. Leaves `GameCore` and `PlayerCommand` unchanged.
    @discardableResult
    public func borrowAndAcquireRealLines(_ offer: RealLineBundleOffer) -> Bool {
        guard offer.acquisitions != nil, offer.problem == nil, let total = offer.price?.total else {
            message = StatusMessage(kind: .failure, text: offer.problemText(in: language) ?? "")
            return false
        }
        if !world.economy.canAfford(total) {
            guard let plan = RealLineLoanPlan.plan(price: total, in: world) else {
                message = StatusMessage(
                    kind: .failure,
                    text: offer.shortfallText(
                        balance: world.economy.balance,
                        availableLoan: world.availableLoan,
                        in: language
                    ) ?? ""
                )
                return false
            }
            guard borrow(plan.borrowAmount) else { return false }
        }
        return acquireRealLines(offer)
    }

    private func buyRealLines(_ offer: RealLineBundleOffer) -> Bool {
        guard let acquisitions = offer.acquisitions, let first = offer.offers.first else {
            message = StatusMessage(kind: .failure, text: offer.problemText(in: language) ?? "")
            return false
        }
        guard acquisitions.count > 1 else { return buyRealLine(first) }
        let ownedBefore = Set(world.mapExpansion?.owned ?? [])
        let names = acquisitions.map(\.lineName).joined(separator: language.text(", ", "、"))
        let stations = Set(acquisitions.flatMap { $0.stops.map(\.name) }).count
        let trains = acquisitions.reduce(0) { $0 + $1.trainsBought }
        let today = RealLineAcquired.startsToday(at: world.clock.now)
        let handover = RealLineAcquired.handoverText(today: today, in: language)
        let made = RealLineTrial.$inHand.withValue(offer.offers.compactMap(\.trial)) {
            perform(.acquireRealLines(acquisitions)) { _, _, _ in
                language.text(
                    "Bought \(names): their track, \(stations) stations, \(trains) trains and their real timetables. \(handover).",
                    "已收購\(names)：軌道、\(stations) 座車站、\(trains) 列車與真實班次。\(handover)。"
                )
            }
        }
        guard let line = made?.line else { return false }
        let newTiles = (world.mapExpansion?.owned ?? []).filter { !ownedBefore.contains($0) }
        askForOverseasParts(intersecting: newTiles, extraPoints: acquisitions.flatMap { $0.stops.map(\.at) })
        var card = RealLineAcquired(acquisitions[0], line: line.id, today: today)
        card.with = acquisitions.dropFirst().compactMap { acquisition in
            world.acquisition(of: acquisition.realLine)?.line.map { RealLineAcquired(acquisition, line: $0, today: today) }
        }
        lastLineAcquired = card
        shownRealLineOffer = nil
        selectLine(line.id)
        playSound?(.lineAcquired)
        // Decision 1044: each line's opening ceremony waits for its first train.
        awaitOpening(of: [line.id] + card.with.map(\.line))
        // Decision 1072: check whether every real line on this map is now acquired.
        checkAcquireAllRealLinesCareerGoal()
        return true
    }
}
