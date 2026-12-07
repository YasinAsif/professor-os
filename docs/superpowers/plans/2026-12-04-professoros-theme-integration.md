# ProfessorOS Theme Integration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Tasks are grouped into independent checkpoints; each screen group must pass its focused tests before the next group begins.

**Goal:** Replace FYP_YASIN’s Journal and Marginalia interfaces with the ProfessorOS design system and motion while preserving every existing route, role-specific action, validation, and API workflow.

**Architecture:** Port the ProfessorOS token and interaction patterns into FYP_YASIN’s existing Flutter app. Keep Riverpod, GoRouter, repositories, backend contracts, and screen state as the source of behavior; change the presentation layer and theme state only, except for the due-date validation fix in Task 1.

**Tech Stack:** Flutter/Dart from `frontend/pubspec.yaml` (Dart `^3.5.3`), Flutter Riverpod, GoRouter, `google_fonts`, existing Flutter animation APIs, pytest backend suite. Add no dependencies.

---

## Decisions and boundaries

- ProfessorOS replaces both `DesignSystem.journal` and `DesignSystem.marginalia`; it is the only design system after migration.
- Theme mode is System, Light, or Dark and remains persistent using the existing secure-storage preference mechanism.
- Use the source design’s emerald accent, light/dark palette, typography, spacing, radius, and motion values. Keep status colors meaningful for success, warning, and error.
- Keep actual FYP_YASIN identity, course data, provider state, route parameters, permission rules, validation, and API calls. Do not copy `lib/data/mock.dart`, the prototype’s role simulator, its demo toolbar, or its mock navigation.
- Keep GoRouter and its deep links. Adapt the source rail/drawer and transitions to the current route tree.
- Keep exam and quiz in focus mode without the normal app shell.
- Preserve the current responsive navigation behavior while centralizing its breakpoint. Do not change role routing as part of visual work.
- Before the wizard redesign, fix the verified date-picker, rubric-validation, and empty-CLO overflow defects and establish regression tests.

## Current repository map

### Theme, motion, and shell

- `frontend/lib/core/theme/app_theme.dart` — current Journal, Marginalia, and dark palettes plus `ThemeData.themeFor`.
- `frontend/lib/core/theme/theme_provider.dart` — current `DesignSystem` and Light/Dark preferences in secure storage.
- `frontend/lib/core/theme/app_animations.dart` — existing shared animation durations.
- `frontend/lib/app.dart` — applies `themeStateProvider` to `MaterialApp.router`.
- `frontend/lib/core/router/app_router.dart` — auth redirect, role landing behavior, route tree, and role-aware desktop rail.
- `frontend/lib/core/router/responsive_navigation.dart` — mobile navigation shell and breakpoint policy.
- `frontend/lib/shared/journal_ui/journal_scaffold.dart` and `journal_components.dart` — current Journal shell and components.

### Shared widgets to migrate

Reuse and update the existing controls rather than creating a parallel widget library:

- `frontend/lib/shared/widgets/prof_button.dart`, `prof_card.dart`, `prof_chip.dart`, `prof_text_field.dart`, `prof_badge.dart`, `prof_breadcrumbs.dart`, `prof_leading_stripe.dart`
- `frontend/lib/shared/widgets/prof_data_table.dart`, `prof_search_bar.dart`, `prof_weight_slider.dart`, `hec_weightage_widget.dart`, `assessment_weightage_donut.dart`, `hec_quality_badge.dart`, `submission_triage.dart`, `marginalia_strip.dart`
- `frontend/lib/shared/widgets/prof_dialog.dart`, `prof_confirm_sheet.dart`, `prof_empty_state.dart`, `prof_error_state.dart`, `prof_loading_skeleton.dart`, `prof_shimmer.dart`, `prof_stat_card.dart`, `prof_toast.dart`

### Screen groups

- Auth: `features/auth/presentation/{login,register,verify_email,forgot_password,reset_password}_screen.dart`
- Courses and assessments: `features/courses/presentation/{student_dashboard,ta_dashboard,course_list,create_course,course_detail,assignment_creation_wizard,assignment_detail,exam,quiz_attempt}_screen.dart`
- Analytics: `features/analytics/presentation/analytics_dashboard_screen.dart`
- Admin: `features/admin/presentation/{admin_dashboard,user_management_screen,pending_approvals_tab}.dart` and `features/admin/presentation/widgets/{add_user_dialog,change_role_dialog,reset_password_dialog,user_detail_dialog}.dart`
- Profile: `features/profile/presentation/profile_screen.dart`
- Existing relevant tests: `frontend/test/theme_tokens_test.dart`, `role_mobile_test.dart`, `course_mobile_test.dart`, `collapsible_sidebar_test.dart`, `assignment_deadline_widget_test.dart`, `login_and_course_tweaks_test.dart`, `exam_screen_widget_test.dart`, and the existing repository/state tests.

### ProfessorOS reference files

Read these as references during implementation; do not import demo application state or mock content:

- `E:/professoros_flutter/professoros/lib/theme/app_tokens.dart`
- `E:/professoros_flutter/professoros/lib/theme/app_theme.dart`
- `E:/professoros_flutter/professoros/lib/core/motion.dart`
- `E:/professoros_flutter/professoros/lib/core/layout.dart`
- `E:/professoros_flutter/professoros/lib/core/nav.dart`
- `E:/professoros_flutter/professoros/lib/widgets/{shell,tactile,app_card,app_input,sheets,toast,burst,progress,reveal,tilt,count_up}.dart`
- Matching source screens under `E:/professoros_flutter/professoros/lib/screens/`.

## Task 1: Fix and lock the existing assignment-wizard defects

**Files:**

- Modify: `frontend/lib/features/courses/presentation/assignment_creation_wizard.dart`
- Modify: `backend/app/schemas/assignment.py`
- Modify: `backend/app/services/assignment_service.py` to enforce the deadline rule in create/update service paths as a second guard behind schema validation.
- Test: `frontend/test/assignment_deadline_widget_test.dart`
- Test: `frontend/test/assignment_creation_wizard_validation_test.dart` (new)
- Test: `backend/tests/test_assignment_validation.py`

- [ ] Keep `[DATE-001]` as a failing regression test and assert that the picker’s `firstDate` is `DateUtils.dateOnly(DateTime.now())`.
- [ ] Change `[DATE-002]` to assert that the first selectable day is today and that today and a later day can be selected; the test should not accept yesterday as a valid lower bound.
- [ ] Add a test selecting today with an earlier-than-now time and assert that the wizard reports a validation error and blocks Publish.
- [ ] Add backend schema/service tests for optional `None`, future deadline, past deadline on create, past deadline on update, and the chosen naive-timestamp policy. Treat a naive timestamp as UTC to match the existing submission service’s current behavior unless callers prove that they rely on another convention.
- [ ] Add widget tests that change rubric weights away from 100 and blank a criterion name; assert Publish is disabled before any repository request can be made.
- [ ] Add a widget test for an empty CLO provider at the current desktop width and a 390px viewport; assert there is no RenderFlex overflow and the “Add Default CLO-1” action remains visible.
- [ ] Run the focused tests and capture the current failures before changing production code.
- [ ] Set the date picker’s lower bound to the local calendar date today. Reject a selected same-day time earlier than the current local time. Serialize valid selected local date/time to UTC as the existing payload does.
- [ ] Include rubric count, criterion-name, level, and total-weight checks in the wizard’s Publish gate. Keep the server-side publish validation as the authority. Do not send create/save/publish requests if the client-visible rubric is invalid.
- [ ] Replace the empty-CLO horizontal `Row` with a responsive layout that wraps the text and action at constrained widths.
- [ ] Run focused frontend tests, backend assignment validation tests, then analyze the frontend.

Run from `E:/FYP_YASIN/frontend`:

```powershell
flutter test --no-pub --concurrency=1 test/assignment_deadline_widget_test.dart test/assignment_creation_wizard_validation_test.dart
flutter analyze --no-pub
```

Run backend tests from `E:/FYP_YASIN`:

```powershell
$env:PYTHONPATH = 'E:/FYP_YASIN/backend'
python -m pytest backend/tests/test_assignment_validation.py -q
```

Expected: focused tests pass, the picker blocks yesterday and past same-day times, invalid rubrics do not create a draft, and empty-CLO layout has no overflow.

## Task 2: Establish token and theme contracts

**Files:**

- Create: `frontend/lib/core/theme/professor_tokens.dart`
- Create: `frontend/lib/core/theme/professor_type.dart`
- Modify: `frontend/lib/core/theme/app_theme.dart`
- Modify: `frontend/lib/core/theme/theme_provider.dart`
- Modify: `frontend/lib/app.dart`
- Test: `frontend/test/theme_tokens_test.dart`

- [ ] Add token tests for light/dark page, canvas, surface, border, primary ink, emerald, warning, critical, and success pairs.
- [ ] Add tests for theme mode selection: system follows platform brightness; explicit Light and Dark override it.
- [ ] Add persistence tests for stored `light`, `dark`, and `system`, missing/unknown value fallback, and secure-storage read/write failure.
- [ ] Run the focused tests and confirm the new token/mode cases fail against the current Journal/Marginalia implementation.
- [ ] Create `ProfessorTokens extends ThemeExtension<ProfessorTokens>` with the source light and dark semantic colors and shadows. Add a `BuildContext` getter that reads the extension from `Theme.of(context)`.
- [ ] Add shared spacing/radius constants and Inter/JetBrains Mono type helpers based on the source scale. Keep the number helper configured with tabular figures.
- [ ] Replace `DesignSystem` state with one ProfessorOS theme state and a System/Light/Dark mode. Preserve the existing mode storage key; ignore the old design-system preference key so old installations safely open in the new single design.
- [ ] Configure `MaterialApp.router` with `theme`, `darkTheme`, and `themeMode`; attach `ProfessorTokens` to each `ThemeData`.
- [ ] Keep `google_fonts` as the existing font package and introduce no dependency.
- [ ] Run the focused theme tests and `flutter analyze --no-pub`.

Expected: no design-system selector remains in theme state, all three theme modes resolve correctly, and token reads are dynamic under the active theme.

## Task 3: Migrate global shell and GoRouter transitions

**Files:**

- Modify: `frontend/lib/core/router/app_router.dart`
- Modify: `frontend/lib/core/router/responsive_navigation.dart`
- Modify: `frontend/lib/shared/journal_ui/journal_scaffold.dart`
- Modify: `frontend/lib/shared/journal_ui/journal_components.dart`
- Modify: `frontend/lib/app.dart`
- Test: `frontend/test/collapsible_sidebar_test.dart`
- Test: `frontend/test/role_mobile_test.dart`
- Test: `frontend/test/widget_test.dart`
- Test: `frontend/test/app_navigation_theme_test.dart` (new)

- [ ] Add widget tests for professor, TA, student, and admin rail/drawer destinations; detail routes must keep their parent destination active.
- [ ] Add route tests for login/register/recovery, dashboard/course flows, profile/admin, and the focus-only exam/quiz shell behavior.
- [ ] Add transition tests that verify route content reaches the destination and reduced motion uses no animated delay.
- [ ] Run these tests and record any current role/shell differences before editing.
- [ ] Replace Journal/Marginalia-specific rail and mobile header visuals with the ProfessorOS rail, active marker, tooltips, mobile top bar, and drawer. Use the real signed-in role and existing route list.
- [ ] Preserve the existing responsive-navigation threshold and centralize its value so the shell and pages make the same layout decision.
- [ ] Add the source fade plus small vertical-offset route transition using GoRouter custom pages. Preserve URI, path parameters, `extra`, refresh/deep-link behavior, and back stack.
- [ ] Keep exam and quiz outside the normal shell and preserve authentication redirects.
- [ ] Remove any Journal/Marginalia toggle from navigation or settings. Do not add the source demo toolbar or mock “All screens” picker.
- [ ] Run the focused navigation tests, then `flutter analyze --no-pub`.

Expected: every current URL and authorization path continues to resolve as before; only shell appearance and transitions change.

## Task 4: Build ProfessorOS shared interaction primitives

**Files:**

- Modify: `frontend/lib/core/theme/app_animations.dart`
- Modify: `frontend/lib/shared/widgets/prof_button.dart`
- Modify: `frontend/lib/shared/widgets/prof_card.dart`
- Modify: `frontend/lib/shared/widgets/prof_chip.dart`
- Modify: `frontend/lib/shared/widgets/prof_text_field.dart`
- Modify: `frontend/lib/shared/widgets/prof_badge.dart`
- Modify: `frontend/lib/shared/widgets/prof_breadcrumbs.dart`
- Modify: `frontend/lib/shared/widgets/prof_leading_stripe.dart`
- Modify: `frontend/lib/shared/widgets/prof_data_table.dart`
- Modify: `frontend/lib/shared/widgets/prof_search_bar.dart`
- Modify: `frontend/lib/shared/widgets/prof_dialog.dart`
- Modify: `frontend/lib/shared/widgets/prof_confirm_sheet.dart`
- Modify: `frontend/lib/shared/widgets/prof_empty_state.dart`
- Modify: `frontend/lib/shared/widgets/prof_error_state.dart`
- Modify: `frontend/lib/shared/widgets/prof_loading_skeleton.dart`
- Modify: `frontend/lib/shared/widgets/prof_shimmer.dart`
- Modify: `frontend/lib/shared/widgets/prof_stat_card.dart`
- Modify: `frontend/lib/shared/widgets/prof_toast.dart`
- Modify: `frontend/lib/shared/widgets/prof_weight_slider.dart`
- Modify: `frontend/lib/shared/widgets/hec_quality_badge.dart`
- Modify: `frontend/lib/shared/widgets/hec_weightage_widget.dart`
- Modify: `frontend/lib/shared/widgets/assessment_weightage_donut.dart`
- Modify: `frontend/lib/shared/widgets/submission_triage.dart`
- Modify: `frontend/lib/shared/widgets/marginalia_strip.dart`
- Test: existing widget tests for these components plus new coverage in `frontend/test/professor_components_test.dart`

- [ ] Add component tests for enabled/disabled/loading press controls, semantic labels, long text, keyboard focus, error states, and small-width rendering.
- [ ] Add theme tests that pump representative components in both light and dark modes and assert their surfaces/text use `ProfessorTokens`.
- [ ] Add reduced-motion tests for press feedback, shimmer, loading skeleton, toast entry/exit, and number changes.
- [ ] Run new tests first and confirm the missing token/behavior assertions fail.
- [ ] Update existing widgets in place. Use source press scale and durations, animated error size, token-derived borders/surfaces, and source type styles. Keep current callback signatures and controller ownership.
- [ ] Make empty/error/loading states accessible and keep reduced-motion transitions immediate. Ensure shimmer/loops stop on dispose and disabled controls never call their callbacks.
- [ ] Run the component tests and analyzer.

Expected: screens can be migrated using existing shared components; no parallel replacement component library is introduced.

## Task 5: Redesign authentication and recovery screens

**Files:**

- Modify: `frontend/lib/features/auth/presentation/login_screen.dart`
- Modify: `frontend/lib/features/auth/presentation/register_screen.dart`
- Modify: `frontend/lib/features/auth/presentation/verify_email_screen.dart`
- Modify: `frontend/lib/features/auth/presentation/forgot_password_screen.dart`
- Modify: `frontend/lib/features/auth/presentation/reset_password_screen.dart`
- Test: `frontend/test/login_and_course_tweaks_test.dart`
- Test: `frontend/test/auth_screens_widget_test.dart` (new)

- [ ] Add tests for login empty/malformed credentials, password visibility, loading, API failure, and successful role redirect.
- [ ] Add tests for registration role choice, required identity fields, password rules, pending approval, and server failure.
- [ ] Add verification tests for loading, success, expired token, and resend; add recovery/reset tests for invalid email, token, mismatch, password failure, and success.
- [ ] Run tests and verify current behavior before reworking layout.
- [ ] Apply the ProfessorOS auth frame and shared fields/buttons to all five screens. Use the tilt only on the login hero on wide screens; disable it on mobile and under reduced motion.
- [ ] Keep all current provider/repository calls, field keys/controllers, autofill, URL query values, focus order, and auth routes.
- [ ] Run auth widget tests and analyzer.

Expected: visual consistency across auth flows without a role selector that could conflict with real account roles.

## Task 6: Redesign student and TA dashboards

**Files:**

- Modify: `frontend/lib/features/courses/presentation/student_dashboard_screen.dart`
- Modify: `frontend/lib/features/courses/presentation/ta_dashboard_screen.dart`
- Modify: `frontend/lib/features/courses/presentation/widgets/recent_feedback_widget.dart`
- Modify: `frontend/lib/features/courses/presentation/widgets/upcoming_deadlines_widget.dart`
- Test: `frontend/test/role_mobile_test.dart`
- Test: `frontend/test/course_mobile_test.dart`
- Test: `frontend/test/dashboards_widget_test.dart` (new)

- [ ] Add student tests for loading/error/retry, empty courses, action queue items, join-course valid/invalid/already-enrolled/error/success, and navigation from each action.
- [ ] Add TA tests for queue loading/empty/error, each current search/filter control, delegated submission links, and return-to-queue behavior.
- [ ] Pump both screens in Light/Dark at desktop, current tablet threshold, and 390px mobile width; assert no overflow.
- [ ] Apply ProfessorOS metric hierarchy, status markers, card/list treatments, action rows, empty states, and toasts. Keep real provider values and role actions.
- [ ] Add success burst only when the existing action queue is fully cleared or a real grading action succeeds; gate it on reduced motion.
- [ ] Run focused dashboard tests and analyzer.

Expected: student and TA users see their existing tasks and actions with clearer visual hierarchy and the same route destinations.

## Task 7: Redesign course ledger and create/edit course

**Files:**

- Modify: `frontend/lib/features/courses/presentation/course_list_screen.dart`
- Modify: `frontend/lib/features/courses/presentation/create_course_screen.dart`
- Test: `frontend/test/course_list_filters_test.dart`
- Test: `frontend/test/course_mobile_test.dart`
- Test: `frontend/test/course_create_widget_test.dart` (new)

- [ ] Add create/edit tests for title, code normalization, department/semester selections, required fields, duplicate-code response, retry preserving entered values, and generated join-code copy.
- [ ] Keep existing search/filter tests and add role-specific action visibility and empty semester/no-search states.
- [ ] Apply ProfessorOS course ledger cards, code badges, count typography, pending-dispute state, and create form/CTA.
- [ ] Preserve edit mode, create/update requests, selected semester, generated join code, and all existing access rules.
- [ ] Add course-card Hero tags derived from course ID and test route transition to detail without changing navigation semantics.
- [ ] Run focused course tests and analyzer.

Expected: the ledger and create/edit path use the new visual system from list through successful course creation.

## Task 8: Redesign course detail and its in-screen workflows

**Files:**

- Modify: `frontend/lib/features/courses/presentation/course_detail_screen.dart`
- Modify: `frontend/lib/features/courses/presentation/widgets/exam_mobile_block_view.dart`
- Modify: `frontend/lib/features/courses/presentation/widgets/recent_feedback_widget.dart`
- Modify: `frontend/lib/features/courses/presentation/widgets/upcoming_deadlines_widget.dart`
- Test: `frontend/test/course_detail_widget_test.dart` (new)
- Test: existing course repository/provider/mobile tests

- [ ] Add role tests for the professor/admin Assessments, Materials, Students Roster, Course Settings tabs and student Assessments/Materials tabs.
- [ ] Add workflow tests for create/open assessment, roster import and row actions, materials upload/download/delete, CLO create/delete, copy join code, export, archive/delete confirmation, and assistant open/send/error/retry/close.
- [ ] Add loading, empty, API error, and retry tests for each data-backed tab.
- [ ] Apply the ProfessorOS course hero/header, tab indicator, content-width rules, tables/cards, join-code toast, sheets, confirmations, and empty/error states.
- [ ] Keep student/TA/professor/admin action visibility and existing repository/provider calls unchanged.
- [ ] Run course-detail tests and analyzer.

Expected: every existing course-detail tab and action has a corresponding redesigned state, including mobile layouts.

## Task 9: Redesign assignment creation and assignment detail/SpeedGrader

**Files:**

- Modify: `frontend/lib/features/courses/presentation/assignment_creation_wizard.dart`
- Modify: `frontend/lib/features/courses/presentation/assignment_detail_screen.dart`
- Modify: relevant course and assignment provider/repository call sites only if a presentation test reveals missing state access; do not change endpoint shapes for styling.
- Test: `frontend/test/assignment_deadline_widget_test.dart`
- Test: `frontend/test/assignment_creation_wizard_validation_test.dart`
- Test: `frontend/test/assignment_detail_grading_widget_test.dart` (new)
- Test: `frontend/test/structured_qa_assessment_test.dart`
- Test: `frontend/test/submission_triage_test.dart`

- [ ] Add wizard tests for Internal/Midterm/Final categories; text/file/MCQ/proctored types; question/option/reference answer/marks inputs; CLO selection; due date/time; late policy; rubric fields/levels/weights; TA assignment; draft and publish; API error/retry.
- [ ] Assert MCQ hides rubric controls and invalid rubric disables Publish before requests begin.
- [ ] Add detail tests for student submission, file/text/MCQ answers, on-time/late state, professor/TA grading panels, AI failure/manual fallback, score bounds, feedback, appeals, and previous/next submission.
- [ ] Keep all new wizard tests from Task 1 passing before style changes.
- [ ] Apply source wizard progress and selection styles, clear form sections, tokenized rubric total feedback, and responsive controls. Apply SpeedGrader split view on desktop and answer-first sheet/action layout on mobile.
- [ ] Add grading score `AnimatedSwitcher` and success transition only after the grading API succeeds; preserve answers if AI grading fails.
- [ ] Use stable Hero tags for the queue item/submission identity; prevent animation from hiding the answer or changing selected submission.
- [ ] Run wizard and grading widget tests plus analyzer.

Expected: the creation and grading screens are visually redesigned while keeping all existing assessment types and server-side grading rules intact.

## Task 10: Redesign exam and quiz focus screens

**Files:**

- Modify: `frontend/lib/features/courses/presentation/exam_screen.dart`
- Modify: `frontend/lib/features/courses/presentation/quiz_attempt_screen.dart`
- Modify: `frontend/lib/core/router/app_router.dart` for focus-route transition handling defined in Task 3.
- Test: `frontend/test/exam_screen_widget_test.dart`
- Test: `frontend/test/exam_submission_test.dart`
- Test: `frontend/test/exam_draft_serializer_test.dart`
- Test: `frontend/test/exam_route_test.dart`
- Test: `frontend/test/quiz_attempt_widget_test.dart` (new)
- Test: existing proctor detector, offline queue, and mobile-proctor tests

- [ ] Add quiz tests for each answer type, prev/next/jump, answer persistence, flag/unflag, unanswered review, submit confirmation, expiry auto-submit, retry, and loading/error states.
- [ ] Keep exam tests covering start/resume, heartbeat/autosave, focus loss, fullscreen/mobile restriction, offline/reconnect, violation threshold, expiry, 409 termination, and exactly-once submission.
- [ ] Apply the ProfessorOS always-dark focus bar, tabular timer, sync/violation status, question panels, answer/flag palette, and submit confirmation.
- [ ] Keep exam/quiz shell-free. Animate timer/status only with tabular digits; avoid distracting motion inside response fields.
- [ ] Under reduced motion, suppress decorative transitions without delaying save, submit, termination, or route changes.
- [ ] Run exam and quiz tests on the supported web/mobile configurations and analyzer.

Expected: focus flows preserve proctoring and submission logic while adopting the high-contrast ProfessorOS exam/quiz treatment.

## Task 11: Redesign analytics

**Files:**

- Modify: `frontend/lib/features/analytics/presentation/analytics_dashboard_screen.dart`
- Modify: `frontend/lib/shared/widgets/assessment_weightage_donut.dart`
- Modify: `frontend/lib/shared/widgets/hec_weightage_widget.dart`
- Modify: `frontend/lib/shared/widgets/prof_stat_card.dart`
- Test: `frontend/test/analytics_repository_test.dart`
- Test: `frontend/test/analytics_widget_test.dart` (new)
- Test: `frontend/test/role_mobile_test.dart`

- [ ] Test course selection, loading/error/retry, no graded data, exact at-risk threshold, chart labels/data, threshold controls, and export success/failure.
- [ ] Apply ProfessorOS metric typography, chart grid/tooltip, CLO attainment bars, at-risk row treatment, and mobile touch interactions.
- [ ] Keep chart axes, percentages, course scope, export endpoint, and boundary rules tied to the current API/provider values.
- [ ] Run focused analytics tests and analyzer.

Expected: analytics reads clearly in both themes and maintains exact values/thresholds from the existing service.

## Task 12: Redesign admin console and dialogs

**Files:**

- Modify: `frontend/lib/features/admin/presentation/admin_dashboard_screen.dart`
- Modify: `frontend/lib/features/admin/presentation/user_management_screen.dart`
- Modify: `frontend/lib/features/admin/presentation/pending_approvals_tab.dart`
- Modify: `frontend/lib/features/admin/presentation/widgets/add_user_dialog.dart`
- Modify: `frontend/lib/features/admin/presentation/widgets/change_role_dialog.dart`
- Modify: `frontend/lib/features/admin/presentation/widgets/reset_password_dialog.dart`
- Modify: `frontend/lib/features/admin/presentation/widgets/user_detail_dialog.dart`
- Test: `frontend/test/admin_repository_test.dart`
- Test: `frontend/test/admin_widget_test.dart` (new)
- Test: `frontend/test/role_mobile_test.dart`

- [ ] Test each admin tab, search/role/status filters, current paging controls, add-user validation, row details, role/password changes, activate/deactivate, approve/reject, semester date validation, HEC sliders/radios, and refresh after success.
- [ ] Test all dialogs for cancel, validation, API failure with values retained, repeated submit, and mobile viewport fit.
- [ ] Apply ProfessorOS user ledger/table, pending approval warning, semantic role/status badges, dialogs/sheets, empty search state, and loading/error states.
- [ ] Keep admin-only navigation and backend checks; hide or disable dangerous actions only according to current rules and response state.
- [ ] Run admin widget/repository tests and analyzer.

Expected: all four admin areas and their user actions are redesigned, with role checks and mutation outcomes unchanged.

## Task 13: Redesign profile and theme controls

**Files:**

- Modify: `frontend/lib/features/profile/presentation/profile_screen.dart`
- Modify: `frontend/lib/core/theme/theme_provider.dart`
- Test: `frontend/test/profile_widget_test.dart` (new)
- Test: `frontend/test/theme_tokens_test.dart`

- [ ] Test identity rendering, profile editing, password wrong/current/mismatch/weak/success/API failure, session revoke confirmation, sign out, and System/Light/Dark selection.
- [ ] Apply ProfessorOS identity/security/appearance sections, password guidance, live strength feedback, confirmation sheet, and toast states.
- [ ] Verify selected appearance persists across app restart; System follows platform brightness.
- [ ] Run focused profile/theme tests and analyzer.

Expected: theme choice and account-security workflows remain functional and match the final ProfessorOS theme across routes.

## Task 14: Remove old theme paths and complete cross-screen token migration

**Files:**

- Modify: `frontend/lib/core/theme/app_theme.dart`
- Modify: `frontend/lib/core/theme/theme_provider.dart`
- Modify: `frontend/lib/shared/journal_ui/journal_scaffold.dart`
- Modify: `frontend/lib/shared/journal_ui/journal_components.dart`
- Modify all screen/widget files in Tasks 4–13 that still reference static Journal/Marginalia palettes or Outfit/other legacy styles.
- Test: all `frontend/test/theme*`, component, and screen tests

- [ ] Search `frontend/lib` for `DesignSystem`, `JournalThemeMode`, `AppColorsDark`, `AppColorsLight`, Marginalia-only selectors, and old palette literals.
- [ ] Replace remaining dynamic surface/text/border references with `ProfessorTokens` values and source font helpers. Keep semantic status tokens paired with their accessible text labels.
- [ ] Remove the old Journal/Marginalia switching code only after no production screen reads it.
- [ ] Search again and assert no old design-system selector remains; ensure legacy project colors remain only where they express semantic state or branding explicitly retained by the user.
- [ ] Run `flutter analyze --no-pub` and the full Flutter suite.

Expected: a single ProfessorOS visual system is applied consistently rather than coexisting with legacy palette fragments.

## Task 15: Full regression and role-flow acceptance

**Files:**

- Test: all tests under `frontend/test/`
- Test: all tests under `backend/tests/`
- Test: existing Selenium suite only after a disposable database target is explicitly configured.
- Update: `docs/qa/full-field-qa-plan.md` and `docs/qa/verified-issues.md` with final outcomes.

- [ ] Run `flutter analyze --no-pub` from `E:/FYP_YASIN/frontend`; require no analyzer issues.
- [ ] Run `flutter test --no-pub --concurrency=1` from `E:/FYP_YASIN/frontend`; require all tests pass, including date/rubric/overflow regressions.
- [ ] Run `python -m pytest backend/tests -q` from `E:/FYP_YASIN` with `PYTHONPATH=E:/FYP_YASIN/backend`; require the isolated suite pass.
- [ ] If and only if Selenium points at a confirmed disposable database, exercise Student, TA, Professor, and Admin role journeys from login through their primary actions.
- [ ] Verify Light/Dark/System, reduced motion, desktop, tablet, and 390px mobile layouts. Check focus order, text contrast, clipping, and keyboard/touch activation.
- [ ] Update QA documents with exact commands, counts, skipped flows, and any remaining known limitations.

Acceptance: no existing route, role action, form validation, request payload, exam safeguard, grading rule, or recovery path is lost; all screens use ProfessorOS tokens; all decorative motion respects reduced motion; all known wizard defects have passing regression tests.

## Screen-to-task traceability

| Screen or flow | Task |
|---|---:|
| Login | 5 |
| Register | 5 |
| Verify email | 5 |
| Forgot password | 5 |
| Reset password | 5 |
| Student dashboard / join course | 6 |
| TA dashboard / grading queue | 6 |
| Course list | 7 |
| Create/edit course | 7 |
| Course detail: Assessments, Materials, Students Roster, Course Settings | 8 |
| Assignment wizard | 1, 9 |
| Assignment detail / SpeedGrader / appeals | 9 |
| Exam | 10 |
| Quiz | 10 |
| Analytics | 11 |
| Admin: User Management, Pending Approvals, Semesters, HEC Guidelines, dialogs | 12 |
| Profile/security/appearance | 13 |
| Global tokens, shell, shared components, reduced motion | 2, 3, 4, 14 |
| End-to-end QA | 15 |

## Current known baseline and constraints

- The last full frontend run reported 87 passed and 3 failed after adding the focused due-date/overflow tests. The three new failures were the date lower bound, date-test rendering exception, and horizontal overflow.
- `flutter analyze --no-pub` passed before this integration plan.
- Backend suite last reported 156 passed and 3 deselected.
- Browser Selenium setup writes fixture records through the configured application DB; do not run it until its database is confirmed disposable.
- The app currently has no dedicated tests for all 17 screens and every field. Add field-level cases as each screen task begins; do not report a case passed until its test is executed.
