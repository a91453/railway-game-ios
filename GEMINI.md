# GEMINI.md

Instructions for Gemini agents (Antigravity, Gemini CLI) in this repository.

Read [`AGENTS.md`](AGENTS.md) first and follow it: it is the entry point for
every agent other than Claude Code, says what Antigravity takes in the
division of work, and points to [`CLAUDE.md`](CLAUDE.md), the rule book for
every agent. Then read `docs/handoff/COORDINATOR-HANDOFF.md` in the private
assets repository, and before starting check for a clash and claim your task
as `CLAUDE.md` (Workflow) describes.

What a container should build, the models and the checks for each platform:
[`docs/CODING_ENVIRONMENTS.md`](docs/CODING_ENVIRONMENTS.md) (§6 for cloud
containers).

Skills: Antigravity loads `.agents/skills/` (one folder per skill, each with
a `SKILL.md`) by itself; they are the same skills Claude Code and Codex use
(`.agents/skills/README.md`). Add or change a skill there, never in a copy.

Which branch names to use is in `AGENTS.md` (Division of work); what a commit
message may not carry is in `CLAUDE.md` (Workflow).
