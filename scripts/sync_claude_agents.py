#!/usr/bin/env python3
"""Generate .claude/agents/*.md from the Codex agents in .codex/agents/*.toml.

.codex/agents is the single source of truth for the PropertyOS agent team.
Edit the TOML, then run:

    python3 scripts/sync_claude_agents.py          # rewrite .claude/agents
    python3 scripts/sync_claude_agents.py --check  # exit 1 if they have drifted (CI)
"""

import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / ".codex" / "agents"
TARGET = ROOT / ".claude" / "agents"

READ_ONLY_TOOLS = ["Read", "Grep", "Glob"]
WRITE_TOOLS = ["Read", "Grep", "Glob", "Bash", "Edit", "Write"]
# Read-only roles that still run non-mutating checks (tests, CI status, git).
RUNS_CHECKS = {"qa_engineer", "release_manager"}
BASH_GUARDRAIL = (
    "You may use Bash only for non-mutating commands such as running tests, "
    "analysis, `git log`/`git diff` and `gh` read operations. Never edit files, "
    "commit, push or change external systems."
)


def render(path: Path) -> tuple[str, str]:
    agent = tomllib.loads(path.read_text())
    codex_name = agent["name"]
    if agent["sandbox_mode"] == "workspace-write":
        tools = WRITE_TOOLS
    else:
        tools = READ_ONLY_TOOLS + (["Bash"] if codex_name in RUNS_CHECKS else [])
    name = codex_name.replace("_", "-")
    body = agent["developer_instructions"].strip()
    if codex_name in RUNS_CHECKS:
        body += "\n\n" + BASH_GUARDRAIL
    text = (
        "---\n"
        f"name: {name}\n"
        f"description: {agent['description']}\n"
        f"tools: {', '.join(tools)}\n"
        "---\n\n"
        f"<!-- Generated from .codex/agents/{path.name} by "
        "scripts/sync_claude_agents.py. Edit the TOML, not this file. -->\n\n"
        f"{body}\n"
    )
    return f"{name}.md", text


def main() -> int:
    check = "--check" in sys.argv[1:]
    expected = dict(render(p) for p in sorted(SOURCE.glob("*.toml")))
    actual = {p.name: p.read_text() for p in TARGET.glob("*.md")}

    stale = sorted(n for n in expected if actual.get(n) != expected[n])
    orphans = sorted(set(actual) - set(expected))

    if check:
        for n in stale:
            print(f"out of date: .claude/agents/{n}")
        for n in orphans:
            print(f"no Codex source: .claude/agents/{n}")
        if stale or orphans:
            print("Run: python3 scripts/sync_claude_agents.py")
            return 1
        return 0

    TARGET.mkdir(parents=True, exist_ok=True)
    for n in stale:
        (TARGET / n).write_text(expected[n])
        print(f"wrote .claude/agents/{n}")
    for n in orphans:
        (TARGET / n).unlink()
        print(f"removed .claude/agents/{n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
