# PropertyOS engineering instructions

## Starting a session

Follow the reading order in `docs/HANDOVER.md`. It and `docs/CURRENT_STATE.md`
record an August 2026 baseline, so confirm the `main` head and the Alpha
`version.json` before relying on them.

## Product boundary

PropertyOS is a private Alpha for independent UK residential landlords. Keep
the frozen scope in `docs/PropertyOS_Alpha_Build_Specification.md`. New ideas
belong in the backlog unless they block an Alpha acceptance outcome.

## Architecture

- Flutter Web with Riverpod and GoRouter
- Supabase Auth, PostgreSQL and private Storage
- All business data is scoped by `organisation_id`
- Row-Level Security is mandatory before real data is used
- Today recommendations are deterministic and traceable to source records
- AI suggestions never alter confirmed operational facts without user approval

## Conventions

- Use UK terminology, GBP and `dd/MM/yyyy` in the interface.
- Use feature-first Flutter folders.
- Store money as integer pence and dates as PostgreSQL `date` where time is not
  meaningful.
- Never commit credentials, `.env` files, tenant identity documents or real
  portfolio data.
- Migrations are immutable after they have been applied to a shared environment.

## Multi-agent workflow

Use the project agents in `.codex/agents/` for milestone work when Karl asks
for the PropertyOS multi-agent workflow or explicitly asks for delegation.

- Delegate independent discovery and review in parallel.
- Keep the primary agent responsible for the implementation contract, sequencing
  and consolidated recommendation.
- Use only one write-enabled implementation owner at a time. The Flutter and
  Supabase engineers must not edit overlapping files concurrently.
- Keep Product Lead, Solution Architect, QA, Security and Release Manager
  read-only.
- Follow `docs/Codex_Multi_Agent_Development_Workflow.md` for handoffs and
  approval gates.

Karl must explicitly approve milestone scope, material architecture or database
decisions, movement of a draft PR to ready, merge into `main`, and production
deployment. An unresolved high-severity security finding blocks PR readiness
unless Karl explicitly accepts it.

A merge into `main` deploys the Alpha web app (and the marketing site when
`marketing/` changes), so merging is a deployment. Apply hosted Supabase
migrations before the web build that depends on them.

## Issues and domain docs

- Issues: GitHub Issues on `KalMacBron/PropertyOSUK` via `gh`; see
  `docs/agents/issue-tracker.md` and `docs/agents/triage-labels.md`.
- Domain language and decisions: root `GLOSSARY.md` and
  `docs/Architecture_Decisions/`; see `docs/agents/domain.md`.

## Required checks

Run the available subset before committing:

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
supabase db reset
supabase test db
```

If a tool is unavailable, report the unrun check explicitly. A skipped
integration test is a visible milestone target, not evidence of a passing flow.

## Definition of done

- Code and migrations are reviewed for cross-organisation references.
- RLS policies cover every organisation-scoped table and Storage path.
- Tests cover the changed rule or workflow.
- User-facing claims do not certify compliance or provide legal or tax advice.
- Documentation reflects material architecture or scope changes.
