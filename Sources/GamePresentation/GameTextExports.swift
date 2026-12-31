// Decision 2483: re-export the `GameText` leaf module (`DisplayLanguage`,
// `DisplayTextTemplate`, `TranslationTable`, and the Japanese translation
// shards) so callers inside `GamePresentation`, the app, `GameSim`, and
// tests that `import GamePresentation` keep resolving its public API with
// zero source changes.
@_exported import GameText
