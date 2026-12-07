# Fix Plan (Historical — Completed)

> **Status: Archived (2026-12-07).** These early-stage setup items have been implemented in the codebase (Alembic migrations, `.env.example`, student dashboard, HEC weightage matching, CSV import handling, etc.). Kept for project history.

## Backend Fixes
- [x] 1. Alembic: Initialize migration system
- [x] 2. .env.example: Create sample env files

## Frontend Fixes
- [x] 3. assignment_creation_wizard.dart: Remove unsupported fields (category, has_attachment, attachment_name)
- [x] 4. assignment_creation_wizard.dart: Fix type mapping for qna → text, hybrid → text
- [x] 5. assignment_creation_wizard.dart: Add rubric level description fields in step 3
- [x] 6. assignment_creation_wizard.dart: Simplify TA delegation (step 4) to informational
- [x] 7. create_course_screen.dart: Fix fragile HEC weightage mapping (use exact name matching)
- [x] 8. course_detail_screen.dart: Fix CSV import response handling
- [x] 9. user_management_screen.dart: Fix CSV import response handling
- [x] 10. Create student dashboard screen (basic placeholder)
- [x] 11. analytics_dashboard_screen.dart: Course cache invalidation
- [x] 12. assignment_list: Add pagination support

## Run
- [x] 13. Start Flutter web server

