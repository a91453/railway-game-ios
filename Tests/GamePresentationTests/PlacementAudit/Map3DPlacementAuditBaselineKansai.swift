/// Kansai placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
///
/// Decision 1835: a file of its own, so that a pull request on Kansai's
/// lines and one on Kyushu's change no file of each other's.
/// `Map3DPlacementAuditBaselineJapan.swift` held no number of Kansai's to
/// move here: its `japan` is Fukuoka's map, and Kansai's has only been
/// counted and printed (decision 1756, ``Map3DPlacementAuditKansaiTests``).
extension Map3DPlacementAuditBaseline {
    /// What Kansai's whole count is held to; `nil` while nothing is.
    static let wholeKansai: CountryCounts? = nil
}
