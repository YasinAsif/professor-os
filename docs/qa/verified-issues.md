# FYP_YASIN — Verified QA Issues

**Rechecked:** 2026-12-07  
**Scope:** Previously confirmed assignment deadline, rubric, and CLO layout findings plus Aura migration, responsive, backend safety, and grader-conflict regressions.

## Prior findings and current evidence

### QA-001 — Past due dates selectable in the professor wizard

**Status: Fixed in current worktree; focused tests pass.** `CalendarDatePicker.firstDate` now starts at local today. The selected local day/time is validated before publish and converted to UTC in the request. `frontend/test/assignment_deadline_widget_test.dart` confirms yesterday is unavailable and today/future remain selectable. `frontend/test/deadline_validation_test.dart` covers a deadline earlier than the current instant.

The API schema also rejects past instants for create and update (`backend/app/schemas/assignment.py`). Regression tests cover offset-aware UTC+05 values and naive values interpreted as UTC. DST transitions and multi-client live API tests remain unverified.

### QA-002 — Backend accepted past assignment deadlines

**Status: Fixed in current worktree; backend regression suite passes.** Pydantic validates timezone-aware instants against UTC and interprets naive values as UTC. Tests cover past/future values with a UTC+05 offset and a naive past value. DST-transition behavior and live API boundary races remain unverified.

### QA-003 — Partial assignment drafts and retry duplicates

**Status: Invalid-rubric client path fixed; partial network failures/retries remain a confirmed risk.** The wizard blocks publish for fewer than three criteria, blank names, invalid weights, missing levels, and totals other than 100%. The backend rubric schema enforces criterion count/name/weight bounds, and publish revalidates rubric integrity. The current wizard still performs create, rubric save, and publish as separate requests. If a later request fails after creation, a draft can remain; retrying after a lost response can create another draft. No idempotency guarantee is present yet.

### QA-004 — Empty-CLO wizard horizontal overflow

**Status: Fixed at the previously failing desktop width; focused widget test passes.** The CLO empty-state content wraps rather than forcing the explanatory text and button into a single row. Phone/tablet matrix testing remains outstanding.

### QA-005 — Concurrent grader saves

**Status: Stale-grader conflicts are guarded in the service/API; live PostgreSQL behavior and audit recording remain unverified.** A grader submits the observed `graded_at`; the service locks and refreshes the submission row, compares that timestamp, and returns HTTP 409 on a stale edit. Mocked service tests cover first-save and stale-save behavior. No grade-specific audit model exists in the current code, and no live PostgreSQL race test was run because `TEST_PG_URL` is not configured.

### QA-006 — Login email field expands and hides the form

**Status: Fixed and regression-tested.** At 866×601, the email field grew to 100,000 px in the shadcn Material bridge and Flutter reported missing `MaterialLocalizations`. The app root now uses Flutter's `MaterialApp.router` with the same Aura `AppTheme.light`. The production-shell widget test verifies the email field stays at or below 80 px and the sign-in button remains inside the viewport. The unused shadcn bridge packages were removed.

## Verification run (2026-12-07)

- `frontend`: `flutter test --no-pub --concurrency=1` — **103 passed**; the strengthened sign-in button viewport assertion also passes in its focused test.
- `frontend`: `flutter analyze --no-pub` on Flutter 3.47.9 / Dart 3.13.7 — **no issues found**.
- `frontend`: `flutter build web --release --no-pub` — **built successfully**. Flutter reported WebAssembly dry-run incompatibilities in the existing `flutter_secure_storage_web` package (`dart:html`, `dart:js_util`, `package:js`); the standard web release output was produced.
- `backend`: `python -m pytest tests -q` — **167 passed, 3 deselected**. The deselected tests include opt-in PostgreSQL checks requiring `TEST_PG_URL`.

These are suite/build results, not a complete field-by-field or live-system QA pass. The configured database was not confirmed disposable, so no mutating browser journey or live PostgreSQL concurrency scenario was executed.

## Confirmed security finding fixed in current worktree

Application startup previously reset `admin@professoros.edu.pk` and `admin@example.com` to `password123` and forced admin permissions on every non-test boot. Startup now bootstraps only when both `INITIAL_ADMIN_EMAIL` and `INITIAL_ADMIN_PASSWORD` are explicitly configured, only outside production, and only when the account does not already exist. Existing user role, status, lockout, and password are left untouched. Backend focused tests verify no-op and no-reset behavior. Local bootstrap credentials must be set in the untracked `.env`; none are shipped as source defaults.

## Remaining high-priority QA

- Atomic assignment/rubric/publish flow and idempotent retry after response timeout.
- Live two-grader save race, overlapping feedback conflict policy, and consequential grade audit.
- Two professors editing rubric/deadline; stale publish after another user closes or publishes.
- Simultaneous admin decisions and repeated-click/request idempotency.
- Full field/control inventory and visual review across all roles, including API failure/loading/empty/error, keyboard/focus, reduced motion, accessibility/text scale, and responsive sizes.
