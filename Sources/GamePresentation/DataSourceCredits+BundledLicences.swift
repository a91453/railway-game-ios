// The data sources page: the licence texts that come with the app.
// One file of `DataSourceCredits` (DATA-CREDITS-PER-MAP).
//
// Decision 1763: MapLibre Native's licence and notices and Noto Sans's SIL
// Open Font License travel inside the app (RailwayGameApp/Resources/Licenses,
// copied to the bundle's root as resources), so the page opens them without
// a network rather than only linking to their projects' pages.
// Decision 1799: earcut's ISC licence text travels inside the app too.
// Decision 1869: so do the copyright notices and the MIT License of the
// three MIT projects whose code is ported into the game.

extension DataSourceCredits {
    /// A licence text the app carries as a resource.
    public struct BundledLicence: Identifiable, Hashable, Sendable {
        /// The software or font it covers, a proper name.
        public let title: String
        /// The file's name in the bundle, without its extension.
        public let resource: String
        public let fileExtension: String

        public var id: String { resource }
    }

    public static let bundledLicences: [BundledLicence] = [
        BundledLicence(title: "MapLibre Native", resource: "MapLibre-iOS-LICENSE", fileExtension: "md"),
        BundledLicence(title: "Noto Sans", resource: "NotoSans-OFL", fileExtension: "txt"),
        BundledLicence(title: "earcut", resource: "earcut-ISC", fileExtension: "txt"),
        BundledLicence(title: "Mini Tokyo 3D, ImmersiveMap, Slop New York", resource: "MIT-notices", fileExtension: "txt"),
    ]

    /// The heading of the licence texts on the data sources page.
    public static func bundledLicencesTitle(in language: DisplayLanguage) -> String {
        written("Licence Texts in the App", "隨附授權條款全文", "アプリに同梱のライセンス全文", in: language)
    }

    /// What a row of the list says it opens, for VoiceOver.
    public static func bundledLicenceHint(in language: DisplayLanguage) -> String {
        written("Opens the full licence text.", "開啟授權條款全文。", "ライセンスの全文を開きます。", in: language)
    }

    /// The text cut into paragraphs at blank lines, so a long licence is
    /// laid out a paragraph at a time.
    public static func paragraphs(of text: String) -> [String] {
        var paragraphs: [String] = []
        var current: [Substring] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.allSatisfy(\.isWhitespace) {
                if !current.isEmpty {
                    paragraphs.append(current.joined(separator: "\n"))
                    current = []
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty {
            paragraphs.append(current.joined(separator: "\n"))
        }
        return paragraphs
    }
}
