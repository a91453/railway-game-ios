# CI: what each workflow does and when it runs

How the checks in `.github/workflows/` work. Moved out of `CLAUDE.md` by
decision 1906. The rules every session follows (what to run before pushing,
what never to cancel, who merges, who releases) stay in
[`CLAUDE.md`](../CLAUDE.md); where a rule and this file differ, `CLAUDE.md`
holds. Which environment a ticket uses: [`CODING_ENVIRONMENTS.md`](CODING_ENVIRONMENTS.md).

改 workflow、CI 紅了看不懂、或要合併與發版前讀這份；平常寫程式不用讀。

## 1. `ci.yml`: the Swift package on Linux (Swift 6.4 only)

How many shards and jobs a run has changes often, so no number is kept here:
`swift-shards.sh shards` and the workflow files say.

### Manual and nightly runs

- Nightly at 01:37 Taiwan time, skipped when `main`'s newest commit already
  had a green full run (decision 413).
- They build everything from nothing and run every test with the campaigns not
  reduced, split into parallel shards by `.github/scripts/swift-shards.sh`,
  which also proves each job ran exactly its tests.
- They also play every line with a real timetable through a whole day in the
  `timetable-checkup` jobs (decision 844: runs not sent, late, late out of a
  depot, peak gaps, against `main`'s numbers; the gate does not wait for
  them). A new whole-day checkup test is added to a group of that job's
  matrix; `swift-shards-selftest.sh` is red when one is in none.
- They run the whole placement audit in the `placement-audit` jobs, a group of
  countries each.

### Pull requests and pushes to `main`

They build everything but run the tier their changed files need (ARCHITECTURE
decision 185, `swift-shards.sh plan`; pushes since decision 413):

| Changed | Tier |
| --- | --- |
| GameCore, the package, the CI scripts, a test file other test files use, two edited campaigns (or one beside GamePresentation) | every shard |
| GamePresentation, its tests, the app's bundled data, a `tools/` file they read | all the GamePresentation tests |
| `GoldenScenarios/`, `SaveFixtures/`, `ReplayFixtures/` | the classes that read the fixtures |
| a GameCore test file no other file uses | the classes it declares |
| several of these | the union |
| nothing the package builds or tests | the Swift jobs are skipped; the gate still reports |

- **All the GamePresentation tests** are two test targets,
  `GamePresentationTests` and `GamePresentationStandaloneTests` (decision 1967):
  one entry point of 1,568 classes took 14 to 16 GB to compile on Linux. The
  scripts always take the two together, and `swift-shards-selftest.sh` warns
  from 1,000 classes in one target.
- **Narrowing**: a pull request (not a push) then narrows the tier to the test
  classes its changed files reach by name, plus a smoke list of the core, when
  every file can be followed and the result is at most half the tier (decision
  1012, `affected-tests.py`); so a test should name the type it tests. A full
  tier (GameCore, the package, the CI scripts) is never narrowed: its pull
  request runs every shard (decision 1012's later note). The list of tests is
  the Changes job's `tests` output, said once, never repeated in the matrix's
  parts or put with it in a step's `env:` (Linux takes 128 KiB a variable, a
  job's outputs 1 MB; decision 2577).
- With the GamePresentation tests a pull request runs the short checkup,
  `TimetableCheckupTests` and `TimetableCheckupTaiwanTests`.
- **Release notes only** (`WhatsNew.entries`, `WhatsNewNext/` lines, the
  Japanese of those lines in `Translations/Japanese_*.swift`, the What to Test
  text, docs): only the classes of `NOTES_TESTS` in `swift-shards.sh`, and no
  macOS job (decisions 1017 and 2307, `release-notes-only.py`). The release
  pull request takes no `full-ci` label.
- **The label `full-ci`** runs every shard of a pull request: add it, then
  re-run the pull request's run (on a draft all three workflows below, or push
  again).
- **`doc-numbers`**, a step of the Changes job (a job of its own until decision
  2456), runs when a pull request or push changes a file
  `tools/golden-checks/doc_numbers.py` reads (`docs/`, the tool, the save
  version, the golden schema, the fixture directories), and on every manual
  and nightly run: `doc_numbers.py --selftest` and `--check`. The gate is red
  when it fails, on a docs-only pull request too, where the Swift jobs skip
  (decision 830). The Changes job itself stays green then, so that the build
  and the shards still run: the numbers that differ are in its log and summary.
- **`stack-frames`** (a reminder the gate does not wait for) starts on a pull
  request only when the Changes job finds a change to GameCore, GamePresentation,
  `Package.swift` or `tools/stack-frames/` (decision 2456).

### Draft pull requests (decision 2433)

`.github/scripts/draft-ci-guard.py` decides, for `ci.yml`, `ios-build.yml` and
`android-probe.yml`; other workflows treat a draft as any pull request.

| Draft | What runs |
| --- | --- |
| labelled `full-ci` | everything, as for a ready pull request |
| title with 未完成, 交接, the word WIP or DO NOT MERGE, or label `wip` or `no-ci` | no build and no test |
| any other | the Swift build, the self-test, the number check, and the tier's shards when it is `affected`, `notes` or at most 6 shards, otherwise 4 `selected` ones or the first 2; the Android JVM tests; no stack frames, no Mac, no emulator, no APK |

- **The gate of a draft is always red** (but with `full-ci`), and so is its
  iOS App Build run when the change needs a Mac: red there does not mean that
  something is broken. The gate's log says which: a step before 「A draft is
  never green」 failed, or only that one.
- **Ready for review** starts all three workflows again in full.

### The gate

- `Swift CI (gate)` always reports, but on a cancelled push run of `main`
  (decision 187) and on a pull request run a newer push replaced, which shows
  it skipped rather than red (decision 329). `main`'s branch rule requires
  that job, so never rename it.
- On a pull request the gate also waits for the same commit's `ios-build.yml`
  run and is red when that run fails (decision 265), so a pull request set to
  merge automatically waits for its Xcode build and UI tests. After a failed
  iOS run is re-run and passes, re-run the gate too (Re-run failed jobs).
- When swift-build or swift test itself is killed by a signal before any test
  started, the build or that batch runs once more (decision 329); a compile
  error or a failing test never does.
- Pushes to `main` share one concurrency group: a burst of merges runs the run
  in progress and the newest one. The replaced runs show as cancelled with no
  result of their own, and a push is compared with the head of the last
  successful push run so nothing goes untested. When it turns red, run
  `ci.yml` by hand on the replaced commits to bisect.

### How it builds, and new tests

- CI builds once (`swift build --build-tests -Xswiftc -warnings-as-errors` in
  the `swift-build` job, decision 411's shared build). A pull request and a
  push to `main` build on `main`'s cached `.build` unless GameCore or
  `Package.swift` changed; the nightly and manual runs build from nothing
  (decision 545). Each shard downloads that `.build` and runs with
  `swift test --skip-build` (plain `swift test` would rebuild everything);
  `.github/scripts/swift-shards.sh run <shard>` runs one shard the same way.
- On Linux `Package.swift` builds GameCore and GameCoreTests with -O (decision
  544); Xcode's iOS builds GameCore and GamePresentation with -O in Debug too
  (decision 624).
- A new test class needs no CI change: the `rest` shard runs everything the
  campaign shards do not name. Move a long campaign to another shard in
  `classes_of` in that script when the shard timings drift apart.

## 2. `ios-build.yml` and the full lane (macOS)

Committed-project drift check, Xcode Simulator build, iPhone UI tests, the
Traditional Chinese translation check. Not run for changes the iOS app cannot
see: docs, the package's tests and fixtures, `Android/`,
`Sources/GameCoreJNI/`, `Web/`, `tools/`, `.claude/`, `.agents/`, the other
workflows' files.

- **A pull request** runs a short gate list of UI tests (only the toolbar test
  when it changes only 3D models, map data or the release notes, decision
  1019, `ui-gate.py`), and the iPad tutorial tests only when it touches the
  tutorial's own files.
- **The full lane** runs every UI test, its iPhone tests split over several
  jobs (the `FULL_LANE_…_JOB` variables name the classes of the jobs beside
  the build job, which runs the rest, MapInteractionTests among them;
  decisions 604 and 754), and the iPad tutorial tests (the missing-button
  proof nightly and on request).
  - It runs on `main` once a night (`ios-full-lane.yml`, 02:17 Taiwan time,
    unless `main`'s newest commit already had one or one is still going) and
    by hand, only for the commit a release will use and to bisect a red full
    lane. When that one full run is red or ran out of time, the nightly job
    ends red too and starts no other (decision 2358).
  - A merge does not start it (decision 582, amending 265), and its red result
    does not block a pull request.
  - The iPad job waits for the other iPhone UI jobs, so the full lane never
    holds all the account's macOS runners and leaves some for pull requests'
    iOS checks.
- To check one or two UI tests by hand, give the `only_testing` input instead
  of running the full lane.
- CI's UI tests (`RailwayGameApp/UITests/`) assert on the Simulator and take no
  screenshots (the owner checks the screens on devices; only the website's
  screenshots are taken, by `website-screenshots.yml`). A failed run's uploaded
  result bundle holds XCTest's own failure screenshots, and nothing compares
  images.

## 3. The other workflows

| Workflow | What it does, and when |
| --- | --- |
| `release-archive.yml` | Unsigned Release device archive: manual, nightly, and on pull requests that change project settings, the app's entry point, the asset catalog, the String Catalog or the localized Info.plist strings |
| `testflight.yml` | Signed archive → IPA → App Store Connect. `workflow_dispatch` from `main` only, secrets in the `testflight` environment. Who may start it: `CLAUDE.md`, Red lines |
| `testflight-checks.yml` | Tests of the release scripts with fake values and a macOS dry run; no secrets |
| `website-screenshots.yml` | The website's screenshots from the Debug app on an iPhone Simulator (`WebsiteScreenshotTests`): by hand only, on the branch whose screenshots are wanted (decisions 165 and 187) |
| `claude.yml` | `@claude` in an issue, a pull request comment or a review by the owner or a collaborator runs `anthropics/claude-code-action` on a Linux runner, billed to the Claude API key in the repository secret `ANTHROPIC_API_KEY` (decision 187's later amendment) |
| `full-lane-watch.yml` | When a full lane of `main` finishes, `tools/ci-watch/full_lane_watch.py` comments on the work registry (#3733) if it turned red, a job turned red that had not in this red streak, or it turned green again; as github-actions[bot], never with an at sign (decision 329). A full lane cut off at its time limit (GitHub calls it cancelled) is red, and the watch's own job is red while `main`'s latest full lane is (decision 2358); neither holds up a pull request |
| `conflict-watch.yml` | After every push to `main`, and by hand, `tools/ci-watch/conflict_watch.py` comments on each open pull request into `main`, drafts too, that conflicts with `main`: 「和 main 衝突，CI 不會跑，請併 main」, once per head, as github-actions[bot], never with an at sign. A conflicting pull request gets no CI run at all, so the comment is what wakes its session, which then merges `main` and pushes (decision 830) |
| `lessons-link.yml` | A pull request that adds or changes a file in `RailwayGameApp/Resources/Models/` or adds a `Map3D*.swift` under `Sources/GamePresentation/` names its lessons file, the private assets repository's `docs/studio/lessons/<model>.md`, in its description, or a line 「經驗：<reason>」; red otherwise (owner, 2026-11-20). A pull request that touches none of those places, nor `Sources/Map3DMeshData/`, does not start it (decision 2456) |
| `ios-compilation-cache.yml` | A push to `main` that changes GameCore, the package manifest or the Xcode project builds the app for the Simulator with `ios-build.yml`'s exact build command and saves the compilation cache pull requests read; no UI tests (decision 775's later note) |
| `android-probe.yml` | The package and its fixtures on an Android emulator (only for GameCore, the fixtures and the tests run there, decision 2307), the debug APK, the app's JVM tests; not part of the gate |
| `android-release-aab.yml` | The Android release bundle, by hand only; a release is the owner's decision |
| `android-materials.yml` | The Android 3D map's Filament materials compiled into an artifact to commit, on macOS, by hand only (decision 2369; `Android/README.md`) |
| `workflow-lint.yml` | `actionlint` over every workflow, `shellcheck` over the CI scripts and `draft-ci-guard.py`'s self-test, on a pull request that changes `.github/workflows/` or `.github/scripts/`, and by hand; not part of the gate (decision 2433) |
| `audio-check.yml` | The game's audio is exactly what its tools make; only when its files change |
| `gltf-validate.yml` | The Khronos validator over GLB and glTF files; only when its files change |
| `skills-check.yml` | The skill folders, links and names; only when its files change |
| `meshpack-tools.yml` | The 3D map's mesh packs: `tools/meshpack`'s tests, every pack in `Sources/Map3DMeshData/Packs` and the Swift file beside it; runs when they, the mesh writers/readers and Android packing scripts covered by its tests, `affected-tests.py` or `lessons-link.yml` change (decisions 2372, 2465) |

`tools/translations/check_terms.py` runs in no workflow: run it yourself
(`CLAUDE.md`, Red lines).

## 4. Runners and merging order

The account runs at most 40 jobs at once, 5 of them macOS, and a full Swift
tier takes a large part of them (every shard of `swift-shards.sh shards`, the
build and the self-test; decision 187,
`docs/research/CI_INCIDENT_2026-10-12.md`). What every session does about it is
in `CLAUDE.md` (Workflow, CI use).

Merging order, for the coordinator (decision 1895; there is no more waiting for
`main` after every 3 to 5 pull requests):

- A pull request that stands on its own (docs, 3D models and landmarks,
  wording, the Android app, an interface or performance change that does not
  touch the core) is merged as soon as its own `Swift CI (gate)` is green, and
  its `iOS App Build` where one ran. Several may follow one another: `main`'s
  concurrency group tests them together.
- When two or more green pull requests change `Sources/GameCore/` rules or the
  same underlying system, watch one `ci.yml` run of `main` after that group, so
  that a red one is easy to trace. Other pull requests do not wait for it.
- Merge `main` into one pull request at a time, just before it is merged;
  never into every open pull request at once. On 2026-11-27, 30 of 38 merges
  of `main` into pull requests had no conflict, and each started CI again
  (`docs/handoff/CIOPT-18.md`).
- A wrong combination that slips through is caught by `main`'s push run, and
  fixed with a pull request.

## 5. Distribution

GitHub Actions → internal TestFlight (`docs/TESTFLIGHT_GITHUB_ACTIONS.md`).

- A real run has verified the signed Release archive, the App Store
  distribution export, the IPA check, the upload to App Store Connect and its
  processing. Archive signing is `adhoc`, the default: a team with no
  registered device cannot make the development profile `automatic` needs.
- Builds are released regularly and installed and played on real devices
  through TestFlight (decision 1895).
- A release can also be signed and packaged on the owner's Mac
  (`docs/TESTFLIGHT_LOCAL.md`). Xcode Cloud is deferred
  (`docs/XCODE_CLOUD_ONBOARDING.md`).
- Signing is automatic through the App Store Connect API key. The key and its
  IDs are secrets in the GitHub environment `testflight`. The Team ID and app
  ID are variables there; GitHub does not mask variables, so they appear in the
  public workflow logs (they are public identifiers).
- The unsigned archive and the dry run do not prove signing, upload or
  TestFlight; only a real `testflight.yml` run with the Apple account can, and
  it proves at most the upload, not TestFlight installation.
