package io.github.a91453.railwaygame

/**
 * Decision 2229: how the build panel names the lines Hong Kong's and Rovaniemi's
 * maps sell. GameCoreC gives a line's Chinese name alone; the English and Chinese
 * here are `RealBranchLine.overseasLines`' (`OverseasCatalogLinesTest` holds them
 * to it), the Japanese the names the app's other texts use.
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
    fun isMainLine(key: String): Boolean = key.startsWith("vr:")
}
