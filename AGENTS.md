# AGENTS.md

Entry point for coding agents other than Claude Code (for example Codex and
Antigravity).

## The rules

[`CLAUDE.md`](CLAUDE.md) is the rule book for every agent in this repository,
not only Claude Code. Read it first and follow it. This file does not repeat
its rules, so that the two cannot drift apart (decision 1895); when they
differ, `CLAUDE.md` holds. Each kind of rule is kept in one place:

| What | Where |
| --- | --- |
| Lasting rules: GameCore, fixtures, workflow, who decides, who merges, what a public repository may not hold | [`CLAUDE.md`](CLAUDE.md) |
| What changes often: models and effort, where CI runs, what a cloud container can build, how each platform is checked | [`docs/CODING_ENVIRONMENTS.md`](docs/CODING_ENVIRONMENTS.md) |
| What each workflow does, which tests a change gets, the merging order | [`docs/CI.md`](docs/CI.md) |
| What the owner's reference repository holds | [`docs/REFERENCE_SOURCES.md`](docs/REFERENCE_SOURCES.md) |
| Which repository takes assets | [`docs/ASSET_REPOSITORIES.md`](docs/ASSET_REPOSITORIES.md) |
| Who is doing what now, how to reach the coordinator, asset rules | the private assets repository: `docs/handoff/COORDINATOR-HANDOFF.md`, `AGENTS.md` |

## What differs outside Claude Code

- **Skills**: each skill's one copy is `.agents/skills/<name>/SKILL.md`, the
  open Agent Skills format. Codex and Antigravity load `.agents/skills/` by
  themselves; Claude Code loads `.claude/skills/`, where each skill is a
  symlink to it, so a path written as `.claude/skills/X/...` opens the same
  file. A new skill goes in `.agents/skills/<name>/` and gets its symlink from
  `python3 -I tools/skills/check_skills.py --fix`; never a copy in
  `.claude/skills/` (`.agents/skills/README.md`). An agent that loads no
  skills opens the ones `CLAUDE.md` (Workflow) names by hand, before the work
  they cover.
- An agent that cannot look at pictures (a local model without vision) does
  not judge a 3D model's look: it writes the recipe and says so, and an agent
  that can see takes the look rounds.
- **Swift on Linux**: the SessionStart hook runs only in Claude Code. Where
  Swift is needed, install the release CI uses:

  ```sh
  .github/scripts/install-swift-linux.sh 6.4.4 /opt/swift
  export PATH=/opt/swift/usr/bin:$PATH
  ```

  What a container should build depends on its cores and its `.build` cache:
  look first, then follow `docs/CODING_ENVIRONMENTS.md` §6.1 (a container with
  fewer than 4 cores and no cache does not compile from nothing, §6.4).
- Xcode, `xcodebuild` and the iOS Simulator exist only on macOS; on Linux, App
  code is checked by reading and by `ios-build.yml`.

## Division of work

Agents work in parallel on separate branches, one writer per set of files at a
time. Who takes what (decision 1895; it replaces the trial split of
2026-10-16):

- **Antigravity**: the coordinator, one session at a time. It plans, scores
  and orders the work, writes the briefs, decides the trade-offs, checks and
  merges pull requests, and runs the author's Mac: the local studio, Xcode and
  the Simulator. Branches start with
  `gemini/`; work run from the Mac also uses `feat/`, `chore/` and `docs/`.
- **Claude Code**: the main development, mostly in the cloud. GameCore and its
  records (`GoldenScenarios/`, `SavedGame` and `SaveFixtures/`,
  `ReplayFixtures/`, `Tests/GameCoreTests/ReferenceWorld.swift`, the
  decisions), GamePresentation, the App, the Android app, and heavy Linux work.
  Branches start with `claude/`.
- **Codex**: independent review and tasks of its own. On request it reviews a
  risky pull request (train control, saves, game time, economy): it looks for
  counterexamples (old saves, two trains, loops, pause and resume) and for
  tests written to pass rather than to check behaviour. Findings go back to
  the pull request's author; Codex does not push to that branch. Its tasks are
  complete and checkable, with their own files. Branches start with `codex/`.

A task whose brief reserves no save version, golden schema or decision number
does not take one: say in the pull request that it needs one instead.

The tutorial and map camera interfaces that the app's tutorial screens and
the large map are built against, the names of the controls the tutorial
outlines, and who changes which file while they are built in parallel:
[`docs/UI_INTERFACES.md`](docs/UI_INTERFACES.md).

Shared files that conflict easily:

- `RailwayGameApp/RailwayGame.xcodeproj` is generated. Never merge it by hand:
  after a rebase or merge, regenerate it from `RailwayGameApp/project.yml` with
  the pinned XcodeGen (see `CLAUDE.md`) and commit the result.
- `RailwayGameApp/Resources/Localizable.xcstrings`: add or remove only your
  own entries, each with its `zh-Hant` translation (Taiwan usage).

## Pull requests

- One task per branch and pull request; open it as a draft.
- Say what changed, which files, which checks ran and where (**VERIFIED**),
  what was not checked (**UNVERIFIED**), and where the next agent picks up.
  Linux tests passing is not the App working on the Simulator, and neither is
  a device.
