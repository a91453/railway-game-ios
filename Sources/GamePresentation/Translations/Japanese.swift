// The game's Japanese (decision 1034), sharded into alphabetical bucket files
// written by tools/translations/merge.py from the translators' answers; add to
// them with that tool rather than by hand.

extension TranslationTable {
    static let japaneseSources: [String] = [
        japaneseSource_Other,
        japaneseSource_A_C,
        japaneseSource_D_K,
        japaneseSource_L_O,
        japaneseSource_P_S,
        japaneseSource_T_Z,
    ]

    static var japaneseSource: String {
        japaneseSources.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
