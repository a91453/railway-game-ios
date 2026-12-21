// The data sources page: Kansai's station buildings (decisions 1284 and
// 1293), a
// credit of Kansai's section (`DataSourceCredits+Kansai.swift`) in a file
// of its own (DATA-CREDITS-PER-MAP), which `section(of:in:)` adds after
// the section's own.

extension DataSourceCredits {
    /// Decision 1284: Kansai's four hero stations, three of them made on
    /// MLIT's Project PLATEAU buildings and Osaka Station's two towers
    /// measured from them; PLATEAU's terms (PDL 1.0) ask for the
    /// dataset's name and that it was processed. Decision 1293: four of
    /// its south (Kansai Airport, Nankai's Namba, Shin-Imamiya, Tennoji)
    /// made from OpenStreetMap's outlines and track lines alone, Tajiri's
    /// and the rest having no PLATEAU model the studio used.
    static func kansaiStations(in language: DisplayLanguage) -> DataSourceCredit {
        DataSourceCredit(
            id: "kansaiStations",
            title: language.text("Kansai’s station buildings", "京阪神的車站建築"),
            detail: language.text(
                "The 3D buildings of Osaka, Shin-Osaka, Kyoto, Hankyu’s Osaka-umeda, Kansai Airport, Nankai’s Namba, Shin-Imamiya and Tennoji Stations.",
                "大阪、新大阪、京都、阪急大阪梅田、關西機場、南海難波、新今宮與天王寺八座車站的 3D 建築。"
            ),
            notice: "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）（https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）を加工して作成. "
                + language.text("Outlines: © OpenStreetMap contributors, ODbL 1.0.", "外框：© OpenStreetMap 貢獻者，ODbL 1.0。") + " "
                + language.text(
                    "Kansai Airport, Nankai’s Namba, Shin-Imamiya and Tennoji Stations: drawn from OpenStreetMap outlines and track lines.",
                    "關西機場、南海難波、新今宮與天王寺四站：依 OpenStreetMap 的外框與軌道線繪製。"
                ),
            links: [
                DataSourceCredit.Link(title: "Project PLATEAU", url: "https://www.mlit.go.jp/plateau/site-policy/"),
                DataSourceCredit.Link(title: language.text("Project PLATEAU: Osaka City (2025)", "Project PLATEAU：大阪市（2025）"),
                                      url: "https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025"),
                DataSourceCredit.Link(title: language.text("Project PLATEAU: Kyoto City (2025)", "Project PLATEAU：京都市（2025）"),
                                      url: "https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025"),
                openStreetMapCopyright(in: language),
            ]
        )
    }

    /// Kansai's section with its station buildings' credit after its own.
    static func kansaiSectionWithStations(in language: DisplayLanguage) -> DataSourceSection {
        let section = kansaiSection(in: language)
        return DataSourceSection(id: section.id, title: section.title, credits: section.credits + [kansaiStations(in: language)], footer: section.footer)
    }
}
