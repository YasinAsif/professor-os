# FYP_YASIN File-by-File Test Case Catalog

**Target repository:** `E:\FYP_YASIN`  
**Frontend:** `frontend/lib` (87 Dart source files)  
**Backend:** `backend/app` (60 Python source files)  
**Baseline:** Flutter analyzer clean; 87 frontend tests passed; backend 156 passed, 3 deselected.  
**Test artifact type:** Executable test specifications with IDs, actions, and expected results. This document is not a claim that every case has already been automated or executed.

## 1. Existing QA baseline and confirmed issue

The completed baseline commands and detailed field-level matrix are in [the full field QA plan](2026-12-04-fyp-yasin-full-field-qa-plan.md). The assignment date picker currently passes `now.subtract(const Duration(days: 1))` as its first selectable date in `frontend/lib/features/courses/presentation/assignment_creation_wizard.dart` (around line 1606). That permits yesterday. No fix was made; the cases below establish expected behavior before a fix.

The Selenium suite was not run: its session fixture calls `local_bootstrap.py`, which inserts or updates users, a course, an assignment, enrollments, and TA delegation through the configured app database. It must only run after the active database is explicitly confirmed to be disposable.

## 2. Test design rules

- Use deterministic fixtures and a fixed clock for date/time and timer boundaries. Mock repository boundaries only where a widget cannot otherwise be isolated; test real validators, parsers, mappers, and state machines directly.
- Give each automated test one behavior and a descriptive test name. Keep the case ID in the test name or a nearby test comment so this catalog traces to code.
- For every form field, cover valid, missing/blank, malformed, lower/upper boundary, one value outside the boundary, keyboard/paste entry, validation feedback, persistence, request mapping, and server error recovery as applicable.
- For every picker/selector, cover the default, every meaningful option, cancel, keyboard operation, stale/invalid value after data refresh, the selected value in the outgoing request, and persistence after reload.
- For every asynchronous action, cover loading, success, recoverable error, retry without data loss, and duplicate tap protection.
- For every role-sensitive screen, test both allowed and denied roles at the widget/router layer and confirm the backend rejects a direct unauthorized call.
- Do not use real secrets, production accounts, or production database records in fixtures. Redact tokens, passwords, student identifiers, and submitted work in artifacts.

## 3. Detailed test cases

### 3.1 App startup, core utilities, routing, and theme

| ID | File(s) | Test actions | Expected |
|---|---|---|---|
| APP-001 | `frontend/lib/main.dart`, `app.dart` | Pump app with ProviderScope, no session, then with each role session. Trigger pointer activity and advance fake time around inactivity threshold. | App boots without error; route/auth state is correct; timer resets only on qualifying activity; timeout logs out exactly once; disposed app cancels timer. |
| DEV-001 | `core/device/device_inspector.dart`, `_stub.dart`, `_web.dart` | Evaluate mobile/browser/device detection under web, narrow width, wide width, and VM/native stub. | Correct platform result; stub never imports web-only APIs at runtime; width/device decisions are stable at breakpoint boundaries. |
| API-001 | `core/network/api_constants.dart` | Resolve explicit base URL, web same-origin default, localhost native fallback, trailing slash, invalid/empty override, and path joining. | Correct origin/path with no duplicate/missing slash; invalid override follows documented fallback; no credentials appear in URL. |
| NET-001 | `core/network/dio_client.dart` | Test token save/clear, request authorization, one unauthorized retry, refresh failure, retried request, refresh endpoint recursion, and concurrent unauthorized requests. | Tokens are attached/cleared correctly; ordinary request retries at most once; refresh request never recursively refreshes; failed refresh logs out cleanly; concurrent callers do not corrupt token state. |
| ROUTE-001 | `core/router/app_router.dart` | Route unauthenticated/authenticated roles to `/`, every auth route, each nested course/assignment route, exam, quiz, profile, and admin. Repeat with direct URL and refresh. | Redirects match role and current policy; query/extra values map correctly; course/assignment IDs parse; malformed IDs show a recoverable route error rather than crashing; exam/quiz remain outside normal shell. |
| ROUTE-002 | `core/router/app_router.dart` | Attempt admin-only paths as student, TA, professor, and admin; call the same backend endpoint directly under denied role. | Unauthorized route is redirected/blocked and backend returns the correct denial; hiding a navigation item is not the only protection. |
| NAV-001 | `core/router/responsive_navigation.dart` | Test just below, exactly at, and just above 800px; exercise every role destination, active nested route, hamburger/drawer, bottom bar, collapse, and sign out. | Correct nav mode at boundary; active destination matches nested path; each destination opens correct route; drawer closes after selection; no hidden role route leaks; keyboard focus is visible. |
| THEME-001 | `core/theme/app_theme.dart`, `theme_provider.dart` | Test light/dark themes, Journal/Marginalia stored value, unknown stored value, storage read/write failure, switching and app restart. | Tokens and contrast are valid; unknown/failed values safely fall back; chosen theme persists; a storage error does not crash app. |
| MOTION-001 | `core/theme/app_animations.dart` | Pump transitions normally and with reduced motion enabled. | Durations/curves are deterministic; reduced motion suppresses or shortens nonessential movement; no state change depends on animation completion. |
| UTIL-001 | `core/utils/validators.dart` | Exercise each validator with null/empty, whitespace, valid, malformed, Unicode, and boundary values found in callers. | Exact, stable validation result; no uncaught parse errors; caller and backend agree on accepted values. |
| UTIL-002 | `core/utils/error_parser.dart` | Parse known API validation, auth, conflict, timeout, network, malformed JSON, unknown status, and empty error body. | User-facing message is safe and actionable; no stack trace/token/password leaks; unknown payload uses fallback. |
| UTIL-003 | `core/utils/avatar_helper.dart` | Resolve initials/image for empty, one-word, multiword, Unicode, null URL, valid URL, and image load failure. | Stable initials/fallback; no indexing crash; failed image uses fallback. |

### 3.2 Shared components — every file has a behavioral case

| ID | File(s) | Test actions | Expected |
|---|---|---|---|
| UI-001 | `shared/journal_ui/journal_components.dart` | Pump each exported component with default, custom, disabled, long-text, and dark-theme inputs. | Semantic colors/type are applied; no overflow; disabled actions cannot fire; semantics expose labels/state. |
| UI-002 | `shared/journal_ui/journal_scaffold.dart` | Render role/path combinations at desktop/tablet/mobile; navigate nested routes; exercise drawer/profile/sign-out. | Shell layout and selected navigation remain correct; content receives constraints; role-specific routes and sign-out behave correctly. |
| UI-003 | `shared/widgets/assessment_weightage_donut.dart` | Render zero, valid total, missing category, over/under total, and dark palette; inspect semantics. | No division-by-zero/NaN; values and labels match input; warning/empty state is explicit. |
| UI-004 | `shared/widgets/hec_quality_badge.dart` | Exercise each grade/status plus unknown/null status. | Correct semantic color and accessible text; unknown state has neutral fallback. |
| UI-005 | `shared/widgets/hec_weightage_widget.dart` | Test standard values, changed values, total=100, under/over 100, and small width. | Current 30/20/50 baseline is represented correctly; invalid total is visible and blocks submit where required; values do not overflow. |
| UI-006 | `shared/widgets/marginalia_strip.dart` | Render empty, one, and many labels under light/dark and small width. | Strip wraps/clips by design, preserves labels, and has no overflow or inaccessible text. |
| UI-007 | `shared/widgets/prof_badge.dart` | Render each role/status, unknown role, long label, and both themes. | Correct role label/colors and neutral unknown fallback. |
| UI-008 | `shared/widgets/prof_breadcrumbs.dart` | Test zero, one, many crumbs, long labels, and click each ancestor. | Empty renders no stray divider; correct order; only navigable ancestors respond; label is announced. |
| UI-009 | `shared/widgets/prof_button.dart` | Test enabled, disabled, loading, icon-only, keyboard activation, repeated tap, and long label. | Callback fires once only when enabled; loading blocks duplicate action; progress/semantics are visible; minimum touch target maintained. |
| UI-010 | `shared/widgets/prof_card.dart` | Test static/clickable, hover/focus, disabled, semantic label, and constrained width. | Static card is not announced as a button; clickable card supports keyboard/focus; press does not shift layout. |
| UI-011 | `shared/widgets/prof_chip.dart` | Test selected/unselected/disabled/removable states and keyboard/touch. | Selected state is announced; callbacks fire only when available; remove action is distinct and accessible. |
| UI-012 | `shared/widgets/prof_confirm_sheet.dart` | Test confirm, cancel, scrim, escape, back, drag-close, async busy, and repeated confirm. | Correct callback exactly once; cancel has no side effect; busy state prevents duplicate; focus returns to trigger. |
| UI-013 | `shared/widgets/prof_data_table.dart` | Test empty, one/many rows, sort, pagination, selection, long cells, and mobile constraints. | Sort/pagination map to correct rows; row action uses that row's ID; empty state and semantics are clear; no horizontal overflow on supported layout. |
| UI-014 | `shared/widgets/prof_dialog.dart` | Test open/close, validation, escape/back, focus trap/return, narrow viewport, and async submit. | Dialog stays within viewport; accessible title/controls; close behavior follows policy; submit once; focus restored. |
| UI-015 | `shared/widgets/prof_empty_state.dart` | Test with/without CTA and long text. | CTA fires only when provided; empty state has a useful semantic label and no dead button. |
| UI-016 | `shared/widgets/prof_error_state.dart` | Test retry present/absent, repeated retry, and long API error. | Retry fires once; unsafe server details are not exposed; no dead retry control. |
| UI-017 | `shared/widgets/prof_leading_stripe.dart` | Test success/warning/critical/neutral and high-contrast themes. | Stripe matches semantic state and does not carry meaning by color alone. |
| UI-018 | `shared/widgets/prof_loading_skeleton.dart` | Pump skeleton with reduced motion, dispose while animating, and compare target layout sizes. | No exception after dispose; reduced motion respected; skeleton dimensions prevent layout shift. |
| UI-019 | `shared/widgets/prof_search_bar.dart` | Type, clear, submit, paste, IME action, empty query, and dispose. | Query updates once and in expected order; clear empties; keyboard action submits; no stale callback after dispose. |
| UI-020 | `shared/widgets/prof_shimmer.dart` | Test animation enabled/disabled and disposal. | Shimmer is decorative, motion-safe, does not alter semantics/layout, and stops on disposal. |
| UI-021 | `shared/widgets/prof_stat_card.dart` | Render zero/null/large/fractional metrics and long caption. | Correct numeric text, tabular figures, semantic label, and responsive layout. |
| UI-022 | `shared/widgets/prof_text_field.dart` | Required, optional, obscured, multiline, prefix/suffix, disabled, error, focus, autofill, max length, and submit. | Text/selection/controller survive rebuild; validator and error text work; keyboard/autofill settings are correct; disposed controller is not reused. |
| UI-023 | `shared/widgets/prof_toast.dart` | Show success/error/info, overlapping toasts, dismissal, timeout, and reduced motion. | Correct semantic message; no stale overlay or duplicate; timer cancels on dispose; toast does not cover primary action indefinitely. |
| UI-024 | `shared/widgets/prof_weight_slider.dart` | Test min/max/tick values, keyboard adjustment, label/value update, disabled, and invalid initial value. | Value clamps/validates as specified; callback receives correct numeric value; label stays synchronized and accessible. |
| UI-025 | `shared/widgets/submission_triage.dart` | Render each triage reason, no issue, multiple reasons, and unknown reason. | Every reason maps to correct semantic badge; clean result has no false badge; unknown reason is safe. |

### 3.3 Auth and profile feature files

| ID | File(s) | Test actions | Expected |
|---|---|---|---|
| AUTH-001 | `features/auth/data/auth_repository.dart` | Mock each endpoint: login, register, verify/resend, forgot/reset; valid response, 4xx/5xx, timeout, malformed response. | Correct payload and typed result; token/session handling is correct; errors map safely; no secret is logged. |
| AUTH-002 | `features/auth/providers/auth_provider.dart` | Exercise initial loading, authenticated, logged out, login failure, refresh, logout, and revocation. | Provider state transitions exactly once; concurrent refresh does not duplicate; logout clears protected state. |
| AUTH-003 | `features/auth/presentation/login_screen.dart` | Email/password valid/invalid, autofill, visibility toggle, enter key, pending, invalid credentials, locked account, network error, each role redirect. | Field validation and error states match repository; submit disabled while pending; correct redirect and no password leakage. |
| AUTH-004 | `register_screen.dart` | Full name/email/institution ID, role selector, password rules, submit success/failure and pending approval. | Each field validates; role is mapped correctly; payload is correct; success follows verification policy. |
| AUTH-005 | `verify_email_screen.dart` | Token present/missing/expired, query email, resend, already verified, reload. | Correct state and endpoint; invalid links recover; resend feedback; no crash on absent query. |
| AUTH-006 | `forgot_password_screen.dart` | Email blank/malformed/unknown/known, duplicate request and API failure. | Validation works; response avoids unintended account enumeration; error/success recover without stale form. |
| AUTH-007 | `reset_password_screen.dart` | Token plus new/confirm fields, weak/mismatch/expired, show/hide, submit error/success. | Rules and match indicator update live; invalid token is recoverable; request sends token/password correctly. |
| PROF-001 | `features/profile/presentation/profile_screen.dart` | Name update; current/new/confirm password; light/dark/system or design selector; sign out and revoke all sessions. | Validation, persistence, confirmations, secure storage, and session revocation are correct; failure preserves values safely. |

### 3.4 Courses, assignment authoring, student work, TA grading, and exam utilities

| ID | File(s) | Test actions | Expected |
|---|---|---|---|
| COURSE-001 | `features/courses/data/course_repository.dart` | Exercise each course, roster, CLO, assignment, submission, materials, join/enroll, grade/export, and assistant method with query/body/multipart variants and errors. | Correct path, HTTP method, IDs, encoding, nullable fields, and status handling; failures do not fabricate success. |
| COURSE-002 | `features/courses/providers/course_providers.dart` | Test provider loading, cache hit, invalidation after create/edit/enroll/archive, error/retry, and course-ID changes. | Stale course/analytics/roster values are invalidated; no cross-course data leak. |
| COURSE-003 | `course_list_screen.dart` | Search, semester/status filters, pagination if present, join/create actions, empty/loading/error, active/archive. | Filters compose; actions route to correct role-safe flow; no-match clear; list refresh after mutation. |
| COURSE-004 | `create_course_screen.dart` | Code, title, department, section, academic term, professor/master-course selectors, credits, summary, HEC weights, threshold/CLO values; create and edit. | Required and unique fields validate; each selector maps ID/value; thresholds/weights honor bounds; edit initialization and save round-trip are correct. |
| COURSE-005 | `course_detail_screen.dart` | Assessments/roster/CLO/settings/materials tabs; copy code; single enrollment role dropdown; CSV import/export; CLO add/edit/delete; materials; archive/delete. | Correct tab data/action; code copies exactly; CSV constraints/results are clear; CLO state refreshes; destructive action requires confirmation and permissions. |
| COURSE-006 | `assignment_creation_wizard.dart` | Category/subcategory/type, title/instructions, marks/weight, optional due date/time, CLOs, duration, late toggle/penalties, question/part/marks, MCQ options/correct answer, rubric criteria/weights/levels, draft/publish. | Each branch validates required values and request mapping; MCQ rubric rule stays correct; rubric totals; no duplicate submit; payload preserves order and IDs. Include DATE-001 through DATE-012 below. |
| DATE-001 | `assignment_creation_wizard.dart` | Open picker and inspect every selectable day around today's boundary; attempt yesterday with mouse and keyboard. | Yesterday cannot be selected for a new deadline. Current code is known to fail this expected result. |
| DATE-002 | `assignment_creation_wizard.dart`, `course_repository.dart` | Select today + future time; capture mocked API payload. | Local date/time preserved as same instant in UTC; UI displays selected local value. |
| DATE-003 | Same | Select today + earlier time; submit. | Past instant rejected or constrained; never silently saved as an expired deadline. |
| DATE-004 | Same | Today at 23:59, tomorrow, month/year boundary, leap day. | Date/time and UTC serialization are correct; no one-day shift. |
| DATE-005 | Same | Cancel date picker and cancel time picker independently, with and without prior deadline. | No partial date mutation; existing value stays unchanged. |
| DATE-006 | Same | Edit future deadline; change date only/time only; save/reload. | Existing value initializes correctly; changed components persist. |
| DATE-007 | Same | Edit assignment whose deadline is already past; open/cancel/change picker. | No picker assertion; product policy for unchanged historical deadline is explicit; any new selection obeys no-past rule. |
| DATE-008 | Student assignment view | Read a deadline near midnight in UTC+5 and UTC browser settings. | Correct local date/time display from UTC instant. |
| DATE-009 | Student submission + backend | Submit just before, at, and after deadline with late policy off/on. | Server boundary is authoritative; late penalty/cap is applied exactly once. |
| DATE-010 | Wizard + backend | Publish with no optional deadline. | Null/omission follows current API contract and means open/untimed. |
| DATE-011 | Wizard + backend | Set invalid type, malformed ISO value, or UTC-offset boundary through request validation. | API rejects invalid timestamp safely and leaves no partial assignment/rubric. |
| DATE-012 | Same | Repeat under timezone UTC+5 and UTC; advance fixed clock across midnight. | Date-only eligibility uses local calendar day; UTC is only transport/storage representation. |
| COURSE-007 | `assignment_detail_screen.dart` | Role-specific tabs; student written/MCQ/file answer; professor/TA rubric/score/feedback; dispute appeal; proctor filters/config; search/navigation. | Answer state and grading fields bind to correct record; score 0/max/over-max works; publish/appeal/review permissions hold; errors preserve input. |
| COURSE-008 | `student_dashboard_screen.dart` | Upcoming deadlines, queue rows, feedback/disputes, enrollment empty state, refresh and links. | Deadline labels use correct local date; actions route to matching course/assignment; stale cache refreshes. |
| COURSE-009 | `ta_dashboard_screen.dart` | Queue status/filter/search/sort, workload values, assignment open, return navigation. | Only assigned work appears; counts match rows; empty/error/retry; grading action opens correct submission. |
| COURSE-010 | `exam_screen.dart` | Preflight, start, each text/code/MCQ answer, question nav, timer, autosave, fullscreen/focus, network, submit. | Correct state and backend request; per-question answers remain separate; timer/termination/auto-submit and proctor strikes are correct; focus recovery preserves work. |
| COURSE-011 | `quiz_attempt_screen.dart` | Every answer type, next/prev/jump, flag/unflag, timer, review, submit, proctor switch. | Selection and flags persist; unanswered/answered state correct; auto-submit once; offline/error recovery. |
| COURSE-012 | `widgets/exam_mobile_block_view.dart` | Render blocked state; activate return action. | Explanatory message and one working return action; keyboard/touch support. |
| COURSE-013 | `widgets/recent_feedback_widget.dart` | Empty, one/many feedback items, long text, tap destination. | Correct ordering/text; safe overflow; tap opens matching item. |
| COURSE-014 | `widgets/upcoming_deadlines_widget.dart` | Empty, today/tomorrow/past/future deadlines, malformed/null deadline. | Correct local-day labels and urgency; invalid date has safe fallback; no negative-day mislabel. |
| EXAM-001 | `utils/exam_config_loader.dart` | Valid config, missing keys, unknown type, wrong primitive types, out-of-range timing/strike values. | Defaults/failures follow contract; values are bounded; no cast exception. |
| EXAM-002 | `utils/exam_draft_serializer.dart` | Text, code, MCQ, empty, Unicode, multi-question, legacy, malformed input encode/decode round-trip. | No answer/question loss or type confusion; unknown legacy data fails safely. |
| EXAM-003 | `utils/exam_route.dart` | Construct route with each optional extra, missing values, wrong types, malformed IDs. | URL/extra maps all required values; fallback values are explicit; bad IDs recover safely. |
| EXAM-004 | `utils/exam_state_machine.dart` | Exercise every legal transition, every illegal transition, duplicate event, termination and restart. | Legal transitions succeed once; illegal transitions are rejected without corrupting state. |
| EXAM-005 | `utils/exam_submission.dart` | Empty and populated text/file/MCQ; submit retry; auto-submit and regular submit. | Flags/payload indicate correct mode; no empty placeholder is misclassified; retry does not duplicate submission. |
| EXAM-006 | `utils/mcq_parser.dart` | JSON, markdown, plaintext, malformed, 0/1/4 options, Unicode, duplicate numbering, answer key. | Correct question/options/answer; no false parse of ordinary text; malformed input returns safe empty/error result. |
| EXAM-007 | `utils/mobile_proctor_service.dart` | Android, non-Android, web/VM; start/end lock; plugin throws/unavailable. | Native lock called only on supported platform; graceful no-op/failure state elsewhere. |
| EXAM-008 | `utils/offline_violation_queue.dart` | Enqueue, order, drain success, drain failure, duplicate, empty, offline/online toggle. | FIFO retained on failure; no lost/duplicated violation; status accurately reflects queue. |
| EXAM-009 | `utils/proctor_attempts.dart` | Repeated attempts by one student, active/flagged/dismissed, missing data, ordering. | Attempts remain distinct; counts and flags are correct. |
| EXAM-010 | `utils/proctor_detector.dart` | Every violation type, dedupe window, focus-loss grouping, restore mode, file picker grace, timer reset. | Correct events deduplicate; intentional restore/picker does not create false strikes; safety reset works. |
| EXAM-011 | `utils/web_window_listener.dart`, `_stub.dart`, `_web.dart` | Visibility, blur/focus, tab switch, unsupported platform, duplicate listener registration/dispose. | Web events map once; native stub safe; listeners removed; no false strike during expected browser picker/restore. |

### 3.5 Analytics, admin, and server API coverage

| ID | File(s) | Test actions | Expected |
|---|---|---|---|
| ANALYTICS-001 | `features/analytics/data/analytics_repository.dart`, `providers/analytics_provider.dart` | Valid course ID/threshold, 0/50/100 boundary, refresh, cache invalidation, export and server errors. | Query/body correct; cache scoped to course and threshold; export filename/data/error handled; no stale course result. |
| ANALYTICS-002 | `analytics_dashboard_screen.dart` | Loading/error/retry/no data, course change, slider threshold, grade chart, CLO chart, at-risk boundary, export. | Chart labels/data agree with API; no-data is readable; 49.9% at-risk and 50.0% not if rule is `<50`; export feedback and responsive layout work. |
| ADMIN-001 | `features/admin/data/admin_repository.dart`, `providers/admin_providers.dart` | Users page/role filters, create/update/role/reset/approve/reject/semester/HEC operations, errors, cache invalidation. | Correct payload and authorization; UI refreshes after mutation; failure does not optimistically claim success. |
| ADMIN-002 | `admin_dashboard_screen.dart`, `pending_approvals_tab.dart` | User Management, Pending Approvals, Semesters, HEC tabs; approve/reject; semester form; date start/end; credit slider; grading radio. | Each tab/action maps to correct endpoint/state; start <= end; admin-only; duplicate action guarded; historical semester dates remain supported. |
| ADMIN-003 | `user_management_screen.dart` | Search, role/status filters, pagination, activate/deactivate, row actions, empty/error state. | Filters compose and clear; actions target exact user; last-admin/self-deactivation safeguards hold. |
| ADMIN-004 | `widgets/add_user_dialog.dart` | Name/email/role/temp password, valid/invalid/duplicate, submit/cancel, async failure. | Required fields and roles validate; payload correct; busy prevents duplicate; failure preserves data. |
| ADMIN-005 | `widgets/change_role_dialog.dart` | Choose every role, cancel, confirm, attempt invalid/self/last-admin change. | One role selected; cancel leaves account unchanged; server guard respected. |
| ADMIN-006 | `widgets/reset_password_dialog.dart` | Empty/short/valid password, show/hide, submit/error/success/cancel. | Password requirement enforced; secret hidden by default; no secret shown in success message/log. |
| ADMIN-007 | `widgets/user_detail_dialog.dart` | Valid/partial/unknown user data, close, narrow screen. | All available details render safely; null fields use fallback; close/focus behavior correct. |

### 3.6 Backend files and service contracts

Every backend module gets a direct unit/contract test or is explicitly covered by a router/service integration case. For request endpoints, each route needs: unauthenticated; each allowed/denied role; valid request; missing required field; wrong type; lower/upper boundary and one outside; missing/foreign resource; duplicate/retry; expected error; and transaction rollback where a multi-step write is involved.

| ID | Backend source file(s) | Required test cases |
|---|---|---|
| PY-001 | `app/__init__.py`, `api/__init__.py`, `api/v1/__init__.py`, `config/__init__.py`, `core/__init__.py`, `db/__init__.py`, `models/__init__.py`, `schemas/__init__.py`, `services/__init__.py`, `tasks/__init__.py` | Import/export contract: importing package does not start worker, connect to external service, mutate data, or fail due optional config; public model/schema exports resolve. |
| PY-002 | `app/main.py` | App factory/lifespan, health/version routes, CORS, static mount, startup/shutdown, TESTING flag disables daemons, dependency override and exception response. |
| PY-003 | `app/celery_app.py` | Broker/backend config, task registration, eager/test behavior, missing broker, task failure result; importing module does not start broker connection. |
| PY-004 | `app/config/llm_config.py`, `app/core/config.py`, `app/config/settings.py` | Environment defaults, missing/invalid values, URL validation, secret redaction, test-mode isolation, config precedence, unsupported provider/model. |
| PY-005 | `app/core/auth_guards.py`, `dependencies.py`, `proctor_config.py` | Authenticated/anonymous, active/locked/unapproved/verified, role matrix, course ownership/delegation, proctor policy defaults and invalid config. |
| PY-006 | `app/core/security.py` | Password hash/verify, wrong password, malformed hash, access/refresh token expiry, invalid signature, revocation boundary, claim validation, timezone-aware expiry. |
| PY-007 | `app/db/base.py` | Session commit/rollback, dependency close, async transaction failure, test DB override, no live DB access under test configuration. |
| PY-008 | `app/models/user.py`, `course.py`, `assignment.py`, `rubric.py`, `submission.py`, `analytics.py`, `exam_attempt.py`, `quiz_obe.py` | Required fields/defaults, foreign-key and relationship integrity, enum/status values, uniqueness, cascade policy, nullable boundary, timezone/date persistence, score constraints. |
| PY-009 | `app/schemas/auth.py`, `user.py`, `course.py`, `assignment.py`, `rubric.py`, `submission.py`, `analytics.py` | Each request/response schema: valid round-trip, required/optional, wrong type, length/range, enum, nested object, forbidden extra field, datetime timezone parse/serialization, redacted secrets. |
| PY-010 | `app/api/v1/auth.py` | Registration policy/role, email verification token, login throttling/lockout, refresh/revoke, password reset, invalid/expired token, error response and no account enumeration. |
| PY-011 | `app/api/v1/users.py` | Profile get/update, user search/pagination, role/status/reset, self/last-admin restrictions, cross-user access, admin guard and audit result. |
| PY-012 | `app/api/v1/courses.py` | Create/edit/list/detail/archive/delete, join code generation/join, enrollment/roster/CSV, CLO/settings/materials; roles, duplicate code, malformed CSV, size/type, transaction rollback. |
| PY-013 | `app/api/v1/assignments.py` | Create/update/list/detail/publish/draft, category/type/marks/weight/CLO, due date, rubric mapping, role/course scope, nullable deadline, past-deadline policy, partial rubric failure rollback. |
| PY-014 | `app/api/v1/submissions.py` | Text/file/MCQ submissions, late policy, duplicate/retry, grading, appeals, feedback, status guards, AI fail/manual fallback, role/course/student ownership, max-mark constraints. |
| PY-015 | `app/api/v1/exams.py` | Start/resume, timer/deadline, draft autosave, heartbeat, focus/tab violations, idempotent submit, expiry/409, concurrency, unauthorized attempts and transaction consistency. |
| PY-016 | `app/api/v1/quizzes.py` | Create/configure/attempt, question/option validation, result publication, timer, proctor state, duplicate answer/submit, ownership/role and boundary timing. |
| PY-017 | `app/api/v1/analytics.py` | Course access, threshold query boundaries, all aggregates, no-data, cache refresh, export response/content type, invalid course ID. |
| PY-018 | `app/services/auth_service.py`, `registration_policy.py`, `user_service.py` | Registration approval/verification, login throttle/lock, reset, token revocation, user role/security guards, duplicate and concurrent mutation. |
| PY-019 | `app/services/course_service.py`, `student_access.py`, `student_dashboard_service.py` | Course ownership, join/enrollment role, dashboard counts and links, empty data, foreign course isolation, archived/active visibility. |
| PY-020 | `app/services/assignment_service.py`, `assignment_access.py` | Valid/invalid assignment values, category/type mapping, deadline policy, course/TA/student access, save/update and multi-step rollback. |
| PY-021 | `app/services/submission_service.py` | On-time/at/after deadline, late allowed/disallowed, penalty/cap, graded/closed assignment, missing assignment, duplicate/retry, race at boundary. |
| PY-022 | `app/services/grading_pipeline.py` | Valid provider response, aliases/normalization, malformed JSON, missing criterion, score-sum mismatch, rounding tolerance, provider timeout, manual fallback and no answer loss. |
| PY-023 | `app/services/analytics_service.py` | Mean/median/deviation, empty/single cohort, HEC grade mapping, at-risk exact threshold, rubric/CLO aggregation, invalid inputs. |
| PY-024 | `app/services/approval_state.py` | Legal/illegal approval transitions, repeated approval, reject-after-approve, concurrent decision, audit idempotency. |
| PY-025 | `app/services/cache_service.py` | Cache miss/hit/expiry/invalidate, serialization failure, backend unavailable, key includes role/course/threshold, stale data after mutation. |
| PY-026 | `app/services/document_ingestion.py` | Supported/unsupported file, empty/large/corrupt document, encoding, extraction error, prompt injection in document treated as data, safe cleanup. |
| PY-027 | `app/services/email_service.py` | Valid configuration, missing configuration, SMTP success/failure/timeout, safe retry, no password/token in logs. |
| PY-028 | `app/services/exam_monitor.py` | Start/stop, heartbeat timeout, duplicate event, expired attempt, test mode disables background worker, graceful shutdown. |
| PY-029 | `app/services/intent_router.py` | Known intent, ambiguous input, unknown intent, malformed model response, provider failure, safe fallback with no unauthorized tool action. |
| PY-030 | `app/services/assignment_access.py` | Professor owner, delegated TA, enrolled student, unrelated user, archived course, missing assignment. |
| PY-031 | `app/tasks/__init__.py` | Task package import and task registration; no eager external side effects. |

The service/API cases above are a minimum per file. Where multiple files share a case row, tests must still identify which module's public behavior they exercise; one broad smoke test does not replace a direct boundary test.

## 4. File-by-file traceability checklist

Mark a file covered only when the named test exists and has been executed. “Listed” means the case is specified here, not that implementation is complete.

### Frontend — `frontend/lib` (87 files)

| File or file group | Cases |
|---|---|
| `app.dart`, `main.dart` | APP-001 |
| `core/device/device_inspector.dart`, `_stub.dart`, `_web.dart` | DEV-001 |
| `core/network/api_constants.dart`, `dio_client.dart` | API-001, NET-001 |
| `core/router/app_router.dart`, `responsive_navigation.dart` | ROUTE-001, ROUTE-002, NAV-001 |
| `core/theme/app_animations.dart`, `app_theme.dart`, `theme_provider.dart` | MOTION-001, THEME-001 |
| `core/utils/avatar_helper.dart`, `error_parser.dart`, `validators.dart` | UTIL-003, UTIL-002, UTIL-001 |
| `features/admin/data/admin_repository.dart`, `providers/admin_providers.dart` | ADMIN-001 |
| `features/admin/presentation/admin_dashboard_screen.dart`, `pending_approvals_tab.dart`, `user_management_screen.dart` | ADMIN-002, ADMIN-003 |
| `features/admin/presentation/widgets/add_user_dialog.dart`, `change_role_dialog.dart`, `reset_password_dialog.dart`, `user_detail_dialog.dart` | ADMIN-004 through ADMIN-007 |
| `features/analytics/data/analytics_repository.dart`, `providers/analytics_provider.dart`, `presentation/analytics_dashboard_screen.dart` | ANALYTICS-001, ANALYTICS-002 |
| `features/auth/data/auth_repository.dart`, `providers/auth_provider.dart` | AUTH-001, AUTH-002 |
| `features/auth/presentation/login_screen.dart`, `register_screen.dart`, `verify_email_screen.dart`, `forgot_password_screen.dart`, `reset_password_screen.dart` | AUTH-003 through AUTH-007 |
| `features/courses/data/course_repository.dart`, `providers/course_providers.dart` | COURSE-001, COURSE-002 |
| `features/courses/presentation/course_list_screen.dart`, `create_course_screen.dart`, `course_detail_screen.dart` | COURSE-003 through COURSE-005 |
| `features/courses/presentation/assignment_creation_wizard.dart`, `assignment_detail_screen.dart` | COURSE-006, COURSE-007, DATE-001 through DATE-012 |
| `features/courses/presentation/student_dashboard_screen.dart`, `ta_dashboard_screen.dart` | COURSE-008, COURSE-009 |
| `features/courses/presentation/exam_screen.dart`, `quiz_attempt_screen.dart` | COURSE-010, COURSE-011 |
| `features/courses/presentation/widgets/exam_mobile_block_view.dart`, `recent_feedback_widget.dart`, `upcoming_deadlines_widget.dart` | COURSE-012 through COURSE-014 |
| `features/courses/utils/exam_config_loader.dart`, `exam_draft_serializer.dart`, `exam_route.dart`, `exam_state_machine.dart`, `exam_submission.dart` | EXAM-001 through EXAM-005 |
| `features/courses/utils/mcq_parser.dart`, `mobile_proctor_service.dart`, `offline_violation_queue.dart`, `proctor_attempts.dart`, `proctor_detector.dart` | EXAM-006 through EXAM-010 |
| `features/courses/utils/web_window_listener.dart`, `_stub.dart`, `_web.dart` | EXAM-011 |
| `features/profile/presentation/profile_screen.dart` | PROF-001 |
| `shared/journal_ui/journal_components.dart`, `journal_scaffold.dart` | UI-001, UI-002 |
| `shared/widgets/assessment_weightage_donut.dart`, `hec_quality_badge.dart`, `hec_weightage_widget.dart`, `marginalia_strip.dart` | UI-003 through UI-006 |
| `shared/widgets/prof_badge.dart`, `prof_breadcrumbs.dart`, `prof_button.dart`, `prof_card.dart`, `prof_chip.dart` | UI-007 through UI-011 |
| `shared/widgets/prof_confirm_sheet.dart`, `prof_data_table.dart`, `prof_dialog.dart`, `prof_empty_state.dart`, `prof_error_state.dart` | UI-012 through UI-016 |
| `shared/widgets/prof_leading_stripe.dart`, `prof_loading_skeleton.dart`, `prof_search_bar.dart`, `prof_shimmer.dart`, `prof_stat_card.dart` | UI-017 through UI-021 |
| `shared/widgets/prof_text_field.dart`, `prof_toast.dart`, `prof_weight_slider.dart`, `submission_triage.dart` | UI-022 through UI-025 |

### Backend — `backend/app` (60 files)

| File or file group | Cases |
|---|---|
| `__init__.py`, `api/__init__.py`, `api/v1/__init__.py`, `config/__init__.py`, `core/__init__.py`, `db/__init__.py`, `models/__init__.py`, `schemas/__init__.py`, `services/__init__.py`, `tasks/__init__.py` | PY-001 |
| `main.py`, `celery_app.py` | PY-002, PY-003 |
| `config/llm_config.py`, `config/settings.py`, `core/config.py` | PY-004 |
| `core/auth_guards.py`, `core/dependencies.py`, `core/proctor_config.py`, `core/security.py` | PY-005, PY-006 |
| `db/base.py` | PY-007 |
| `models/analytics.py`, `assignment.py`, `course.py`, `exam_attempt.py`, `quiz_obe.py`, `rubric.py`, `submission.py`, `user.py` | PY-008 |
| `schemas/analytics.py`, `assignment.py`, `auth.py`, `course.py`, `rubric.py`, `submission.py`, `user.py` | PY-009 |
| `api/v1/auth.py`, `users.py`, `courses.py`, `assignments.py`, `submissions.py`, `exams.py`, `quizzes.py`, `analytics.py` | PY-010 through PY-017 |
| `services/auth_service.py`, `registration_policy.py`, `user_service.py` | PY-018 |
| `services/course_service.py`, `student_access.py`, `student_dashboard_service.py` | PY-019 |
| `services/assignment_service.py`, `assignment_access.py` | PY-020, PY-030 |
| `services/submission_service.py`, `grading_pipeline.py`, `analytics_service.py` | PY-021 through PY-023 |
| `services/approval_state.py`, `cache_service.py`, `document_ingestion.py`, `email_service.py`, `exam_monitor.py`, `intent_router.py` | PY-024 through PY-029 |

## 5. Current automated coverage map

The baseline run covers the current 28 Flutter test files (87 passing test cases) and 36 backend test files (156 passing, 3 deselected). Existing frontend coverage includes API/auth repositories, device inspection, course filtering/mobile, exam routing/draft/proctor/submission, structured question parsing, triage, theme tokens, and a small set of widget journeys. Existing backend coverage includes auth/security, assignment/course access and validation, exam concurrency/proctoring, grading, submissions, analytics, cache, deployment, and selected migration contracts.

The most important uncovered behavior identified so far is the actual assignment date picker boundary and local date/time to UTC round-trip. The current Selenium suite covers role journeys but not every field; it is blocked until it is guaranteed to use a disposable database.

## 6. Execution order

1. Set up a disposable database and re-run the existing passing baselines there.
2. Add DATE-001/002/003 widget/repository tests first and verify the current yesterday-selection behavior fails the desired case before touching production code.
3. Add component/core tests UI-001 through UI-025 and utility/network tests DEV/API/NET/UTIL/EXAM in small batches.
4. Add per-screen field widget tests AUTH/PROF/COURSE/ANALYTICS/ADMIN.
5. Add API/schema/service cases PY-001 through PY-031, avoiding duplicated tests where an existing test already covers the exact behavior; update traceability with the existing filename instead.
6. Run every changed focused test, then complete Flutter and backend suites, then Selenium role/field journeys against scratch DB. Record actual counts, failures, screenshots, and skipped cases.

## 7. Non-goals and safety

- This catalog does not change application code or claim every case already passes.
- Do not add a weak test merely to create one test per file. Package initializer files are covered by import/side-effect contract; shared widgets by focused interaction tests; business modules by direct public-contract tests.
- Do not run Selenium against the configured database until it is confirmed disposable. Never use the repository-root `run_tests.py` defaults for this audit.
- Filesystem execution boundary: this catalog is saved in the current writable workspace. The FYP_YASIN repository is `E:\FYP_YASIN`, outside this session's configured write root; adding executable test files there requires write access or opening that repository as the active workspace.
