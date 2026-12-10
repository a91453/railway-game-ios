// The data sources page: Kansai's station buildings (decision 1284), a
// credit of Kansai's section (`DataSourceCredits+Kansai.swift`) in a file
// of its own (DATA-CREDITS-PER-MAP), which `section(of:in:)` adds after
// the section's own.

extension DataSourceCredits {
    /// Decision 1284: Kansai's four hero stations, three of them made on
    /// MLIT's Project PLATEAU buildings and Osaka Station's two towers
    /// measured from them; PLATEAU's terms (PDL 1.0) ask for the
    /// dataset's name and that it was processed.
    static func kansaiStations(in language: DisplayLanguage) -> DataSourceCredit {
        DataSourceCredit(
            id: "kansaiStations",
            title: language.text("Kansai’s station buildings", "京阪神的車站建築"),
            detail: language.text(
                "The 3D buildings of Osaka, Shin-Osaka, Kyoto and Hankyu’s Osaka-umeda Stations.",
                "大阪、新大阪、京都與阪急大阪梅田四座車站的 3D 建築。"
            ),
            notice: "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）（https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）を加工して作成. "
                + language.text("Outlines: © OpenStreetMap contributors, ODbL 1.0.", "外框：© OpenStreetMap 貢獻者，ODbL 1.0。"),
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
        return DataSourceSection(id: section.id, title: section.title, credits: section.credits + [kansaiStations(in: language)])
    }
}
