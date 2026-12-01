# PropertyOS Engineering Runbook

## Local setup

Install Flutter, Docker, the Supabase CLI and Deno. The validated versions are
recorded in `../.tool-versions`; CI and Alpha deployment pin the same Flutter,
Supabase CLI and Deno versions. From the repository root:

```bash
cp .env.example .env
supabase start
supabase db reset
flutter pub get
flutter run -d chrome \
  --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_LOCAL_PUBLISHABLE_KEY
```

Use fictitious data locally. `.env` is local-only and must never be committed.
The client requires `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.

## Required validation

Run the available relevant subset before committing or requesting review:

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
supabase db reset
supabase test db
```

For TC-000, start ChromeDriver 150 (or the version matching local Chrome), reset
the disposable local database, and run:

```bash
chromedriver --port=4444
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/vertical_slice_test.dart -d chrome \
  --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_LOCAL_PUBLISHABLE_KEY
```

Never run this destructive fixture journey against a shared or production
project. A skipped integration test is an uncompleted acceptance target, not a
pass.

For Edge Function changes, also run:

```bash
deno fmt --check supabase/functions
deno lint supabase/functions
deno check supabase/functions/certificate-processing/index.ts
```

Report every unavailable or unrun check explicitly in the PR.

## Data-change rules

- Shared migrations are immutable; add a new migration for subsequent changes.
- Review every organisation-scoped table, relationship, view, function and
  Storage path for tenant isolation and add a focused SQL test.
- Store money as integer pence and calendar-only dates as PostgreSQL `date`.
- Use private organisation-prefixed Storage paths.
- Do not broaden Data API grants without a tested rationale.

### Applying migrations to the hosted project

The hosted history table (`supabase_migrations.schema_migrations`) must record
each migration under its repository filename version. The Supabase CLI matches
migrations by version, so a mismatch makes `supabase db push` re-run migrations
that are already applied.

- Prefer `supabase db push` from a linked checkout of current `main`: it records
  the filename version.
- Never run a migration as plain SQL (SQL editor or `execute_sql`): it leaves no
  history row.
- If you apply one through the Supabase connector's `apply_migration`, it records
  the time of applying instead. In the same session, set that row's `version` and
  `name` to the filename's.
- After applying, check that the hosted versions equal the filenames:

  ```sql
  select version, name from supabase_migrations.schema_migrations order by version;
  ```

  compared with `ls supabase/migrations`.

`supabase/ops/2026-12-01_repair_migration_history.sql` records the one-off repair
of the history drift found on 01/12/2026.

## Branch, PR and approval flow

1. Confirm the approved outcome, acceptance criteria and exclusions.
2. Create a focused branch from current `main`.
3. Implement the smallest coherent change with tests.
4. Run and record the relevant checks.
5. Open a draft PR describing behaviour, security impact and unrun checks.
6. Keep it draft until Karl approves readiness.
7. Karl separately approves merge into `main`.
8. Alpha deployment may proceed inside approved scope.
9. Production creation or deployment always requires separate approval.

Use [the specialist workflow](Codex_Multi_Agent_Development_Workflow.md) only
when Karl explicitly requests delegation or the PropertyOS multi-agent workflow.

## Alpha deployment verification

Pushes to `main` build Flutter Web, disable the Alpha PWA worker, version the
application bundle, write `version.json`, and upload incrementally to Hostinger.

After deployment:

1. Fetch `https://alpha.propertyosuk.com/version.json`.
2. Compare its full commit to the tested `main` head and Actions run.
3. Sign in with a safe test account and execute the changed journey.
4. Use a hard refresh or private window when investigating stale assets.
5. Record the exact commit, environment, time and acceptance result.

Frontend version equality does not prove database migrations or Edge Functions
are current. Verify those separately for backend-dependent changes.

Never expose FTP, Supabase service-role or OpenAI secrets in logs, screenshots
or documentation.
