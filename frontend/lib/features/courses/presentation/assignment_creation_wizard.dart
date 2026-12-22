import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../core/utils/deadline_validation.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/prof_card.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../../shared/widgets/code_workbench_widget.dart';
import '../data/course_repository.dart';
import '../providers/course_providers.dart';

String partLabelForIndex(int index) {
  if (index < 0) return 'a';
  if (index < 26) return String.fromCharCode(97 + index);
  return 'p${index + 1}';
}

class AssignmentCreationWizard extends ConsumerStatefulWidget {
  final int courseId;
  const AssignmentCreationWizard({super.key, required this.courseId});

  @override
  ConsumerState<AssignmentCreationWizard> createState() => _WizardState();
}

class _WizardState extends ConsumerState<AssignmentCreationWizard> {
  bool _loading = false;

  // Step 1: Category & Sub-category
  String _primaryCategory = 'internal'; // 'midterm', 'final', 'internal'
  String _internalSubCategory = 'quiz'; // 'quiz', 'assignment', 'project'

  // Quiz internal type ('mcq', 'text', or 'programming')
  String _quizType = 'mcq';
  String _counting = 'normal'; // quizzes only: normal, extra or practice
  // Assignment internal type ('text', 'mcq', 'file', 'programming')
  String _assignType = 'text';

  // Overall type sent to API: 'text', 'file', 'mcq', 'programming'
  String _type = 'text';

  // Step 2: Details
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _marksCtrl = TextEditingController(text: '20');
  final _weightageCtrl = TextEditingController(text: '20');
  final _timeLimitCtrl = TextEditingController();
  DateTime? _deadline;
  bool _allowLate = false;
  double _latePenalty = 10;
  double _maxPenaltyCap = 50;
  String _latePenaltyText = '10.0';
  String _maxPenaltyCapText = '50.0';
  int _maxAttempts = 1;
  bool _randomizeQuestions = false;
  bool _showResultsAfter = true;
  String? _selectedFileName;
  String? _selectedFileSizeStr;
  List<int>? _selectedFileBytes;
  bool _attachmentUploaded = false;
  int? _createdAssignmentId;
  bool _didAutoSelectInitialClo = false;
  bool _creatingDefaultClo = false;
  bool _allowPop = false;
  final Set<int> _selectedCloIds = {};
  final Set<int> _selectedTaIds = {};

  // MCQ Questions
  final List<_McqQuestion> _mcqQuestions = [];

  // Structured Questions for Midterm, Final, and Short Question Quizzes/Assignments
  final List<_MainQuestion> _mainQuestions = [];

  // Step 3: Rubric Builder (Criteria list)
  final List<_RubricRow> _criteria = [
    _RubricRow(name: 'Technical Accuracy', weight: 40),
    _RubricRow(name: 'Structure & Quality', weight: 30),
    _RubricRow(name: 'Documentation', weight: 30),
  ];

  // Wave 3 Studio Stepper & Focus Keys
  final _keyFormat = GlobalKey();
  final _keySpecs = GlobalKey();
  final _keyQuestions = GlobalKey();
  final _keyRubric = GlobalKey();
  final _keyTa = GlobalKey();
  bool _stepByStepMode = false;
  int _activeStepIdx = 0;

  @override
  void initState() {
    super.initState();
    _timeLimitCtrl.addListener(_onFieldChanged);
    _titleCtrl.addListener(_onFieldChanged);
    _descCtrl.addListener(_onFieldChanged);
    _marksCtrl.addListener(_onFieldChanged);
    _weightageCtrl.addListener(_onFieldChanged);
    _switchToPrimaryCategory('internal');
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  void _disposeQuestions() {
    for (final q in _mainQuestions) {
      q.dispose();
    }
    _mainQuestions.clear();
    for (final q in _mcqQuestions) {
      q.dispose();
    }
    _mcqQuestions.clear();
  }

  bool _hasUnsavedQuestionContent() {
    for (final mq in _mainQuestions) {
      if (mq.questionCtrl.text.trim().isNotEmpty ||
          mq.refAnswerCtrl.text.trim().isNotEmpty) {
        return true;
      }
      for (final p in mq.parts) {
        if (p.questionCtrl.text.trim().isNotEmpty ||
            p.refAnswerCtrl.text.trim().isNotEmpty) {
          return true;
        }
      }
    }
    for (final q in _mcqQuestions) {
      if (q.questionCtrl.text.trim().isNotEmpty) return true;
      if (q.optionCtrls.any((c) => c.text.trim().isNotEmpty)) return true;
    }
    return false;
  }

  Future<bool> _confirmDiscardQuestions(String targetLabel) async {
    if (!_hasUnsavedQuestionContent()) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Switch to $targetLabel?',
          style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'You have typed questions in the current format. Switching will clear them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Editing'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRose,
              foregroundColor: Colors.white,
            ),
            child: const Text('Discard & Switch'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _confirmAndSwitchPrimaryCategory(String cat) async {
    if (cat == _primaryCategory) return;
    final label = cat == 'midterm'
        ? 'Midterm'
        : (cat == 'final' ? 'Final Exam' : 'Internal Assessment');
    if (await _confirmDiscardQuestions(label)) {
      _switchToPrimaryCategory(cat);
    }
  }

  Future<void> _confirmAndSwitchInternalSubCategory(String sub) async {
    if (sub == _internalSubCategory) return;
    final label = sub == 'quiz'
        ? 'Quiz'
        : (sub == 'assignment' ? 'Assignment' : 'Project / Presentation');
    if (sub == 'project' && !(await _confirmDiscardQuestions(label))) {
      return;
    }
    _switchToInternalSubCategory(sub);
  }

  void _switchToPrimaryCategory(String cat) {
    setState(() {
      _primaryCategory = cat;
      // Exam results stay hidden by default while others may still be writing.
      _showResultsAfter = cat == 'internal';
      if (cat == 'midterm') {
        _marksCtrl.text = '20';
        _weightageCtrl.text = '20';
        _type = 'text';
        _disposeQuestions();
        for (int i = 0; i < 4; i++) {
          _mainQuestions.add(_MainQuestion(marks: '5.0'));
        }
      } else if (cat == 'final') {
        _marksCtrl.text = '50';
        _weightageCtrl.text = '50';
        _type = 'text';
        _disposeQuestions();
        for (int i = 0; i < 5; i++) {
          _mainQuestions.add(_MainQuestion(marks: '10.0'));
        }
      } else {
        _disposeQuestions();
        _switchToInternalSubCategory(_internalSubCategory);
      }
    });
  }

  void _switchToInternalSubCategory(String sub) {
    setState(() {
      _internalSubCategory = sub;
      _weightageCtrl.text = '10';
      if (sub == 'quiz') {
        _marksCtrl.text = '10';
        _type = _quizType;
        if (_type == 'text' && _mainQuestions.isEmpty) {
          _mainQuestions.add(_MainQuestion(marks: '10.0'));
        } else if (_type == 'programming' && _mainQuestions.isEmpty) {
          _mainQuestions.add(_MainQuestion(marks: '10.0', questionType: 'coding'));
        } else if (_type == 'mcq' && _mcqQuestions.isEmpty) {
          _mcqQuestions.add(_McqQuestion());
        }
      } else if (sub == 'assignment') {
        _marksCtrl.text = '20';
        _type = _assignType;
        if (_type == 'text' && _mainQuestions.isEmpty) {
          _mainQuestions.add(_MainQuestion(marks: '20.0'));
        } else if (_type == 'programming' && _mainQuestions.isEmpty) {
          _mainQuestions.add(_MainQuestion(marks: '20.0', questionType: 'coding'));
        } else if (_type == 'mcq' && _mcqQuestions.isEmpty) {
          _mcqQuestions.add(_McqQuestion());
        }
      } else if (sub == 'project') {
        _marksCtrl.text = '30';
        _type = 'file';
        _disposeQuestions();
      }
    });
  }

  bool get _isQuiz =>
      _primaryCategory == 'internal' && _internalSubCategory == 'quiz';

  /// Extra and practice quizzes take no marks of their own.
  bool get _hasOwnMarks => !_isQuiz || _counting == 'normal';

  bool get _isStructuredPaperMode =>
      _primaryCategory == 'midterm' ||
      _primaryCategory == 'final' ||
      (_primaryCategory == 'internal' &&
          (_internalSubCategory == 'quiz' || _internalSubCategory == 'assignment') &&
          (_type == 'text' || _type == 'programming'));

  bool get _needsRubric {
    if (_type == 'mcq') return false;
    if (_isStructuredPaperMode && _mainQuestions.isNotEmpty) {
      final allPureTestCoding = _mainQuestions.every((mq) =>
          mq.questionType == 'coding' &&
          mq.rubricWeightPct == 0 &&
          mq.testCases.isNotEmpty);
      if (allPureTestCoding) return false;
    }
    return true;
  }

  bool get _hasDirtyForm =>
      _titleCtrl.text.trim().isNotEmpty ||
      _descCtrl.text.trim().isNotEmpty ||
      _selectedFileBytes != null ||
      _hasUnsavedQuestionContent();

  Future<bool> _confirmDiscardAssessment() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Discard Unsaved Assessment?',
          style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'You have unsaved changes in this assessment. Leaving now will discard them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Editing'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRose,
              foregroundColor: Colors.white,
            ),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _handleClosePressed() async {
    if (_hasDirtyForm && !_allowPop) {
      final discard = await _confirmDiscardAssessment();
      if (!discard || !mounted) return;
      _allowPop = true;
    }
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/courses/${widget.courseId}');
    }
  }

  Future<void> _showCreateCloDialog() async {
    final codeCtrl = TextEditingController(text: 'CLO-');
    final descCtrl = TextEditingController();
    bool saving = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Add Course Learning Outcome',
              style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: codeCtrl,
                onChanged: (_) {
                  if (errorMsg != null) setDlgState(() => errorMsg = null);
                },
                decoration: const InputDecoration(
                    labelText: 'CLO Code', hintText: 'e.g. CLO-2'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                onChanged: (_) {
                  if (errorMsg != null) setDlgState(() => errorMsg = null);
                },
                decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. Design relational database schemas'),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  errorMsg!,
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 12, color: AppColors.dangerRose),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim();
                      final desc = descCtrl.text.trim();
                      if (code.isEmpty || desc.isEmpty) {
                        setDlgState(() => errorMsg =
                            'Both CLO code and description are required.');
                        return;
                      }
                      setDlgState(() {
                        saving = true;
                        errorMsg = null;
                      });
                      try {
                        final created = await CourseRepository()
                            .createClo(widget.courseId, code, desc);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          setState(() {
                            _selectedCloIds.add(created['id'] as int);
                          });
                          ref.invalidate(courseClosProvider(widget.courseId));
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlgState(() {
                            saving = false;
                            errorMsg = ErrorParser.parse(e);
                          });
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Add CLO'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    descCtrl.dispose();
  }

  String? _getDraftValidationIssue({
    double remainingInternalWeight = 30.0,
    bool hasActiveMidterm = false,
    bool hasActiveFinal = false,
  }) {
    if (_titleCtrl.text.trim().isEmpty) {
      return 'Assessment title is required.';
    }
    if (_primaryCategory == 'midterm' && hasActiveMidterm) {
      return 'This course already has an active Midterm.';
    }
    if (_primaryCategory == 'final' && hasActiveFinal) {
      return 'This course already has an active Final Exam.';
    }

    final deadlineIssue =
        validateAssignmentDeadline(_deadline, now: DateTime.now());
    if (deadlineIssue != null) return deadlineIssue;

    final marksVal = double.tryParse(_marksCtrl.text.trim());
    if (marksVal == null || marksVal <= 0) {
      return 'Total Marks must be a valid positive number.';
    }

    final weightVal = double.tryParse(_weightageCtrl.text.trim());
    if (_hasOwnMarks && (weightVal == null || weightVal <= 0)) {
      return 'Weightage must be a valid positive number.';
    }

    if (_primaryCategory == 'internal' && _hasOwnMarks && weightVal != null) {
      if (weightVal > 30.0) {
        return 'Internal assessment weightage cannot exceed 30 marks.';
      }
      if (weightVal > remainingInternalWeight + 0.01) {
        return 'Only ${remainingInternalWeight.toStringAsFixed(1)} marks are left for ${_internalSubCategory == 'quiz' ? 'quizzes' : 'assignments and projects'}. ${_isQuiz ? 'Make this an extra or practice quiz, lower the weightage,' : 'Lower the weightage'} or change the split in Course Settings.';
      }
    }

    if (_timeLimitCtrl.text.trim().isNotEmpty) {
      final tl = int.tryParse(_timeLimitCtrl.text.trim());
      if (tl == null || tl <= 0) {
        return 'Time limit must be a positive integer in minutes.';
      }
    }

    if (_allowLate) {
      final penalty = double.tryParse(_latePenaltyText.trim());
      if (penalty == null || penalty < 0 || penalty > 100) {
        return 'Late penalty per day must be between 0% and 100%.';
      }
      final cap = double.tryParse(_maxPenaltyCapText.trim());
      if (cap == null || cap < 0 || cap > 100) {
        return 'Max penalty cap must be between 0% and 100%.';
      }
      if (cap < penalty) {
        return 'Max penalty cap cannot be less than daily late penalty.';
      }
    }

    return null;
  }

  String? _getPublishValidationIssue({
    double remainingInternalWeight = 30.0,
    bool hasActiveMidterm = false,
    bool hasActiveFinal = false,
  }) {
    final draftIssue = _getDraftValidationIssue(
      remainingInternalWeight: remainingInternalWeight,
      hasActiveMidterm: hasActiveMidterm,
      hasActiveFinal: hasActiveFinal,
    );
    if (draftIssue != null) return draftIssue;

    if (_needsRubric) {
      if (_criteria.length < 3) return 'Add at least three rubric criteria.';
      for (var i = 0; i < _criteria.length; i++) {
        final criterion = _criteria[i];
        if (criterion.nameCtrl.text.trim().isEmpty) {
          return 'Criterion ${i + 1} needs a name.';
        }
        if (criterion.weight < 0 || criterion.weight > 100) {
          return 'Criterion ${i + 1} weight must be between 0 and 100.';
        }
        if (criterion.levels.length != 4) {
          return 'Each criterion needs four performance levels.';
        }
      }
      final rubricTotal =
          _criteria.fold<double>(0, (sum, item) => sum + item.weight);
      if ((rubricTotal - 100).abs() > 0.01) {
        return 'Rubric weights must total 100%. Current total: ${rubricTotal.toStringAsFixed(0)}%.';
      }
    }

    if (_isStructuredPaperMode) {
      if (_mainQuestions.isEmpty) {
        return 'Please add at least one question.';
      }
      if (_primaryCategory == 'midterm' && _mainQuestions.length > 4) {
        return 'Midterm can have a maximum of 4 main questions.';
      }
      if (_primaryCategory == 'final' && _mainQuestions.length > 5) {
        return 'Final exam can have a maximum of 5 main questions.';
      }

      double totalMarks = 0.0;
      for (int i = 0; i < _mainQuestions.length; i++) {
        final mq = _mainQuestions[i];
        if (mq.questionCtrl.text.trim().isEmpty) {
          return 'Question ${i + 1} text cannot be empty.';
        }
        double questionMarks = 0.0;
        if (mq.questionType == 'coding') {
          if (mq.allowedLanguages.isEmpty) {
            return 'Question ${i + 1}: select at least one allowed programming language.';
          }
          final sec = double.tryParse(mq.timeLimitSecCtrl.text.trim());
          if (sec == null || sec < 1 || sec > 60) {
            return 'Question ${i + 1}: execution timeout must be between 1 and 60 seconds.';
          }
          for (int tci = 0; tci < mq.testCases.length; tci++) {
            final tcWeight =
                double.tryParse(mq.testCases[tci].weightCtrl.text.trim());
            if (tcWeight == null || tcWeight <= 0) {
              return 'Question ${i + 1} test case ${tci + 1}: weight must be greater than 0.';
            }
          }
          final validCases = mq.testCases
              .where((tc) => tc.expectedCtrl.text.trim().isNotEmpty)
              .toList();
          if (validCases.isEmpty && mq.refSolutionCtrl.text.trim().isEmpty) {
            return 'Question ${i + 1}: add at least one test case with expected output or a reference solution.';
          }
          final qMarks = double.tryParse(mq.marksCtrl.text.trim()) ?? 0.0;
          if (qMarks <= 0) {
            return 'Question ${i + 1} marks must be greater than 0.';
          }
          questionMarks += qMarks;
        } else if (mq.parts.isNotEmpty) {
          for (int j = 0; j < mq.parts.length; j++) {
            final part = mq.parts[j];
            final partLabel = partLabelForIndex(j);
            if (part.questionCtrl.text.trim().isEmpty) {
              return 'Question ${i + 1} part ($partLabel) text cannot be empty.';
            }
            if (part.refAnswerCtrl.text.trim().isEmpty) {
              return 'Question ${i + 1} part ($partLabel) is missing a reference answer.';
            }
            final pMarks = double.tryParse(part.marksCtrl.text.trim()) ?? 0.0;
            if (pMarks <= 0) {
              return 'Question ${i + 1} part ($partLabel) marks must be greater than 0.';
            }
            questionMarks += pMarks;
          }
        } else {
          if (mq.refAnswerCtrl.text.trim().isEmpty) {
            return 'Question ${i + 1} is missing a reference answer.';
          }
          final qMarks = double.tryParse(mq.marksCtrl.text.trim()) ?? 0.0;
          if (qMarks <= 0) {
            return 'Question ${i + 1} marks must be greater than 0.';
          }
          questionMarks += qMarks;
        }

        if (_primaryCategory == 'midterm' && (questionMarks - 5.0).abs() > 0.01) {
          return 'Question ${i + 1} must be worth exactly 5.0 marks for Midterm (currently ${questionMarks.toStringAsFixed(1)}).';
        }
        if (_primaryCategory == 'final' && (questionMarks - 10.0).abs() > 0.01) {
          return 'Question ${i + 1} must be worth exactly 10.0 marks for Final Exam (currently ${questionMarks.toStringAsFixed(1)}).';
        }

        totalMarks += questionMarks;
      }

      if (_primaryCategory == 'midterm') {
        if (_mainQuestions.length != 4) {
          return 'Midterm requires exactly 4 main questions of 5.0 marks each (currently ${_mainQuestions.length} questions).';
        }
        if ((totalMarks - 20.0).abs() > 0.01) {
          return 'Midterm question marks must sum to exactly 20.0 (currently ${totalMarks.toStringAsFixed(1)}).';
        }
      }
      if (_primaryCategory == 'final') {
        if (_mainQuestions.length != 5) {
          return 'Final exam requires exactly 5 main questions of 10.0 marks each (currently ${_mainQuestions.length} questions).';
        }
        if ((totalMarks - 50.0).abs() > 0.01) {
          return 'Final exam question marks must sum to exactly 50.0 (currently ${totalMarks.toStringAsFixed(1)}).';
        }
      }
      if (_primaryCategory == 'internal') {
        final marksVal = double.tryParse(_marksCtrl.text.trim()) ?? 0.0;
        if ((totalMarks - marksVal).abs() > 0.01) {
          return 'Question marks (${totalMarks.toStringAsFixed(1)}) must sum to Total Marks (${marksVal.toStringAsFixed(1)}).';
        }
      }
    }

    if (_type == 'mcq') {
      if (_mcqQuestions.isEmpty) {
        return 'MCQ assessment requires at least one question.';
      }
      for (int i = 0; i < _mcqQuestions.length; i++) {
        final q = _mcqQuestions[i];
        if (q.questionCtrl.text.trim().isEmpty) {
          return 'MCQ Question ${i + 1} text cannot be empty.';
        }
        final validOpts =
            q.optionCtrls.where((c) => c.text.trim().isNotEmpty).toList();
        if (validOpts.length < 2) {
          return 'MCQ Question ${i + 1} must have at least 2 non-empty options.';
        }
        if (q.correctIndex < 0 || q.correctIndex >= q.optionCtrls.length) {
          return 'MCQ Question ${i + 1} must have a selected correct option.';
        }
        if (q.optionCtrls[q.correctIndex].text.trim().isEmpty) {
          return 'MCQ Question ${i + 1} correct option cannot be blank.';
        }
      }
    }

    return null;
  }

  Future<void> _publish(
    bool asDraft, {
    double remainingInternalWeight = 30.0,
    bool hasActiveMidterm = false,
    bool hasActiveFinal = false,
  }) async {
    if (_loading) return;
    final validationError = asDraft
        ? _getDraftValidationIssue(
            remainingInternalWeight: remainingInternalWeight,
            hasActiveMidterm: hasActiveMidterm,
            hasActiveFinal: hasActiveFinal,
          )
        : _getPublishValidationIssue(
            remainingInternalWeight: remainingInternalWeight,
            hasActiveMidterm: hasActiveMidterm,
            hasActiveFinal: hasActiveFinal,
          );
    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(validationError),
        backgroundColor: AppColors.dangerRose,
      ));
      return;
    }

    setState(() => _loading = true);
    try {
      final repo = CourseRepository();
      String mappedType = _type;
      if (_type == 'file') {
        mappedType = 'file';
      } else if (_type == 'mcq') {
        mappedType = 'mcq';
      } else if (_type == 'programming' ||
          (_isStructuredPaperMode &&
              _mainQuestions.isNotEmpty &&
              _mainQuestions.every((q) => q.questionType == 'coding'))) {
        mappedType = 'programming';
      } else {
        mappedType = 'text';
      }

      if (_selectedFileBytes != null &&
          _selectedFileName != null &&
          !_attachmentUploaded) {
        await repo.uploadCourseMaterial(
          widget.courseId,
          _selectedFileBytes!,
          _selectedFileName!,
        );
        _attachmentUploaded = true;
      }

      String category =
          _primaryCategory == 'internal' ? _internalSubCategory : _primaryCategory;
      double weightage = double.tryParse(_weightageCtrl.text.trim()) ??
          (_primaryCategory == 'midterm'
              ? 20.0
              : (_primaryCategory == 'final' ? 50.0 : 10.0));

      String instructionsText = _descCtrl.text.trim();
      if (_selectedFileName != null &&
          !instructionsText.contains('[Reference Attachment]: $_selectedFileName')) {
        instructionsText = instructionsText.isEmpty
            ? '[Reference Attachment]: $_selectedFileName (uploaded to Course Materials)'
            : '$instructionsText\n\n[Reference Attachment]: $_selectedFileName (uploaded to Course Materials)';
      }

      String descriptionPayload = instructionsText;
      if (_isStructuredPaperMode) {
        descriptionPayload = jsonEncode({
          'type': mappedType,
          'category': category,
          'instructions': instructionsText,
          'questions': _mainQuestions
              .asMap()
              .entries
              .map((e) => e.value.toJson(e.key + 1))
              .toList(),
        });
      } else if (_type == 'mcq' && _mcqQuestions.isNotEmpty) {
        descriptionPayload = jsonEncode({
          'type': _type,
          'category': category,
          'instructions': instructionsText,
          'questions': _mcqQuestions.map((q) => q.toJson()).toList(),
        });
      }

      final assignData = {
        'title': _titleCtrl.text.trim(),
        'description': descriptionPayload,
        'category': category,
        'weightage': _hasOwnMarks ? weightage : 0.0,
        'counting': _isQuiz ? _counting : 'normal',
        'type': mappedType,
        'max_marks': double.parse(_marksCtrl.text),
        'deadline': _deadline?.toUtc().toIso8601String(),
        'time_limit_minutes': int.tryParse(_timeLimitCtrl.text.trim()),
        'allow_late': _allowLate,
        'late_penalty_per_day': _latePenalty,
        'max_penalty_cap': _maxPenaltyCap,
        'max_attempts': _maxAttempts,
        'randomize_questions': _randomizeQuestions,
        'show_results_after': _showResultsAfter,
        'clo_ids': _selectedCloIds.toList(),
      };

      final int aid;
      if (_createdAssignmentId == null) {
        final created = await repo.createAssignment(widget.courseId, assignData);
        aid = created['id'] as int;
        _createdAssignmentId = aid;
      } else {
        aid = _createdAssignmentId!;
        await repo.updateAssignment(widget.courseId, aid, assignData);
      }

      // 2. Create/Update Rubric (skip for MCQs or pure test-case coding assessments)
      if (_needsRubric && _criteria.isNotEmpty) {
        final rubricData = {
          'criteria': _criteria
              .map((c) => {
                    'name': c.nameCtrl.text.trim(),
                    'weight': c.weight,
                    'levels': c.levels
                        .map((l) => {
                              'level': l.levelName,
                              'description': l.descCtrl.text.trim(),
                            })
                        .toList(),
                  })
              .toList()
        };
        await repo.saveRubric(aid, rubricData);
      }

      // 3. Delegate selected TAs
      for (final taId in _selectedTaIds) {
        try {
          await repo.assignTA(widget.courseId, aid, taId);
        } catch (_) {
          // Ignore if already assigned on retry
        }
      }

      // 4. Publish if requested
      if (!asDraft) {
        await repo.publishAssignment(widget.courseId, aid);
      }

      if (mounted) {
        _allowPop = true;
        ref.invalidate(assignmentListProvider(widget.courseId));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(asDraft
              ? 'Assessment saved as draft!'
              : 'Assessment published successfully!'),
          backgroundColor: AppColors.successGreen,
        ));
        context.go('/courses/${widget.courseId}/assignments/$aid');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _timeLimitCtrl.removeListener(_onFieldChanged);
    _titleCtrl.removeListener(_onFieldChanged);
    _descCtrl.removeListener(_onFieldChanged);
    _marksCtrl.removeListener(_onFieldChanged);
    _weightageCtrl.removeListener(_onFieldChanged);
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _marksCtrl.dispose();
    _weightageCtrl.dispose();
    _timeLimitCtrl.dispose();
    for (var c in _criteria) {
      c.dispose();
    }
    for (var q in _mcqQuestions) {
      q.dispose();
    }
    for (var mq in _mainQuestions) {
      mq.dispose();
    }
    super.dispose();
  }

  List<({String id, String label, GlobalKey key})> _buildStudioSteps() {
    final hasQuestions = _isStructuredPaperMode || _type == 'mcq';
    var n = 1;
    final steps = <({String id, String label, GlobalKey key})>[
      (id: 'format', label: '${n++}. Format', key: _keyFormat),
      (id: 'specs', label: '${n++}. Details & CLOs', key: _keySpecs),
    ];
    if (hasQuestions) {
      steps.add((id: 'questions', label: '${n++}. Questions', key: _keyQuestions));
    }
    if (_needsRubric) {
      steps.add((id: 'rubric', label: '${n++}. Rubric', key: _keyRubric));
    }
    steps.add((id: 'ta', label: '${n++}. TA Delegation', key: _keyTa));
    return steps;
  }

  bool _isStepReady(
    String stepId, {
    required double remainingInternalWeight,
    required bool hasActiveMidterm,
    required bool hasActiveFinal,
  }) {
    switch (stepId) {
      case 'format':
        if (_primaryCategory == 'midterm' && hasActiveMidterm) return false;
        if (_primaryCategory == 'final' && hasActiveFinal) return false;
        return true;
      case 'specs':
        return _getDraftValidationIssue(
                  remainingInternalWeight: remainingInternalWeight,
                  hasActiveMidterm: hasActiveMidterm,
                  hasActiveFinal: hasActiveFinal,
                ) ==
                null &&
            _selectedCloIds.isNotEmpty;
      case 'questions':
        if (_type == 'mcq') {
          return _mcqQuestions.isNotEmpty &&
              _mcqQuestions.every((q) =>
                  q.questionCtrl.text.trim().isNotEmpty &&
                  q.correctIndex >= 0 &&
                  q.optionCtrls[q.correctIndex].text.trim().isNotEmpty);
        }
        return _mainQuestions.isNotEmpty &&
            _mainQuestions.every((mq) {
              if (mq.questionCtrl.text.trim().isEmpty) return false;
              if (mq.questionType == 'coding') {
                return mq.testCases.isNotEmpty &&
                    mq.testCases
                        .every((tc) => tc.expectedCtrl.text.trim().isNotEmpty);
              }
              if (mq.parts.isNotEmpty) {
                return mq.parts.every((p) =>
                    p.questionCtrl.text.trim().isNotEmpty &&
                    p.refAnswerCtrl.text.trim().isNotEmpty);
              }
              return mq.refAnswerCtrl.text.trim().isNotEmpty;
            });
      case 'rubric':
        final total = _criteria.fold<double>(0.0, (s, c) => s + c.weight);
        return _criteria.length >= 3 &&
            (total - 100.0).abs() <= 0.1 &&
            _criteria.every((c) => c.nameCtrl.text.trim().isNotEmpty);
      default:
        return true;
    }
  }

  void _showStudentPreview() {
    final title = _titleCtrl.text.trim().isEmpty
        ? 'Untitled Assessment'
        : _titleCtrl.text.trim();
    final desc = _descCtrl.text.trim();
    final maxMarksText = _marksCtrl.text.trim().isEmpty ? '20' : _marksCtrl.text.trim();
    final timeLimitText = _timeLimitCtrl.text.trim();
    final catLabel = (_primaryCategory == 'internal'
            ? _internalSubCategory
            : _primaryCategory)
        .toUpperCase();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.visibility_outlined, color: context.t.accentInk),
            const SizedBox(width: 8),
            const Expanded(child: Text('Student View Preview')),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(ctx).width - 48).clamp(260.0, 680.0),
            maxHeight: (MediaQuery.sizeOf(ctx).height * 0.72).clamp(260.0, 620.0),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Chip(label: Text(catLabel)),
                    Chip(label: Text('$maxMarksText Marks')),
                    if (timeLimitText.isNotEmpty)
                      Chip(label: Text('$timeLimitText mins timer')),
                    Chip(
                      label: Text(_allowLate
                          ? 'Late allowed (-${_latePenaltyText}%/day)'
                          : 'No late submissions'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.t.ink,
                  ),
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    desc,
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 13.5,
                      color: context.t.ink2,
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Divider(color: context.t.border),
                const SizedBox(height: 12),
                if (_type == 'file')
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: context.t.canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.t.border),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.cloud_upload_outlined,
                            size: 28, color: context.t.accentInk),
                        const SizedBox(height: 8),
                        Text(
                          'Student Submission Upload Zone (.pdf, .docx, .zip, images)',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 13,
                            color: context.t.ink2,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_type == 'mcq')
                  ..._mcqQuestions.asMap().entries.map((e) {
                    final qi = e.key;
                    final q = e.value;
                    final qText = q.questionCtrl.text.trim().isEmpty
                        ? '(Question ${qi + 1} prompt pending)'
                        : q.questionCtrl.text.trim();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Q${qi + 1}. $qText',
                            style: GoogleFonts.ibmPlexSans(
                              fontWeight: FontWeight.w600,
                              color: context.t.ink,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ...List.generate(4, (oi) {
                            final letter = String.fromCharCode(65 + oi);
                            final optText = q.optionCtrls[oi].text.trim();
                            return Padding(
                              padding: const EdgeInsets.only(left: 12, bottom: 4),
                              child: Text(
                                '$letter) ${optText.isEmpty ? '—' : optText}',
                                style: GoogleFonts.ibmPlexSans(
                                  fontSize: 13,
                                  color: context.t.ink2,
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    );
                  })
                else
                  ..._mainQuestions.asMap().entries.map((e) {
                    final qi = e.key;
                    final mq = e.value;
                    final qText = mq.questionCtrl.text.trim().isEmpty
                        ? '(Question ${qi + 1} prompt pending)'
                        : mq.questionCtrl.text.trim();
                    final sampleCases = mq.questionType == 'coding'
                        ? mq.testCases.where((tc) => !tc.isHidden).toList()
                        : const <_CodingTestCase>[];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.t.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.t.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Text(
                                'Question ${qi + 1}',
                                style: GoogleFonts.ibmPlexSans(
                                  fontWeight: FontWeight.w700,
                                  color: context.t.accentInk,
                                ),
                              ),
                              Text(
                                '${mq.totalMarks.toStringAsFixed(1)} Marks',
                                style: GoogleFonts.ibmPlexMono(
                                  fontSize: 12,
                                  color: context.t.ink2,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            qText,
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 13.5,
                              color: context.t.ink,
                            ),
                          ),
                          if (mq.parts.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ...mq.parts.asMap().entries.map((pe) {
                              final label = partLabelForIndex(pe.key);
                              final pText = pe.value.questionCtrl.text.trim();
                              return Padding(
                                padding:
                                    const EdgeInsets.only(left: 10, bottom: 4),
                                child: Text(
                                  '($label) ${pText.isEmpty ? '—' : pText} [${pe.value.marksCtrl.text} Marks]',
                                  style: GoogleFonts.ibmPlexSans(
                                    fontSize: 12.5,
                                    color: context.t.ink2,
                                  ),
                                ),
                              );
                            }),
                          ],
                          if (mq.questionType == 'coding') ...[
                            const SizedBox(height: 8),
                            Text(
                              'Allowed Languages: ${mq.allowedLanguages.map((l) => kLanguageLabels[l] ?? l).join(', ')}',
                              style: GoogleFonts.ibmPlexMono(
                                fontSize: 11,
                                color: context.t.ink2,
                              ),
                            ),
                            if (sampleCases.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              ...sampleCases.map((tc) => Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      'Sample ${tc.nameCtrl.text}: in="${tc.stdinCtrl.text.trim()}" → out="${tc.expectedCtrl.text.trim()}"',
                                      style: GoogleFonts.ibmPlexMono(
                                        fontSize: 11.5,
                                        color: context.t.ink2,
                                      ),
                                    ),
                                  )),
                            ],
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close Preview'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existingAssignments =
        (ref.watch(assignmentListProvider(widget.courseId)).valueOrNull?['assignments']
                    as List<dynamic>? ??
                <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .where((a) => _createdAssignmentId == null || a['id'] != _createdAssignmentId)
            .toList();
    final hasActiveMidterm = existingAssignments.any((a) =>
        (a['category']?.toString().toLowerCase() == 'midterm') &&
        (a['status']?.toString().toLowerCase() != 'archived'));
    final hasActiveFinal = existingAssignments.any((a) =>
        (a['category']?.toString().toLowerCase() == 'final') &&
        (a['status']?.toString().toLowerCase() != 'archived'));
    final double usedInternalWeight = existingAssignments.fold<double>(0.0, (sum, a) {
      final cat = (a['category']?.toString() ?? 'assignment').toLowerCase();
      final status = (a['status']?.toString() ?? '').toLowerCase();
      if ((cat == 'quiz' || cat == 'assignment' || cat == 'project') &&
          (cat == 'quiz') == (_internalSubCategory == 'quiz') &&
          status != 'archived') {
        return sum + ((a['weightage'] as num?)?.toDouble() ?? 0.0);
      }
      return sum;
    });
    // Quizzes and assignments/projects each have their own share of the 30 marks.
    final course = ref.watch(courseDetailProvider(widget.courseId)).valueOrNull;
    final double internalBudget = ((course?[_internalSubCategory == 'quiz'
                ? 'quiz_weight'
                : 'assignment_weight'] as num?) ??
            30.0)
        .toDouble();
    final double remainingInternalWeight =
        (internalBudget - usedInternalWeight).clamp(0.0, 30.0);

    final draftIssue = _getDraftValidationIssue(
      remainingInternalWeight: remainingInternalWeight,
      hasActiveMidterm: hasActiveMidterm,
      hasActiveFinal: hasActiveFinal,
    );
    final publishIssue = _getPublishValidationIssue(
      remainingInternalWeight: remainingInternalWeight,
      hasActiveMidterm: hasActiveMidterm,
      hasActiveFinal: hasActiveFinal,
    );

    final steps = _buildStudioSteps();
    final safeStepIdx =
        steps.isEmpty ? 0 : _activeStepIdx.clamp(0, steps.length - 1);
    final isNarrowBar = MediaQuery.sizeOf(context).width < 600;

    return PopScope(
      canPop: !_hasDirtyForm || _allowPop,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _allowPop) return;
        final discard = await _confirmDiscardAssessment();
        if (discard == true && mounted) {
          setState(() => _allowPop = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/courses/${widget.courseId}');
            }
          });
        }
      },
      child: Scaffold(
        backgroundColor: context.t.canvas,
        appBar: AppBar(
          leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: _handleClosePressed),
          title: ProfBreadcrumbs(
            items: [
              const BreadcrumbItem(label: 'Courses', path: '/courses'),
              BreadcrumbItem(label: 'Course', path: '/courses/${widget.courseId}'),
              const BreadcrumbItem(label: 'Create Assessment'),
            ],
          ),
          actions: [
            if (isNarrowBar)
              IconButton(
                tooltip: 'Preview as Student',
                icon: const Icon(Icons.visibility_outlined),
                onPressed: _showStudentPreview,
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('Preview as Student'),
                  onPressed: _showStudentPreview,
                ),
              ),
          ],
        ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: isNarrowBar ? 12 : 40,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: context.t.surface,
              border: Border(bottom: BorderSide(color: context.t.border)),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: steps.asMap().entries.map((e) {
                            final idx = e.key;
                            final st = e.value;
                            final isCurrent = idx == safeStepIdx;
                            final ready = _isStepReady(
                              st.id,
                              remainingInternalWeight: remainingInternalWeight,
                              hasActiveMidterm: hasActiveMidterm,
                              hasActiveFinal: hasActiveFinal,
                            );
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () {
                                  setState(() => _activeStepIdx = idx);
                                  if (!_stepByStepMode) {
                                    final targetCtx = st.key.currentContext;
                                    if (targetCtx != null) {
                                      Scrollable.ensureVisible(
                                        targetCtx,
                                        duration:
                                            const Duration(milliseconds: 280),
                                        curve: Curves.easeOutCubic,
                                      );
                                    }
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isCurrent
                                        ? context.t.accentSoft
                                        : context.t.canvas,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isCurrent
                                          ? context.t.accent
                                          : context.t.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (ready) ...[
                                        Icon(Icons.check_circle_rounded,
                                            size: 14, color: context.t.passInk),
                                        const SizedBox(width: 5),
                                      ],
                                      Text(
                                        st.label,
                                        style: GoogleFonts.ibmPlexSans(
                                          fontSize: 12,
                                          fontWeight: isCurrent
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: isCurrent
                                              ? context.t.accentInk
                                              : context.t.ink2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: Icon(
                        _stepByStepMode
                            ? Icons.view_agenda_outlined
                            : Icons.linear_scale_rounded,
                        size: 15,
                      ),
                      label: Text(
                        _stepByStepMode ? 'All Sections' : 'Guided',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () =>
                          setState(() => _stepByStepMode = !_stepByStepMode),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 600 ? 20 : 40, vertical: 30),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ASSESSMENT STUDIO  /  DESIGN', style: GoogleFonts.ibmPlexMono(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1, color: context.t.accentInk)),
                      const SizedBox(height: 9),
                      Text('Make the brief clear.', style: GoogleFonts.ibmPlexSans(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1.4, color: context.t.ink)),
                      const SizedBox(height: 6),
                      Text('Set the learning target, shape the work, then publish when the rubric is ready.', style: GoogleFonts.ibmPlexSans(fontSize: 14, color: context.t.ink2)),
                      const SizedBox(height: 28),
                      if (!_stepByStepMode || steps[safeStepIdx].id == 'format') ...[
                        KeyedSubtree(
                          key: _keyFormat,
                          child: _buildAssessmentHierarchySelector(
                            hasActiveMidterm: hasActiveMidterm,
                            hasActiveFinal: hasActiveFinal,
                          ),
                        ),
                        if (!_stepByStepMode) const SizedBox(height: 36),
                      ],
                      if (!_stepByStepMode || steps[safeStepIdx].id == 'specs') ...[
                        KeyedSubtree(
                          key: _keySpecs,
                          child: _buildStep2Details(
                            usedInternalWeight: usedInternalWeight,
                            remainingInternalWeight: remainingInternalWeight,
                          ),
                        ),
                        if (!_stepByStepMode) const SizedBox(height: 36),
                      ],
                      if (!_stepByStepMode || steps[safeStepIdx].id == 'questions') ...[
                        if (_isStructuredPaperMode) ...[
                          KeyedSubtree(
                            key: _keyQuestions,
                            child: _buildStructuredQuestionsStep(),
                          ),
                          if (!_stepByStepMode) const SizedBox(height: 36),
                        ] else if (_type == 'mcq') ...[
                          KeyedSubtree(
                            key: _keyQuestions,
                            child: _buildMcqQuestionsStep(),
                          ),
                          if (!_stepByStepMode) const SizedBox(height: 36),
                        ],
                      ],
                      if ((!_stepByStepMode || steps[safeStepIdx].id == 'rubric') &&
                          _needsRubric) ...[
                        KeyedSubtree(
                          key: _keyRubric,
                          child: _buildStep3Rubric(),
                        ),
                        if (!_stepByStepMode) const SizedBox(height: 36),
                      ],
                      if (!_stepByStepMode || steps[safeStepIdx].id == 'ta')
                        KeyedSubtree(
                          key: _keyTa,
                          child: _buildStep4TA(),
                        ),
                      if (_stepByStepMode) ...[
                        const SizedBox(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (safeStepIdx > 0)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.arrow_back_rounded,
                                    size: 16),
                                label: const Text('Previous Step'),
                                onPressed: () => setState(
                                    () => _activeStepIdx = safeStepIdx - 1),
                              )
                            else
                              const SizedBox.shrink(),
                            if (safeStepIdx + 1 < steps.length)
                              FilledButton.icon(
                                icon: const Icon(Icons.arrow_forward_rounded,
                                    size: 16),
                                label: const Text('Next Step'),
                                onPressed: () => setState(
                                    () => _activeStepIdx = safeStepIdx + 1),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 64),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: MediaQuery.sizeOf(context).width < 500 ? 16 : 40,
              vertical: 14,
            ),
            decoration: BoxDecoration(
              color: context.t.surface,
              border: Border(top: BorderSide(color: context.t.border)),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (publishIssue != null) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: context.t.critBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: context.t.critBd),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline_rounded,
                                color: context.t.critInk, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                publishIssue,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.ibmPlexSans(
                                  color: context.t.critInk,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isCompact = constraints.maxWidth < 500;
                        final saveDraft = OutlinedButton(
                          onPressed: (_loading || draftIssue != null)
                              ? null
                              : () => _publish(
                                    true,
                                    remainingInternalWeight:
                                        remainingInternalWeight,
                                    hasActiveMidterm: hasActiveMidterm,
                                    hasActiveFinal: hasActiveFinal,
                                  ),
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                                horizontal: isCompact ? 12 : 24,
                                vertical: isCompact ? 14 : 16),
                          ),
                          child: const Text('Save Draft',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        );

                        final publish = ElevatedButton(
                          onPressed: (_loading || publishIssue != null)
                              ? null
                              : () {
                                  if (_formKey.currentState?.validate() ==
                                      false) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                            content: const Text(
                                                'Please complete all required fields.'),
                                            backgroundColor:
                                                context.t.critInk));
                                    return;
                                  }
                                  _publish(
                                    false,
                                    remainingInternalWeight:
                                        remainingInternalWeight,
                                    hasActiveMidterm: hasActiveMidterm,
                                    hasActiveFinal: hasActiveFinal,
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: context.t.accent,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(
                                horizontal: isCompact ? 12 : 32,
                                vertical: isCompact ? 14 : 16),
                            elevation: 0,
                          ),
                          child: _loading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      color: Colors.white, strokeWidth: 2))
                              : Text('Publish Assessment',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.ibmPlexSans(
                                      fontWeight: FontWeight.w600)),
                        );

                        if (isCompact) {
                          return Row(
                            children: [
                              Expanded(child: saveDraft),
                              const SizedBox(width: 10),
                              Expanded(child: publish),
                            ],
                          );
                        }
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            saveDraft,
                            const SizedBox(width: 16),
                            publish,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildAssessmentHierarchySelector({
    bool hasActiveMidterm = false,
    bool hasActiveFinal = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '1. Assessment Classification',
          style: GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        Text(
          'Choose examination level and internal instrument format.',
          style: GoogleFonts.ibmPlexSans(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _categoryChoiceCard(
                keyId: 'internal',
                title: 'Internal Assessment',
                subtitle: 'Capped at 30 Marks\nQuiz / Assignment / Project',
                icon: Icons.layers_rounded,
                selected: _primaryCategory == 'internal',
                onTap: () => _confirmAndSwitchPrimaryCategory('internal'),
              ),
              _categoryChoiceCard(
                keyId: 'midterm',
                title: 'Midterm',
                subtitle: hasActiveMidterm
                    ? 'Already Created in Course\n(Max 1 active Midterm)'
                    : '20 Marks (Fixed)\nMax 4 Qs (Short/Long)',
                icon: Icons.assignment_turned_in_rounded,
                selected: _primaryCategory == 'midterm',
                disabled: hasActiveMidterm,
                onTap: () => _confirmAndSwitchPrimaryCategory('midterm'),
              ),
              _categoryChoiceCard(
                keyId: 'final',
                title: 'Final Exam',
                subtitle: hasActiveFinal
                    ? 'Already Created in Course\n(Max 1 active Final)'
                    : '50 Marks (Fixed)\nMax 5 Qs (Short/Long)',
                icon: Icons.school_rounded,
                selected: _primaryCategory == 'final',
                disabled: hasActiveFinal,
                onTap: () => _confirmAndSwitchPrimaryCategory('final'),
              ),
            ];
            if (constraints.maxWidth < 600) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  cards[0],
                  const SizedBox(height: 10),
                  cards[1],
                  const SizedBox(height: 10),
                  cards[2],
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 12),
                Expanded(child: cards[1]),
                const SizedBox(width: 12),
                Expanded(child: cards[2]),
              ],
            );
          },
        ),

        if (_primaryCategory == 'internal') ...[
          const SizedBox(height: 20),
          Text(
            'Internal Instrument',
            style: GoogleFonts.ibmPlexSans(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final subCards = [
                _categoryChoiceCard(
                  keyId: 'quiz',
                  title: 'Quiz',
                  subtitle: 'MCQs or Short Qs\nFast auto-graded checks',
                  icon: Icons.quiz_rounded,
                  selected: _internalSubCategory == 'quiz',
                  onTap: () => _confirmAndSwitchInternalSubCategory('quiz'),
                ),
                _categoryChoiceCard(
                  keyId: 'assignment',
                  title: 'Assignment',
                  subtitle: 'Short Qs, MCQs, or File\nIn-depth coursework',
                  icon: Icons.description_rounded,
                  selected: _internalSubCategory == 'assignment',
                  onTap: () => _confirmAndSwitchInternalSubCategory('assignment'),
                ),
                _categoryChoiceCard(
                  keyId: 'project',
                  title: 'Project / Presentation',
                  subtitle: 'File Upload Only\nNo question builder / MCQs',
                  icon: Icons.co_present_rounded,
                  selected: _internalSubCategory == 'project',
                  onTap: () => _confirmAndSwitchInternalSubCategory('project'),
                ),
              ];
              if (constraints.maxWidth < 600) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    subCards[0],
                    const SizedBox(height: 10),
                    subCards[1],
                    const SizedBox(height: 10),
                    subCards[2],
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: subCards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: subCards[1]),
                  const SizedBox(width: 12),
                  Expanded(child: subCards[2]),
                ],
              );
            },
          ),

          // Sub-type choices for Quiz and Assignment
          if (_internalSubCategory == 'quiz') ...[
            const SizedBox(height: 16),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('Quiz Question Format: ',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                ChoiceChip(
                  label: const Text('MCQs Only'),
                  selected: _type == 'mcq',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _quizType = 'mcq';
                        _type = 'mcq';
                        if (_mcqQuestions.isEmpty) {
                          _mcqQuestions.add(_McqQuestion());
                        }
                      });
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Short Questions'),
                  selected: _type == 'text',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _quizType = 'text';
                        _type = 'text';
                        if (_mainQuestions.isEmpty) {
                          _mainQuestions.add(_MainQuestion(marks: '10.0'));
                        } else {
                          for (final mq in _mainQuestions) {
                            mq.questionType = 'text';
                          }
                        }
                      });
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Coding / Compiler'),
                  selected: _type == 'programming',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _quizType = 'programming';
                        _type = 'programming';
                        if (_mainQuestions.isEmpty) {
                          _mainQuestions.add(_MainQuestion(
                              marks: '10.0', questionType: 'coding'));
                        } else {
                          for (final mq in _mainQuestions) {
                            mq.questionType = 'coding';
                          }
                        }
                      });
                    }
                  },
                ),
              ],
            ),
          ] else if (_internalSubCategory == 'assignment') ...[
            const SizedBox(height: 16),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('Submission Mode: ',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                ChoiceChip(
                  label: const Text('Short Questions'),
                  selected: _type == 'text',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _assignType = 'text';
                        _type = 'text';
                        if (_mainQuestions.isEmpty) {
                          _mainQuestions.add(_MainQuestion(marks: '20.0'));
                        } else {
                          for (final mq in _mainQuestions) {
                            mq.questionType = 'text';
                          }
                        }
                      });
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('Coding / Compiler'),
                  selected: _type == 'programming',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _assignType = 'programming';
                        _type = 'programming';
                        if (_mainQuestions.isEmpty) {
                          _mainQuestions.add(_MainQuestion(
                              marks: '20.0', questionType: 'coding'));
                        } else {
                          for (final mq in _mainQuestions) {
                            mq.questionType = 'coding';
                          }
                        }
                      });
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('MCQs'),
                  selected: _type == 'mcq',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _assignType = 'mcq';
                        _type = 'mcq';
                        if (_mcqQuestions.isEmpty) {
                          _mcqQuestions.add(_McqQuestion());
                        }
                      });
                    }
                  },
                ),
                ChoiceChip(
                  label: const Text('File Upload'),
                  selected: _type == 'file',
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _assignType = 'file';
                        _type = 'file';
                      });
                    }
                  },
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _categoryChoiceCard({
    required String keyId,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool selected,
    bool disabled = false,
    required VoidCallback onTap,
  }) {
    return Opacity(
      opacity: disabled ? 0.55 : 1.0,
      child: InkWell(
        onTap: disabled ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: selected ? context.t.accentSoft : context.t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? context.t.accent : context.t.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon,
                      size: 20,
                      color: selected ? context.t.accentInk : context.t.ink2),
                  const Spacer(),
                  if (disabled)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: context.t.warnBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Already Created',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: context.t.warnInk,
                        ),
                      ),
                    )
                  else if (selected)
                    Icon(Icons.check_circle_rounded,
                        size: 16, color: context.t.accentInk),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? context.t.accentInk : context.t.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 11.5,
                  color: context.t.ink2,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStructuredQuestionsStep() {
    final isMidterm = _primaryCategory == 'midterm';
    final isFinal = _primaryCategory == 'final';
    final maxQuestions = isMidterm ? 4 : (isFinal ? 5 : 20);

    double currentTotalMarks = 0.0;
    for (var mq in _mainQuestions) {
      currentTotalMarks += mq.totalMarks;
    }

    final targetMarks = double.tryParse(_marksCtrl.text.trim()) ?? 0.0;
    final isMarksMatched = (currentTotalMarks - targetMarks).abs() < 0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final heading = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('3. Question Paper Builder',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: context.t.ink)),
                const SizedBox(height: 4),
                Text(
                  isMidterm
                      ? 'Midterm Examination (Fixed 20 Marks, Max 4 Main Questions, Short/Long Only)'
                      : (isFinal
                          ? 'Final Examination (Fixed 50 Marks, Max 5 Main Questions, Short/Long Only)'
                          : 'Continuous Assessment Questions with Teacher Reference Answers'),
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 13, color: context.t.ink2),
                ),
              ],
            );

            final totalPill = Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isMarksMatched ? context.t.accentSoft : context.t.critBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isMarksMatched ? context.t.accent : context.t.critBd,
                ),
              ),
              child: Text(
                'Total: ${currentTotalMarks.toStringAsFixed(1)} / ${targetMarks.toStringAsFixed(0)} Marks',
                style: GoogleFonts.ibmPlexMono(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color:
                      isMarksMatched ? context.t.accentInk : context.t.critInk,
                ),
              ),
            );

            if (constraints.maxWidth < 560) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  const SizedBox(height: 10),
                  totalPill,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: heading),
                const SizedBox(width: 12),
                totalPill,
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        ..._mainQuestions.asMap().entries.map((entry) {
          final qi = entry.key;
          final mq = entry.value;

          return Container(
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: context.t.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.t.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: context.t.accentSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('Question ${qi + 1}',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.t.accentInk)),
                    ),
                    Text(
                      'Marks: ${mq.totalMarks.toStringAsFixed(1)}',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.t.ink2),
                    ),
                    ChoiceChip(
                      label: const Text('Written'),
                      selected: mq.questionType == 'text',
                      onSelected: (val) {
                        if (val) setState(() => mq.questionType = 'text');
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Coding'),
                      selected: mq.questionType == 'coding',
                      onSelected: (val) {
                        if (val) {
                          setState(() {
                            mq.questionType = 'coding';
                            for (final p in mq.parts) {
                              p.dispose();
                            }
                            mq.parts.clear();
                          });
                        }
                      },
                    ),
                    if (_mainQuestions.length > 1)
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            color: context.t.critInk, size: 20),
                        onPressed: () {
                          setState(() {
                            mq.dispose();
                            _mainQuestions.removeAt(qi);
                          });
                        },
                        tooltip: 'Remove Main Question',
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: mq.questionCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Question ${qi + 1} Prompt *',
                    hintText: 'Enter question statement or problem prompt...',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 14),

                // Coding question configuration OR Written / sub-parts
                if (mq.questionType == 'coding') ...[
                  _buildCodingQuestionEditorCard(mq, qi, isMidterm, isFinal),
                ] else if (mq.parts.isEmpty) ...[
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 140,
                        child: TextFormField(
                          controller: mq.marksCtrl,
                          readOnly: isMidterm || isFinal,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: (isMidterm || isFinal)
                                ? 'Marks (Fixed)'
                                : 'Marks *',
                            filled: isMidterm || isFinal,
                            fillColor: (isMidterm || isFinal)
                                ? context.t.canvas
                                : null,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() {
                            // Add first two sub-parts with divided marks
                            final cur = isMidterm
                                ? 5.0
                                : (isFinal
                                    ? 10.0
                                    : (double.tryParse(mq.marksCtrl.text) ?? 5.0));
                            final half = (cur / 2).toStringAsFixed(1);
                            mq.parts.add(_QuestionPart(marks: half));
                            mq.parts.add(_QuestionPart(marks: half));
                          });
                        },
                        icon: const Icon(Icons.account_tree_outlined, size: 16),
                        label: const Text('Add Part (a, b)'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: mq.refAnswerCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText:
                          'Teacher Reference Answer (Authoritative Ground Truth) *',
                      hintText:
                          'Provide the exact model answer or key concepts. AI grading strictly evaluates against this answer.',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                      filled: true,
                      fillColor: const Color(0xFF2648C8).withOpacity(0.03),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ] else ...[
                  // Question has parts!
                  const SizedBox(height: 8),
                  Text('Question Parts:',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 8),
                  ...mq.parts.asMap().entries.map((partEntry) {
                    final pi = partEntry.key;
                    final part = partEntry.value;
                    final label = partLabelForIndex(pi);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.bgPage,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppColors.border.withOpacity(0.8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text('Part ($label)',
                                  style: GoogleFonts.ibmPlexSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF2648C8))),
                              const Spacer(),
                              SizedBox(
                                width: 100,
                                child: TextFormField(
                                  controller: part.marksCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: 'Marks',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.close_rounded,
                                    size: 18, color: AppColors.dangerRose),
                                onPressed: () {
                                  setState(() {
                                    part.dispose();
                                    mq.parts.removeAt(pi);
                                    if (mq.parts.isEmpty) {
                                      mq.marksCtrl.text = isMidterm
                                          ? '5.0'
                                          : (isFinal ? '10.0' : '5.0');
                                    }
                                  });
                                },
                                tooltip: 'Remove Part',
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: part.questionCtrl,
                            decoration: InputDecoration(
                              labelText: 'Part ($label) Statement *',
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: part.refAnswerCtrl,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText:
                                  'Part ($label) Teacher Reference Answer *',
                              hintText:
                                  'Model solution or ground truth for sub-part ($label)...',
                              isDense: true,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8)),
                              filled: true,
                              fillColor:
                                  const Color(0xFF2648C8).withOpacity(0.03),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                      ),
                    );
                  }),
                  Builder(builder: (ctx) {
                    final partTotal = mq.parts.fold<double>(
                        0.0,
                        (sum, p) =>
                            sum +
                            (double.tryParse(p.marksCtrl.text.trim()) ?? 0.0));
                    if (!isMidterm && !isFinal) {
                      return Container(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.statusInfoBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: AppColors.statusInfoInk.withOpacity(0.35)),
                        ),
                        child: Text(
                          'Parts Total: ${partTotal.toStringAsFixed(1)} Marks',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.statusInfoInk,
                          ),
                        ),
                      );
                    }
                    final target = isMidterm ? 5.0 : 10.0;
                    final isSumCorrect = (partTotal - target).abs() <= 0.01;
                    return Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: isSumCorrect
                            ? AppColors.statusPassBg
                            : AppColors.statusCriticalBg,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: isSumCorrect
                                ? AppColors.statusPassInk.withOpacity(0.4)
                                : AppColors.statusCriticalInk.withOpacity(0.4)),
                      ),
                      child: Text(
                        isSumCorrect
                            ? '✓ Parts Total: ${partTotal.toStringAsFixed(1)} / ${target.toStringAsFixed(1)} Marks'
                            : '⚠ Parts Total: ${partTotal.toStringAsFixed(1)} / ${target.toStringAsFixed(1)} Marks (Must equal exactly ${target.toStringAsFixed(1)})',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isSumCorrect
                              ? AppColors.statusPassInk
                              : AppColors.statusCriticalInk,
                        ),
                      ),
                    );
                  }),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        setState(() {
                          mq.parts.add(_QuestionPart(marks: '2.5'));
                        });
                      },
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add Another Part'),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),

        if (_mainQuestions.length < maxQuestions)
          ElevatedButton.icon(
            onPressed: () {
              setState(() {
                final defMarks = isMidterm ? '5.0' : (isFinal ? '10.0' : '5.0');
                _mainQuestions.add(_MainQuestion(
                  marks: defMarks,
                  questionType: _type == 'programming' ? 'coding' : 'text',
                ));
              });
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text('Add Question (${_mainQuestions.length + 1})'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2648C8),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.bgSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.marginRule),
            ),
            child: Text(
              'Maximum $maxQuestions main questions reached for ${_primaryCategory.toUpperCase()}. Optional sub-parts can still be added to any question.',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ),
      ],
    );
  }

  Future<void> _verifyDraftSolutionForQuestion(_MainQuestion mq) async {
    if (mq.refSolutionCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Enter a reference solution to verify.'),
        backgroundColor: AppColors.dangerRose,
      ));
      return;
    }
    if (mq.testCases.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Add at least one test case before verifying.'),
        backgroundColor: AppColors.dangerRose,
      ));
      return;
    }
    setState(() => mq.verifyingSolution = true);
    try {
      final res = await CourseRepository().verifyDraftCodingSolution({
        'language': mq.referenceLanguage,
        'source_code': mq.refSolutionCtrl.text,
        'execution_profile': mq.executionProfile,
        'time_limit_sec': double.tryParse(mq.timeLimitSecCtrl.text) ?? 5.0,
        'memory_limit_mb': 256,
        'compiler_flags': mq.compilerFlagsCtrl.text.trim(),
        'test_cases': mq.testCases.map((tc) => tc.toJson()).toList(),
      });
      if (mounted) {
        setState(() => mq.lastVerifyResult = res);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.dangerRose,
        ));
      }
    } finally {
      if (mounted) setState(() => mq.verifyingSolution = false);
    }
  }

  Widget _buildCodingQuestionEditorCard(
    _MainQuestion mq,
    int qi,
    bool isMidterm,
    bool isFinal,
  ) {
    final langList = mq.allowedLanguages.toList();
    if (!langList.contains(mq.defaultLanguage) && langList.isNotEmpty) {
      mq.defaultLanguage = langList.first;
    }
    if (!langList.contains(mq.referenceLanguage) && langList.isNotEmpty) {
      mq.referenceLanguage = langList.first;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 140,
              child: TextFormField(
                controller: mq.marksCtrl,
                readOnly: isMidterm || isFinal,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: (isMidterm || isFinal) ? 'Marks (Fixed)' : 'Marks *',
                  isDense: true,
                  filled: isMidterm || isFinal,
                  fillColor: (isMidterm || isFinal) ? AppColors.bgPage : null,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String>(
                value: mq.executionProfile,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(
                  labelText: 'Runtime Profile',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'standard',
                      child: Text('Standard (PF / OOP / DSA)',
                          overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(
                      value: 'data_science',
                      child: Text('Python ML (NumPy / Pandas)',
                          overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(
                      value: 'systems_os',
                      child: Text('Systems / OS (fork, pthread)',
                          overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => mq.executionProfile = val);
                },
              ),
            ),
            SizedBox(
              width: 110,
              child: TextFormField(
                controller: mq.timeLimitSecCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Timeout (s)',
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
            SizedBox(
              width: 170,
              child: TextFormField(
                controller: mq.compilerFlagsCtrl,
                decoration: InputDecoration(
                  labelText: 'Flags (e.g. -lpthread)',
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Allowed Languages:',
            style: GoogleFonts.ibmPlexSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: kLanguageLabels.entries.map((e) {
            final selected = mq.allowedLanguages.contains(e.key);
            return FilterChip(
              label: Text(e.value),
              selected: selected,
              onSelected: (val) {
                setState(() {
                  if (val) {
                    mq.allowedLanguages.add(e.key);
                  } else if (mq.allowedLanguages.length > 1) {
                    mq.allowedLanguages.remove(e.key);
                  }
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Grading Split:',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.t.ink2)),
            ChoiceChip(
              label: const Text('100% Auto Test Cases'),
              selected: mq.rubricWeightPct == 0,
              onSelected: (val) {
                if (val) setState(() => mq.rubricWeightPct = 0);
              },
            ),
            ChoiceChip(
              label: Text(
                  'Hybrid (${100 - mq.rubricWeightPct}% Tests + ${mq.rubricWeightPct}% AI Rubric)'),
              selected: mq.rubricWeightPct > 0,
              onSelected: (val) {
                if (val && mq.rubricWeightPct == 0) {
                  setState(() => mq.rubricWeightPct = 30);
                }
              },
            ),
          ],
        ),
        if (mq.rubricWeightPct > 0) ...[
          Slider(
            value: mq.rubricWeightPct.toDouble(),
            min: 10,
            max: 50,
            divisions: 4,
            label: '${mq.rubricWeightPct}% AI Rubric',
            onChanged: (v) => setState(() => mq.rubricWeightPct = v.round()),
          ),
        ],
        const SizedBox(height: 12),
        // Starter Code Editor for Default Language
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
                'Starter Code (${kLanguageLabels[mq.defaultLanguage] ?? mq.defaultLanguage}):',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.t.ink2)),
            DropdownButton<String>(
              value: mq.defaultLanguage,
              isDense: true,
              items: mq.allowedLanguages
                  .map((l) => DropdownMenuItem(
                      value: l, child: Text(kLanguageLabels[l] ?? l)))
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => mq.defaultLanguage = val);
              },
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: mq.starterFor(mq.defaultLanguage),
          maxLines: 5,
          style: GoogleFonts.ibmPlexMono(fontSize: 12),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true,
            fillColor: context.t.canvas,
          ),
        ),
        const SizedBox(height: 16),
        // Test Cases Builder
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Test Cases (${mq.testCases.length})',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: context.t.ink)),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  mq.testCases.add(_CodingTestCase(
                    name: 'Test Case ${mq.testCases.length + 1}',
                    isHidden: mq.testCases.isNotEmpty,
                  ));
                });
              },
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Add Test Case'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...mq.testCases.asMap().entries.map((tcEntry) {
          final ti = tcEntry.key;
          final tc = tcEntry.value;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.t.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.t.border),
            ),
            child: LayoutBuilder(
              builder: (context, tcConstraints) {
                final isCompactTc = tcConstraints.maxWidth < 540;
                final nameField = TextFormField(
                  controller: tc.nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Case Name', isDense: true),
                );
                final weightField = TextFormField(
                  controller: tc.weightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration:
                      const InputDecoration(labelText: 'Weight', isDense: true),
                );
                final hiddenToggle = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: tc.isHidden,
                      onChanged: (v) => setState(() => tc.isHidden = v),
                    ),
                    Icon(
                      tc.isHidden
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 16,
                      color: tc.isHidden ? context.t.warnInk : context.t.ink3,
                    ),
                    const SizedBox(width: 4),
                    Text(tc.isHidden ? 'Hidden' : 'Sample',
                        style: const TextStyle(fontSize: 11.5)),
                  ],
                );
                final deleteBtn = mq.testCases.length > 1
                    ? IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 18, color: context.t.critInk),
                        onPressed: () {
                          setState(() {
                            tc.dispose();
                            mq.testCases.removeAt(ti);
                          });
                        },
                      )
                    : const SizedBox.shrink();
                final stdinField = TextFormField(
                  controller: tc.stdinCtrl,
                  maxLines: 2,
                  style: GoogleFonts.ibmPlexMono(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Input (stdin)',
                    isDense: true,
                  ),
                );
                final expectedField = TextFormField(
                  controller: tc.expectedCtrl,
                  maxLines: 2,
                  style: GoogleFonts.ibmPlexMono(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Expected Output (stdout) *',
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                );

                return Column(
                  children: [
                    if (isCompactTc) ...[
                      Row(
                        children: [
                          Expanded(child: nameField),
                          if (mq.testCases.length > 1) deleteBtn,
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: weightField),
                          const SizedBox(width: 8),
                          hiddenToggle,
                        ],
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(flex: 3, child: nameField),
                          const SizedBox(width: 8),
                          Expanded(child: weightField),
                          const SizedBox(width: 8),
                          hiddenToggle,
                          if (mq.testCases.length > 1) deleteBtn,
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (isCompactTc) ...[
                      stdinField,
                      const SizedBox(height: 8),
                      expectedField,
                    ] else
                      Row(
                        children: [
                          Expanded(child: stdinField),
                          const SizedBox(width: 10),
                          Expanded(child: expectedField),
                        ],
                      ),
                  ],
                );
              },
            ),
          );
        }),
        const SizedBox(height: 12),
        // Reference Solution + Verify Button
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Reference Solution (Hidden from Students):',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: context.t.ink2)),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DropdownButton<String>(
                  value: mq.referenceLanguage,
                  isDense: true,
                  items: mq.allowedLanguages
                      .map((l) => DropdownMenuItem(
                          value: l, child: Text(kLanguageLabels[l] ?? l)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => mq.referenceLanguage = val);
                  },
                ),
                ElevatedButton.icon(
                  onPressed: mq.verifyingSolution
                      ? null
                      : () => _verifyDraftSolutionForQuestion(mq),
                  icon: mq.verifyingSolution
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_outlined, size: 16),
                  label: const Text('Verify Solution'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF238636),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: mq.refSolutionCtrl,
          maxLines: 5,
          style: GoogleFonts.ibmPlexMono(fontSize: 12),
          decoration: InputDecoration(
            hintText: 'Paste working reference code to verify test cases...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            filled: true,
            fillColor: const Color(0xFF2648C8).withValues(alpha: 0.03),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (mq.lastVerifyResult != null) ...[
          const SizedBox(height: 8),
          Builder(builder: (_) {
            final r = mq.lastVerifyResult!;
            final passed = r['passed_count'] ?? 0;
            final total = r['total_count'] ?? 0;
            final ok = passed == total && total > 0;
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ok ? AppColors.statusPassBg : AppColors.statusCriticalBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                ok
                    ? '✓ Verified: $passed / $total test cases passed (${r['weighted_score_pct']}%)'
                    : '⚠ Verification: $passed / $total passed (${r['status']}). ${r['compile_error'] ?? ''}',
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: ok ? AppColors.statusPassInk : AppColors.statusCriticalInk,
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildMcqQuestionsStep() {
    const optionLabels = ['A', 'B', 'C', 'D'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('3. MCQ Questions',
            style: GoogleFonts.ibmPlexSans(
                fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          'Add multiple-choice questions with 4 options and select the correct answer key.',
          style: GoogleFonts.ibmPlexSans(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 24),
        if (_mcqQuestions.isEmpty)
          Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: AppColors.bgSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Center(
              child: Column(
                children: [
                  const Icon(Icons.quiz_outlined,
                      size: 44, color: AppColors.textMuted),
                  const SizedBox(height: 12),
                  Text('No MCQ questions yet.',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 16,
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Click "Add MCQ" below to create questions.',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13, color: AppColors.textMuted)),
                ],
              ),
            ),
          ),
        ...List.generate(_mcqQuestions.length, (qi) {
          final q = _mcqQuestions[qi];
          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.bgSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primaryIndigo.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('MCQ ${qi + 1}',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryIndigo)),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: AppColors.dangerRose, size: 20),
                      onPressed: () => setState(() {
                        _mcqQuestions[qi].dispose();
                        _mcqQuestions.removeAt(qi);
                      }),
                      tooltip: 'Remove Question',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: q.questionCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Question Statement *',
                      hintText:
                          'e.g. What is the time complexity of quicksort in average case?'),
                  maxLines: 2,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 14),
                Text('Options — select the radio for the correct option:',
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                ...List.generate(
                    4,
                    (oi) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Radio<int>(
                                value: oi,
                                groupValue: q.correctIndex,
                                onChanged: (val) =>
                                    setState(() => q.correctIndex = val!),
                                activeColor: AppColors.successGreen,
                              ),
                              Container(
                                width: 28,
                                height: 28,
                                margin: const EdgeInsets.only(right: 8),
                                decoration: BoxDecoration(
                                  color: q.correctIndex == oi
                                      ? AppColors.successGreen.withOpacity(0.1)
                                      : AppColors.bgPage,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: q.correctIndex == oi
                                        ? AppColors.successGreen
                                        : AppColors.border,
                                  ),
                                ),
                                child: Center(
                                  child: Text(optionLabels[oi],
                                      style: GoogleFonts.ibmPlexSans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: q.correctIndex == oi
                                              ? AppColors.successGreen
                                              : AppColors.textSecondary)),
                                ),
                              ),
                              Expanded(
                                child: TextFormField(
                                  controller: q.optionCtrls[oi],
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Option ${optionLabels[oi]} *',
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                        )),
              ],
            ),
          );
        }),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: () => setState(() => _mcqQuestions.add(_McqQuestion())),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add MCQ Question'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryIndigo,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );
  }

  Widget _countingChooser({required bool quizMarksFull}) {
    final t = context.t;
    const options = [
      ('normal', 'Normal', 'Uses marks from the quiz share.'),
      ('extra', 'Extra', "Replaces a student's weaker quiz, only if it helps them."),
      ('practice', 'Practice', 'For revision. Never changes the grade.'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('How does this quiz count?',
            style: GoogleFonts.ibmPlexSans(
                fontSize: 13.5, fontWeight: FontWeight.w600, color: t.ink)),
        if (quizMarksFull)
          Text(
              'All quiz marks are already used, so choose Extra or Practice.',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 12.5, height: 1.5, color: t.warnInk)),
        for (final (value, title, hint) in options)
          RadioListTile<String>(
            value: value,
            groupValue: _counting,
            onChanged: (v) => setState(() => _counting = v!),
            dense: true,
            contentPadding: EdgeInsets.zero,
            activeColor: t.accent,
            title: Text(title,
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 14, fontWeight: FontWeight.w600, color: t.ink)),
            subtitle: Text(hint,
                style:
                    GoogleFonts.ibmPlexSans(fontSize: 12.5, color: t.ink2)),
          ),
      ],
    );
  }

  Widget _buildStep2Details({
    double usedInternalWeight = 0.0,
    double remainingInternalWeight = 30.0,
  }) {
    final extensions = _type == 'file'
        ? '.pdf, .docx, .zip, .png, .jpg'
        : '.pdf, .docx, .txt';

    final isFixedMarks = _primaryCategory == 'midterm' || _primaryCategory == 'final';

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('2. Specifications & Exam Policy',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 22, fontWeight: FontWeight.w700)),
          Text(
              'Configure metadata, marks, course weightage budget, exam policy, and CLOs.',
              style: GoogleFonts.ibmPlexSans(fontSize: 13, color: AppColors.textMuted)),
          const SizedBox(height: 24),
          ProfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_primaryCategory == 'internal') ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2648C8).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF2648C8).withOpacity(0.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.pie_chart_outline_rounded,
                            size: 18, color: Color(0xFF2648C8)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${_internalSubCategory == 'quiz' ? 'Quizzes' : 'Assignments and projects'}: ${usedInternalWeight.toStringAsFixed(0)} of ${(usedInternalWeight + remainingInternalWeight).toStringAsFixed(0)} marks used  •  ${remainingInternalWeight.toStringAsFixed(0)} left',
                            style: GoogleFonts.ibmPlexSans(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: remainingInternalWeight <= 0
                                  ? AppColors.dangerRose
                                  : const Color(0xFF2648C8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_isQuiz) ...[
                  _countingChooser(quizMarksFull: remainingInternalWeight <= 0),
                  const SizedBox(height: 18),
                ],
                TextFormField(
                  controller: _titleCtrl,
                  validator: Validators.required,
                  decoration: const InputDecoration(
                      labelText: 'Assessment Title *',
                      hintText: 'e.g. Midterm Examination - Spring 2027'),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Assessment Guidelines & Student Instructions',
                    hintText:
                        'Enter assessment instructions, allowed materials, or syllabus guidelines...',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 18),

                // Category & Marks & Weightage row
                LayoutBuilder(
                  builder: (context, constraints) {
                    final classificationBox = Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: context.t.canvas,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: context.t.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Classification',
                              style: GoogleFonts.ibmPlexSans(
                                  fontSize: 11, color: context.t.ink2)),
                          const SizedBox(height: 2),
                          Text(
                            _primaryCategory == 'midterm'
                                ? 'MIDTERM (20 Marks)'
                                : (_primaryCategory == 'final'
                                    ? 'FINAL EXAM (50 Marks)'
                                    : 'INTERNAL (${_internalSubCategory.toUpperCase()})'),
                            style: GoogleFonts.ibmPlexMono(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: context.t.accentInk,
                            ),
                          ),
                        ],
                      ),
                    );
                    final marksField = TextFormField(
                      controller: _marksCtrl,
                      readOnly: isFixedMarks,
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Total marks is required.';
                        }
                        final n = double.tryParse(val.trim());
                        if (n == null || n <= 0) {
                          return 'Must be a positive number.';
                        }
                        return null;
                      },
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d*')),
                      ],
                      decoration: InputDecoration(
                        labelText: isFixedMarks
                            ? 'Total Marks (Fixed)'
                            : 'Total Marks *',
                        filled: isFixedMarks,
                        fillColor: isFixedMarks
                            ? context.t.canvas
                            : context.t.surface,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    );
                    final weightField = TextFormField(
                      controller: _weightageCtrl,
                      readOnly: isFixedMarks,
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Weightage is required.';
                        }
                        final n = double.tryParse(val.trim());
                        if (n == null || n <= 0) {
                          return 'Must be a positive number.';
                        }
                        if (_primaryCategory == 'internal' && n > 30) {
                          return 'Internal cap: 30%';
                        }
                        return null;
                      },
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d*')),
                      ],
                      decoration: InputDecoration(
                        labelText: isFixedMarks
                            ? 'Weightage % (Fixed)'
                            : 'Weightage (Max 30) *',
                        helperText: _primaryCategory == 'internal'
                            ? 'Internal cap: 30%'
                            : null,
                        filled: isFixedMarks,
                        fillColor: isFixedMarks
                            ? context.t.canvas
                            : context.t.surface,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    );

                    if (constraints.maxWidth < 560) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          classificationBox,
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: marksField),
                              if (_hasOwnMarks) ...[
                                const SizedBox(width: 12),
                                Expanded(child: weightField),
                              ],
                            ],
                          ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: classificationBox),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: marksField),
                        if (_hasOwnMarks) ...[
                          const SizedBox(width: 12),
                          Expanded(flex: 2, child: weightField),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),

                LayoutBuilder(
                  builder: (context, constraints) {
                    final duePicker = InkWell(
                      onTap: () async {
                        final now = DateTime.now();
                        final today = DateUtils.dateOnly(now);
                        final rawInitial =
                            _deadline ?? today.add(const Duration(days: 7));
                        final safeInitial = rawInitial.isBefore(today)
                            ? today
                            : DateUtils.dateOnly(rawInitial);
                        final pickedDate = await showDatePicker(
                          context: context,
                          initialDate: safeInitial,
                          firstDate: today,
                          lastDate: DateUtils.dateOnly(
                              now.add(const Duration(days: 365))),
                        );
                        if (pickedDate != null && mounted) {
                          final pickedTime = await showTimePicker(
                            context: context,
                            initialTime: _deadline != null
                                ? TimeOfDay(
                                    hour: _deadline!.hour,
                                    minute: _deadline!.minute)
                                : const TimeOfDay(hour: 23, minute: 59),
                          );
                          if (pickedTime != null && mounted) {
                            setState(() {
                              _deadline = DateTime(
                                pickedDate.year,
                                pickedDate.month,
                                pickedDate.day,
                                pickedTime.hour,
                                pickedTime.minute,
                              );
                            });
                          }
                        }
                      },
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Due Date & Time (Optional)',
                          suffixIcon: _deadline != null
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded,
                                      size: 18),
                                  onPressed: () =>
                                      setState(() => _deadline = null),
                                )
                              : const Icon(Icons.calendar_today_rounded,
                                  size: 18),
                        ),
                        child: Text(
                          _deadline == null
                              ? 'No deadline (untimed / open)'
                              : '${_deadline!.year}-${_deadline!.month.toString().padLeft(2, '0')}-${_deadline!.day.toString().padLeft(2, '0')} ${_deadline!.hour.toString().padLeft(2, '0')}:${_deadline!.minute.toString().padLeft(2, '0')}',
                          style: GoogleFonts.ibmPlexSans(
                            color: _deadline == null
                                ? context.t.ink3
                                : context.t.ink,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    );

                    final timeLimitField = TextFormField(
                      controller: _timeLimitCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Time Limit (Mins)',
                        hintText: 'e.g. 60 (optional)',
                      ),
                    );

                    if (constraints.maxWidth < 540) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          duePicker,
                          const SizedBox(height: 14),
                          timeLimitField,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(flex: 2, child: duePicker),
                        const SizedBox(width: 16),
                        Expanded(flex: 1, child: timeLimitField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),
                Text('Exam & Result Visibility Policy',
                    style: GoogleFonts.ibmPlexSans(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.textPrimary)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: _maxAttempts,
                        decoration: const InputDecoration(
                          labelText: 'Max Attempts',
                          isDense: true,
                        ),
                        items: [1, 2, 3, 4, 5]
                            .map((n) => DropdownMenuItem(
                                  value: n,
                                  child: Text('$n ${n == 1 ? 'Attempt' : 'Attempts'}'),
                                ))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _maxAttempts = val);
                        },
                      ),
                    ),
                  ],
                ),
                if (_type == 'mcq' || _timeLimitCtrl.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Randomize Question Order'),
                    subtitle: const Text(
                        'Shuffles question sequence per student attempt.'),
                    value: _randomizeQuestions,
                    onChanged: (val) => setState(() => _randomizeQuestions = val),
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppColors.primaryIndigo,
                  ),
                ],
                SwitchListTile(
                  title: const Text('Release Results Immediately'),
                  subtitle: const Text(
                      'When off, scores & feedback stay hidden until you release them.'),
                  value: _showResultsAfter,
                  onChanged: (val) => setState(() => _showResultsAfter = val),
                  contentPadding: EdgeInsets.zero,
                  activeColor: AppColors.primaryIndigo,
                ),
                const SizedBox(height: 12),
                Text('Late Submission Policy',
                    style: GoogleFonts.ibmPlexSans(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.textPrimary)),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Allow Late Submissions'),
                  subtitle: const Text(
                      'Students can submit after the deadline with a penalty.'),
                  value: _allowLate,
                  onChanged: (val) => setState(() => _allowLate = val),
                  contentPadding: EdgeInsets.zero,
                  activeColor: AppColors.primaryIndigo,
                ),
                if (_allowLate) ...[
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final penaltyField = TextFormField(
                        initialValue: _latePenalty.toString(),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d*')),
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Late Penalty (%) per day',
                            hintText: '10.0'),
                        onChanged: (val) => setState(() {
                          _latePenaltyText = val;
                          _latePenalty = double.tryParse(val) ?? _latePenalty;
                        }),
                      );
                      final capField = TextFormField(
                        initialValue: _maxPenaltyCap.toString(),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d*')),
                        ],
                        decoration: const InputDecoration(
                            labelText: 'Max Penalty Cap (%)',
                            hintText: '50.0'),
                        onChanged: (val) => setState(() {
                          _maxPenaltyCapText = val;
                          _maxPenaltyCap =
                              double.tryParse(val) ?? _maxPenaltyCap;
                        }),
                      );
                      if (constraints.maxWidth < 480) {
                        return Column(
                          children: [
                            penaltyField,
                            const SizedBox(height: 12),
                            capField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: penaltyField),
                          const SizedBox(width: 16),
                          Expanded(child: capField),
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                                'Linked Course Learning Outcomes (CLOs)*',
                                style: GoogleFonts.ibmPlexSans(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                    color: context.t.ink)),
                          ),
                          const SizedBox(width: 6),
                          Tooltip(
                            message:
                                'Course Learning Outcomes (CLOs) are the skills students should demonstrate in this course, used for HEC accreditation tracking.',
                            child: Icon(Icons.help_outline_rounded,
                                size: 16, color: context.t.ink2),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label:
                          const Text('Add CLO', style: TextStyle(fontSize: 12)),
                      onPressed: () => _showCreateCloDialog(),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ref.watch(courseClosProvider(widget.courseId)).when(
                      loading: () => const LinearProgressIndicator(),
                      error: (e, _) => Text('Could not load learning outcomes (CLOs). ${ErrorParser.parse(e)}',
                          style: const TextStyle(
                              color: AppColors.dangerRose, fontSize: 12)),
                      data: (clos) {
                        if (clos.isEmpty) {
                          return Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              Text('No CLOs defined for this course yet.',
                                  style: GoogleFonts.ibmPlexSans(
                                      color: AppColors.textMuted,
                                      fontSize: 13)),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('Add Default CLO-1'),
                                onPressed: _creatingDefaultClo
                                    ? null
                                    : () async {
                                        setState(
                                            () => _creatingDefaultClo = true);
                                        try {
                                          final created =
                                              await CourseRepository()
                                                  .createClo(
                                                      widget.courseId,
                                                      'CLO-1',
                                                      'Basic outcome objectives');
                                          if (mounted) {
                                            setState(() {
                                              _selectedCloIds
                                                  .add(created['id'] as int);
                                              _didAutoSelectInitialClo = true;
                                            });
                                            ref.invalidate(courseClosProvider(
                                                widget.courseId));
                                          }
                                        } catch (e) {
                                          if (mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(SnackBar(
                                              content:
                                                  Text(ErrorParser.parse(e)),
                                              backgroundColor:
                                                  AppColors.dangerRose,
                                            ));
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() =>
                                                _creatingDefaultClo = false);
                                          }
                                        }
                                      },
                              )
                            ],
                          );
                        }
                        if (!_didAutoSelectInitialClo &&
                            _selectedCloIds.isEmpty &&
                            clos.isNotEmpty) {
                          _didAutoSelectInitialClo = true;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && _selectedCloIds.isEmpty) {
                              setState(() {
                                _selectedCloIds.add(clos.first['id'] as int);
                              });
                            }
                          });
                        }
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: clos.map<Widget>((clo) {
                            final id = clo['id'] as int;
                            final isSelected = _selectedCloIds.contains(id);
                            return FilterChip(
                              selected: isSelected,
                              label:
                                  Text('${clo['code']}: ${clo['description']}'),
                              selectedColor:
                                  AppColors.primaryIndigo.withOpacity(0.18),
                              checkmarkColor: AppColors.primaryIndigo,
                              onSelected: (val) {
                                setState(() {
                                  if (val) {
                                    _selectedCloIds.add(id);
                                  } else {
                                    _selectedCloIds.remove(id);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        );
                      },
                    ),
                const SizedBox(height: 20),
                Text('Reference Materials / Starter Package',
                    style: GoogleFonts.ibmPlexSans(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.textPrimary)),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  decoration: BoxDecoration(
                    color: AppColors.bgPage,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.primaryIndigo.withOpacity(0.3),
                        style: BorderStyle.solid),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.cloud_upload_outlined,
                          size: 36, color: AppColors.primaryIndigo),
                      const SizedBox(height: 10),
                      Text('Drag & drop prompt attachment, or browse files',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                          'Max file size: 25 MB • Allowed formats: $extensions',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 12, color: AppColors.textMuted)),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final allowedExtList = _type == 'file'
                              ? ['pdf', 'docx', 'doc', 'zip', 'png', 'jpg', 'jpeg', 'txt']
                              : ['pdf', 'docx', 'doc', 'txt'];
                          final result = await FilePicker.platform.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: allowedExtList,
                            withData: true,
                          );
                          if (result != null && result.files.isNotEmpty) {
                            final file = result.files.single;
                            final ext = file.name.contains('.')
                                ? file.name.split('.').last.toLowerCase()
                                : '';
                            if (!allowedExtList.contains(ext)) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(
                                            'Invalid file format: .$ext is not permitted.'),
                                        backgroundColor: AppColors.dangerRose));
                              }
                              return;
                            }
                            if (file.size > 25 * 1024 * 1024) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'File exceeds maximum allowed size of 25 MB.'),
                                        backgroundColor: AppColors.dangerRose));
                              }
                              return;
                            }
                            setState(() {
                              _selectedFileName = file.name;
                              _selectedFileBytes = file.bytes;
                              _attachmentUploaded = false;
                              final kb = (file.size / 1024).round();
                              _selectedFileSizeStr = kb > 1024
                                  ? '${(kb / 1024).toStringAsFixed(1)} MB'
                                  : '$kb KB';
                            });
                          }
                        },
                        icon: const Icon(Icons.attach_file_rounded, size: 16),
                        label: const Text('Browse Files'),
                      ),
                      if (_selectedFileName != null) ...[
                        const SizedBox(height: 12),
                        Chip(
                          avatar: const Icon(Icons.insert_drive_file_rounded,
                              size: 16),
                          label: Text(
                              '$_selectedFileName ($_selectedFileSizeStr)'),
                          deleteIcon: const Icon(Icons.close_rounded, size: 16),
                          onDeleted: () => setState(() {
                            _selectedFileName = null;
                            _selectedFileSizeStr = null;
                            _selectedFileBytes = null;
                            _attachmentUploaded = false;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Rubric() {
    final total = _criteria.fold<double>(0, (sum, item) => sum + item.weight);
    final isValid = (total - 100).abs() <= 0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('4. Rubric Builder',
            style:
                GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700)),
        Text(
            'HEC policy requires at least 3 criteria, with weights summing to 100%.',
            style: GoogleFonts.ibmPlexSans(fontSize: 13, color: AppColors.textMuted)),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isValid
                ? AppColors.successGreen.withOpacity(0.08)
                : AppColors.dangerRose.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: isValid
                    ? AppColors.successGreen.withOpacity(0.3)
                    : AppColors.dangerRose.withOpacity(0.3)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                      isValid
                          ? Icons.check_circle_rounded
                          : Icons.warning_amber_rounded,
                      color: isValid ? context.t.passInk : context.t.critInk,
                      size: 20),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Rubric Total Weight: ${total.toInt()}%',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isValid ? context.t.passInk : context.t.critInk),
                    ),
                  ),
                ],
              ),
              Text('Min 3 Criteria (${_criteria.length} added)',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: context.t.ink2)),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _criteria.length,
          itemBuilder: (context, index) {
            final c = _criteria[index];
            return Container(
              key: ValueKey(c),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.t.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.t.border),
              ),
              child: Column(
                children: [
                  LayoutBuilder(
                    builder: (context, critConstraints) {
                      final nameField = TextFormField(
                        controller: c.nameCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                            labelText: 'Criterion ${index + 1} Name',
                            isDense: true),
                      );
                      final weightField = TextFormField(
                        initialValue: c.weight.toInt().toString(),
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Weight (%)', isDense: true),
                        onChanged: (val) {
                          final w = double.tryParse(val) ?? 0;
                          setState(() => c.weight = w);
                        },
                      );
                      final deleteBtn = _criteria.length > 3
                          ? IconButton(
                              icon: Icon(Icons.delete_outline_rounded,
                                  color: context.t.critInk, size: 20),
                              onPressed: () => setState(() {
                                _criteria[index].dispose();
                                _criteria.removeAt(index);
                              }),
                            )
                          : const SizedBox.shrink();

                      if (critConstraints.maxWidth < 460) {
                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: nameField),
                                if (_criteria.length > 3) deleteBtn,
                              ],
                            ),
                            const SizedBox(height: 10),
                            weightField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(flex: 3, child: nameField),
                          const SizedBox(width: 16),
                          Expanded(flex: 1, child: weightField),
                          if (_criteria.length > 3) deleteBtn,
                        ],
                      );
                    },
                  ),
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(top: 8),
                        title: Text(
                          'Edit Performance Levels (4)',
                          style: GoogleFonts.ibmPlexSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF2648C8),
                          ),
                        ),
                        children: c.levels
                            .map(
                              (lvl) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: TextFormField(
                                  controller: lvl.descCtrl,
                                  decoration: InputDecoration(
                                    labelText:
                                        '${lvl.levelName[0].toUpperCase()}${lvl.levelName.substring(1)} Level Description',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => setState(() =>
              _criteria.add(_RubricRow(name: 'New Criterion', weight: 0))),
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text('Add Rubric Criterion'),
        ),
      ],
    );
  }

  Widget _buildStep4TA() {
    final enrollmentsAsync = ref.watch(courseEnrollmentsProvider(widget.courseId));
    final taList = (enrollmentsAsync.valueOrNull ?? <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .where((e) => (e['role']?.toString().toLowerCase() ?? '') == 'ta')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('5. TA Grading Delegation',
            style:
                GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700)),
        Text(
            'Optionally assign enrolled Teaching Assistants to grade submissions for this assessment.',
            style: GoogleFonts.ibmPlexSans(fontSize: 13, color: AppColors.textMuted)),
        const SizedBox(height: 16),
        ProfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: const Color(0xFF2648C8).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.supervisor_account_rounded,
                        color: Color(0xFF2648C8), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      taList.isEmpty
                          ? 'No TAs Enrolled Yet'
                          : 'Select TAs (${_selectedTaIds.length} selected)',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (taList.isEmpty)
                Text(
                  'No TAs are enrolled in this course yet. Enroll a TA from the Students Roster, or delegate TAs later from the Assessment Detail page.',
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 13,
                    color: AppColors.textMuted,
                    height: 1.4,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: taList.map((ta) {
                    final uid = (ta['user_id'] as num?)?.toInt();
                    if (uid == null) return const SizedBox.shrink();
                    final label = (ta['user_name'] as String?)?.isNotEmpty == true
                        ? '${ta['user_name']} (${ta['user_email'] ?? ''})'
                        : (ta['user_email']?.toString() ?? 'TA #$uid');
                    final selected = _selectedTaIds.contains(uid);
                    return FilterChip(
                      selected: selected,
                      label: Text(label),
                      selectedColor: const Color(0xFF2648C8).withOpacity(0.14),
                      checkmarkColor: const Color(0xFF2648C8),
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _selectedTaIds.add(uid);
                          } else {
                            _selectedTaIds.remove(uid);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Question Models ─────────────────────────────────
class _QuestionPart {
  final TextEditingController questionCtrl;
  final TextEditingController marksCtrl;
  final TextEditingController refAnswerCtrl;

  _QuestionPart({String marks = '2.5'})
      : questionCtrl = TextEditingController(),
        marksCtrl = TextEditingController(text: marks),
        refAnswerCtrl = TextEditingController();

  void dispose() {
    questionCtrl.dispose();
    marksCtrl.dispose();
    refAnswerCtrl.dispose();
  }

  Map<String, dynamic> toJson(String label) => {
        'part': label,
        'part_label': label,
        'question': questionCtrl.text.trim(),
        'marks': double.tryParse(marksCtrl.text.trim()) ?? 0.0,
        'reference_answer': refAnswerCtrl.text.trim(),
      };
}

class _CodingTestCase {
  final TextEditingController nameCtrl;
  final TextEditingController stdinCtrl;
  final TextEditingController expectedCtrl;
  final TextEditingController weightCtrl;
  bool isHidden;

  _CodingTestCase({
    String name = 'Sample Case 1',
    String stdin = '',
    String expected = '',
    String weight = '1.0',
    this.isHidden = false,
  })  : nameCtrl = TextEditingController(text: name),
        stdinCtrl = TextEditingController(text: stdin),
        expectedCtrl = TextEditingController(text: expected),
        weightCtrl = TextEditingController(text: weight);

  void dispose() {
    nameCtrl.dispose();
    stdinCtrl.dispose();
    expectedCtrl.dispose();
    weightCtrl.dispose();
  }

  Map<String, dynamic> toJson() => {
        'name': nameCtrl.text.trim().isEmpty ? 'Test Case' : nameCtrl.text.trim(),
        'stdin': stdinCtrl.text,
        'expected_output': expectedCtrl.text,
        'weight': double.tryParse(weightCtrl.text.trim()) ?? 1.0,
        'is_hidden': isHidden,
      };
}

class _MainQuestion {
  final TextEditingController questionCtrl;
  final TextEditingController marksCtrl;
  final TextEditingController refAnswerCtrl;
  final List<_QuestionPart> parts;

  String questionType; // 'text' | 'coding'
  final Set<String> allowedLanguages;
  String defaultLanguage;
  String executionProfile;
  int rubricWeightPct;
  final TextEditingController timeLimitSecCtrl;
  final TextEditingController compilerFlagsCtrl;
  final Map<String, TextEditingController> starterCtrls;
  final List<_CodingTestCase> testCases;
  String referenceLanguage;
  final TextEditingController refSolutionCtrl;
  Map<String, dynamic>? lastVerifyResult;
  bool verifyingSolution;

  _MainQuestion({String marks = '5.0', this.questionType = 'text'})
      : questionCtrl = TextEditingController(),
        marksCtrl = TextEditingController(text: marks),
        refAnswerCtrl = TextEditingController(),
        parts = [],
        allowedLanguages = {'python', 'c', 'cpp', 'java'},
        defaultLanguage = 'python',
        executionProfile = 'standard',
        rubricWeightPct = 0,
        timeLimitSecCtrl = TextEditingController(text: '5'),
        compilerFlagsCtrl = TextEditingController(),
        starterCtrls = {},
        testCases = [_CodingTestCase(name: 'Sample Test 1', isHidden: false)],
        referenceLanguage = 'python',
        refSolutionCtrl = TextEditingController(),
        verifyingSolution = false;

  TextEditingController starterFor(String lang) {
    return starterCtrls.putIfAbsent(
      lang,
      () => TextEditingController(text: kDefaultCodeStarters[lang] ?? ''),
    );
  }

  void dispose() {
    questionCtrl.dispose();
    marksCtrl.dispose();
    refAnswerCtrl.dispose();
    timeLimitSecCtrl.dispose();
    compilerFlagsCtrl.dispose();
    refSolutionCtrl.dispose();
    for (final c in starterCtrls.values) {
      c.dispose();
    }
    for (final tc in testCases) {
      tc.dispose();
    }
    for (final p in parts) {
      p.dispose();
    }
  }

  double get totalMarks {
    if (questionType != 'coding' && parts.isNotEmpty) {
      return parts.fold<double>(
          0.0,
          (sum, p) =>
              sum + (double.tryParse(p.marksCtrl.text.trim()) ?? 0.0));
    }
    return double.tryParse(marksCtrl.text.trim()) ?? 0.0;
  }

  Map<String, dynamic> toJson(int index) {
    if (questionType == 'coding') {
      final starters = <String, String>{};
      for (final lang in allowedLanguages) {
        starters[lang] = starterCtrls[lang]?.text ?? kDefaultCodeStarters[lang] ?? '';
      }
      return {
        'type': 'coding',
        'question': questionCtrl.text.trim(),
        'marks': totalMarks,
        'allowed_languages': allowedLanguages.toList(),
        'default_language': defaultLanguage,
        'execution_profile': executionProfile,
        'time_limit_sec': double.tryParse(timeLimitSecCtrl.text.trim()) ?? 5.0,
        'memory_limit_mb': 256,
        'compiler_flags': compilerFlagsCtrl.text.trim(),
        'starter_code': starters,
        'grading_config': {
          'test_case_weight_pct': 100 - rubricWeightPct,
          'rubric_weight_pct': rubricWeightPct,
        },
        'test_cases': testCases.map((tc) => tc.toJson()).toList(),
        'reference_solution': {
          'language': referenceLanguage,
          'code': refSolutionCtrl.text,
        },
      };
    }
    if (parts.isNotEmpty) {
      return {
        'type': 'text',
        'question': questionCtrl.text.trim(),
        'marks': totalMarks,
        'parts': parts
            .asMap()
            .entries
            .map((e) => e.value.toJson(partLabelForIndex(e.key)))
            .toList(),
      };
    }
    return {
      'type': 'text',
      'question': questionCtrl.text.trim(),
      'marks': totalMarks,
      'reference_answer': refAnswerCtrl.text.trim(),
    };
  }
}

class _McqQuestion {
  final TextEditingController questionCtrl;
  final List<TextEditingController> optionCtrls;
  int correctIndex;

  _McqQuestion()
      : questionCtrl = TextEditingController(),
        optionCtrls = List.generate(4, (_) => TextEditingController()),
        correctIndex = -1; // nothing chosen until the professor picks one

  void dispose() {
    questionCtrl.dispose();
    for (final c in optionCtrls) {
      c.dispose();
    }
  }

  /// Blank options are dropped here, so students and the key count the same list.
  Map<String, dynamic> toJson() {
    final filled =
        optionCtrls.where((c) => c.text.trim().isNotEmpty).toList();
    return {
      'question': questionCtrl.text.trim(),
      'options': filled.map((c) => c.text.trim()).toList(),
      'correct':
          correctIndex < 0 ? -1 : filled.indexOf(optionCtrls[correctIndex]),
    };
  }
}

class _RubricLevel {
  final String levelName;
  final TextEditingController descCtrl;
  _RubricLevel({required this.levelName, String defaultDesc = ''})
      : descCtrl = TextEditingController(text: defaultDesc);
  void dispose() => descCtrl.dispose();
}

class _RubricRow {
  final TextEditingController nameCtrl;
  double weight;
  final List<_RubricLevel> levels;
  _RubricRow({required String name, required this.weight})
      : nameCtrl = TextEditingController(text: name),
        levels = List.generate(4, (i) {
          final levelNames = [
            'excellent',
            'satisfactory',
            'developing',
            'insufficient'
          ];
          final defaults = [
            'Exceptional quality with deep mastery',
            'Good quality showing solid understanding',
            'Basic quality with room for improvement',
            'Below expected standard, needs significant revision',
          ];
          return _RubricLevel(
              levelName: levelNames[i], defaultDesc: defaults[i]);
        });
  void dispose() {
    nameCtrl.dispose();
    for (var l in levels) {
      l.dispose();
    }
  }
}

