# GEMINI.md

Instructions for Gemini agents (Antigravity, Gemini CLI) in this repository.

Read [`AGENTS.md`](AGENTS.md) first and follow it: it is the entry point for
every agent other than Claude Code, says what Antigravity takes in the
division of work, and points to [`CLAUDE.md`](CLAUDE.md), the rule book for
every agent. Then read [`docs/HANDOFF.md`](docs/HANDOFF.md) and claim your
task in the work registry, issue #3733 (#2878 before 2026-12-20, #2118 before 2026-11-29, #1579 before 2026-11-13, #1041 before 2026-10-30, #231 before 2026-10-22), before starting.

On a fresh 2-core cloud Linux container (`nproc <= 2`) without an existing
`.build` cache, do **not** run a cold `swift build --build-tests` or
`swift test` (even for pure `GamePresentation` or translation PRs): verify
with Python scripts and `swiftc -parse`, push the PR with a 3-line handoff
card, and leave compilation/tests to GitHub Actions CI or the local Mac
([`docs/CODING_ENVIRONMENTS.md`](docs/CODING_ENVIRONMENTS.md) §6.1–§6.4).

Skills: Antigravity loads `.agents/skills/` (one folder per skill, each with
a `SKILL.md`) by itself; they are the same skills Claude Code and Codex use
(`.agents/skills/README.md`). Add or change a skill there, never in a copy.

Branches start with `gemini/`; commits end with `Agent: Antigravity`.
