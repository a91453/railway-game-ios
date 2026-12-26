package io.github.a91453.railwaygame

/**
 * Decisions 2229 and 2241: how the build panel names the lines the maps of Hong Kong,
 * Rovaniemi, Kansai and Kyushu sell. GameCoreC gives a line's Chinese name alone; the English and Chinese
 * here are `RealBranchLine.overseasLines`' (`OverseasCatalogLinesTest` holds them
 * to it), the Japanese the names the app's other texts use, and in Japan the railways' own.
 */
internal object OverseasCatalogLines {
    private class Names(val english: String, val chinese: String, val japanese: String)

    private val names = linkedMapOf(
        "hkmtr:TCL" to Names("Tung Chung Line", "東涌綫", "東涌線"),
        "hkmtr:AEL" to Names("Airport Express", "機場快綫", "エアポート・エクスプレス"),
        "hkmtr:EAL_LMC" to Names("East Rail Line (Lok Ma Chau)", "東鐵綫（落馬洲）", "東鉄線（落馬洲）"),
        "hkmtr:TKL_LHP" to Names("Tseung Kwan O Line (LOHAS Park)", "將軍澳綫（康城）", "将軍澳線（康城）"),
        "hkmtr:SIL" to Names("South Island Line", "南港島綫", "南港島線"),
        "hkmtr:DRL" to Names("Disneyland Resort Line", "迪士尼綫", "ディズニーランド・リゾート線"),
        "vr:KJA" to Names("Kemijärvi Line", "凱米耶爾維線", "ケミヤルヴィ線"),
        "vr:MUL" to Names("Rovaniemi–Muurola", "羅瓦涅米—穆羅拉", "ロヴァニエミ―ムーロラ"),
        "osakametro:M" to Names("Midosuji Line", "御堂筋線", "御堂筋線"),
        "sanyoshinkansen:SYK" to Names("Sanyo Shinkansen (Shin-Kobe–Shin-Osaka)", "山陽新幹線（新神戶—新大阪）", "山陽新幹線（新神戸〜新大阪）"),
        "tokaidoshinkansen:TK" to Names("Tokaido Shinkansen", "東海道新幹線", "東海道新幹線"),
        "jrwest:A" to Names("JR Kyoto and Kobe Lines", "JR 京都・神戶線", "JR京都線・神戸線"),
        "jrwest:O" to Names("Osaka Loop Line", "大阪環狀線", "大阪環状線"),
        "hankyu:HK" to Names("Hankyu Kyoto Main Line", "阪急京都本線", "阪急京都本線"),
        "jrwest:R" to Names("Hanwa Line", "阪和線", "阪和線"),
        "jrwest:S" to Names("Kansai Airport Line", "關西機場線", "関西空港線"),
        "jrwest:HRK" to Names("Limited Express Haruka", "關空特急遙", "特急はるか"),
        "hanshin:HS" to Names("Hanshin Main Line", "阪神本線", "阪神本線"),
        "hanshin:HSN" to Names("Hanshin Namba Line", "阪神難波線", "阪神なんば線"),
        "kintetsu:A" to Names("Kintetsu Namba and Nara Line", "近鐵難波・奈良線", "近鉄難波線・奈良線"),
        "keihan:KH" to Names("Keihan Main and Oto Lines", "京阪本線・鴨東線", "京阪本線・鴨東線"),
        "keihan:KHN" to Names("Keihan Nakanoshima Line", "京阪中之島線", "京阪中之島線"),
        "nankai:NK" to Names("Nankai Main Line", "南海本線", "南海本線"),
        "nankai:NKA" to Names("Nankai Airport Line", "南海空港線", "南海空港線"),
        "fksubway:K" to Names("Kuko Line", "空港線", "空港線"),
        "fksubway:H" to Names("Hakozaki Line", "箱崎線", "箱崎線"),
        "fksubway:N" to Names("Nanakuma Line", "七隈線", "七隈線"),
        "kyushushinkansen:KS" to Names("Kyushu Shinkansen", "九州新幹線", "九州新幹線"),
        "kyushushinkansen:NK" to Names("Nishi-Kyushu Shinkansen", "西九州新幹線", "西九州新幹線"),
        "jrkyushu:RK" to Names("Relay Kamome", "海鷗接力號", "リレーかもめ"),
        "jrkyushu:HH" to Names("Hohi Line", "豐肥本線", "豊肥本線"),
        "jrkyushu:NP" to Names("Nippo Line (Kokura–Oita)", "日豐本線（小倉—大分）", "日豊本線（小倉〜大分）"),
        "jrkyushu:NS" to Names("Nippo Line (Oita–Miyazaki Airport)", "日豐本線（大分—宮崎機場）", "日豊本線（大分〜宮崎空港）"),
        "sanyoshinkansen:SY" to Names("Sanyo Shinkansen", "山陽新幹線", "山陽新幹線"),
        "kumamotocity:A" to Names("Kumamoto City Tram Line A", "熊本市電A系統", "熊本市電A系統"),
        "kumamotocity:B" to Names("Kumamoto City Tram Line B", "熊本市電B系統", "熊本市電B系統"),
        "nagasakitram:1" to Names("Nagasaki Tram Route 1", "長崎電車1號系統", "長崎電気軌道1号系統"),
        "nagasakitram:3" to Names("Nagasaki Tram Route 3", "長崎電車3號系統", "長崎電気軌道3号系統"),
        "kagoshimatram:1" to Names("Kagoshima Tram Route 1", "鹿兒島市電1系統", "鹿児島市電1系統"),
        "kagoshimatram:2" to Names("Kagoshima Tram Route 2", "鹿兒島市電2系統", "鹿児島市電2系統"),
        "kitakyushumonorail:KM" to Names("Kitakyushu Monorail", "北九州單軌電車", "北九州モノレール小倉線"),
    )

    /** The lines named here, in the order they are sold. */
    val keys: List<String> get() = names.keys.toList()

    /** The name of the line [key] in [language], or `null` for a line of another map. */
    fun name(key: String, language: AdvisorLanguage): String? = names[key]?.let {
        when (language) {
            AdvisorLanguage.ENGLISH -> it.english
            AdvisorLanguage.TRADITIONAL_CHINESE -> it.chinese
            AdvisorLanguage.JAPANESE -> it.japanese
        }
    }

    /** Whether the line [key] is a main-line railway's, so neither a metro nor a light rail. */
    fun isMainLine(key: String): Boolean = key.substringBefore(':') in mainLineRailways

    /** Finland's VR, the Shinkansen, JR and Kansai's private railways. */
    private val mainLineRailways = setOf(
        "vr", "sanyoshinkansen", "tokaidoshinkansen", "kyushushinkansen", "jrwest", "jrkyushu",
        "hankyu", "hanshin", "kintetsu", "keihan", "nankai",
    )
}
