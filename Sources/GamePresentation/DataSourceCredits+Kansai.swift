// The data sources page: Kansai's map (Japan).
// One file of `DataSourceCredits` (DATA-CREDITS-PER-MAP): `sections(in:)` in
// DataSourceCredits.swift lists the sections in their order; the shared
// links and notices are there too.

extension DataSourceCredits {
    /// Decision 1262: Kansai's map (`MapPacks/kansai`, made by
    /// `tools/kansai-map/`), credited once it is open: its railways now,
    /// its ground's sources when the pack has its ground.
    static func kansaiSection(in language: DisplayLanguage) -> DataSourceSection {
        DataSourceSection(
            id: "kansaiRailways",
            title: language.text("Kansai’s Railways", "京阪神的鐵道"),
            credits: [
                DataSourceCredit(
                    id: "kansaiLines",
                    title: language.text("Railways of Osaka, Kyoto and Kobe", "大阪、京都、神戶的鐵道"),
                    detail: language.text(
                        "Osaka Metro’s Midosuji Line, the Sanyo Shinkansen from Shin-Kobe to Shin-Osaka, the Tokaido Shinkansen from Shin-Osaka to Maibara, JR West’s Kyoto and Kobe Lines and Osaka Loop Line and Hankyu’s Kyoto Main Line, with their stations’ names in Chinese, English and Japanese. There is no published timetable, so their trains run at estimated intervals and call at every station.",
                        "大阪地鐵御堂筋線、山陽新幹線新神戶到新大阪、東海道新幹線新大阪到米原、JR西日本的京都・神戶線與大阪環狀線，以及阪急京都本線，車站有中文、英文與日文站名。沒有公開的時刻表，所以列車照估計的班距行駛，每站都停。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; the two Shinkansen lines’ track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Osaka Metro, West Japan Railway Company, Central Japan Railway Company, Hankyu Corporation or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；兩條新幹線的軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與 Osaka Metro、西日本旅客鐵道、東海旅客鐵道、阪急電鐵、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        DataSourceCredit.Link(title: language.text("GSI terms of use", "國土地理院使用條款"), url: "https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html"),
                    ]
                ),
            ]
        )
    }
}
