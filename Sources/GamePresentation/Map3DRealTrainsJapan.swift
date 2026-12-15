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
            // the Airport and Hakozaki lines, which run the same trains,
            // and the Nanakuma line's own four cars.
            switch id {
            case "K", "H": return Formation(key: Map3DFukuokaAirportLine.key, cars: Map3DFukuokaAirportLine.cars)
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
            if id == "HH" {
                let asoboy = Formation(key: Map3DKyushuAsoboy.key, cars: 4)
                let kiha220 = Formation(key: Map3DKyushuKiha200.key220, cars: Map3DKyushuKiha200.cars220)
                let kiha200 = Formation(key: Map3DKyushuKiha200.key, cars: Map3DKyushuKiha200.cars)
                let runs = hohiAsoboyRuns.map { ($0, asoboy) } + hohiKiha220Runs.map { ($0, kiha220) }
                    + hohiKiha200Runs.map { ($0, kiha200) }
                return Formation(key: Map3DKyushuKiha185.key, cars: Map3DKyushuKiha185.cars,
                                 runs: Dictionary(uniqueKeysWithValues: runs))
            }
            // Decision 1147: the Nippo Line south of Oita, the Nichirin's
            // 787 series, four cars; north of it (decision 1152) the
            // Sonic's 885, its other runs the 883, the Relay Kamome's below.
            if id == "NS" { return Formation(key: Map3DKyushu787.key, cars: 4) }
            if id == "NP" { return Formation(key: Map3DKyushu885.key, cars: 6, alternate: Map3DKyushu883.key) }
            return Formation(key: Map3DKyushu885.key, cars: Map3DKyushu885.cars, alternate: Map3DKyushu787.key)
        case "sanyoshinkansen":
            // Decision 1029: the Sanyo Shinkansen's N700S, sixteen cars,
            // its odd-numbered trains the 700 series' sixteen (the
            // garage's, first drawn on a line here), the line's two
            // fleets as the game has them.
            // Decision 1301: on Kansai's `SYK` section, background real
            // traffic also includes 8-car Kyushu N700 (Mizuho/Sakura) and
            // 500 series V-sets (Kodama) on selected runs while keeping
            // 16-car N700S / 700 series as the primary and alternate fleets.
            if id == "SYK" {
                let kyushuN700 = Formation(key: Map3DKyushuN700.key, cars: Map3DKyushuN700.cars)
                let series500 = Formation(key: Map3DShinkansen500.key, cars: Map3DShinkansen500.cars)
                var runs: [Int: Formation] = [:]
                for run in stride(from: 2, to: 282, by: 8) { runs[run] = kyushuN700 }
                for run in stride(from: 6, to: 282, by: 16) { runs[run] = series500 }
                return Formation(key: Map3DN700S.key, cars: 16, alternate: Map3DSeries700.key, runs: runs)
            }
            return Formation(key: Map3DN700S.key, cars: 16, alternate: Map3DSeries700.key)
        case "tokaidoshinkansen":
            // Decision 1301: the Tokaido Shinkansen runs strictly 16-car
            // sets — N700S (primary) and 700 series (alternate); through
            // Nozomi/Hikari sets (`THROUGH`) run 16-car N700S formations.
            if id == "THROUGH" { return Formation(key: Map3DN700S.key, cars: 16) }
            return Formation(key: Map3DN700S.key, cars: 16, alternate: Map3DSeries700.key)
        case "kumamotocity":
            // Decision 1041: the Kumamoto City Tram's low-floor trams,
            // one model a train (decision 1041, continued: the studio's
            // `kumamoto-tram-lowfloor`, until then Kaohsiung's Citadis).
            return Formation(key: Map3DKumamotoTram.key, cars: 1)
        case "nagasakitram":
            // Decision 1102: the Nagasaki Electric Tramway's trams, one
            // model a train. Decision 1116: the studio's 3000, 5000 and
            // 6000 types, each train one of them by its number
            // (``Map3DNagasakiTram/unit(number:)``), where Kumamoto's
            // low-floor tram stood in for them.
            return Formation(key: Map3DNagasakiTram.lineKey, cars: 1)
        case "kagoshimatram":
            // Decision 1119: the Kagoshima City Tram's trams, one model a
            // train. Decision 1116's studio 1000, 7000 and 7500 types, each
            // train one of them by its number
            // (``Map3DKagoshimaTram/unit(number:)``), where Kumamoto's
            // low-floor tram stood in for them (KAGOSHIMA-TRAM-MODEL).
            return Formation(key: Map3DKagoshimaTram.lineKey, cars: 1)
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
        case "hanshin" where id == "HSN", "kintetsu" where id == "A":
            // The pack has all-stop services only. Use the shared commuter
            // stock here and reserve the 80000 for limited expresses.
            return Formation(key: Map3DHanshin1000.key, cars: Map3DHanshin1000.cars)
        case "keihan":
            // Decision 1349: the 8000 series, eight cars with its double
            // decker and Premium Car, on the Main and Oto Lines; it stands
            // in on the Nakanoshima Line too, whose own trains have no
            // model yet.
            return id == "KH" || id == "KHN" ? Formation(key: Map3DKeihan8000.key, cars: Map3DKeihan8000.cars) : nil
        case "nankai":
            // Decision 1349: the 50000 series (the rapi:t), six cars, on
            // the Airport Line. Decision 1461: the Main Line's own
            // commuter trains, the 8300 series' four cars, where the
            // rapi:t stood in for them.
            switch id {
            case "NK": return Formation(key: Map3DNankai8300.key, cars: Map3DNankai8300.cars)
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

    /// Decision 1152 (continued): the Hohi Line's ASO BOY! runs, by their
    /// number in its day (`tools/fukuoka-map/build_hohi_line.py` `TRIPS`,
    /// sorted by when they set off): its two round trips between Kumamoto
    /// and Miyaji, among the Kyushu Odan's three between Kumamoto and
    /// Oita.
    static let hohiAsoboyRuns: Set<Int> = [4, 8, 11, 15]

    /// Decision 1164: the Hohi Line's local runs between Miyaji and
    /// Bungo-Taketa, by their number in its day as ``hohiAsoboyRuns``: the
    /// KiHa 220's, one car on the mountain section.
    static let hohiKiha220Runs: Set<Int> = [0, 1, 5, 6, 10, 17, 18, 19]

    /// Decision 1164: the Hohi Line's two local runs to Miyaji from the
    /// Oita side (the 13:46 from Oita, the 17:00 from Mie-machi): the KiHa
    /// 200's two cars, as the Oita side's locals run.
    static let hohiKiha200Runs: Set<Int> = [12, 16]
}
