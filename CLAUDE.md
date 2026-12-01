# PropertyOS: Claude Code instructions

`AGENTS.md` holds the engineering rules for Claude Code and Codex alike:

@AGENTS.md

## Claude Code subagents

`.claude/agents/` is generated from `.codex/agents/` with hyphenated names
(`qa_engineer` → `qa-engineer`). Edit the TOML and run
`python3 scripts/sync_claude_agents.py`; CI fails if they drift.
