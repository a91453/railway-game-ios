import GamePresentation
import SwiftUI

/// Where the game's real-world data comes from and the licences it is used
/// under (``DataSourceCredits``), after the `Railway/` site's data sources
/// page: from Help and the foot of Settings (decision 381; the start
/// screen had a capsule of its own), and from the map style menu of a
/// real-world map.
struct DataSourcesView: View {
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss

    private var language: DisplayLanguage { launcher.language }

    var body: some View {
        NavigationStack {
            List {
                ForEach(DataSourceCredits.sections(in: language)) { section in
                    Section {
                        ForEach(section.credits) { credit in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: credit.title)
                                    .font(.headline)
                                if !credit.detail.isEmpty {
                                    Text(verbatim: credit.detail)
                                        .font(.subheadline)
                                }
                                Text(verbatim: credit.notice)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                ForEach(credit.links, id: \.url) { link in
                                    if let url = URL(string: link.url) {
                                        // Borderless, so each link in the row
                                        // opens on its own.
                                        Link(destination: url) {
                                            Text(verbatim: link.title)
                                                .font(.footnote.weight(.semibold))
                                                .multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text(verbatim: section.title)
                    } footer: {
                        if let footer = section.footer {
                            Text(verbatim: footer)
                        }
                    }
                }
                // Decision 1763: the licence texts the app carries, readable
                // with no network.
                Section {
                    ForEach(DataSourceCredits.bundledLicences) { licence in
                        NavigationLink {
                            BundledLicenceView(licence: licence, language: language)
                        } label: {
                            Text(verbatim: licence.title)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .accessibilityHint(Text(verbatim: DataSourceCredits.bundledLicenceHint(in: language)))
                    }
                } header: {
                    Text(verbatim: DataSourceCredits.bundledLicencesTitle(in: language))
                }
                // The bundled data files that could not be read: shown so a
                // broken file is seen rather than silently missing.
                let issues = launcher.realWorldIssues + (launcher.railways?.operations?.timetableIssues ?? [])
                if launcher.isLoadingRealWorldData {
                    Section {
                        ProgressView {
                            Text(verbatim: language.text("Reading the real-world data…", "正在讀取實景資料…"))
                                .font(.footnote)
                        }
                    }
                } else if !issues.isEmpty {
                    Section {
                        ForEach(issues, id: \.self) { issue in
                            Text(verbatim: issue.description)
                                .font(.footnote.monospaced())
                        }
                    } header: {
                        Text(verbatim: language.text("Files that could not be read", "無法讀取的檔案"))
                    }
                }
                Section {
                    Text(verbatim: "© 2026 CHIENLIN YEH")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Data Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("dataSources.done")
                }
            }
        }
    }
}

/// Decision 1763: one licence text the app carries, read from the bundle and
/// shown whole in a monospaced, scrolling, selectable list of paragraphs.
private struct BundledLicenceView: View {
    let licence: DataSourceCredits.BundledLicence
    let language: DisplayLanguage

    /// The file in the bundle: under Licenses/ if it is ever copied as a
    /// folder, else at the root, where the Resources group puts it now.
    private var paragraphs: [String] {
        let bundle = Bundle.main
        let url = bundle.url(forResource: licence.resource, withExtension: licence.fileExtension, subdirectory: "Licenses")
            ?? bundle.url(forResource: licence.resource, withExtension: licence.fileExtension)
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return DataSourceCredits.paragraphs(of: text)
    }

    var body: some View {
        let paragraphs = paragraphs
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if paragraphs.isEmpty {
                    Text(verbatim: language.text("Files that could not be read", "無法讀取的檔案"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { @Sendable entry in
                    BundledLicenceParagraphRow(text: entry.element)
                }
            }
            .textSelection(.enabled)
            .padding()
        }
        .navigationTitle(Text(verbatim: licence.title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// CRASHSWEEP-2: one paragraph row built by a `@Sendable` `ForEach` inside a
/// `LazyVStack`, so SwiftUI's async layout never trips a main-actor check.
private struct BundledLicenceParagraphRow: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.footnote.monospaced())
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
