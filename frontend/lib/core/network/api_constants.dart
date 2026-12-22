/// ProfessorOS – API constants.

import 'package:flutter/foundation.dart';

class ApiConstants {
  ApiConstants._();

  // Override for Android and explicitly configured deployments with:
  // --dart-define=API_BASE_URL=https://your-api.example.com/api/v1
  static String get baseUrl => resolveBaseUrl(
        configured: const String.fromEnvironment('API_BASE_URL'),
        isWeb: kIsWeb,
        webOrigin: kIsWeb ? Uri.base.origin : null,
      );

  static String resolveBaseUrl({
    required String configured,
    required bool isWeb,
    String? webOrigin,
  }) {
    if (configured.isNotEmpty) return configured;
    if (isWeb && webOrigin != null && webOrigin.isNotEmpty) {
      final origin = Uri.tryParse(webOrigin);
      // Local Flutter web runs on its own dev port; the API lives on 8000.
      if (origin != null &&
          (origin.host == 'localhost' || origin.host == '127.0.0.1') &&
          origin.port != 8000) {
        return 'http://${origin.host}:8000/api/v1';
      }
      return '$webOrigin/api/v1';
    }
    return 'http://localhost:8000/api/v1';
  }

  // ── Auth ───────────────────────────────────────────
  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';
  static const String verifyEmail = '/auth/verify-email';
  static const String resendVerification = '/auth/resend-verification';
  static const String forgotPassword = '/auth/forgot-password';
  static const String resetPassword = '/auth/reset-password';

  // ── Users ──────────────────────────────────────────
  static const String me = '/users/me';
  static const String studentDashboard = '/users/me/student-dashboard';
  static const String taDashboard = '/users/me/ta-dashboard';
  static const String professorDashboard = '/users/me/professor-dashboard';
  static const String changePassword = '/users/me/password';
  static const String signOutAll = '/users/me/sessions';
  static const String adminUsers = '/admin/users';
  static const String adminImport = '/admin/users/import';
  static const String adminUserStats = '/admin/users/stats';
  static const String adminUserExport = '/admin/users/export';
  static String adminUserStatus(int id) => '/admin/users/$id/status';
  static String adminUserDelete(int id) => '/admin/users/$id';
  static String adminUserRole(int id) => '/admin/users/$id/role';
  static String adminUserResetPassword(int id) =>
      '/admin/users/$id/reset-password';
  static const String adminPendingUsers = '/admin/users/pending';
  static String adminApproveUser(int id) => '/admin/users/$id/approve';
  static String adminRejectUser(int id) => '/admin/users/$id/reject';

  // ── Grade Appeals ─────────────────────────────────
  static String submitAppeal(int sid) => '/submissions/$sid/appeal';
  static String getAppeal(int sid) => '/submissions/$sid/appeal';
  static String assignmentAppeals(int aid) => '/submissions/assignments/$aid/appeals';
  static String resolveAppeal(int id) => '/submissions/appeals/$id';

  // ── Courses ────────────────────────────────────────
  static const String courses = '/courses';
  static String course(int id) => '/courses/$id';
  static String permanentDeleteCourse(int id) => '/courses/$id/permanent';
  static String courseEnroll(int id) => '/courses/$id/enroll';
  static String courseEnrollments(int id) => '/courses/$id/enrollments';
  static String courseEnrollCsv(int id) => '/courses/$id/enroll/csv';
  static String courseClos(int id) => '/courses/$id/clos';
  static String courseAssignments(int id) => '/courses/$id/assignments';
  static String courseAnalytics(int id) => '/courses/$id/analytics';
  static String courseMaterials(int id) => '/courses/$id/materials';
  static String uploadCourseMaterial(int id) => '/courses/$id/materials/ingest';
  static String downloadCourseMaterial(int id, String matId) =>
      '/courses/$id/materials/$matId/download';

  // ── Assignments ────────────────────────────────────
  static String assignment(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid';
  static String publishAssignment(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/publish';
  static String deleteAssignment(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid';
  static String assignmentTAs(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/tas';
  static String assignmentTA(int courseId, int aid, int taUserId) =>
      '/courses/$courseId/assignments/$aid/tas/$taUserId';

  // ── Rubrics ────────────────────────────────────────
  static String rubric(int aid) => '/assignments/$aid/rubric';
  static String deleteRubric(int aid) => '/assignments/$aid/rubric';

  // ── Submissions ────────────────────────────────────
  static String submissions(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/submissions';
  static String mySubmission(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/submissions/me';
  static String submitFile(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/submissions/file';
  static String gradeSubmission(int sid) => '/submissions/$sid/grade';
  static String aiGradeSubmission(int sid) => '/submissions/$sid/ai-grade';
  static String batchAiGrade(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/ai-grade-all';
  static String downloadSubmissionFile(int sid) => '/submissions/$sid/file';

  // ── Exams (Anti-Cheat & Timed Assessments) ──────────
  static String examStart(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/start';
  static String examSubmit(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/submit';
  static String examAttempts(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/attempts';
  static String examAttemptDecision(int courseId, int aid, int attemptId) =>
      '/courses/$courseId/assignments/$aid/exam/attempts/$attemptId/decision';
  static String examExportCsv(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/export-csv';
  static String examSettings(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/settings';
  static String attemptViolations(int attemptId) =>
      '/attempts/$attemptId/violations';
  static String attemptHeartbeat(int attemptId) =>
      '/attempts/$attemptId/heartbeat';
  static String attemptState(int attemptId) =>
      '/attempts/$attemptId/state';
  static String examState(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/exam/state';

  // ── Course Chat (M-09 AI Teaching Assistant) ───────
  static String courseChat(int courseId) => '/courses/$courseId/chat';

  // ── AI Assessment & OBE Endpoints ──────────────────
  static String questionBank(int courseId) =>
      '/courses/$courseId/question-bank';
  static String approveQuestion(String qid) => '/question-bank/$qid/approve';
  static String rejectQuestion(String qid) => '/question-bank/$qid/reject';
  static String updateQuestion(String qid) => '/question-bank/$qid';
  static String addQuestionsToQuiz(String quizId) =>
      '/quizzes/$quizId/questions';
  static String publishQuiz(String quizId) => '/quizzes/$quizId/publish';
  static String startQuizAttempt(String quizId) =>
      '/quizzes/$quizId/attempts/start';
  static String submitQuizAttempt(String attemptId) =>
      '/attempts/$attemptId/submit';
  static String quizAttemptResult(String attemptId) =>
      '/attempts/$attemptId/result';
  static String assignmentExportCsv(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/export-csv';
  static String courseGradebookCsv(int courseId) =>
      '/courses/$courseId/gradebook/csv';

  // ── Code Execution & Compiler ─────────────────────────
  static const String codeLanguages = '/code/languages';
  static const String codeVerifyDraft = '/code/verify-draft';
  static String runCode(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/code/run';
  static String verifySolution(int courseId, int aid) =>
      '/courses/$courseId/assignments/$aid/code/verify-solution';
}
