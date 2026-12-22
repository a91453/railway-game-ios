// SPLIT-HOTSPOTS-2 (REAL-TRAINS-PER-REGION): which of the game's train
// sets Japan's real lines run (the Fukuoka City Subway, the Kyushu and
// Nishi-Kyushu Shinkansen, the Relay Kamome and the Sanyo Shinkansen;
// decision 1274: Kansai's JR Kyoto and Kobe Lines, Hankyu Kyoto Main Line
// and Midosuji Line; decision 1291: the JR Kyoto and Kobe Lines' 225; decision 1294: the Osaka Loop Line's 323), split from Map3DRealTrains.swift's ``Map3DRealTrains/formation(system:id:name:)``
// so that a pull request adding one place's trains changes only its file.

extension Map3DRealTrains {
    /// The part of ``formation(system:id:name:)`` for Japan's systems;
    /// `nil` for a system of another place.
    static func japanFormation(system: String, id: String, name: String) -> Formation? {
        switch system {
        case "fksubway":
            // Decision 893: the Airport line's newest six-car train on
            // the Airport and Hakozaki lines, and the Nanakuma line's own
            // four cars. Decision 1843: JR Kyushu's 305 series shares
            // odd-numbered Airport Line runs (through service from the
            // Chikuhi Line; it does not run onto the Hakozaki Line).
            switch id {
            case "K": return Formation(key: Map3DFukuokaAirportLine.key, cars: Map3DFukuokaAirportLine.cars, alternate: Map3DKyushu305.key)
            case "H": return Formation(key: Map3DFukuokaAirportLine.key, cars: Map3DFukuokaAirportLine.cars)
            case "N": return Formation(key: Map3DFukuokaNanakumaLine.key, cars: Map3DFukuokaNanakumaLine.cars)
            default: return Formation(key: "", cars: 3)
            }
        case "kyushushinkansen":
            // Decision 977: the Kyushu Shinkansen's N700 series 7000 and
            // 8000, eight cars (the "Mizuho" and "Sakura" through trains).
            // Decision 978: and its odd-numbered trains the 800 series'
            // six (the "Tsubame"), the line's two fleets.
            // Decision 998: the Nishi-Kyushu Shinkansen's N700S series
            // 8000, six cars (the "Kamome"); decision 998 (continued): in
            // its own livery.
            if id == "NK" { return Formation(key: Map3DN700SKamome.key, cars: Map3DN700SKamome.cars) }
            // Decision 1066 (SHINKANSEN-THROUGH): the Mizuho and Sakura
            // through trains run only the eight-car N700 7000/8000 sets
            // (the 800 series does not run onto the Sanyo Shinkansen).
            if id == "THROUGH" { return Formation(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars) }
            return Formation(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars, alternate: Map3DKyushu800.key)
        case "jrkyushu":
            // Decision 1028 (continued): the Relay Kamome's 885 series,
            // six cars, and its odd-numbered trains the 787 series' six,
            // the line's two fleets (until they had their own models, the
            // Taroko).
            // Decision 1144: the Hohi Line's ASO BOY!, four cars, the one
            // train of the line the game has (its Kyushu Odan Limited
            // Express's KiHa 185 is not yet made). Decision 1152
            // (continued): the Kyushu Odan's KiHa 185, two cars, and the
            // ASO BOY! only on its own runs (``hohiAsoboyRuns``).
            // Decision 1164: and its local trains east of Miyaji the
            // KiHa 220, one car, those from the Oita side the KiHa 200's
            // two (``hohiKiha220Runs``, ``hohiKiha200Runs``).
            // Decision 1773: the afternoon Kumamoto–Miyaji sightseeing round
            // trip (``hohiKawasemiYamasemiRuns``) runs the two-car Kawasemi
            // Yamasemi while the morning round trip (``hohiAsoboyRuns``)
            // stays the four-car ASO BOY!.
            if id == "HH" {
                let asoboy = Formation(key: Map3DKyushuAsoboy.key, cars: 4)
                let kawasemi = Formation(key: Map3DKyushuKawasemiYamasemi.key, cars: Map3DKyushuKawasemiYamasemi.cars)
                let kiha220 = Formation(key: Map3DKyushuKiha200.key220, cars: Map3DKyushuKiha200.cars220)
                let kiha200 = Formation(key: Map3DKyushuKiha200.key, cars: Map3DKyushuKiha200.cars)
                let runs = hohiAsoboyRuns.map { ($0, asoboy) } + hohiKawasemiYamasemiRuns.map { ($0, kawasemi) }
                    + hohiKiha220Runs.map { ($0, kiha220) } + hohiKiha200Runs.map { ($0, kiha200) }
                return Formation(key: Map3DKyushuKiha185.key, cars: Map3DKyushuKiha185.cars,
                                 runs: Dictionary(uniqueKeysWithValues: runs))
            }
            // Decision 1147 & decision 1793: the Nippo Line south of Oita, the
            // Nichirin and Hyuga's four-car 787 series with the four-car 783
            // series Hyper Saloon on its odd-numbered runs; north of it
            // (decision 1152) the Sonic's 885, its other runs the 883, the
            // Relay Kamome's below.
            if id == "NS" { return Formation(key: Map3DKyushu787.key, cars: 4, alternate: Map3DKyushu783.key) }
            if id == "NP" { return Formation(key: Map3DKyushu885.key, cars: 6, alternate: Map3DKyushu883.key) }
            return Formation(key: Map3DKyushu885.key, cars: Map3DKyushu885.cars, alternate: Map3DKyushu787.key)
        case "sanyoshinkansen":
            // Decision 1029: the Sanyo Shinkansen's N700S, sixteen cars.
            // Decision 1301: on Kansai's `SYK` section, background real
            // traffic also includes 8-car Kyushu N700 (Mizuho/Sakura) and
            // 500 series V-sets (Kodama) on selected runs.
            // Decision 1755: the 700 series left the Sanyo and Tokaido
            // Shinkansen's sixteen-car service (its last run 2020-03-01),
            // so no line draws it as an alternate any more; every
            // sixteen-car train is an N700S (the 700 series stays in the
            // garage and showcase). And the Hakata side's `SY` draws its
            // runs as Kansai's do, but by what each run is: the Kodama
            // the 500 series' eight, the faster run calling at Tokuyama
            // (the Mizuho/Sakura) Kyushu's eight-car N700, the other
            // faster run (the Nozomi) the N700S's sixteen.
            let kyushuN700 = Formation(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars)
            let series500 = Formation(key: Map3DShinkansen500.key, cars: Map3DShinkansen500.cars)
            var runs: [Int: Formation] = [:]
            switch id {
            case "SYK":
                for run in stride(from: 2, to: 282, by: 8) { runs[run] = kyushuN700 }
                for run in stride(from: 6, to: 282, by: 16) { runs[run] = series500 }
            case "SY":
                for run in sanyoKodamaRuns { runs[run] = series500 }
                for run in sanyoMizuhoSakuraRuns { runs[run] = kyushuN700 }
            default:
                break
            }
            return Formation(key: Map3DN700S.key, cars: 16, alternate: Map3DN700A.key, runs: runs)
        case "tokaidoshinkansen":
            // Decision 1301: the Tokaido Shinkansen runs strictly 16-car
            // sets; decision 1755 retired the 700 series; decision 1843
            // pairs the 16-car N700S with its real-world N700A partner on
            // odd-numbered runs (`TK` and `THROUGH`).
            return Formation(key: Map3DN700S.key, cars: 16, alternate: Map3DN700A.key)
        case "kumamotocity":
            // Decision 1041: the Kumamoto City Tram's low-floor trams,
            // one model a train. Decision 1843: odd-numbered runs wear the
            // classic high-floor 1200 / 1350 type alongside the low-floor
            // fleet.
            return Formation(key: Map3DKumamotoTram.key, cars: 1, alternate: Map3DKumamotoTram1200.key)
        case "nagasakitram":
            // Decision 1102 & decision 1116: the Nagasaki Electric Tramway's
            // low-floor 3000, 5000 and 6000 types. Decision 1843: every
            // fourth run (2, 6, 10, ...) draws the classic high-floor
            // 200 / 211 / 300 type alongside them.
            let type300 = Formation(key: Map3DNagasakiTram300.key, cars: 1)
            let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 300, by: 4).map { ($0, type300) })
            return Formation(key: Map3DNagasakiTram.lineKey, cars: 1, runs: runs, runsFollowTrainNumber: true)
        case "kagoshimatram":
            // Decision 1119 & decision 1116: the Kagoshima City Tram's
            // low-floor 1000, 7000 and 7500 types. Decision 1843: every
            // fourth run (2, 6, 10, ...) draws the classic high-floor 9500
            // type alongside them.
            let type9500 = Formation(key: Map3DKagoshimaTram9500.key, cars: 1)
            let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 300, by: 4).map { ($0, type9500) })
            return Formation(key: Map3DKagoshimaTram.lineKey, cars: 1, runs: runs, runsFollowTrainNumber: true)
        case "kitakyushumonorail":
            // Decision 1272: the game's straddle monorail (decision 930),
            // four cars as the real 1000 type's; no livery of its own yet.
            return Formation(key: Map3DGuidedMonorail.key, cars: 4)
        case "jrwest":
            // Decision 1274: the JR Kyoto and Kobe Lines' 223 series 2000,
            // a W set's eight cars (the Special Rapid Service's). Decision 1291:
            // its odd-numbered trains the 225 series 100's I sets, eight
            // cars, the line's two Special Rapid fleets. Decision 1294: the
            // Osaka Loop Line's 323 series, eight cars, ready for when the
            // line goes on sale. Decision 1442: the JR Takarazuka (G),
            // Gakkentoshi (H) and Tozai (HZ) Lines' 321 series, seven cars,
            // their odd-numbered trains the 207 series refurbished's 4 + 3.
            switch id {
            case "A", "R", "S": return Formation(key: Map3DJRWest223.key, cars: Map3DJRWest223.cars, alternate: Map3DJRWest225.key)
            case "O": return Formation(key: Map3DJRWest323.key, cars: Map3DJRWest323.cars)
            case "HRK": return Formation(key: Map3DJRWest281.key, cars: Map3DJRWest281.cars, alternate: Map3DJRWest271.key)
            case "G", "H", "HZ": return Formation(key: Map3DJRWest321.key, cars: Map3DJRWest321.cars, alternate: Map3DJRWest207.key)
            default: return nil
            }
        case "hanshin" where id == "HS":
            // Decision 1457: the Main Line's locals, the 1000 series' six
            // cars, its odd-numbered trains the 5700 series' four. Decision
            // 1473: every fourth train (2, 6, 10, …) the 8000 series' six.
            let series8000 = Formation(key: Map3DHanshin8000.key, cars: Map3DHanshin8000.cars)
            let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 300, by: 4).map {
                ($0, series8000)
            })
            return Formation(key: Map3DHanshin1000.key, cars: 6, alternate: Map3DHanshin5700.key, runs: runs,
                             runsFollowTrainNumber: true)
        case "hanshin" where id == "HSN":
            // The pack has all-stop services only; the 80000 is kept for
            // limited expresses. Decision 1755: the Hanshin Namba Line's
            // own 1000 series, six cars, its odd-numbered trains
            // Kintetsu's 5820 series running through from Nara, and every
            // fourth (2, 6, 10, ...) Kintetsu's 9020 series (the 8A has no
            // equipment for running onto Hanshin, so never here).
            let series9020 = Formation(key: Map3DKintetsu9020.key, cars: Map3DKintetsu9020.cars)
            let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 300, by: 4).map { ($0, series9020) })
            return Formation(key: Map3DHanshin1000.key, cars: 6, alternate: Map3DKintetsu5820.key, runs: runs,
                             runsFollowTrainNumber: true)
        case "kintetsu" where id == "A":
            // Decision 1755: the Namba and Nara Lines' own trains, where
            // Hanshin's 1000 series stood in: the 5820 series' six cars,
            // its odd-numbered trains the 9020 series and every fourth
            // (2, 6, 10, ...) the 8A series, which runs Kintetsu's own
            // line only.
            let series8A = Formation(key: Map3DKintetsu8A.key, cars: Map3DKintetsu8A.cars)
            let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 300, by: 4).map { ($0, series8A) })
            return Formation(key: Map3DKintetsu5820.key, cars: Map3DKintetsu5820.cars, alternate: Map3DKintetsu9020.key,
                             runs: runs, runsFollowTrainNumber: true)
        case "keihan":
            // Decision 1349, decision 1810 & decision 1813: the Main and Oto
            // Lines run the eight-car 8000 series, the seven-car 13000 series
            // commuter fleet on odd-numbered runs, and the eight-car 3000
            // series (2nd-gen, double Premium Car) on every fourth run (2, 6,
            // 10, ...); the Nakanoshima Line runs its eight-car 3000 series
            // with the seven-car 13000 series on odd-numbered runs.
            switch id {
            case "KH":
                let series3000 = Formation(key: Map3DKeihan3000.key, cars: Map3DKeihan3000.cars)
                let runs = Dictionary(uniqueKeysWithValues: stride(from: 2, to: 500, by: 4).map { ($0, series3000) })
                return Formation(key: Map3DKeihan8000.key, cars: Map3DKeihan8000.cars,
                                 alternate: Map3DKeihan13000.key, runs: runs, runsFollowTrainNumber: true)
            case "KHN":
                return Formation(key: Map3DKeihan3000.key, cars: Map3DKeihan3000.cars, alternate: Map3DKeihan13000.key)
            default: return nil
            }
        case "nankai":
            // Decision 1349: the 50000 series (the rapi:t), six cars, on
            // the Airport Line. Decision 1461: the Main Line's own
            // commuter trains, the 8300 series' four cars, where the
            // rapi:t stood in for them. Decision 1817: the Main Line's
            // four-car 12000 series express fleet shares odd-numbered
            // runs alongside the 8300 series.
            switch id {
            case "NK": return Formation(key: Map3DNankai8300.key, cars: Map3DNankai8300.cars, alternate: Map3DNankai12000.key)
            case "NKA": return Formation(key: Map3DNankai50000.key, cars: Map3DNankai50000.cars)
            default: return nil
            }
        case "hankyu":
            // Decision 1274: the Kyoto Main Line's 2300 series, eight cars
            // with the PRiVACE fourth. Decision 1450: the Kobe (HKKB) and
            // Takarazuka (HKTB) Main Lines' 1000 series, eight cars.
            // Decision 1465: the Kobe Main Line runs the 8000 series as
            // its odd-numbered alternate fleet. Decision 1466: the
            // Takarazuka Main Line runs the 9000 series as its
            // odd-numbered alternate fleet. Decision 1468: the Kyoto
            // Main Line runs the 1300 series as its odd-numbered
            // alternate fleet.
            switch id {
            case "HK": return Formation(key: Map3DHankyu2300.key, cars: Map3DHankyu2300.cars, alternate: Map3DHankyu1300.key)
            case "HKKB": return Formation(key: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternate: Map3DHankyu8000.key)
            case "HKTB": return Formation(key: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternate: Map3DHankyu9000.key)
            default: return nil
            }
        case "osakametro":
            // Decision 1274: the Midosuji Line's 30000 series, ten cars.
            // Decision 1440: the Chuo Line's 400 series, six cars, and the
            // Sakaisuji Line's refurbished 66 series, eight (ready for
            // when it goes on sale). Decision 1455: the Midosuji Line's
            // odd-numbered trains the Kita-Osaka Kyuko 9000 series, ten
            // cars, which runs through onto it. Decision 1464: the
            // Tanimachi Line's 22 series, six cars, and the Yotsubashi
            // Line's 23 series, six cars (ready for when they go on sale).
            // Decision 1468: the Sakaisuji Line's odd-numbered trains the
            // Hankyu 1300 series running through. Decision 1469: the
            // Sennichimae Line's 25 series, four cars.
            // Decision 1474: the Chuo Line runs the 30000A series
            // alongside the 400 series and 20 series on every fourth run.
            // Decision 1475: the Chuo Line's alternate 20 series six-car fleet.
            switch id {
            case "M":
                return Formation(key: Map3DOsakaMetro30000.key, cars: Map3DOsakaMetro30000.cars, alternate: Map3DKitaOsaka9000.key)
            case "C":
                let three = Formation(key: Map3DOsakaMetro30000A.key, cars: Map3DOsakaMetro30000A.cars)
                var runs: [Int: Formation] = [:]
                for run in stride(from: 2, to: 300, by: 4) { runs[run] = three }
                return Formation(key: Map3DOsakaMetro400.key, cars: Map3DOsakaMetro400.cars,
                                 alternate: Map3DOsakaMetro20.key, runs: runs, runsFollowTrainNumber: true)
            case "K": return Formation(key: Map3DOsakaMetro66.key, cars: Map3DOsakaMetro66.cars, alternate: Map3DHankyu1300.key)
            case "T": return Formation(key: Map3DOsakaMetro22.key, cars: Map3DOsakaMetro22.cars)
            case "Y": return Formation(key: Map3DOsakaMetro23.key, cars: Map3DOsakaMetro23.cars)
            case "S": return Formation(key: Map3DOsakaMetro25.key, cars: Map3DOsakaMetro25.cars)
            default: return nil
            }
        case "kyotosubway":
            // Decision 1453: the Karasuma Line's 20 series, six cars (ready
            // for when it goes on sale); the Tozai Line has no model yet.
            return id == "K" ? Formation(key: Map3DKyotoSubway20.key, cars: Map3DKyotoSubway20.cars) : nil
        case "kitaosaka":
            // Decision 1455: the Kita-Osaka Kyuko Namboku Line's 9000
            // series, ten cars, its odd-numbered trains the Midosuji
            // Line's 30000 series running through (ready for when it goes
            // on sale). Decision 1467: and the 8000 series POLESTAR
            // sharing every fourth run alongside the 9000.
            guard id == "NB" else { return nil }
            let polestar = Formation(key: Map3DKitaOsaka8000.key, cars: Map3DKitaOsaka8000.cars)
            var runs: [Int: Formation] = [:]
            for run in stride(from: 2, to: 300, by: 4) { runs[run] = polestar }
            return Formation(key: Map3DKitaOsaka9000.key, cars: Map3DKitaOsaka9000.cars,
                             alternate: Map3DOsakaMetro30000.key, runs: runs, runsFollowTrainNumber: true)
        default:
            return nil
        }
    }

    /// Decision 1755: the Hakata side's Sanyo Shinkansen (`SY`) Kodama
    /// runs, by their number in its day (their trip's place in
    /// `fukuoka/sanyoshinkansen_times.json`'s set, the key a run with a
    /// kind has): those calling at every station, drawn as the 500 series.
    static let sanyoKodamaRuns: [Int] = [0] + Array(stride(from: 2, to: 48, by: 3)) + Array(stride(from: 49, to: 98, by: 3))

    /// Decision 1755: the `SY` runs as ``sanyoKodamaRuns`` that skip the
    /// Kodama's stations but call at Tokuyama (the Mizuho/Sakura), drawn
    /// as Kyushu's eight-car N700. The others, calling at Kokura and
    /// Shin-Yamaguchi only, stay the N700S's sixteen.
    static let sanyoMizuhoSakuraRuns: [Int] = [1] + Array(stride(from: 3, to: 49, by: 3)) + Array(stride(from: 50, to: 98, by: 3))

    /// Decision 1152 (continued) & decision 1773: the Hohi Line's morning
    /// ASO BOY! round trip between Kumamoto and Miyaji (09:57 from Kumamoto,
    /// 12:02 from Miyaji), by its number in the day
    /// (`tools/fukuoka-map/build_hohi_line.py` `TRIPS`, sorted by departure).
    static let hohiAsoboyRuns: Set<Int> = [4, 8]

    /// Decision 1773: the Hohi Line's afternoon Kawasemi Yamasemi round trip
    /// between Kumamoto and Miyaji (13:36 from Kumamoto, 15:48 from Miyaji),
    /// two cars, sharing the Kumamoto–Miyaji sightseeing corridor with the
    /// morning ASO BOY!.
    static let hohiKawasemiYamasemiRuns: Set<Int> = [11, 15]

    /// Decision 1164: the Hohi Line's local runs between Miyaji and
    /// Bungo-Taketa, by their number in its day as ``hohiAsoboyRuns``: the
    /// KiHa 220's, one car on the mountain section.
    static let hohiKiha220Runs: Set<Int> = [0, 1, 5, 6, 10, 17, 18, 19]

    /// Decision 1164: the Hohi Line's two local runs to Miyaji from the
    /// Oita side (the 13:46 from Oita, the 17:00 from Mie-machi): the KiHa
    /// 200's two cars, as the Oita side's locals run.
    static let hohiKiha200Runs: Set<Int> = [12, 16]
}
