# CLAUDE.md

The rule book for every agent working in this repository. Details that only
some tasks need are in the files it names: read them when the task needs them.

## Red lines

Broken once, these cost players' saves, a release or a leak. No brief,
deadline or red check is a reason to cross one.

1. **Saves, goldens, replays.** Never edit or regenerate a file in
   `SaveFixtures/`, an expected value in `GoldenScenarios/` or a recording in
   `ReplayFixtures/` to make a test pass. A save that stops loading means
   players' old saves stop loading; a moved golden value or checksum is a
   behavior change the PR justifies value by value.
2. **Save version and golden schema** (131 and 79 on 2026-12-23; the code and
   `docs/OVERVIEW.md` §2 have the current ones) stay as they are unless the
   task's claim reserves a new number. A format change old saves cannot be read
   under raises `SavedGame.currentVersion`, adds the migration step and adds a
   fixture of the new version.
3. **Player text in three languages** (English, Traditional Chinese with Taiwan
   usage, Japanese; `tools/translations/README.md`): after changing any, run
   `python3 -I tools/translations/check_terms.py --check`. No workflow runs it.
4. **Docs and decisions**: after changing `docs/`, the save version, the golden
   schema or a fixture directory, run
   `python3 -I tools/golden-checks/doc_numbers.py --check`.
5. **This repository is public.**
   - Never commit secrets: API keys, `.p8`/`.p12`, certificates, provisioning
     profiles, tokens, `.env` files, personal data. The App Store Connect key
     and its IDs live only in the GitHub environment `testflight`, never in the
     repository, logs or artifacts; the Team ID and app ID are never written
     into the repository.
   - New pull requests, commits, code, comments, decisions and public comments
     never name a private repository or give a path on someone's own computer:
     write "the private assets repository" (`docs/ASSET_REPOSITORIES.md` is the
     one place with the names). Older files that do are left as they are
     (decision 1895).
   - Apple account steps (agreements, App Store Connect, API key, testers) are
     the user's; never ask for passwords, 2FA codes or private keys.
6. **Releases are the user's decision.** Never add a trigger to
   `testflight.yml`, never let pull requests reach its secrets, and no session
   runs it on its own. The one exception (owner, 2026-10-23: 「改成我說可以發你才能
   替我發」): after the user says, in the coordinator's own session, to release,
   that session may start it with `workflow_dispatch` on `main`, once, for
   `main`'s HEAD, and only when that commit's full `ci.yml` run (nightly or
   started by hand; a push run tests only its tier) and full lane are both
   green (`docs/HANDOFF.md` §1.2). When either is not, it tells the user what
   is red and starts nothing until the user says to release again.
7. **`main`**: never commit to it, force-push it or rewrite its history, and
   never enable auto-merge. No working session merges a pull request
   (Workflow, Pull requests).
8. **Never claim a check passed unless it actually ran.** Report **VERIFIED**
   (ran, with where) or **UNVERIFIED** (e.g. "UNVERIFIED LOCALLY — requires
   macOS/Xcode CI"). Static inspection is not runtime verification.

## Project

A native railway and city management game for iPhone / iPad and for Android,
both running the same GameCore (long-term goal: deep railway and city
management gameplay). Status, doc map and decision index: `docs/OVERVIEW.md`;
stage history: `docs/ROADMAP.md`.

Planning is kept in the private assets repository, not here (since 2026-11-18;
`docs/ASSET_REPOSITORIES.md` says which repository that is):

- **Read before starting** (decision 1895): `docs/handoff/COORDINATOR-HANDOFF.md`
  there (who is doing what now, the open pull requests, the coordination
  channels) and the specification or handoff files your brief names.
- Look up only when needed: `docs/planning/HANDOFF.md` there, the historical
  archive (some 640,000 characters). The one priority list is
  `docs/planning/NEXT_PRIORITIES_2026-10-12.md`, the scored items
  `docs/priorities/`.
- The old paths here (`docs/HANDOFF.md`, `docs/research/NEXT_PRIORITIES_…`,
  `docs/priorities/`) hold one-line pointers; every `HANDOFF §N` or
  `NEXT_PRIORITIES §N` means the private copy, same section numbers.

### Reuse before inventing

Later stages port the owner's web transport game (`docs/WEB_REFERENCE_STUDY.md`)
and may absorb implementation and data from the owner's private reference
repository. What is in it and where to start: **`docs/REFERENCE_SOURCES.md`**.

- **Port and reuse faithfully.** Everything the owner supplied there is
  authorized: source code (JavaScript/CSS/HTML too), data, text, configuration,
  algorithms, schemas, UI behavior, images, fonts, icons, station, network and
  service data, raw timetables, live data and feeds, routing and operational
  logic, balance values, complete features. Copy, vendor, adapt, translate,
  wrap, bundle or import it.
- Do not reject a useful feature because it was once labeled "reference",
  "research", "not adopted" or "later stage", and do not invent a blanket
  third-party prohibition. Stage/Phase boundaries are sequencing guidance, not
  gates: dependencies that span stages may be ported together.
- Swift translation is required only where the target layer needs Swift
  (especially GameCore); otherwise direct reuse or an adapter is allowed.
- Preserve source behavior and data semantics unless a deliberate change is
  documented; adapt only what GameCore's rules or the target platform require.
- Comply with an explicit licence or attribution requirement of an embedded
  dependency or asset; replace it only when its terms require that. Secrets,
  credentials and personal data stay out of source control.

**Reference check** (every new Stage): attach or clone the reference
repository, check every source `docs/REFERENCE_SOURCES.md` lists, and put a
mapping table in the PR (reference file/function → target file/function, with
any fixed-point scale). Where the reference has nothing, list the gap in the PR
and implement what is missing.

**A hard problem** (an algorithm, a data source, a performance or platform
limit, a design with no obvious answer): look for prior work first, in this
order.

1. The owner's reference repository, ported as above.
2. Open-source projects (for example OpenTTD, Simutrans, A/B Street, MapLibre,
   OSM tooling, Swift packages): search the web or clone a public repository
   into the scratchpad; the session's GitHub tools are scoped to this project's
   repositories, so do not use their code search for others. Read the licence
   first. Permissive code (MIT, BSD, Apache-2.0, zlib and the like) may be
   ported with its copyright notice and licence kept; copyleft code (GPL, LGPL,
   AGPL, MPL) and code with no licence is read for ideas only, never copied,
   unless the user decides otherwise. Data keeps its own licence and
   attribution (OpenStreetMap's ODbL is credited in `DataSourceCredits`).
3. Neither has anything usable: write it yourself, without waiting to ask.

Say in the PR what was searched and found: the reference rows in the mapping
table, an outside project with its URL, licence and what was taken, and
"nothing usable" when nothing was. Adding a dependency needs the user's
agreement.

OpenStreetMap data is read from a whole extract, never asked of Overpass
(`docs/REFERENCE_SOURCES.md`, last section).

### Where things are

- `Sources/GameCore/` — the simulation core (Swift package). **Authoritative
  source of truth** for all game state. Tests: `Tests/GameCoreTests/`.
- `Sources/GamePresentation/` — what the screens show and decide, testable on
  Linux. Tests: `Tests/GamePresentationStandaloneTests/` for a test file that
  uses no other test file's helpers (only `makeWorld` and `testCosts`),
  `Tests/GamePresentationTests/` for the rest. Keep each under 1,000 test
  classes, or Linux runs out of memory building it (decision 1967).
- `RailwayGameApp/` — minimal SwiftUI app. Its `RailwayGame.xcodeproj` is
  generated from `RailwayGameApp/project.yml` by XcodeGen and **committed**
  (Xcode Cloud needs it). Change `project.yml`, regenerate (below), commit
  both; never hand-edit the `.xcodeproj`.
- `Android/` — the Android app (Kotlin, Jetpack Compose, Google Filament 1.82.0
  for the 3D map; `Android/README.md`). It runs the same GameCore through
  `Sources/GameCoreC/` (the C interface) and `Sources/GameCoreJNI/`, so game
  rules are never rewritten in Kotlin.
- `GoldenScenarios/`, `SaveFixtures/`, `ReplayFixtures/` — the behavior
  contracts of red line 1: golden scenarios that pin GameCore
  (`GoldenScenarioTests`), a save of each save version that every later build
  must load (`SavedGameTests`), and recorded network command streams with state
  checksums that every later build must replay to the same states
  (`ReplayFixtureTests`). Each has a `README.md`.
- `.github/workflows/` — **`docs/CI.md`** says what each workflow does, when it
  runs and which tests a change gets.
- Distribution: GitHub Actions → internal TestFlight
  (`docs/TESTFLIGHT_GITHUB_ACTIONS.md`, `docs/CI.md` §5).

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
- Build and test with Swift 6.4 only, in CI and locally; no other release (such
  as 6.0.3) is installed or run for checks (owner, 2026-10-05). Leave
  `swift-tools-version` (6.0) as it is unless a concrete technical reason
  requires changing it.

## Environments and validation

- Claude Code cloud sessions run on **Linux**: `swift build` and `swift test`
  work; Xcode, `xcodebuild`, the iOS Simulator, SwiftUI and UIKit do **not**
  exist there. The SessionStart hook (`.claude/hooks/session-start.sh`)
  installs Swift 6.4.4 (what CI's image resolves to on 2026-12-20) into
  `/opt/swift` and puts it on the `PATH`. By hand, use
  `.github/scripts/install-swift-linux.sh 6.4.4 /opt/swift`, never a download
  URL of your own (swift.org names every release with three numbers). When CI
  moves to a new Swift, update the hook's version with it.
- Apple-only checks run only in GitHub Actions on macOS (`ios-build.yml`,
  `release-archive.yml`, `testflight-checks.yml`).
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
- Whenever the package changes, run only the fast checks before pushing, not
  the whole suite:
  1. `swift build --build-tests -Xswiftc -warnings-as-errors` (keep it clean);
  2. the tests the change touches, `swift test --skip-build --filter <Class>`;
  3. the shard of any campaign whose code or behaviour it changes,
     `.github/scripts/swift-shards.sh run <shard>`.

  The full suite is CI's job: when CI turns red, fix the failure and push
  rather than rerunning everything locally. Run more locally only when the task
  needs it (to reproduce a CI failure, or to measure shard times). Report the
  local checks as VERIFIED and the rest as left to CI.
- Logic a UI test would check (what a menu lists, where a card goes, when a
  step advances) goes into GamePresentation with a Linux test where it can,
  leaving the UI test what only a Simulator can answer: whether it shows and a
  finger reaches it. A new UI test joins the gate list in `ios-build.yml` only
  if it is steady, only a Simulator can answer it, and the gate's tests stay
  within about 6 minutes; otherwise it runs in the full lane (decision 199).
- UI tests wait with `appears(within:)` and `disappears(within:)`, which answer
  at once; `waitForExistence(timeout:)` first looks after a second. Something
  that slides in, turns or is uncovered exists before it comes to rest: ask
  `becomesHittable(within:)` (or `waitUntilSettled`), not `isHittable`, right
  after it appears.
- Real-device visual checks are manual (internal TestFlight).
- Which kind of test a change needs, and when to clean the Mac's Simulator
  data: `docs/TESTING_SOP.md`. Which environment and which model and effort a
  ticket uses, and how to fall back to the cloud when the Mac is busy:
  `docs/CODING_ENVIRONMENTS.md` (models: §3).

## Workflow

Inspect the latest remote state (`git fetch`, `main`, the files involved)
rather than trusting memory from earlier sessions. Prefer small, minimal
changes: no speculative architecture, abstractions with no current use, new
dependencies, or unrelated refactors or formatting.

### Who decides (decision 1895)

- **The session**: details inside its own files (splitting out a helper, names,
  which test cases). Decide from five angles: player, railway fan (how true it
  is to real railways and their data, and where that data comes from),
  developer, art and music, with one line of reason per angle in the PR (and in
  the decision when there is one; "railway fan: none" or "music: none" when it
  has nothing to do with them).
- **The coordinator** (the one Antigravity game-planning session): architecture
  and trade-offs between options, work outside the brief's files, the order or
  splitting of tickets, a threshold, a golden value a rule change moves, a
  compromise in how something looks. Ask on the private discussion issue and
  ring its doorbell (both in `COORDINATOR-HANDOFF.md` §1) with the options and
  your recommendation; keep the other options' previews. Do not ask the owner.
- **The owner**, only for four things: relaxing a timetable checkup budget;
  shipping 1.0 with a red check; letting a Claude session merge a pull request
  (one at a time); and a release, payments, App Store Connect, Play Console or
  a major change of the product. Also the owner's, always: Apple account steps,
  secrets, adding a dependency, reusing copyleft or unlicensed code, and any
  "never" rule in this file.

**Scoring**: every new or pending item (a feature, a fix, a leftover in a
handoff, a next step in a decision) is scored before anyone works on it or
dispatches it: each angle 1–5 with the weights of
`docs/research/NEXT_PRIORITIES_2026-10-12.md` §19 (player 30, developer 25, art
15, railway fan 15, music 15). The weighted score puts it in the priority list;
bugs go before features. Do not ask the owner whether to do it (owner,
2026-11-14). A pull request that scores new items writes them itself, as
`docs/priorities/<TASK>.md` in the private assets repository (its
`docs/priorities/README.md`, decision 832; a pull request there beside this
repository's), not as the next section of NEXT_PRIORITIES;
`doc_numbers.py --priorities --root <its clone>` checks its form and weights.

### Starting: avoid clashes, claim numbers

Several sessions work in parallel. Check three places first (decision 1895); do
not read the whole work registry:

1. every open pull request and the files it changes, drafts too: a draft can
   stay open for weeks (`gh pr list --state open --limit 100 --json
   number,title,isDraft,files`; where only REST works, `gh api` on
   `pulls?state=open` and each one's `pulls/<N>/files`);
2. `COORDINATOR-HANDOFF.md`, for work given out that has no pull request yet;
3. `docs/decisions/` and the newest 30 comments of the work registry, issue
   #3733, for the newest claims and the largest numbers taken.

Then post a claim in #3733, unless the coordinator already did for you: the
session, branch, task, main files, and the save version, ARCHITECTURE decision
and golden schema the task reserves (or "不動"). Take each number as one more
than the largest on `main` or in any claim not yet released. When another claim
covers the same feature or files, coordinate first (through the coordinator).
Comment again when the PR opens, the scope changes, it merges, or it is dropped
(release its numbers). Only comment; never edit the issue's body.

### Decisions and handoffs

- A new decision (329 on) is a file of its own, `docs/decisions/<N>.md`, whose
  first heading is `### N. <title>` (`docs/decisions/README.md`): not appended
  to `docs/ARCHITECTURE.md` or added to the index in `docs/OVERVIEW.md` §9.
  Decisions 1–328 and their later amendments stay in ARCHITECTURE.
- Handoffs live on `main`. Work half done, left for later or passed on gets a
  file of its own, `docs/handoff/<TASK>.md` (`docs/handoff/README.md`; in the
  private assets repository when it is about planning or the studio), in the
  session's last pull request. A handoff only in a `send_message`, a pull
  request's description or a registry comment is lost to the next session. Only
  the coordinator edits `COORDINATOR-HANDOFF.md`.
- An implementation session takes no new work after its first context compaction
  and stops at the second: it pushes its work to a draft pull request and
  writes its handoff. It keeps the count in its pull request's description (or
  its handoff file), not in the work registry (decision 1895).

### Pull requests

- Work on a task branch and open the pull request as a draft; fix red CI and
  push. **No working session merges here** (decision 1895), its own pull
  request or another's, cloud or local, whichever agent: the coordinator checks
  it, marks it ready and merges it. Only the owner makes an exception: a pull
  request the owner names, one at a time, or a time when the owner announces
  that the coordinator is paused and sessions merge their own. Where another
  document or a skill says a pull request "merges once CI is green", read "is
  ready for the coordinator".
- Merge `origin/main` into the branch only when the pull request conflicts with
  `main` (GitHub says so, or `conflict-watch.yml` comments) or needs something
  that is only on `main`, never just because `main` has moved (owner,
  2026-11-26: 「只有真衝突的才併 main 重跑」); it is then merged only after the
  new head's CI is green.
- Commit messages carry no `Co-Authored-By:` line and no signature of an AI
  tool, even when the tool adds one by default, and need no `Agent:` or
  `Claude-Session:` trailer (decision 1895). Who made a commit is told by its
  branch's prefix and its claim.
- Sessions comment on GitHub as the owner's account, so never write `@claude`
  in an issue, comment or review unless you mean to start `claude.yml`: every
  mention is a run billed to the API key.
- Previews and generated art the game does not load (more than about 2 MB in
  one pull request) go to the assets repository `docs/ASSET_REPOSITORIES.md`
  names as taking new material, `game-art-previews/docs/art/` (decision 842);
  the pull request keeps one overview image, the README and the images code or
  docs link to. There, only the newest round of a model keeps its models and
  its viewer (which opens offline, so no ZIP of the folder's own files); a
  round it replaces keeps only its PNG previews, README and source record, and
  nothing commits a `history/` copy of an earlier round (owner, 2026-10-25).

### CI use

The account runs at most 40 jobs at once, 5 of them macOS. How the runs work,
and the coordinator's merging order: `docs/CI.md`.

- Never cancel a push run of `main` (`ci.yml`), by hand or from a session: a
  cancelled run leaves a commit with no result. To free runners, cancel pull
  request runs.
- Push a change when it is ready, not piece by piece while CI runs, and do not
  start `ios-build.yml` by hand on a commit its pull request run is already
  testing. To check one or two UI tests by hand, give its `only_testing` input
  instead of running the full lane.
- At most 2 pull requests that change GameCore (a full tier) run CI at once.
- Never rename the `Swift CI (gate)` job: `main`'s branch rule requires it.

### Text players read

Text the game shows players, in every language, says only what a control or
feature does for them, in a sentence or two: never design reasons, how it is
computed, internal units or IDs, or program and library names. Those go in the
decision; data and licence credits stay (`docs/UI_THEME.md`, 玩家看的文字).

### Skills: read before the work

Each skill's one copy is `.agents/skills/<name>/SKILL.md`, shared by every agent;
`.claude/skills/<name>` is a symlink to its folder, so both paths open the same
file.
Adding or changing one: `.agents/skills/README.md`, then
`python3 -I tools/skills/check_skills.py --fix`; never a real folder in
`.claude/skills/`.

| Before | Read |
| --- | --- |
| drawing or changing any icon, glyph, character or illustration | `art-style` (the SVG format) and the private assets repository's `docs/studio/art-style.md` |
| building, rebuilding or restyling any native 3D model (a station, a building, a kit part, a train, a bus) | `model-look` (decision 685) |
| … that belongs to one of the 14 asset kits (`station-kit` to `coach-bus`) | also `kit-models` (decision 1906) |
| … that is a train | also `rolling-stock` |
| building a landmark or a natural spot (a castle, temple, shrine, tower, bridge, falls, gorge) | `landmark-survey`: footprint, height, bearing and ground are measured with `tools/landmark-survey/survey.py`, each with its source, before it is modelled |
| making a model with Meshy | `meshy-3d-generation` |
| changing how a real line is laid when bought (stations, loops, viaducts, a shared station) | `real-line-laying` (decision 848): two lines at one station stand side by side at one height, never stacked |
| adding or changing a depot or yard | `depot-work`, and the rule below |
| adding or changing any animation or transition | `motion` (`MotionRule`, decision 253, and what Reduce Motion does) |
| adding, changing or reviewing music or a jingle | `music-review` (loudness, band, peak and loop-seam targets, `tools/audio/measure_music.py`; how listening files reach the owner) |
| adding or changing a screen, panel, list or chart | `ui-review`, and the screenshot levels below |
| changing a rule or constant that moves money, ridership or city growth | `economy-balance` |
| diagnosing a hard bug, a deadlock or a performance regression | `diagnosing-bugs` |

**3D models.** The kits' tests only say nothing is broken, so a model is looked
at beside real photographs at the game's camera angle and on-screen size, and
the owner or another session judges its overview, not its maker.

- Reviews (owner, 2026-11-26; model-look §4): the automatic check first
  (`tools/texture-palette/port_check.py` for trains,
  `tools/landmark-survey/landmark_check.py` for buildings and landmarks). Then
  a train ported from the owner's old version takes one review; an old building
  ported, a new train or a new building take two. Every review is by an AI
  family other than the maker's; the same account or the first round's reviewer
  may take the second, and nothing waits for another account. Small fixes are
  ready once the check is green again; only major items left after the second
  review open a third.
- The studio workflow (who builds, briefs, reviews, lessons, the list of models
  still to make) is in the private assets repository, `docs/studio/`.
- Before dispatching any model work (a studio batch, a model brief, a dispatch
  sheet, a thread to build or bring in a model), follow that repository's
  `docs/planning/DISPATCH-CHECKLIST.md` (owner, 2026-12-02): check each model
  against the studio's newest round, both assets repositories' `main` and this
  repository's `main` by the actual model (`tools/model_status.py --find`
  there), dispatch only models never made or rebuilds with a reason, and write
  the evidence per item; its `AGENTS.md` rule 11 makes a new brief without it
  red.

**Depots.** A new or reworked depot of a real line is laid on the real depot's
OpenStreetMap boundary and its real tracks: never moved to empty land beside it
with a made-up ladder of sidings (owner, 2026-12-20). When the track-laying
engine cannot do a yard, the engine is improved.

**Screenshots** (`website-screenshots.yml`, one run at a time, started
alongside CI, before the pull request is ready). Decision 482's amendment sets
three levels; when unsure, take the higher:

| Change | Level |
| --- | --- |
| text only, a new row in an existing card, performance, rules, tools, tests | no screenshots |
| a small change to an existing screen | screenshotted and reviewed by its own session, ready once CI is green |
| a new screen, panel, chart, icon, illustration, 3D model or livery | merged only after the coordinator has seen the screenshots |

One try only (owner, 2026-11-15): a run that fails, times out or misses a
screen is not re-run or waited for; the pull request is ready once CI is green,
at every level, and the owner looks at the screens after the release (ui-review
§3). A 3D model or livery the local studio built and its reviewer passed against
photographs (model-look §1) takes no screenshot run at all and is ready once CI
is green.
