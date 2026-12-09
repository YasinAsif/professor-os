/// ProfessorOS – Academic Quiz Attempt Screen (Mobile & Web).
///
/// Features:
///   - Dispatches start request to /api/v1/quizzes/{quiz_id}/attempts/start.
///   - One-question-at-a-time navigation with progress tracker and countdown timer.
///   - Interactive MCQ radio options and text field answer inputs.
///   - Real-time timer with auto-submission upon expiry.
///   - Automatic grading submission to /api/v1/attempts/{attempt_id}/submit.
///   - Post-attempt result breakdown and feedback screen.

import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/network/api_constants.dart';
import '../../../core/utils/error_parser.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/journal_ui/journal_components.dart';
import '../utils/web_window_listener.dart';

class QuizAttemptScreen extends ConsumerStatefulWidget {
  final String quizId;
  final String quizTitle;
  final String? proctorSessionId;
  final bool initialShowResult;
  final Map<String, dynamic>? initialResultData;

  const QuizAttemptScreen({
    super.key,
    required this.quizId,
    required this.quizTitle,
    this.proctorSessionId,
    this.initialShowResult = false,
    this.initialResultData,
  }) : assert(
          !kReleaseMode || (!initialShowResult && initialResultData == null),
          'Test result overrides are forbidden in release builds.',
        );

  @override
  ConsumerState<QuizAttemptScreen> createState() => _QuizAttemptScreenState();
}

class _QuizAttemptScreenState extends ConsumerState<QuizAttemptScreen>
    with WidgetsBindingObserver {
  final Dio _dio = DioClient.instance;

  // ── State ────────────────────────────────────────────────────────────
  bool _loading = true;
  String? _errorMessage;
  String? _attemptId;
  int? _timeLimitMinutes;
  List<Map<String, dynamic>> _questions = [];
  int _currentIndex = 0;

  // Answers map: question_id -> selected_option or text_answer
  final Map<String, String> _userAnswers = {};
  final Map<String, TextEditingController> _textControllers = {};
  // Flagged questions set for review
  final Set<String> _flaggedQuestions = {};

  TextEditingController _controllerForQuestion(String qId) {
    return _textControllers.putIfAbsent(
      qId,
      () => TextEditingController(text: _userAnswers[qId] ?? ''),
    );
  }

  // Anti-cheat
  int _tabSwitchCount = 0;
  bool _showingWarning = false;

  // Timer
  Timer? _timer;
  int _secondsRemaining = 0;
  bool _submitting = false;

  // Results state
  bool _showResult = false;
  Map<String, dynamic>? _resultData;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    attachWebVisibilityListener(
      onFocusLost: () {
        if (!_loading && !_showResult && !_submitting) {
          _handleTabSwitch();
        }
      },
      onFocusGained: () {},
    );
    if (!kReleaseMode && widget.initialShowResult) {
      _loading = false;
      _showResult = true;
      _resultData = widget.initialResultData;
      return;
    }
    _startOrResumeAttempt();
  }

  @override
  void dispose() {
    detachWebVisibilityListener();
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    for (final ctrl in _textControllers.values) {
      ctrl.dispose();
    }
    _textControllers.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_loading || _showResult || _submitting) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _handleTabSwitch();
    }
  }

  void _handleTabSwitch() {
    if (_showingWarning) return;
    setState(() {
      _tabSwitchCount++;
      _showingWarning = true;
    });

    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: AppColorsLight.surface,
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFB45309), size: 26),
              const SizedBox(width: 8),
              Text(
                'Focus Alert',
                style: GoogleFonts.ibmPlexSans(
                    fontWeight: FontWeight.w700,
                    color: AppColorsLight.inkTitle),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You moved away from the assessment window.',
                style: GoogleFonts.ibmPlexSans(
                    fontWeight: FontWeight.w500,
                    color: AppColorsLight.inkPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Recorded tab/window switches: $_tabSwitchCount',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 13, color: AppColorsLight.inkSecondary),
              ),
              if (_tabSwitchCount >= 3) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColorsLight.statusCriticalBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: AppColorsLight.statusCriticalBorder),
                  ),
                  child: Text(
                    '⚠️ Flagged: Excessive switches recorded. Instructor will be notified.',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColorsLight.statusCriticalInk),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColorsLight.primaryAction,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6)),
              ),
              onPressed: () {
                Navigator.pop(context);
                setState(() => _showingWarning = false);
              },
              child: const Text('Return to Assessment',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }
  }

  // ── 1. Start or Resume Attempt ───────────────────────────────────────
  Future<void> _startOrResumeAttempt() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final response = await _dio.post(
        ApiConstants.startQuizAttempt(widget.quizId),
        data: {
          if (widget.proctorSessionId != null)
            'proctor_session_id': widget.proctorSessionId,
        },
      );

      final data = response.data as Map<String, dynamic>;
      _attemptId = data['attempt_id'] as String;
      _timeLimitMinutes = data['time_limit_minutes'] as int?;

      final rawQuestions = (data['questions'] as List<dynamic>?) ?? [];
      _questions =
          rawQuestions.map((q) => Map<String, dynamic>.from(q as Map)).toList();

      if (_timeLimitMinutes != null && _timeLimitMinutes! > 0) {
        final totalSecs = _timeLimitMinutes! * 60;
        final startedAt = DateTime.tryParse(data['started_at']?.toString() ?? '');
        if (startedAt != null) {
          final elapsed = DateTime.now().toUtc().difference(startedAt.toUtc()).inSeconds;
          _secondsRemaining = (totalSecs - elapsed).clamp(0, totalSecs);
        } else {
          _secondsRemaining = totalSecs;
        }
        _startTimer();
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = ErrorParser.parse(e);
      });
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsRemaining <= 1) {
        timer.cancel();
        _submitAttempt(autoSubmit: true);
      } else {
        setState(() {
          _secondsRemaining--;
        });
      }
    });
  }

  String _formatTimer(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  // ── 2. Submit Answers ────────────────────────────────────────────────
  Future<void> _submitAttempt({bool autoSubmit = false}) async {
    if (_attemptId == null || _submitting) return;

    if (!autoSubmit) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Submit Assessment?',
              style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.bold)),
          content: Text(
            'You have answered ${_userAnswers.length} of ${_questions.length} questions. '
            'Are you sure you want to finalize your submission?',
            style: GoogleFonts.ibmPlexSans(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Review Answers'),
            ),
            ElevatedButton(
              style:
                  ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm Submit',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (confirm != true) return;
    }

    setState(() => _submitting = true);
    _timer?.cancel();

    try {
      final answersList = _questions.map((q) {
        final qid = q['question_id'] as String;
        final ans = _userAnswers[qid];
        final type = q['question_type'] as String? ?? 'MCQ';

        if (type == 'MCQ') {
          return {'question_id': qid, 'selected_option': ans};
        } else {
          return {'question_id': qid, 'text_answer': ans};
        }
      }).toList();

      await _dio.post(
        ApiConstants.submitQuizAttempt(_attemptId!),
        data: {'answers': answersList},
      );

      // Fetch final detailed result
      await _fetchResult();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: Colors.red,
        ),
      );
      setState(() => _submitting = false);
    }
  }

  // ── 3. Fetch Result ──────────────────────────────────────────────────
  Future<void> _fetchResult() async {
    try {
      final res = await _dio.get(ApiConstants.quizAttemptResult(_attemptId!));
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _showResult = true;
        _resultData = res.data as Map<String, dynamic>;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _showResult = true;
      });
    }
  }

  // ── 4. UI Builders ───────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.quizTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.quizTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline,
                    size: 56, color: Colors.redAccent),
                const SizedBox(height: 16),
                Text('Notice',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(_errorMessage!,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.ibmPlexSans(color: AppColorsLight.inkSecondary)),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Back to Course'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_showResult) {
      return _buildResultScreen();
    }

    if (_questions.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.quizTitle)),
        body: const Center(
            child: Text('No questions available in this assessment.')),
      );
    }

    final currentQ = _questions[_currentIndex];
    final qId = currentQ['question_id'] as String;
    final qText = currentQ['question_text'] as String? ?? '';
    final qType = currentQ['question_type'] as String? ?? 'MCQ';
    final rawOptions = currentQ['options'];
    final options = (rawOptions is List)
        ? rawOptions.map((o) {
            if (o is Map) {
              return (o['text'] ?? o['option'] ?? o['label'] ?? o.toString()).toString();
            }
            return o.toString();
          }).toList()
        : <String>[];
    final bloom = currentQ['bloom_level'] as String? ?? 'C2';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgPage = isDark ? AppColors.canvas : AppColorsLight.canvas;
    final surface = isDark ? AppColors.surface : AppColorsLight.surface;
    final surfaceMid = isDark ? AppColors.surfaceMid : AppColorsLight.surfaceMid;
    final rule = isDark ? AppColors.rule : AppColorsLight.rule;
    final textPrimary = isDark ? AppColors.inkPrimary : AppColorsLight.inkPrimary;
    final textSecondary = isDark ? AppColors.inkSecondary : AppColorsLight.inkSecondary;
    const primaryIndigo = Color(0xFF2648C8);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final exit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Leave Assessment?',
                style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
            content: const Text(
                'Your timer will continue running in the background. Are you sure you want to leave?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Stay')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child:
                      const Text('Leave', style: TextStyle(color: Colors.red))),
            ],
          ),
        );
        if (exit == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: bgPage,
        appBar: AppBar(
          backgroundColor: bgPage,
          elevation: 0,
          title: Text(
            widget.quizTitle,
            style: GoogleFonts.ibmPlexSans(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: rule),
          ),
          actions: [
            if (_timeLimitMinutes != null)
              Container(
                margin: const EdgeInsets.only(right: 16),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _secondsRemaining < 120
                      ? AppColors.statusCriticalBg
                      : surfaceMid,
                  borderRadius: BorderRadius.circular(AppRadius.r2),
                  border: Border.all(
                    color: _secondsRemaining < 120
                        ? AppColors.statusCriticalInk
                        : rule,
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      _secondsRemaining < 120 ? '!' : '◷',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _secondsRemaining < 120
                            ? AppColors.statusCriticalInk
                            : textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _formatTimer(_secondsRemaining),
                      style: GoogleFonts.ibmPlexMono(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _secondsRemaining < 120
                            ? AppColors.statusCriticalInk
                            : textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        body: _submitting
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(
                        color: primaryIndigo),
                    const SizedBox(height: 16),
                    Text(
                      'Auto-scoring your assessment...',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 14,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_tabSwitchCount > 0) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (_tabSwitchCount >= 3
                                  ? AppColorsLight.statusCriticalBg
                                  : AppColorsLight.statusPendingBg),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: (_tabSwitchCount >= 3
                                ? AppColorsLight.statusCriticalBorder
                                : AppColorsLight.statusPendingBorder),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _tabSwitchCount >= 3
                                  ? Icons.flag_rounded
                                  : Icons.warning_amber_rounded,
                              color: _tabSwitchCount >= 3
                                  ? AppColorsLight.statusCriticalInk
                                  : AppColorsLight.statusPendingInk,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _tabSwitchCount >= 3
                                    ? 'Attempt flagged ($_tabSwitchCount switches) — instructor notified'
                                    : 'Tab switches recorded: $_tabSwitchCount / 3 before flagging',
                                style: GoogleFonts.ibmPlexSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _tabSwitchCount >= 3
                                      ? AppColorsLight.statusCriticalInk
                                      : AppColorsLight.statusPendingInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Top Question Selector / Segmented Navigation
                    _buildQuestionNavigationHeader(),
                    const SizedBox(height: 16),

                    // Progress Bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.r2),
                      child: LinearProgressIndicator(
                        value: (_currentIndex + 1) / _questions.length,
                        minHeight: 4,
                        backgroundColor: AppColors.surfaceMid,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.inkAccent),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Taxonomy & Flag Action Bar
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        StampBadge(
                          label: 'Bloom: $bloom',
                          type: StampType.neutral,
                        ),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                if (_flaggedQuestions.contains(qId)) {
                                  _flaggedQuestions.remove(qId);
                                } else {
                                  _flaggedQuestions.add(qId);
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: _flaggedQuestions.contains(qId)
                                    ? AppColors.statusPendingBg
                                    : AppColors.surfaceMid,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.r2),
                                border: Border.all(
                                  color: _flaggedQuestions.contains(qId)
                                      ? AppColors.statusPendingInk
                                      : AppColors.rule,
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _flaggedQuestions.contains(qId) ? '⚑' : '⚐',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: _flaggedQuestions.contains(qId)
                                          ? AppColors.statusPendingInk
                                          : AppColors.inkSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _flaggedQuestions.contains(qId)
                                        ? 'Flagged for Review'
                                        : 'Flag for Review',
                                    style: GoogleFonts.ibmPlexSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: _flaggedQuestions.contains(qId)
                                          ? AppColors.statusPendingInk
                                          : AppColors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Question Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: rule, width: 1),
                      ),
                      child: Text(
                        qText,
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                          color: textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Options / Input
                    if (qType == 'MCQ') ...[
                      Text(
                        'SELECT YOUR ANSWER:',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...options.map((opt) {
                        final isSelected = _userAnswers[qId] == opt;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? (isDark ? const Color(0xFF047857).withOpacity(0.4) : const Color(0xFFD1FAE5))
                                : surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? primaryIndigo
                                  : rule,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setState(() {
                                _userAnswers[qId] = opt;
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isSelected
                                            ? primaryIndigo
                                            : textSecondary,
                                        width: isSelected ? 5.0 : 1.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      opt,
                                      style: GoogleFonts.ibmPlexSans(
                                        fontSize: 14,
                                        fontWeight: isSelected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: isSelected
                                            ? (isDark ? Colors.white : primaryIndigo)
                                            : textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ] else ...[
                      Text(
                        'YOUR ANSWER:',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        maxLines: 5,
                        enableInteractiveSelection: false,
                        controller: _controllerForQuestion(qId),
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 14, color: textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Enter your response...',
                          filled: true,
                          fillColor: surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: rule),
                          ),
                        ),
                        onChanged: (val) {
                          _userAnswers[qId] = val;
                        },
                      ),
                    ],

                    const SizedBox(height: 32),

                    // Bottom Navigation Buttons
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SecondaryButton(
                          label: '← Previous',
                          onPressed: _currentIndex > 0
                              ? () => setState(() => _currentIndex--)
                              : null,
                        ),
                        if (_currentIndex < _questions.length - 1)
                          PrimaryButton(
                            label: 'Next →',
                            onPressed: () => setState(() => _currentIndex++),
                          )
                        else
                          PrimaryButton(
                            label: 'Submit Assessment',
                            onPressed: () => _submitAttempt(),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildQuestionNavigationHeader() {
    final int total = _questions.length;
    final int flaggedCount = _flaggedQuestions.length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surface : AppColorsLight.surface;
    final surfaceHigh = isDark ? AppColors.surfaceHigh : AppColorsLight.surfaceHigh;
    final rule = isDark ? AppColors.rule : AppColorsLight.rule;
    final textSecondary = isDark ? AppColors.inkSecondary : AppColorsLight.inkSecondary;

    // Condition: <= 15 questions use numbered target tiles (minimum 32x32px, r4)
    if (total <= 15) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(total, (i) {
          final q = _questions[i];
          final id = q['question_id'] as String;
          final bool isActive = i == _currentIndex;
          final bool isAnswered =
              _userAnswers.containsKey(id) && _userAnswers[id]!.isNotEmpty;
          final bool isFlagged = _flaggedQuestions.contains(id);

          Color bgColor = surface;
          Color borderColor = rule;
          if (isActive) {
            bgColor = isDark ? const Color(0xFF047857).withOpacity(0.5) : const Color(0xFFD1FAE5);
            borderColor = const Color(0xFF2648C8);
          } else if (isFlagged) {
            bgColor = AppColors.statusPendingBg;
            borderColor = AppColors.statusPendingInk;
          } else if (isAnswered) {
            bgColor = surfaceHigh;
            borderColor = rule;
          }

          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => setState(() => _currentIndex = i),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: borderColor,
                    width: isActive ? 2.0 : 1.0,
                  ),
                ),
                alignment: Alignment.center,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      '${i + 1}',
                      style: GoogleFonts.ibmPlexMono(
                        fontSize: 13,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w500,
                        color: isActive
                            ? (isDark ? Colors.white : const Color(0xFF2648C8))
                            : textSecondary,
                      ),
                    ),
                    if (isAnswered && !isActive)
                      Positioned(
                        bottom: 2,
                        right: 2,
                        child: Text(
                          '✓',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: AppColors.statusPassInk,
                          ),
                        ),
                      ),
                    if (isFlagged)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(
                            color: AppColors.statusPendingInk,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      );
    }

    // > 15 questions: Segmented strip with dropdown question drawer
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMid,
        borderRadius: BorderRadius.circular(AppRadius.r4),
        border: Border.all(color: AppColors.rule, width: 1),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Question ${_currentIndex + 1} of $total${flaggedCount > 0 ? ' ($flaggedCount Flagged)' : ''}',
            style: GoogleFonts.ibmPlexMono(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.inkPrimary,
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: _currentIndex,
              dropdownColor: AppColors.surfaceHigh,
              icon: const Icon(Icons.arrow_drop_down,
                  color: AppColors.inkSecondary),
              items: List.generate(total, (i) {
                final id = _questions[i]['question_id'] as String;
                final bool isAnswered = _userAnswers.containsKey(id) &&
                    _userAnswers[id]!.isNotEmpty;
                final bool isFlagged = _flaggedQuestions.contains(id);
                String suffix = '';
                if (isFlagged) suffix += ' ⚑';
                if (isAnswered) suffix += ' ✓';

                return DropdownMenuItem<int>(
                  value: i,
                  child: Text(
                    'Q${i + 1}$suffix',
                    style: GoogleFonts.ibmPlexMono(
                      fontSize: 13,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                );
              }),
              onChanged: (val) {
                if (val != null) setState(() => _currentIndex = val);
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── 5. Results Screen ────────────────────────────────────────────────
  Widget _buildResultScreen() {
    final score = _resultData?['score'] ?? 0.0;
    final total = _resultData?['total_possible'] ?? 1.0;
    final pct = (_resultData?['percentage'] as num?)?.toDouble() ?? 0.0;
    final breakdown = (_resultData?['breakdown'] as List<dynamic>?) ?? [];
    final showAnswersAfter = _resultData?['show_answers'] as bool? ??
        _resultData?['show_answers_after'] as bool? ??
        _resultData?['show_results_after'] as bool? ??
        true;
    final isPass = pct >= 50.0;

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.quizTitle} – Result'),
        automaticallyImplyLeading: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // Score Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: !showAnswersAfter
                    ? Colors.indigo.shade50
                    : isPass
                        ? Colors.green.shade50
                        : Colors.red.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: !showAnswersAfter
                      ? Colors.indigo
                      : isPass
                          ? Colors.green
                          : Colors.red,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    !showAnswersAfter
                        ? Icons.check_circle_outline_rounded
                        : isPass
                            ? Icons.celebration
                            : Icons.sentiment_dissatisfied,
                    size: 54,
                    color: !showAnswersAfter
                        ? Colors.indigo
                        : isPass
                            ? Colors.green
                            : Colors.red,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    !showAnswersAfter
                        ? 'Submission Recorded'
                        : isPass
                            ? 'Assessment Completed!'
                            : 'Assessment Finished',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    !showAnswersAfter
                        ? 'Results are held until released by your instructor.'
                        : 'Score: $score / $total ($pct%)',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.ibmPlexMono(
                      fontSize: !showAnswersAfter ? 15 : 22,
                      fontWeight: FontWeight.bold,
                      color: !showAnswersAfter
                          ? Colors.indigo.shade800
                          : isPass
                              ? Colors.green.shade800
                              : Colors.red.shade800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Question Breakdown
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Question Breakdown',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 12),

            ...breakdown.map((b) {
              final bMap = Map<String, dynamic>.from(b as Map);
              final isCorrect = showAnswersAfter && bMap['is_correct'] == true;
              final qText = bMap['question_text'] ?? '';
              final studentAns = bMap['student_answer'] ?? '(No answer)';
              final correctAns = showAnswersAfter ? bMap['correct_answer'] : null;
              final rationale = showAnswersAfter ? bMap['distractor_rationale'] : null;

              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: !showAnswersAfter
                        ? Colors.grey.shade300
                        : isCorrect
                            ? Colors.green.shade200
                            : Colors.red.shade200,
                  ),
                ),
                color: !showAnswersAfter
                    ? Colors.grey.shade50
                    : isCorrect
                        ? Colors.green.shade50.withOpacity(0.3)
                        : Colors.red.shade50.withOpacity(0.3),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            !showAnswersAfter
                                ? Icons.task_alt_rounded
                                : isCorrect
                                    ? Icons.check_circle
                                    : Icons.cancel,
                            color: !showAnswersAfter
                                ? Colors.indigo
                                : isCorrect
                                    ? Colors.green
                                    : Colors.red,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(qText,
                                style: GoogleFonts.ibmPlexSans(
                                    fontWeight: FontWeight.w600, fontSize: 14)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('Your Answer: $studentAns',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 13, color: AppColorsLight.inkPrimary)),
                      if (correctAns != null) ...[
                        const SizedBox(height: 4),
                        Text('Correct Answer: $correctAns',
                            style: GoogleFonts.ibmPlexSans(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade800)),
                      ],
                      if (rationale != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Text('Rationale: $rationale',
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: 11, color: Colors.amber.shade900)),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text('Back to Course',
                    style: TextStyle(color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

