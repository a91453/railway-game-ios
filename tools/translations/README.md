# tools/translations

The languages beside English and Traditional Chinese (decision 1034). The game's
sentences are written at the call sites as `language.text(english, chinese)`;
another language is a table from each English sentence's key (the literal with
`{0}`, `{1}`, ... for its interpolations) to the language's sentence, stored in
`Sources/GamePresentation/Translations/<Language>.swift` and its 6 alphabetical
shard files (`<Language>_Other.swift`, `<Language>_A_C.swift`,
`<Language>_D_K.swift`, `<Language>_L_O.swift`, `<Language>_P_S.swift`,
`<Language>_T_Z.swift`).

```sh
python3 -I tools/translations/extract.py --coverage ja          # how many sentences have Japanese
python3 -I tools/translations/batches.py ja OUT_DIR             # the missing ones, in batches for a translator
python3 -I tools/translations/merge.py ja OUT_DIR/ids.json A.txt B.txt   # add the translator's answers
python3 -I tools/translations/check_terms.py --check            # check Swift literals & catalog for prohibited terms
python3 -I tools/translations/check_terms.py --selftest         # self-test the terminology checker
```

`extract.py` also reads the sentences the tutorial, the lessons and the first
line's hints keep in a value before showing them (`TUPLE_FILES` and
`PAIR_FILES` in it, decision 1332); a new file of such steps is added there.
Since decision 1416 it reads, in every source file, a challenge's card
(`titles: (english, chinese)`, `stories: (...)`) and a story beat's line
(`StoryBeat(id, moment, speaker, english, chinese`), and the help guide's
`question:`/`answer:` pairs (`HELP_FILES`), so a new challenge, story or
help entry without Japanese shows in `--coverage`. Its tests:

```sh
python3 -B -m unittest discover -s tools/translations
```

`merge.py` also corrects a sentence the table has: write an `ids.json` that
names the key (`{"g0001": {"kind": "g", "key": "Waiting"}}`) and answer it.

`PROMPT-ja.md` is the translator's rules and glossary (Japanese railway terms,
place names, what stays untranslated), copied into every batch folder.
A new language: a `DisplayLanguage` case, a `TranslationTable` static, a line in
`table.py`'s `LANGUAGES`, and its own `PROMPT-<code>.md`.

**Cloud verification (2-core containers without `.build`):** after `merge.py`,
confirm `extract.py --coverage <lang>` reports `0 fall back to English`,
`batches.py <lang> <tmp>` reports `0 sentences`, and (if Swift is already
installed) run `swiftc -parse` on the edited shard files. Do **not** cold-compile
`swift build --build-tests` or `swift test` on a fresh 2-core cloud container;
push the PR and let GitHub Actions CI run `TranslationTableTests` and
`JapaneseGameTests` (`docs/CODING_ENVIRONMENTS.md` §6.4).
