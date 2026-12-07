# FYP_YASIN Full Field QA Plan

**Target:** `E:\FYP_YASIN` (Flutter frontend + FastAPI backend)  
**Prepared:** 2026-12-04  
**Scope:** Read-only baseline QA and a field-by-field verification plan for public, Professor, TA, Student, and Admin workflows.  
**Status:** Initial automated baseline completed; browser-level field traversal not yet run.

## 1. Initial QA results

| Check | Result | Notes |
|---|---|---|
| `flutter analyze --no-pub` from `E:\FYP_YASIN\frontend` | Pass | `No issues found!` (66.8 seconds). |
| `flutter test --no-pub --concurrency=1` from `E:\FYP_YASIN\frontend` | Pass | 87 tests passed. One exam widget test printed a warning that the `Return to Exam` tap coordinate was outside the 800×600 test viewport; the test continued and passed. |
| `python -m pytest backend\tests -q` from `E:\FYP_YASIN` | Pass | 156 passed, 3 deselected, 19.74 seconds. Backend `conftest.py` sets `TESTING=1` and uses an invalid database URL unless explicit opt-in `TEST_PG_URL` is present. |
| Frontend due-date boundary test | Missing | Search found no test that opens the assignment wizard date picker and asserts its earliest selectable date or deadline serialization. Existing tests cover assignment categories/MCQ rubric behavior; backend tests cover rejecting late submissions, not the professor's date selection. |
| Full browser field traversal | Not run | Existing Selenium autouse fixture runs `local_bootstrap.py`, which inserts or updates test users, a course, an assignment, enrollments, and TA delegation through the active application database session. Although its README says the fixture is local, the code does not independently force a disposable database. Do not run it against an unknown `DATABASE_URL`; first give the fixture a known scratch DB. Do not use `run_tests.py` unmodified: it defaults to a hosted URL and admin credentials. |

These are baseline results, not a claim that all UI fields or browser flows have passed.

## 2. Confirmed due-date finding

### Evidence

- In `E:\FYP_YASIN\frontend\lib\features\courses\presentation\assignment_creation_wizard.dart`, `showDatePicker` is called with `firstDate: now.subtract(const Duration(days: 1))` (around line 1606). That explicitly makes the previous calendar day selectable.
- After choosing a date and time, the wizard builds a local `DateTime` (around lines 1619–1626). It converts that value to UTC when serializing the `deadline` request field (around line 377).
- Backend submission/exam paths compare deadlines against current UTC time. A deadline accidentally chosen in the past can therefore be stored and then block normal student submission.
- The separate semester picker in `admin_dashboard_screen.dart` intentionally allows a historical date range (2020–2035). Do not apply the assignment-deadline rule to semester history.

### Assessment

**Confirmed code defect, runtime reproduction pending.** The previous day is allowed by the picker configuration; no timezone theory is needed to explain that selection. Also test a second boundary: selecting today and then choosing a time earlier than the current time can create a deadline that is already past. Verify local display and UTC payload around midnight in the user's configured timezone before changing the code.

### Due-date test cases

| ID | Role / action | Input | Expected result |
|---|---|---|---|
| DATE-01 | Professor creates assignment | Open picker on current local date | Yesterday is disabled and cannot be returned by mouse, keyboard, or direct test interaction. |
| DATE-02 | Professor creates assignment | Select today with a future time | Accepted; displayed local date/time matches the selected values; API payload represents the same instant in UTC. |
| DATE-03 | Professor creates assignment | Select today with an earlier time | Rejected or time selection constrained; never silently publish a past due instant. |
| DATE-04 | Professor creates assignment | Select tomorrow, month end, year end, leap day where applicable | Accepted and serialized to the correct UTC instant without a one-day shift. |
| DATE-05 | Professor creates assignment | Cancel date picker, then cancel time picker | Existing value remains unchanged; a partially selected date is not saved without a time. |
| DATE-06 | Professor edits existing assignment | Existing deadline is in the future | Existing value is shown; a new valid date/time persists after save and reload. |
| DATE-07 | Professor edits existing assignment | Existing deadline is already in the past | Existing value can be displayed without a picker assertion; newly selected dates follow the no-past rule. Verify whether unchanged past deadlines are allowed by product policy. |
| DATE-08 | Student views assignment | Professor saved a deadline near midnight | Correct local date/time is shown; no UTC-to-local previous-day display error. |
| DATE-09 | Student submits assignment | Deadline is just in the future / exactly reached / just past | Server is authoritative; on-time, boundary, and closed behavior match the documented late policy. |
| DATE-10 | Professor publishes with no due date | Leave optional deadline empty | Request sends null/omits as currently specified; assessment remains open/untimed as intended. |
| DATE-11 | Professor enables late submissions | Past deadline plus `allow_late` | Student can submit according to late policy; penalty and cap are applied once and shown accurately. |
| DATE-12 | Browser timezone changes / UTC+5 | Same selected local date/time | Stored UTC instant and displayed local time remain equivalent; no date-only conversion or DST regression. |

For the authoring rule, compare calendar days in the professor's local timezone and compare the combined selected date/time against local `now` when the chosen day is today. Keep the API timestamp UTC. Confirm whether editing an already-past deadline may preserve its existing value before implementing the rule.

## 3. Field-level execution rules

Apply the following checks to every field/control listed in Section 4, with role-specific authorization and existing validation as the oracle:

### Typed text and numeric fields

- Check initial value, placeholder/label, required/optional behavior, empty input, whitespace-only input, valid input, malformed input, minimum, maximum, one below/above each boundary, leading/trailing spaces, paste, keyboard navigation, and save/reload persistence.
- Check Unicode and long values where the domain permits them; confirm text is not truncated in the request or display. Verify counters/length limits only where code or backend schema defines a limit.
- Numeric fields: zero, negative, fractional, extremely large, decimal precision, locale decimal separator, and values just inside/outside allowed range. Confirm no `NaN`, silent truncation, or client-only acceptance rejected by the server.
- Password fields: visibility toggle, password rules, confirmation match, wrong-current-password response, strength checklist, autofill hints, and no password echo in logs/UI after submit.
- Multiline answers/instructions/feedback: preserve line breaks, Unicode, long text, and structured multi-question boundaries through save, reload, grading, and student review.

### Selectors and toggles

- Dropdowns: default, every option, keyboard selection, open/close without selection, invalid/stale value after data refresh, selection persistence, and correct API enum/value.
- Radio/segmented choices: each option, change-back, exactly one selected, no implicit selection if optional, and branch-specific form changes.
- Checkbox/multi-select: none, one, all, deselect, duplicate prevention, and resulting IDs/order in the request.
- Switches/sliders: default, both ends, exact thresholds, keyboard/touch operation, dependent fields shown/hidden, save/reload, and dependent values cleared or retained according to intended behavior.
- Tabs, filters, question navigation, flags, and theme controls: active state, keyboard focus, route changes, and state retention after resize/reload where expected.

### Date/time and files

- Date/time controls: DATE-01 through DATE-12 above plus leap-year/month/year boundaries, same-day past time, UTC serialization, cancellation, edit-existing, and backend boundary.
- File controls: valid type/size, invalid type, exactly-at-limit and over-limit size, cancel picker, zero-byte file, malformed CSV row, duplicate row, progress, server rejection, retry, and success summary. Verify course roster and assignment attachments separately.

### Submission and consequential actions

- Submit only once per explicit tap; disable/guard duplicate requests while pending. Verify errors retain entered data and retry does not create duplicate entities/submissions.
- Confirm before permanent delete, archive if current policy requires it, revoke sessions, reject approval, grade publication, exam submission, appeal resolution, and destructive moderation actions.
- Verify role guards on the direct route and at the API, not only by hiding a button.

## 4. Field inventory and per-screen cases

Use the live widgets as the field inventory. The repo has evolving screens, so record the rendered label and route for every visible field during execution; this catches fields missing from older docs. `UI_UX_DESIGN_SPEC.md` is a useful reference but its header calls it a pre-implementation design spec, so the current code and schemas win when they differ.

### Public authentication

| Screen | Fields / selections to exercise | Required negative and recovery cases |
|---|---|---|
| Login | Institutional email; password; show/hide password; autofill; submit | Empty/whitespace email; malformed email; empty password; wrong password; locked account; server unavailable; retry; successful login for each role and correct redirect. |
| Register | Full name; institutional email; institutional/student ID; role selection (Student, Professor, TA); password and strength rules; submit | Each required field missing; malformed/unapproved email domain; duplicate account; each role's approval/verification state; weak password per rule; request failure; successful verification route. |
| Verify email | Token/email query parameters; resend action | Missing/expired/invalid token; reload/direct URL; already verified; resend cooldown or server error; successful verify. |
| Forgot password | Email | Empty/malformed address; privacy-safe response for unknown user; repeated request; server failure; success confirmation. |
| Reset password | New password; confirm password; token | Empty/weak password; mismatch; expired/invalid/missing token; submit twice; success and next route. |

### Professor and TA authoring/management

| Screen / role | Fields / selectors | Field-level cases |
|---|---|---|
| Course list — Professor/TA/Student | Search; semester selector; active/archived/all filters; course actions | Search by title/code/semester/professor; case/space behavior; no-match clear; filters compose; role-specific create/join visibility; route to correct course. |
| Create/edit course — Professor/Admin | Course code; title; department; section name; academic term; assigned professor; master course; credit hours; description; HEC weightage inputs/sliders; at-risk threshold; CLOs | Required/optional values; uppercase/duplicate course code; exact semester options; professor/master-course selection; valid/invalid credits; HEC totals and boundaries; threshold min/max; auto-filled field edits; create/edit initialization; server 409; save/reload. |
| Course detail — Professor | Tabs: Assessments, Roster, CLO/OBE, Settings, Materials; join code; export; actions | Tab retention and role visibility; copy code exact; export success/failure; add/edit/delete CLO fields; HEC values; archive/delete confirmation; materials upload/open/delete. |
| Course detail — Professor roster | Enroll single student/TA: user identifier and role dropdown; CSV file picker; remove action | Valid/invalid user; both roles; duplicate enrollment; empty/invalid/oversized CSV; malformed rows and row numbers; cancel; partial failure; remove cancel/confirm; roster refresh. |
| Assignment wizard — Professor | Category (Internal/Midterm/Final); subtype; title; instructions; assessment type (written/file/MCQ/proctored); max marks; weightage; optional due date/time; CLO multi-select; time limit; late-submission switch; penalty/day; cap; questions/parts/marks; MCQ options/correct radio; rubric criterion/name/weight/performance levels; draft/publish | Test every selection branch and input boundary; category order; missing title/prompt/marks; weightage range; CLO none/one/many; due-date matrix; duration positive/range; late toggle hides/shows fields and payload; penalty range/cap; question add/remove/order; MCQ 2/4 options and correct answer; rubric sum=100 and invalid totals; back/next; draft, publish, duplicate tap, API errors. |
| Assignment detail — Professor/TA | Student search/filter; submission selector; rubric rating pills/radios; manual score; qualitative feedback; AI recommendation accept; publish/return; proctor filters; exam policy time limit, flag/autosubmit strike thresholds, strict-mode switches, unsupported-browser dropdown; appeal resolution score/notes/rejection reason | Search/no-match; all rubric choices; score 0, max, negative, fractional, above max; feedback empty/long; AI fail/manual fallback; publish/return authorization; filter combinations; threshold boundary/order; toggle defaults and persistence; policy dropdown values; approve/reject appeal required notes; score correction and audit trail. |
| TA dashboard — TA | Queue status/search/sort/filter controls; assignment and student selection; grade action | Empty/error queue; filters compose; assignment accessible only if delegated; correct student/submission opens; return to queue; grading save/retry. |
| Analytics — Professor/Admin | Course dropdown; at-risk threshold slider; filters; export report | Course change refreshes data/cache; slider endpoints and exact 50%; no-data chart; at-risk boundaries (<50 vs 50); export success/failure; direct course ID and permission. |
| Admin user management | Search; role/status filters; add user name/email/role/password; active switch; change-role radio; reset-password field; details dialog | Search/filter combinations; add fields and duplicate user; all role choices; active/inactive guard; self-deactivation/last-admin guard; reset password requirements; modal cancel/save; pagination and no-match. |
| Admin approvals | Approve/reject selection and confirmation | Pending/approved/rejected states; repeated click; stale queue; unauthorized direct API; feedback and empty state. |
| Admin semesters | Semester name; start date; end date; date picker selectors | Empty/duplicate name; end before start; same-day boundary; supported 2020–2035 historical ranges; cancel each picker; persisted range. Historical semester dates are not assignment due dates. |
| Admin HEC settings | Credit-hour limit slider; absolute/relative grading radio | Minimum/maximum/exact values; default; switch back; reload persistence; non-admin denial. |
| Profile — Professor/TA/Student/Admin | Full name; current/new/confirm password; design/theme controls; sign out all sessions | Name empty/long/Unicode; current password wrong; mismatch/weak password; update failure/retry; theme light/dark persistence; confirm/cancel revoke other sessions; sign out. |

### Student inputs and selections

| Screen / role | Fields / selections | Field-level cases |
|---|---|---|
| Student course list/dashboard | Course search/semester filters; join-course code; action queue links | Join code exactly six hex characters; lowercase/uppercase/spaces/invalid characters/short/long; invalid code 404; already enrolled; network error; success enrollment/refresh; empty course/action queue. |
| Student course detail | Tabs; material open/download; AI assistant prompt input and send; quick prompt chips | Tab navigation; attachment failure; empty/long prompt; multiline/paste; send disabled while empty/loading; streaming response error/retry; close/reopen session. |
| Assignment submission | Written answer or per-question written answers; file attachment/picker; MCQ radio choices; submit | Empty required response; Unicode/long/multiline; answer-to-question mapping; select/change/clear MCQ; valid/invalid file type and size; deadline on-time/at-deadline/late; allow-late penalty; save/submit failure, duplicate tap, refresh recovery. |
| Proctored exam | Per-question response boxes; code answer; MCQ radio; question navigation; timer; review/submit confirmation; fullscreen/focus recovery controls | Each field saves to correct question; navigation preserves answers; flag/answer states; copy/paste if policy permits; offline/reconnect; timer auto-submit; 409 termination; focus-loss threshold; file-picker false strike; refresh/rejoin; final submit exactly once. |
| Quiz attempt | MCQ radio/options; written response; question selector; flag-for-review toggle; submit/review | Every option changes selection; prev/next/jump retains value; unanswered/answered/flagged states; empty/long written text; timer expiry; review then return; submit confirmation and retry on network error. |
| Grade appeal | Challenged criterion selector; justification textarea; submit/cancel | No criterion if optional; required justification empty/whitespace; long evidence; cancel preserves prior grade; duplicate submit; response and status visible after reload. |

### Shared fields and states on both roles

- Search inputs: empty, partial, exact, case/space normalization, no match, clear, and keyboard focus.
- Date/time displays: local date and time, UTC payload, past/today/future boundaries; render in dashboards, course lists, assignment details, student submissions, and analytics consistently.
- Tables/cards: sort and pagination where present; selected row action is for that row; responsive list conversion preserves all values/actions.
- Every async form: idle → invalid → submitting → success or recoverable error; keep entered values on error and prevent duplicate submits.
- Every selection control: mouse/touch and keyboard operation, clear focus indication, screen-reader label, disabled reason, and role-safe action.

## 5. Execution sequence

### Gate 0 — Safe environment and baseline

- [x] Run Flutter analysis and frontend tests; record outputs in Section 1.
- [x] Run isolated backend test suite; record outputs in Section 1.
- [ ] Create/identify a disposable test database and point browser fixture/test server only at it. Confirm the connection target is scratch before running the Selenium autouse `local_bootstrap.py`.
- [ ] Rebuild the screen/field inventory from current visible labels and backend schemas; record any difference from `UI_UX_DESIGN_SPEC.md`.

### Gate 1 — Due-date defect

- [ ] Add focused frontend widget tests for DATE-01 through DATE-08, using a fixed test clock/date where possible.
- [ ] Verify frontend request payload on a mock repository for local date/time → UTC serialization.
- [ ] Add/confirm backend tests for create/update past-deadline policy and student submission exactly before/at/after deadline.
- [ ] Only after tests establish current behavior, change the date boundary/validation; rerun focused cases, Flutter suite, backend date tests, and student submission browser flow.

### Gate 2 — Professor and TA field pass

- [ ] Login as professor and TA in scratch data; execute every row under “Professor and TA authoring/management”.
- [ ] For each control capture screen/route, input, expected result, actual result, API status/payload summary (redact secrets/PII), and pass/fail/blocked.
- [ ] Verify course → assignment → student submission → TA/professor grading lifecycle with one deterministic scratch course.

### Gate 3 — Student field pass

- [ ] Login as student in scratch data; execute every row under “Student inputs and selections”.
- [ ] Verify text/file/MCQ, regular assignment/exam/quiz, join course, feedback, and appeal paths individually.
- [ ] Check that student cannot access professor/admin controls by direct URL or direct API request.

### Gate 4 — Admin and cross-role policies

- [ ] Verify user roles, approval, semester date fields, HEC policies, profile settings, and destructive confirmations as Admin.
- [ ] Re-run the same relevant routes as lower roles to check hidden controls and backend authorization.
- [ ] Confirm all saved values survive refresh and are visible to the intended role only.

### Gate 5 — Responsive, accessibility, and regression pass

- [ ] Repeat all field families at 375px, 768px, 1024px, and 1440px; check focus order, keyboard-only entry, visible errors, touch targets, zoom, and no horizontal overflow.
- [ ] Run light/dark modes, reduced motion, reload/deep links, timezone UTC+5 and UTC boundary tests.
- [ ] Run `flutter analyze --no-pub`, `flutter test --no-pub --concurrency=1`, isolated `python -m pytest backend/tests -q`, then Selenium against the confirmed scratch DB.
- [ ] Produce a defect ledger with severity, exact steps, expected/actual behavior, screenshot/log, role, route, field, and owning layer (widget/provider/repository/API/backend/schema). Keep unrelated QA debt separate from the due-date fix.

## 6. Exit criteria

- No assignment due date can be set to a past instant by UI or API policy; user-local date/time round-trips correctly through UTC and displays correctly to students.
- Every field/control in Section 4 has a recorded result for valid, invalid, boundary, selection/cancel, persistence, and error/retry behavior as applicable.
- Professor, TA, Student, and Admin permissions are verified both in UI and backend; no student field is accidentally hidden behind professor-only role assumptions.
- Existing frontend/backend baselines remain passing, or each failure is classified as pre-existing versus regression and linked to a reproducible defect.
- Browser QA ran only against an explicitly identified disposable database; no production account, course, assignment, student submission, or administrator lockout state was changed.

## 7. Current limitations

- The due-date finding is established by source inspection, but it has not yet been reproduced through a running browser. No fix was made.
- The automated frontend/backend suites pass, but they do not test every visible field. Existing Selenium flows are broad screen journeys, not a complete field-by-field matrix, and their bootstrap is not safely isolated from the configured database.
- No secrets or `.env` contents were inspected. Browser QA needs an explicitly configured scratch database before its fixture is safe to run.
