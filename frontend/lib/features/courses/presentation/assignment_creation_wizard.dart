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
  int _maxAttempts = 1;
  bool _randomizeQuestions = false;
  bool _showResultsAfter = true;
  String? _selectedFileName;
  String? _selectedFileSizeStr;
  List<int>? _selectedFileBytes;
  bool _attachmentUploaded = false;
  int? _createdAssignmentId;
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

  Future<void> _showCreateCloDialog() async {
    final codeCtrl = TextEditingController(text: 'CLO-');
    final descCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Course Learning Outcome',
            style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(
                  labelText: 'CLO Code', hintText: 'e.g. CLO-2'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'e.g. Design relational database schemas'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final code = codeCtrl.text.trim();
              final desc = descCtrl.text.trim();
              if (code.isEmpty || desc.isEmpty) return;
              try {
                final created = await CourseRepository()
                    .createClo(widget.courseId, code, desc);
                if (mounted) {
                  setState(() {
                    _selectedCloIds.add(created['id'] as int);
                  });
                  ref.invalidate(courseClosProvider(widget.courseId));
                  Navigator.pop(ctx);
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ErrorParser.parse(e)),
                    backgroundColor: AppColors.dangerRose,
                  ));
                }
              }
            },
            child: const Text('Add CLO'),
          ),
        ],
      ),
    );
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
    if (weightVal == null || weightVal <= 0) {
      return 'Weightage must be a valid positive number.';
    }

    if (_primaryCategory == 'internal') {
      if (weightVal > 30.0) {
        return 'Internal assessment weightage cannot exceed 30 marks.';
      }
      if (weightVal > remainingInternalWeight + 0.01) {
        return 'Only ${remainingInternalWeight.toStringAsFixed(1)} marks are left for ${_internalSubCategory == 'quiz' ? 'quizzes' : 'assignments and projects'}. Lower the weightage or change the split in Course Settings.';
      }
    }

    if (_timeLimitCtrl.text.trim().isNotEmpty) {
      final tl = int.tryParse(_timeLimitCtrl.text.trim());
      if (tl == null || tl <= 0) {
        return 'Time limit must be a positive integer in minutes.';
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
          const alphabet = ['a', 'b', 'c', 'd', 'e', 'f'];
          for (int j = 0; j < mq.parts.length; j++) {
            final part = mq.parts[j];
            final partLabel = alphabet[j % alphabet.length];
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
        'weightage': weightage,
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

  @override
  Widget build(BuildContext context) {
    final existingAssignments =
        (ref.watch(assignmentListProvider(widget.courseId)).valueOrNull?['assignments']
                    as List<dynamic>? ??
                <dynamic>[])
            .whereType<Map<String, dynamic>>()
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

    return Scaffold(
      backgroundColor: context.t.canvas,
      appBar: AppBar(
        leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => context.pop()),
        title: ProfBreadcrumbs(
          items: [
            const BreadcrumbItem(label: 'Courses', path: '/courses'),
            BreadcrumbItem(label: 'Course', path: '/courses/${widget.courseId}'),
            const BreadcrumbItem(label: 'Create Assessment'),
          ],
        ),
      ),
      body: Column(
        children: [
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
                      _buildAssessmentHierarchySelector(
                        hasActiveMidterm: hasActiveMidterm,
                        hasActiveFinal: hasActiveFinal,
                      ),
                      const SizedBox(height: 36),
                      _buildStep2Details(
                        usedInternalWeight: usedInternalWeight,
                        remainingInternalWeight: remainingInternalWeight,
                      ),
                      const SizedBox(height: 36),
                      if (_isStructuredPaperMode) ...[
                        _buildStructuredQuestionsStep(),
                        const SizedBox(height: 36),
                      ] else if (_type == 'mcq') ...[
                        _buildMcqQuestionsStep(),
                        const SizedBox(height: 36),
                      ],
                      if (_needsRubric) ...[
                        _buildStep3Rubric(),
                        const SizedBox(height: 36),
                      ],
                      _buildStep4TA(),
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
              vertical: 18,
            ),
            decoration: BoxDecoration(
              color: context.t.surface,
              border: Border(top: BorderSide(color: context.t.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (publishIssue != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.dangerRose.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.dangerRose.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            color: AppColors.dangerRose, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            publishIssue,
                            style: GoogleFonts.ibmPlexSans(
                              color: AppColors.dangerRose,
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
                    final saveDraft = OutlinedButton(
                      onPressed: (_loading || draftIssue != null)
                          ? null
                          : () => _publish(
                                true,
                                remainingInternalWeight: remainingInternalWeight,
                                hasActiveMidterm: hasActiveMidterm,
                                hasActiveFinal: hasActiveFinal,
                              ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                      ),
                      child: const Text('Save Draft'),
                    );

                    final publish = ElevatedButton(
                      onPressed: (_loading || publishIssue != null)
                          ? null
                          : () {
                              if (!_formKey.currentState!.validate()) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Please complete all required fields.'),
                                        backgroundColor: AppColors.dangerRose));
                                return;
                              }
                              _publish(
                                false,
                                remainingInternalWeight: remainingInternalWeight,
                                hasActiveMidterm: hasActiveMidterm,
                                hasActiveFinal: hasActiveFinal,
                              );
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.signal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 32, vertical: 16),
                        elevation: 0,
                      ),
                      child: _loading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2))
                          : Text('Publish Assessment',
                              style: GoogleFonts.ibmPlexSans(
                                  fontWeight: FontWeight.w600)),
                    );

                    if (constraints.maxWidth < 500) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          saveDraft,
                          const SizedBox(height: 10),
                          publish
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
        ],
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
            color: selected
                ? const Color(0xFF2648C8).withOpacity(0.08)
                : AppColors.bgSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? const Color(0xFF2648C8) : AppColors.marginRule,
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
                      color: selected
                          ? const Color(0xFF2648C8)
                          : AppColors.textSecondary),
                  const Spacer(),
                  if (disabled)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.accentAmber.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Already Created',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    )
                  else if (selected)
                    const Icon(Icons.check_circle_rounded,
                        size: 16, color: Color(0xFF2648C8)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? const Color(0xFF2648C8)
                      : AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: GoogleFonts.ibmPlexSans(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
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
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('3. Question Paper Builder',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    isMidterm
                        ? 'Midterm Examination (Fixed 20 Marks, Max 4 Main Questions, Short/Long Only)'
                        : (isFinal
                            ? 'Final Examination (Fixed 50 Marks, Max 5 Main Questions, Short/Long Only)'
                            : 'Continuous Assessment Questions with Teacher Reference Answers'),
                    style: GoogleFonts.ibmPlexSans(
                        fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isMarksMatched
                    ? const Color(0xFF2648C8).withOpacity(0.1)
                    : AppColors.dangerRose.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isMarksMatched
                      ? const Color(0xFF2648C8)
                      : AppColors.dangerRose,
                ),
              ),
              child: Text(
                'Total: ${currentTotalMarks.toStringAsFixed(1)} / ${targetMarks.toStringAsFixed(0)} Marks',
                style: GoogleFonts.ibmPlexMono(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isMarksMatched
                      ? const Color(0xFF2648C8)
                      : AppColors.dangerRose,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        ..._mainQuestions.asMap().entries.map((entry) {
          final qi = entry.key;
          final mq = entry.value;

          return Container(
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(20),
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
                        color: const Color(0xFF2648C8).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('Question ${qi + 1}',
                          style: GoogleFonts.ibmPlexSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF2648C8))),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Marks: ${mq.totalMarks.toStringAsFixed(1)}',
                      style: GoogleFonts.ibmPlexSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary),
                    ),
                    const SizedBox(width: 12),
                    ChoiceChip(
                      label: const Text('Written'),
                      selected: mq.questionType == 'text',
                      onSelected: (val) {
                        if (val) setState(() => mq.questionType = 'text');
                      },
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('Coding'),
                      selected: mq.questionType == 'coding',
                      onSelected: (val) {
                        if (val) {
                          setState(() {
                            mq.questionType = 'coding';
                            mq.parts.clear();
                          });
                        }
                      },
                    ),
                    const Spacer(),
                    if (_mainQuestions.length > 1)
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: AppColors.dangerRose, size: 20),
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
                  Row(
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
                                ? AppColors.bgPage
                                : null,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 16),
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
                    const alphabet = ['a', 'b', 'c', 'd', 'e', 'f'];
                    final label = alphabet[pi % alphabet.length];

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
                    final target = isMidterm
                        ? 5.0
                        : (isFinal ? 10.0 : (double.tryParse(mq.marksCtrl.text) ?? 5.0));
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
                isDense: true,
                decoration: InputDecoration(
                  labelText: 'Runtime Profile',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'standard',
                      child: Text('Standard (PF / OOP / DSA)')),
                  DropdownMenuItem(
                      value: 'data_science',
                      child: Text('Python ML (NumPy / Pandas)')),
                  DropdownMenuItem(
                      value: 'systems_os',
                      child: Text('Systems / OS (fork, pthread)')),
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
        Row(
          children: [
            Text('Grading Split: ',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary)),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('100% Auto Test Cases'),
              selected: mq.rubricWeightPct == 0,
              onSelected: (val) {
                if (val) setState(() => mq.rubricWeightPct = 0);
              },
            ),
            const SizedBox(width: 8),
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
        Row(
          children: [
            Text('Starter Code (${kLanguageLabels[mq.defaultLanguage] ?? mq.defaultLanguage}):',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary)),
            const Spacer(),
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
            fillColor: AppColors.bgPage,
          ),
        ),
        const SizedBox(height: 16),
        // Test Cases Builder
        Row(
          children: [
            Text('Test Cases (${mq.testCases.length})',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary)),
            const Spacer(),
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
              color: AppColors.bgPage,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: tc.nameCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Case Name', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: tc.weightCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Weight', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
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
                          color: tc.isHidden
                              ? AppColors.accentAmber
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(tc.isHidden ? 'Hidden' : 'Sample',
                            style: const TextStyle(fontSize: 11.5)),
                      ],
                    ),
                    if (mq.testCases.length > 1)
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 18, color: AppColors.dangerRose),
                        onPressed: () {
                          setState(() {
                            tc.dispose();
                            mq.testCases.removeAt(ti);
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: tc.stdinCtrl,
                        maxLines: 2,
                        style: GoogleFonts.ibmPlexMono(fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'Input (stdin)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: tc.expectedCtrl,
                        maxLines: 2,
                        style: GoogleFonts.ibmPlexMono(fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'Expected Output (stdout) *',
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 12),
        // Reference Solution + Verify Button
        Row(
          children: [
            Text('Reference Solution (Hidden from Students):',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary)),
            const Spacer(),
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
            const SizedBox(width: 10),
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
                TextFormField(
                  controller: _titleCtrl,
                  validator: Validators.required,
                  onChanged: (_) => setState(() {}),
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
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.bgPage,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.marginRule),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Classification',
                                style: GoogleFonts.ibmPlexSans(
                                    fontSize: 11, color: AppColors.textMuted)),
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
                                color: const Color(0xFF2648C8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _marksCtrl,
                        readOnly: isFixedMarks,
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return 'Total marks is required.';
                          final n = double.tryParse(val.trim());
                          if (n == null || n <= 0) return 'Must be a positive number.';
                          return null;
                        },
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                        ],
                        decoration: InputDecoration(
                          labelText: isFixedMarks
                              ? 'Total Marks (Fixed)'
                              : 'Total Marks *',
                          filled: isFixedMarks,
                          fillColor: isFixedMarks
                              ? AppColors.bgPage
                              : AppColors.bgSurface,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _weightageCtrl,
                        readOnly: isFixedMarks,
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) return 'Weightage is required.';
                          final n = double.tryParse(val.trim());
                          if (n == null || n <= 0) return 'Must be a positive number.';
                          if (_primaryCategory == 'internal' && n > 30) return 'Internal cap: 30%';
                          return null;
                        },
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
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
                              ? AppColors.bgPage
                              : AppColors.bgSurface,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: InkWell(
                        onTap: () async {
                          final now = DateTime.now();
                          final today = DateUtils.dateOnly(now);
                          final pickedDate = await showDatePicker(
                            context: context,
                            initialDate: _deadline ?? today.add(const Duration(days: 7)),
                            firstDate: today,
                            lastDate: DateUtils.dateOnly(now.add(const Duration(days: 365))),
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
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 1,
                      child: TextFormField(
                        controller: _timeLimitCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Time Limit (Mins)',
                          hintText: 'e.g. 60 (optional)',
                        ),
                      ),
                    ),
                  ],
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
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: _latePenalty.toString(),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Late Penalty (%) per day',
                              hintText: '10.0'),
                          onChanged: (val) =>
                              _latePenalty = double.tryParse(val) ?? 10.0,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TextFormField(
                          initialValue: _maxPenaltyCap.toString(),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Max Penalty Cap (%)',
                              hintText: '50.0'),
                          onChanged: (val) =>
                              _maxPenaltyCap = double.tryParse(val) ?? 50.0,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Linked Course Learning Outcomes (CLOs)*',
                            style: GoogleFonts.ibmPlexSans(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: AppColors.textPrimary)),
                        const SizedBox(width: 6),
                        const Tooltip(
                          message:
                              'Course Learning Outcomes (CLOs) are the skills students should demonstrate in this course, used for HEC accreditation tracking.',
                          child: Icon(Icons.help_outline_rounded,
                              size: 16, color: AppColors.textSecondary),
                        ),
                      ],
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
                                onPressed: () async {
                                  final created = await CourseRepository()
                                      .createClo(widget.courseId, 'CLO-1',
                                          'Basic outcome objectives');
                                  setState(() {
                                    _selectedCloIds.add(created['id'] as int);
                                  });
                                  ref.invalidate(
                                      courseClosProvider(widget.courseId));
                                },
                              )
                            ],
                          );
                        }
                        if (_selectedCloIds.isEmpty && clos.isNotEmpty) {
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
          child: Row(
            children: [
              Icon(
                  isValid
                      ? Icons.check_circle_rounded
                      : Icons.warning_amber_rounded,
                  color:
                      isValid ? AppColors.successGreen : AppColors.dangerRose,
                  size: 20),
              const SizedBox(width: 10),
              Text(
                'Rubric Total Weight: ${total.toInt()}%',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isValid
                        ? AppColors.successGreen
                        : AppColors.dangerRose),
              ),
              const Spacer(),
              Text('Min 3 Criteria (${_criteria.length} added)',
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted)),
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
                color: AppColors.bgSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: c.nameCtrl,
                          decoration: InputDecoration(
                              labelText: 'Criterion ${index + 1} Name',
                              isDense: true),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 1,
                        child: TextFormField(
                          initialValue: c.weight.toInt().toString(),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Weight (%)', isDense: true),
                          onChanged: (val) {
                            final w = double.tryParse(val) ?? 0;
                            setState(() => c.weight = w);
                          },
                        ),
                      ),
                      if (_criteria.length > 3)
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: AppColors.dangerRose, size: 20),
                          onPressed: () => setState(() {
                            _criteria[index].dispose();
                            _criteria.removeAt(index);
                          }),
                        ),
                    ],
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
      const alphabet = ['a', 'b', 'c', 'd', 'e', 'f'];
      return {
        'type': 'text',
        'question': questionCtrl.text.trim(),
        'marks': totalMarks,
        'parts': parts
            .asMap()
            .entries
            .map((e) =>
                e.value.toJson(alphabet[e.key % alphabet.length]))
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
        correctIndex = 0;

  void dispose() {
    questionCtrl.dispose();
    for (final c in optionCtrls) {
      c.dispose();
    }
  }

  Map<String, dynamic> toJson() => {
        'question': questionCtrl.text.trim(),
        'options': optionCtrls.map((c) => c.text.trim()).toList(),
        'correct': correctIndex,
      };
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

