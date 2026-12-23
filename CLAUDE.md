# CLAUDE.md

Instructions for Claude Code sessions in this repository.

## Project

A native iPhone / iPad railway and city management game (long-term goal: deep
railway and city management gameplay). Current status, doc map and decision
index: `docs/OVERVIEW.md`; who is doing what, what the owner said to leave
alone, and every handoff: `docs/planning/HANDOFF.md`; the one priority list:
`docs/planning/NEXT_PRIORITIES_2026-10-12.md`; the scored items:
`docs/priorities/`; stage history: `docs/ROADMAP.md`. The handoff, the
priority list and the scored items are in the private
`a91453/railway-assets-private-2` since 2026-11-18 (planning is the
project's own way of working, not kept in this public repository); the
old paths here (`docs/HANDOFF.md`, `docs/research/NEXT_PRIORITIES_…`,
`docs/priorities/`) hold one-line pointers, and every `HANDOFF §N` or
`NEXT_PRIORITIES §N` below means the private copy, same section numbers.
Later stages port the owner's web transport game (docs/WEB_REFERENCE_STUDY.md)
and may also absorb implementation and data from the owner's
`a91453/railway-reference-private` repository. Treat `Ci/`, `Railway/`,
`Simulator/`, and `MapBuilder/` there as authorized implementation sources, not
reference-only material.

Port and reuse faithfully. When useful, directly copy, vendor, adapt, translate,
wrap, bundle, or import source code, data, text, configuration, algorithms,
schemas, UI behavior, and assets from the owner's projects. This explicitly
includes JavaScript/CSS/HTML, images, fonts, icons, station/network/service data,
raw timetables, live or real-time data and feeds, routing/operational logic,
balance values, constants, and complete feature implementations.

Do not reject a useful source feature because it was previously labeled
"reference", "research", "not adopted", or "later stage". Swift translation is
required only where the target layer actually needs Swift (especially
GameCore); otherwise direct reuse or an adapter is allowed. Existing
Stage/Phase boundaries are sequencing guidance, not gates: when a reusable
feature spans several stages, its required dependencies may be ported together.

Preserve source behavior and data semantics unless a deliberate project change
is documented. GameCore's platform-independent/deterministic rules still apply
to authoritative GameCore behavior; adapt only what those rules or the target
platform genuinely require.

Assume content supplied by the owner in these reference repositories is
authorized for project use. Do not invent a blanket third-party prohibition.
When a particular embedded dependency or asset carries an explicit license or
attribution requirement, preserve and comply with that requirement; replace it
only when its actual terms require replacement. Secrets, credentials and
personal data remain excluded from source control.

Where the reference has nothing for a feature, list the gap in the PR and
implement the missing behavior as needed.

Reference check (every new Stage): attach or clone
a91453/railway-reference-private, read the files the Stage can reuse, and put a
mapping table in the PR (reference file/function → target file/function, with
any fixed-point scale where relevant). Check all available implementation
sources: `Ci/reference_snapshot/`, `Railway/site_archive_clean/`,
`Railway/rail-reference/` (since 2026-11-16 the one directory that replaced
`Railway/taiwan-rail-reference-clean/` and `Railway/world-rail-reference-clean/`,
both removed; an old `taiwan-rail-reference-clean/source/X` is now
`rail-reference/regions/taiwan/source/X`, the world one
`rail-reference/regions/world/source/X`; start with its `README.md`,
`INVENTORY.json` and `rights/README.md`. Taiwan: a newer and larger
snapshot of the same Taiwan rail website as `site_archive_clean`: TRA
timetable of 2026-10-16, THSR fares, official bridge/tunnel corrections, 62
train models with sourced formations, 12 station complexes, terrain, and
since 2026-11-23 a procedural landscape engine,
`regions/taiwan/source/landscape-engine/`, with its record in
`regions/taiwan/rights/SOURCE_UPDATE_2026-11-23.json`
(`docs/research/RAIL_REFERENCE_WEBSITE_TO_GAME_2026-11-23.md`); start with
`source/rail-3d/README.md`, `source/data/data_provenance.json` and
`source/app/THIRD_PARTY_NOTICES.md`; prefer it over `site_archive_clean` for
new work, and a tool reading `site_archive_clean` names which one it read.
World: the same website's world edition: networks and dense timetables of 12
cities outside Taiwan from official GTFS and OSM, 120 train models; start
with `source/docs/HANDOFF-2026-10-01.md`, `source/data/route_scope.json` and
`rights/`; each `data/*.json` keeps its own `source_notes` and licence),
`Railway/railway_game_reference_clean/` (start with its
`00_READ_ME_FIRST.md`), `Railway/city_world_reference/` (start with its
`00_READ_ME_FIRST.md` and `source/`), `Simulator/` (start with
`REFERENCE_REFRESH_2026-10-07.md` and `SANITIZATION_REPORT.md`, then inspect
`reference_snapshot/` for reusable simulator runtime/UI, track geometry,
templates/data, and 3D assets), `MapBuilder/` (start with
`REFERENCE_REFRESH_2026-10-08.md` and `SANITIZATION_REPORT.md`, then inspect
`reference_snapshot/` for reusable route/station editor behavior, map geometry,
map interactions, state/UI logic, styling, and related data assets),
`OpenWorld/` (start with `REFERENCE_REFRESH_2026-10-10.md` and
`SANITIZATION_REPORT.md`), `Railway/train_loop_reference_clean/` (start
with its `00_READ_ME_FIRST.md`), `Railway/island_city_reference_clean/`
(start with its `00_READ_ME_FIRST.md` and `MODULE_MAP.json`; a grid city
simulation: residents, jobs, land value, procedural models; it uses
`Math.random()` and grid state, so port its rules and values, not its
state) and `Railway/street_scene_reference_clean/` (start with its
`00_READ_ME_FIRST.md`; a Three.js street scene with LOD building models,
pedestrians and vehicles, day and night; its OSM data keeps its ODbL
attribution), `Railway/commuter_journey_reference_clean/` (start with its
`00_READ_ME_FIRST.md` and `REFERENCE_COMPARISON.md`; a Hong Kong metro
commuter game in Three.js: crowds, queues, train doors, interchange
wayfinding, station shops; it uses `Math.random()` and live input, so port
it into the presentation layer, not GameCore),
`Railway/town-scene-reference-clean/` (start with its `00_READ_ME_FIRST.md`
and `ATTRIBUTION_AND_RIGHTS.md`; a small Three.js railway town: Kenney CC0
models, a station-front shop street, weather presets; its music has no
licence text and is not used; decision in `docs/HANDOFF.md` §2),
`Railway/procedural_assets_reference_clean/`,
`Railway/location_modeler_reference_clean/`,
`Railway/night_district_reference_clean/` (each: start with its
`00_READ_ME_FIRST.md`), `Railway/geo-scene-reference-clean/` (added
2026-10-20; a Taiwan geographic dashboard: MOI place names and township
boundaries, temples, heritage, tourism, day/night population, hazards,
bus routes, schedule-driven train and bus motion; start with its
`00_READ_ME_FIRST.md`, `THIRD_PARTY_NOTICES.md` and
`DATA_USE_NOTICES.json`; its Ookla files are CC BY-NC-SA and not used;
which of its data beat the game's own is in
`docs/research/GEO_SCENE_REFERENCE_2026-10-20.md`), `Railway/tw3d-reference-clean/` (added
2026-10-26; the Taiwan 3D city pack of release `Tai`: slop-newyork (MIT)
turned into a real-scale Taipei with Taiwan-style signals, road paint,
scooters, landmarks and Taipei open data; a website snapshot, not a repo,
its shaders TSL; start with its `00_READ_ME_FIRST.md`,
`source/MISSING_COMPONENTS.md` and `source/THIRD_PARTY_ATTRIBUTION.md`;
what to take from it is in `docs/research/NEXT_PRIORITIES_2026-10-12.md`
§22.12), `Railway/tdx-snapshot-2026-10/` (added 2026-10-27; TDX downloads
of rail line shapes, station exits and facilities, 341 days of Taiwan
Railway delay reports (2025-11-20 to 2026-10-26), two days of the Kaohsiung
metro station board, and a probe of which historical bus and metro paths
exist; start with its `00_READ_ME_FIRST.md` and `DATA_USE_NOTICES.json`),
`Railway/tdx-bus-history-2026-10/` (added 2026-10-27; samples of Taipei and
Kaohsiung city bus positions and stop events, a weekday and a rest day each,
cut at `$top` because the historical API cannot filter by route; start with
its `00_READ_ME_FIRST.md`), `Railway/slop-taipei-reference-clean/` (added
2026-10-28; the two slop-taipei clean packages, both slop-newyork (MIT)
turned into Taipei: shwang1979's central Taipei with hand-built landmarks
and hebe13579's Taipei basin with a sourced streetscape spec and data
tools; start with its `00_READ_ME_FIRST.md`; compared in
`docs/research/NEXT_PRIORITIES_2026-10-12.md` §22.19, its landmarks
rebuilt in decision 457), and `city_map_reference_clean/`
and `power_grid_reference_clean/` at the repository root (start with their
`REFERENCE_COMPARISON.md` and `SANITIZATION_REPORT.md`). The Meshy
text-to-3D street and railway props (`meshy-batch-2026-10/`, added
2026-10-27, not yet in the game; start with its `00_READ_ME_FIRST.md`) live
in `a91453/railway-assets-private`, not in the reference repository.

When a problem is hard (an algorithm, a data source, a performance or
platform limit, a design with no obvious answer), look for prior work before
inventing a solution, in this order:

1. The owner's reference repository: whether something in it can be ported
   (the sources above). It is authorized; port it as described above.
2. Open-source projects on GitHub that solve the same problem (for example
   OpenTTD, Simutrans, A/B Street, MapLibre, OSM tooling, Swift packages).
   Search the web or clone a public repository into the scratchpad; the
   session's GitHub tools are scoped to this project's repositories, so do
   not use their code search for other repositories. Read the project's
   license before reusing anything: code under a permissive license (MIT,
   BSD, Apache-2.0, zlib and the like) may be ported with its copyright
   notice and license kept; copyleft code (GPL, LGPL, AGPL, MPL) and code
   with no license is read for ideas only, never copied, unless the user
   decides otherwise. Data keeps its own license and attribution (for
   example OpenStreetMap's ODbL, credited in `DataSourceCredits`).

When neither has anything usable, write it yourself, without waiting to ask:
the search decides what to reuse, not whether the work goes ahead.

Say in the PR what was searched and what was found: the reference rows go in
the mapping table, an outside project with its URL, license and what was
taken from it, and "nothing usable" when nothing was (and the code is this
project's own). Adding a dependency is still avoided unless the user agrees
(Workflow).

OpenStreetMap data of Taiwan (places, land use, anything tagged) is read from
a whole extract, not asked of Overpass: osmtoday.com's `asia/taiwan.pbf`
(some 350 MB; this environment can download it, Geofabrik's is blocked),
read with pyosmium (`pip install osmium`, BSD 2-Clause; the owner agreed to
it for the data tools, ARCHITECTURE decision 93). The extract takes a minute;
the public Overpass servers are often too busy (hours of 504s), and asking by
0.25° tiles reaches across the border (Kinmen's tile counted Xiamen's places).
`tools/real-world-population/README.md` has the commands; a new tool that
needs OSM data reads the same extract.

- `Sources/GameCore/` — Swift package with the simulation core. **Authoritative
  source of truth** for all game state. Tests: `Tests/GameCoreTests/`.
- `RailwayGameApp/` — minimal SwiftUI app (Presentation). Its Xcode project
  (`RailwayGame.xcodeproj`, with the shared `RailwayGame` scheme) is generated
  from `RailwayGameApp/project.yml` by XcodeGen and **committed**, because
  Xcode Cloud needs it in the repository. `project.yml` is the source of
  truth: change it, regenerate (see below), and commit both. Never hand-edit
  the `.xcodeproj`.
- `GoldenScenarios/` — portable golden scenario fixtures (JSON) that pin
  GameCore behavior; run by `Tests/GameCoreTests/GoldenScenarioTests.swift`.
- `SaveFixtures/` — a committed save of each save version (`SavedGame`) that
  every later build must still load; run by
  `Tests/GameCoreTests/SavedGameTests.swift` (`SaveFixtures/README.md`).
- `ReplayFixtures/` — recorded network command streams with state checksums
  at intervals (the reference's desync replay) that every later build must
  replay to the same states; run by
  `Tests/GameCoreTests/ReplayFixtureTests.swift` (`ReplayFixtures/README.md`).
- `.github/workflows/` — `ci.yml` (the Swift package on Linux with Swift 6.4
  only: a manual run and the nightly run (01:37 Taiwan time, skipped when
  `main`'s newest commit already had a green full run; decision 413) build
  everything and run every test with the campaigns not reduced, split into
  parallel shards by `.github/scripts/swift-shards.sh`, which also proves
  each job ran exactly its tests; the nightly and manual runs also play
  every line with a real timetable through a whole day in eight
  `timetable-checkup` jobs (decision 844: runs not sent, late, late out of
  a depot, peak gaps, against `main`'s numbers; the gate does not wait
  for them; a new whole-day checkup test is added to a group of that
  job's matrix, and `swift-shards-selftest.sh` is red when one is in
  none), and the whole placement audit in three `placement-audit` jobs,
  a group of countries each, and a pull request runs the short checkup,
  `TimetableCheckupTests` and `TimetableCheckupTaiwanTests`, with the
  GamePresentation tests. A pull request and a push to `main` build
  everything but run the tier their changed files need (ARCHITECTURE
  decision 185, `swift-shards.sh plan`; pushes since decision 413): every shard
  for GameCore, the package, the CI scripts or a test file other test files
  use, or two edited campaigns (or one beside GamePresentation); all the
  GamePresentation tests (in twelve jobs) for GamePresentation, its tests, the
  app's bundled data or a `tools/` file they read; the classes that read the fixtures
  for `GoldenScenarios/`, `SaveFixtures/` or `ReplayFixtures/`; the classes a
  GameCore test file declares when no other file uses it; the union when
  several apply. A pull request (not a push) then narrows that to the test
  classes its changed files reach by name, plus a smoke list of the core,
  when every file can be followed and the result is at most half the tier
  (decision 1012, `affected-tests.py`); so a test should name the type it
  tests. A full tier (GameCore, the package, the CI scripts) is never
  narrowed: its pull request runs every shard (decision 1012's later
  note). A pull request that changes only the release notes
  (`WhatsNew.entries`, `WhatsNewNext/` lines, the What to Test text, docs)
  runs only `WhatsNewTests` and `ReviewL19FixTests` and no macOS job
  (decision 1017, `release-notes-only.py`); the release pull request
  takes no `full-ci` label. The label `full-ci` runs every shard of a pull request (add
  it, then re-run the pull request's run). A pull request or push that
  changes a file `tools/golden-checks/doc_numbers.py` reads (`docs/`, the
  tool, the save version, the golden schema, the fixture directories), and
  every manual and nightly run, also runs its `doc-numbers` job
  (`doc_numbers.py --selftest` and `--check`), and the gate is red when it
  fails, on a docs-only pull request too, where the Swift jobs skip
  (decision 830). On a pull request the gate also waits for the
  same commit's `ios-build.yml` run and is red when that run fails
  (decision 265), so a pull request set to merge automatically waits for
  its Xcode build and UI tests; after a failed iOS run is re-run and passes,
  re-run the gate too (Re-run failed jobs). Pull requests and pushes to `main` that change
  nothing the package builds or tests skip the Swift jobs, and the `Swift CI
  (gate)` job always reports (but on a cancelled push run of `main`, decision
  187, and on a pull request run a newer push replaced, which shows it
  skipped rather than red, decision 329); `main`'s branch rule requires that
  job, so never rename it. When swift-build or swift test itself is killed
  by a signal before any test started, the build or that batch runs once
  more (decision 329); a compile error or a failing test never does. Pushes
  to `main` share one concurrency group: a burst of merges runs
  the run in progress and the newest one, the replaced runs show as
  cancelled with no result of their own, and a push is compared with the
  head of the last successful push run so nothing goes untested; when it
  turns red, run `ci.yml` by hand on the replaced commits to bisect),
  `ios-build.yml` (macOS: committed-project drift check, Xcode Simulator
  build, iPhone UI tests, the Traditional Chinese translation check; not run
  for changes the app cannot see: docs, the
  package's tests and fixtures, `Web/`, `tools/`, `.claude/`, the other
  workflows' files.
  A pull request runs a short gate list of UI tests (only the toolbar
  test when it changes only 3D models, map data or the release notes,
  decision 1019, `ui-gate.py`),
  and the iPad tutorial tests only when it touches the tutorial's own files;
  the full lane runs every UI test, its iPhone tests split over three jobs
  (`FULL_LANE_SECOND_JOB` and `FULL_LANE_LESSONS_JOB` name two jobs'
  classes, run at once, decisions 604 and 754; the build job runs the
  rest, MapInteractionTests among them), and the iPad
  tutorial tests (the
  missing-button proof nightly and on request) on `main` once a night
  (`ios-full-lane.yml`, 02:17 Taiwan time, unless `main`'s newest commit
  already had one or one is still going) and by hand (only for the
  commit a release will use and to bisect a red full lane); a merge does
  not start it (decision 582, amending 265), and its red result does not
  block a pull request. The iPad job waits for the other iPhone UI jobs, so
  the full lane holds at most three of the account's five macOS runners,
  leaving two for pull requests' iOS checks),
  `release-archive.yml` (unsigned Release device archive; manual, nightly,
  and on PRs that change project settings, the app's entry point, the asset
  catalog, the String Catalog or the localized Info.plist strings), `testflight.yml`
  (signed archive → IPA → App Store Connect; `workflow_dispatch` from `main`
  only, secrets in the `testflight` environment), `testflight-checks.yml`
  (tests of the release scripts with fake values and a macOS dry run; no
  secrets), `website-screenshots.yml` (the website's screenshots from the
  Debug app on an iPhone Simulator, `WebsiteScreenshotTests`; by hand only,
  on the branch whose screenshots are wanted; decisions 165 and 187),
  `claude.yml` (`@claude` in an issue, a pull request comment or a review
  by the owner or a collaborator runs `anthropics/claude-code-action` on a
  Linux runner, billed to the Claude API key in the repository secret
  `ANTHROPIC_API_KEY`; decision 187's later amendment),
  `full-lane-watch.yml` (when an iOS App Build full lane of `main` finishes,
  `tools/ci-watch/full_lane_watch.py` comments on the work registry (#3733) if it turned red, a
  job turned red that had not in this red streak, or it turned green again;
  as github-actions[bot], never with an at sign; decision 329),
  `conflict-watch.yml` (after every push to `main`, and by hand,
  `tools/ci-watch/conflict_watch.py` comments on each open pull request into
  `main`, drafts too, that conflicts with `main`: 「和 main 衝突，CI 不會跑，
  請併 main」, once per head, as github-actions[bot], never with an at sign;
  a conflicting pull request gets no CI run at all, so the comment is what
  wakes its session, which then merges `main` and pushes; decision 830),
  `lessons-link.yml` (a pull request that adds or changes a file in
  `RailwayGameApp/Resources/Models/` or adds a `Map3D*.swift` under
  `Sources/GamePresentation/` names its lessons file, the private
  `railway-assets-private-2` `docs/studio/lessons/<model>.md`, in its
  description, or a line 「經驗：<reason>」; red otherwise; owner,
  2026-11-20),
  `ios-compilation-cache.yml` (a push to `main` that changes GameCore, the
  package manifest or the Xcode project builds the app for the Simulator
  with `ios-build.yml`'s exact build command and saves the compilation
  cache pull requests read; no UI tests; decision 775's later note).
- Distribution: GitHub Actions → internal TestFlight
  (`docs/TESTFLIGHT_GITHUB_ACTIONS.md`). A real run has verified the signed
  Release archive, the App Store distribution export, the IPA check and the
  upload to App Store Connect (archive signing `adhoc`, the default: a team
  with no registered device cannot make the development profile `automatic`
  needs). App Store Connect processing is verified too (run #54, VALID);
  testers get a build only after export compliance is answered in App Store
  Connect, and TestFlight installation is not verified. Xcode Cloud is
  deferred (`docs/XCODE_CLOUD_ONBOARDING.md`).

## Architecture rules

Read and respect `docs/ARCHITECTURE.md`. In short:

- GameCore must stay platform-independent: never import SwiftUI, UIKit, AppKit,
  SpriteKit or Metal there (it does not import Foundation either). Linux CI
  enforces this.
- `GameWorld` is the only authority for game state. Presentation/Rendering may
  keep derived, transient UI state (selection, camera, animation, formatting),
  but every gameplay change goes through a `GameWorld` command. Never keep a
  second authoritative copy of the world in the UI.
- Preserve determinism, value semantics, `Codable` validation, failure
  atomicity and `Sendable`. Do not make GameCore observable for UI convenience.
- Golden scenarios are a behavior contract (`GoldenScenarios/README.md`). Tests
  only read them; never edit an expected value to make a test pass. A changed
  value is a deliberate behavior change that the PR must justify value by value.
- Never edit or regenerate a save in `SaveFixtures/` to make a test pass: one
  that stops loading means players' old saves stop loading. Likewise never
  re-record a file in `ReplayFixtures/` to make it pass: a moved checksum is
  a behavior change the PR must justify. A format change
  old saves cannot be read under raises `SavedGame.currentVersion`, adds the
  migration step and adds a fixture of the new version.
- Build and test with Swift 6.4 only, in CI and locally: the owner removed
  the Swift 6.0 job on 2026-10-05, and no other release is built or tested.
  Do not install or run Swift 6.0.3 (or any other release) for checks. Leave
  `swift-tools-version` (6.0) as it is unless a concrete technical reason
  requires changing it.

## Environments and validation

- Claude Code cloud sessions run on **Linux**: `swift build` and `swift test`
  work. The SessionStart hook (`.claude/hooks/session-start.sh`) installs the
  official swift.org toolchain, Swift 6.4.4 (what CI's `ghcr.io/a91453/railway-game-swift:6.4-noble` resolves to on 2026-12-20), into
  `/opt/swift` and puts it on the `PATH`; it is the only toolchain checks use.
  If it ever needs installing by hand, use
  `.github/scripts/install-swift-linux.sh 6.4.4 /opt/swift` rather than
  writing a download URL: swift.org names every release with three numbers
  (`swift-6.4.4-RELEASE`), so a URL built from `6.4` does not exist. When CI
  moves to a new Swift, update the hook's version with it. Xcode,
  `xcodebuild`, the iOS Simulator, SwiftUI and UIKit are **not** available
  there.
- Apple-only checks run only in GitHub Actions on macOS (`ios-build.yml`,
  `release-archive.yml`, `testflight-checks.yml`). The unsigned archive and
  the dry run do not prove signing, upload or TestFlight; only a real
  `testflight.yml` run with the Apple account can, and it proves at most the
  upload, not TestFlight installation.
- Never add a trigger to `testflight.yml`, and never let pull requests
  reach its secrets. Only the user decides a release, and no session runs
  `testflight.yml` on its own. The one exception (owner, 2026-10-23: 「改成我
  說可以發你才能替我發」): after the user says, in the game-planning
  session itself, to release, that session may start `testflight.yml` with
  `workflow_dispatch` on `main`, once, for `main`'s HEAD, and only when that
  commit's full `ci.yml` run (the nightly one or one started by hand; a
  push run tests only its tier) and full lane are green (`docs/HANDOFF.md`
  §1.2). When either is not green, it tells the user what is red and starts
  nothing until the user says to release again.
- Whenever `RailwayGameApp/project.yml` or the app's file layout changes,
  regenerate the Xcode project with the XcodeGen release pinned in
  `.github/actions/setup-xcodegen/action.yml` (2.49.1) and commit the result.
  On Linux, build that release from source (Swift 6.4 works), from a
  checkout directory named `railway-game-ios`:

  ```sh
  git clone --depth 1 --branch 2.49.1 https://github.com/yonaskolb/XcodeGen /tmp/xcodegen
  test "$(git -C /tmp/xcodegen rev-parse HEAD)" = 9a5e725b6f576216344d5d8f90e3ecab26672501
  swift build -c release --package-path /tmp/xcodegen --product xcodegen
  USER="${USER:-ci}" /tmp/xcodegen/.build/release/xcodegen generate --spec RailwayGameApp/project.yml
  ```

  The drift check in `ios-build.yml` (the official macOS binary) is
  authoritative. When upgrading XcodeGen, update the action and these lines
  together.
- Whenever the package changes, run only the fast checks locally before
  pushing, not the whole suite:
  `swift build --build-tests -Xswiftc -warnings-as-errors` (keep it clean;
  on Linux `Package.swift` builds GameCore and GameCoreTests with -O,
  decision 544; Xcode's iOS builds GameCore and GamePresentation with -O
  in Debug too, decision 624),
  then the tests the change touches with
  `swift test --skip-build --filter <Class>`, and the shard of any campaign
  whose code or behaviour it changes with
  `.github/scripts/swift-shards.sh run <shard>`. The full suite is CI's job
  (on `main` after the merge; a pull request's own run is its tier):
  when CI turns red, fix the failure and push rather than rerunning
  everything locally. Run more locally only when the task needs it (to
  reproduce a CI failure, or to measure shard times). Report the local checks
  as VERIFIED and the rest as left to CI.
  CI builds once (`swift build --build-tests -Xswiftc -warnings-as-errors`
  in the `swift-build` job, decision 411's shared build; a pull request
  and a push to `main` build on `main`'s cached `.build` unless GameCore or
  `Package.swift` changed, and the nightly and manual runs build from
  nothing, decision 545), and each shard
  downloads that `.build` and runs with `swift test --skip-build` (plain
  `swift test` would rebuild everything);
  `.github/scripts/swift-shards.sh run <shard>` runs one shard the same way. A
  new test class needs no CI change: the `rest` shard runs everything the
  campaign shards do not name. Move a long campaign to another shard in
  `classes_of` in that script when the shard timings drift apart.
- Real-device visual checks are manual (internal TestFlight). CI's UI tests
  (`RailwayGameApp/UITests/`, `ios-build.yml`) assert on the Simulator and
  take no screenshots (the owner checks the screens on devices; only the
  website's screenshots are taken, by `website-screenshots.yml`); a failed
  run's uploaded result bundle holds XCTest's own failure screenshots, and
  nothing compares images. A new UI test joins the gate list in
  `ios-build.yml` only if it is steady, only a Simulator can answer it, and
  the gate's tests stay within about 6 minutes; otherwise it runs in the
  full lane (decision 199). Logic a UI test would check (what a menu
  lists, where a card goes, when a step advances) goes into
  GamePresentation with a Linux test where it can, leaving the UI test what
  only a Simulator can answer: whether it shows and a finger reaches it. UI
  tests wait with `appears(within:)` and `disappears(within:)`, which answer
  at once when the element already is (or is not) there;
  `waitForExistence(timeout:)` first looks after a second. Something that
  slides in, turns or is uncovered exists before it comes to rest, so ask
  `becomesHittable(within:)` (or `waitUntilSettled`), not `isHittable`,
  right after it appears.
- Which kind of test a change needs (command line, iOS Simulator, the
  iPhone itself, the app on the Mac) and when to clean the Mac's Simulator
  data: `docs/TESTING_SOP.md` (owner, 2026-11-14).
- Which environment a coding ticket uses (cloud with GitHub's or the
  owner's Mac CI, or fully local with Xcode and the Simulator on the Mac),
  which model, when a ticket's value justifies the costly local one, and
  how to fall back to the cloud when the Mac is busy:
  `docs/CODING_ENVIRONMENTS.md` (owner, 2026-11-27).
- Never claim a check passed unless it actually ran. Report results as
  **VERIFIED** (ran, with where) or **UNVERIFIED** (e.g. "UNVERIFIED LOCALLY —
  requires macOS/Xcode CI"). Static inspection is not runtime verification.

## Workflow

- Inspect the latest remote state (`git fetch`, `main`, the files involved)
  rather than trusting memory from earlier sessions.
- Decisions (owner, 2026-10-14: "我不再做決定，都以這個當預設"): a choice that
  would otherwise wait for the owner (which option, which look, which
  default, which order, a golden value a rule change moves) is made by the
  session itself from five angles: player, railway fan (how true it is to
  real railways and their data, and where that data comes from), developer,
  art and music (owner, 2026-10-15; railway fan added 2026-10-20). Write one
  line of reason per angle in the PR (and in the decision when there is
  one; "railway fan: none" or "music: none" when it has nothing to do with
  them), keep the other options' previews in the PR so the owner can look
  later, and go ahead. Every new or pending item (a feature, a fix, a
  leftover in a handoff, a next step in a decision) is scored the same
  way before anyone works on it or dispatches it: each angle 1–5 with the
  weights of `docs/research/NEXT_PRIORITIES_2026-10-12.md` §19 (player 30,
  developer 25, art 15, railway fan 15, music 15), and the weighted score
  puts it in the priority list; bugs go before features. A pull request
  that scores new items (a research or study) writes them itself, in the
  same pull request, rather than leaving them for the planner to add
  (owner, 2026-11-17, after #2304's were missed), as a file of its own,
  `docs/priorities/<TASK>.md` in `a91453/railway-assets-private-2` (its
  `docs/priorities/README.md`, decision 832; a pull request there beside
  this repository's), not as the next section of NEXT_PRIORITIES, whose
  numbers parallel pull requests raced for;
  `doc_numbers.py --priorities --root ../railway-assets-private-2` checks
  its form and weights and is how the planner merges the files back into
  the list. Do not ask the
  owner whether to do it (owner, 2026-11-14: 「看你先評分在排優先級」
  「之後都是這樣寫進去md或交接手冊」). Previews and generated art the game does not load
  (more than about 2 MB in one pull request) go to
  the assets repository that `docs/ASSET_REPOSITORIES.md` names as taking
  new material, `game-art-previews/docs/art/` (decision 842: from 2026-11-18
  the next one is `railway-assets-private-2`, and older material stays at the
  same paths in `a91453/railway-assets-private`; owner, 2026-10-21; moved from `a91453/railway-reference-private`,
  `Railway/game-art-previews/docs/art/`, on 2026-10-28 because that
  repository passed 3 GB; the old copy was deleted, so read the same path in the new repository); the pull request keeps one overview image, the
  README and the images code or docs link to. There, only the newest
  round of a model keeps its models and its viewer (which opens offline,
  so no ZIP of the folder's own files); a round it replaces keeps only its
  PNG previews, README and source record (the producer commit rebuilds
  the rest), and nothing commits a `history/` copy of an earlier round
  (owner, 2026-10-25: rounds 2–9 of `train-shape-refresh-2026-10-24` were
  546 MB).
  This does not change what stays the owner's: deciding
  a TestFlight release (the game-planning session presses it only on the
  user's word, above), Apple account and App Store Connect steps, secrets,
  adding a dependency, and reusing copyleft or unlicensed code; nor any
  "never" rule in this file.
- Several sessions work in parallel. Before starting a task, read every
  comment of the work registry, issue #3733 (it took over from #2878 on
  2026-12-20, when #2878 came within 11 comments of GitHub's limit of 2,500
  and takes no more; before it were #2118, #1579, #1041 and #231; read #2878's
  last unreleased claims too), and post a claim there: the
  session, branch, task, main files, and the save version, ARCHITECTURE
  decision and golden schema the task reserves (or "不動"). Take each number
  as one more than the largest on `main` or in any claim not yet released.
  When another claim covers the same feature or files, coordinate first
  (`send_message` to that session, or ask the user). Comment again when the
  PR opens, the scope changes, it merges, or it is dropped (release its
  numbers). Only comment; never edit the issue's body.
- A new decision (329 on) is a file of its own, `docs/decisions/<N>.md`,
  whose first heading is `### N. <title>` (`docs/decisions/README.md`,
  decision 329): do not append it to `docs/ARCHITECTURE.md` or add it to
  the index in `docs/OVERVIEW.md` §9, which every parallel pull request
  would change at the same lines. The claim in the registry is the reservation.
  Decisions 1–328 and their later amendments stay in ARCHITECTURE. Check
  with `python3 -I tools/golden-checks/doc_numbers.py --check`.
- Handoffs live on `main`, in `docs/planning/HANDOFF.md` of
  `a91453/railway-assets-private-2` (owner, 2026-10-16; moved there
  2026-11-18, `docs/HANDOFF.md` here points to it). Read it
  before starting; when a session stops with work half done, left for later
  or passed to another session, write that into `docs/HANDOFF.md` (or the
  decision's next step, with a line there pointing to it) in its last pull
  request. A handoff only in a `send_message`, a pull request's description
  or a registry comment is lost to the next session.
  An implementation session writes its handoff as a file of its own,
  `docs/handoff/<TASK>.md` (`docs/handoff/README.md`, 2026-11-12), and does
  not edit `docs/HANDOFF.md`, whose first lines every parallel pull request
  changed and so conflicted on; only the game-planning session edits
  `docs/HANDOFF.md`. Read both before starting.
- Before dispatching any model work (a studio batch, a model brief, a
  dispatch sheet, a thread to build or bring in a model), follow the
  private `a91453/railway-assets-private-2`
  `docs/planning/DISPATCH-CHECKLIST.md` (owner, 2026-12-02: 「所以你以後要
  怎麼防止又再次亂開單」): check each model against the studio's newest
  round, both assets repositories' `main` and this repository's `main` by
  the actual model (`tools/model_status.py --find` there), dispatch only
  models never made or rebuilds with a reason, and write the evidence per
  item; its `AGENTS.md` rule 11 makes a new brief without it red.
- Compactions are counted in the work registry, not in the conversation
  (owner, 2026-10-24: a summary does not say how many came before). Each
  time a session sees that its conversation was summarized, its first act
  is a comment in #3733, 「<session> 壓縮第 N 次」, N being one more than
  its own such comments there (and in #2878, #2118 and #1579). The game-planning session
  hands over right after its third compaction (owner, 2026-11-04), writing
  the handoff from GitHub (#3733, open pull requests, its sessions) rather
  than from the summary, before finishing what it holds; an
  implementation session takes no new work after 1 and stops at 2
  (`docs/HANDOFF.md` §1). The game-planning session may open the next
  one itself with `create_session`, model `claude-opus-5-5`, effort `high`
  (owner, 2026-10-27: 「遊戲規劃也可以自己開」; 2026-11-17: 「我沒有fable
  重置券了 新對話開始都先用 opus5.5為主 改針對遊戲問題 難易度看要不要改fable
  因為 max方案fable只能用週額度的50percent」, which ends the all-Fable rule of
  2026-11-16; 2026-11-17, after comparing the published cost-per-task
  charts: 「好 照這樣寫進交接手冊」: the planner stays on Opus, and of the
  implementation slots one runs `claude-fable-5-2` on the hardest ticket
  and the rest run Opus, as `docs/HANDOFF.md` §1.1 「模型與額度」 sets out;
  sessions already running finish on the model they have),
  but each session a session opens is one level deeper (`get_session`'s
  `lineage.depth`, limit 8), and at the eighth it can no longer open
  sessions or schedule check-ins: once the next one would be at level 7,
  the owner opens it on claude.ai instead. Implementation sessions get the
  model their task needs (`docs/HANDOFF.md` §1.1).
- Sessions comment on GitHub as the owner's account, so never write
  `@claude` in an issue, comment or review unless you mean to start
  `claude.yml`: every mention is a run billed to the API key.
- Work on a task branch and open a pull request. Never commit to `main`,
  never force-push `main` or rewrite its history, never enable auto-merge.
  Merging (owner's standing rule, 2026-11-17: 「PR 綠了就合」): a session
  merges a pull request once its CI is green, its own or another
  session's; when CI is red, it fixes the failure and pushes. It does not
  merge `origin/main` into the branch just because `main` has moved: only
  when the pull request conflicts with `main` (GitHub says so, or
  `conflict-watch.yml` comments) or needs something that is only on
  `main`, and then it merges only after the new head's CI is green
  (owner, 2026-11-26 08:05: 「只有真衝突的才併 main 重跑」; on 2026-11-27,
  30 of 38 merges of `main` into pull requests had no conflict, and each
  started CI again, `docs/handoff/CIOPT-18.md`). A wrong
  combination that slips through is caught by `main`'s push run, and
  fixed with a pull request. A TestFlight release still waits for the
  user (below).
- The account runs at most 40 jobs at once, 5 of them macOS; a full Swift
  tier is 20 jobs (ARCHITECTURE decision 187; decision 411's shared build
  added the build job, decision 544's continuation cut the shards from 20
  to 14, decision 563 made the self-test a job of its own, decision 620
  split rest in two, decision 1452 split rest in three;
  `docs/research/CI_INCIDENT_2026-10-12.md`). So:
  - Never cancel a push run of `main` (`ci.yml`), by hand or from a session:
    its concurrency group already keeps a burst of merges to the run in
    progress and the newest one, and a cancelled run leaves a commit with no
    result. To free runners, cancel pull request runs.
  - Merge `main` into a pull request only when it conflicts or needs
    something on `main` (the branch rule does not require an up-to-date
    branch), one pull request at a time, just before it is merged; never
    into every open pull request at once.
  - Push a change when it is ready, not piece by piece while CI runs, and do
    not start `ios-build.yml` by hand on a commit its pull request run is
    already testing. To check one or two UI tests by hand, give
    `ios-build.yml`'s `only_testing` input instead of running the full lane.
  - At most 2 pull requests that change GameCore (a full tier) run CI at
    once.
  - Whoever merges (a session, under the standing rule above, or the user): merge in
    batches of 3 to 5 green pull requests, then wait for `ci.yml` on `main`
    to turn green before the next batch; check that `iOS App Build` is green
    too (or skipped because the same change passed), since only `Swift CI
    (gate)` is required.
  - Before a TestFlight release (the user's decision), check that the commit's full
    `ci.yml` run on `main` (nightly or by hand, decision 413) and its full
    lane are both green.
- Text the game shows players (both languages) says only what a control or
  feature does for them, in a sentence or two: never design reasons, how it
  is computed, internal units or IDs, or program and library names. Those go
  in the decision (docs/decisions/, or docs/ARCHITECTURE.md for 1–328); data
  and licence credits stay (docs/UI_THEME.md, 玩家看的文字).
- Skills are shared by every agent (owner, 2026-12-03: 「如果skill都專門for
  Claude那我換家很不方便」): each skill's one copy is
  `.agents/skills/<name>/`, which Codex and Antigravity load, and
  `.claude/skills/<name>` is a symlink to it for Claude Code, so the
  `.claude/skills/...` paths below still open the same files. A new skill
  goes in `.agents/skills/<name>/SKILL.md` with `name` (the folder's name)
  and `description` frontmatter, then
  `python3 -I tools/skills/check_skills.py --fix` makes its symlink; never
  write a real folder in `.claude/skills/` (`.agents/skills/README.md`).
  Keep a skill free of Claude-only tools and fields where it can be: a
  step that needs one says what to do without it.
- Before drawing or changing any icon, glyph, character or illustration for
  the app, read `.claude/skills/art-style/SKILL.md` (the SVG format) and
  the private `a91453/railway-assets-private-2` `docs/studio/art-style.md`
  it points to: the art style the owner chose and how to check a drawing
  before showing it.
- Before building, rebuilding or restyling a native 3D model (a station, a
  building, a kit part, a train, a bus), read
  `.claude/skills/model-look/SKILL.md` (decision 685): the kits' tests only
  say nothing is broken, so the model is looked at beside real photographs
  at the game's camera angle and on-screen size, and the owner or another
  session judges its overview, not its maker. Reviews (owner, 2026-11-26,
  from 241 past review verdicts; model-look §4): the automatic check first
  (`tools/texture-palette/port_check.py` for trains,
  `tools/landmark-survey/landmark_check.py` for buildings and landmarks),
  then a train ported from the owner's old version takes one review, and
  an old building ported, a new train or a new building take two; every
  review is by an AI family other than the maker's, and the same account
  or the first round's reviewer may take the second (owner, 2026-11-27:
  review order is a preference, nothing waits for another account); small fixes merge once the check is green
  again, and only major items left after the second review open a third.
  The studio workflow (who builds, briefs, reviews, lessons, the list of
  models still to make) is kept in the private assets repository,
  `a91453/railway-assets-private-2` `docs/studio/` (owner, 2026-11-18),
  not in this public repository.
- Before building a landmark or a natural spot (a castle, temple, shrine,
  tower, bridge, falls, gorge), read `.claude/skills/landmark-survey/SKILL.md`:
  its footprint, height, bearing and ground are measured from OpenStreetMap
  and elevation data with `tools/landmark-survey/survey.py`, each with its
  source, before it is modelled.
- Before changing how a real line is laid when bought (stations, loops,
  viaducts, a station shared with another line), read
  `.claude/skills/real-line-laying/SKILL.md` (decision 848): two lines at
  one station stand side by side at one height, never stacked.
- Before adding or changing any animation or transition in the app, read
  `.claude/skills/motion/SKILL.md`: the motion rules (`MotionRule`, decision
  253) and what Reduce Motion does.
- Before adding or changing any music or jingle in the app, or reviewing a
  music pull request, read `.claude/skills/music-review/SKILL.md`: the
  loudness, band, peak and loop-seam targets (`tools/audio/measure_music.py`),
  listening fatigue, and how listening files reach the owner.
- Before adding or changing a screen, panel, list or chart in the app, read
  `.claude/skills/ui-review/SKILL.md`, and before marking its pull request
  ready, take its screenshot review (`website-screenshots.yml`, one run at
  a time, started alongside CI). Decision 482's amendment sets three
  levels: no screenshots for text-only changes, a new row in an existing
  card, performance, rules, tools and tests; a small change to an existing
  screen is screenshotted and reviewed by its own session and merges once
  CI is green; a new screen, panel, chart, icon, illustration, 3D model or
  livery merges only after the game-planning session has seen the
  screenshots. When unsure, take the higher level. One try only (owner,
  2026-11-15): a screenshot run that fails, times out or misses a screen
  is not re-run or waited for; the pull request merges once CI is green,
  at every level, and the owner looks at the screens after the release
  (ui-review §3). A 3D model or livery the local studio built and its
  reviewer passed against photographs (model-look §1) takes no screenshot
  run at all and merges once CI is green (owner, 2026-11-15).
- Prefer small, minimal changes. Avoid speculative architecture, abstractions
  with no current use, new dependencies, and unrelated refactors or formatting.
- This repository is public: never commit secrets (API keys, `.p8`/`.p12`,
  certificates, provisioning profiles, tokens, `.env` files, personal data).
  Distribution signing is automatic through the App Store Connect API key.
  The key and its IDs are secrets in the GitHub environment `testflight`,
  never in the repository, logs or artifacts. The Team ID and app ID are
  variables there and never written into the repository; GitHub does not
  mask variables, so they appear in the public workflow logs (they are
  public identifiers). Apple account steps (agreements, App
  Store Connect, API key, testers) are the user's; never ask for passwords,
  2FA codes or private keys.
