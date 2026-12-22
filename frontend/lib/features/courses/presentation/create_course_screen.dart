/// ProfessorOS – Create / Edit Course Screen (2-step wizard).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/professor_tokens.dart';
import '../../../core/utils/error_parser.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/prof_weight_slider.dart';
import '../../../shared/widgets/prof_breadcrumbs.dart';
import '../../admin/providers/admin_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/course_labels.dart';
import '../data/course_repository.dart';
import '../providers/course_providers.dart';

class _CategoryItem {
  final TextEditingController nameCtrl;
  double weight;
  final bool isCustom;
  final bool isFixed;
  _CategoryItem({
    required String name,
    required this.weight,
    this.isCustom = true,
    this.isFixed = false,
  }) : nameCtrl = TextEditingController(text: name);

  void dispose() {
    nameCtrl.dispose();
  }
}

/// How a course runs in one semester.
enum _TeachingMode {
  single('One class', 'One section with its own teacher.', Icons.person_outline_rounded),
  separate('Separate sections',
      'The same course, a different teacher for each section. Every section keeps its own students and grades.',
      Icons.groups_outlined),
  combined('Combined class',
      'One teacher takes several classes or departments together, e.g. CS and SE, in one gradebook.',
      Icons.merge_rounded);

  const _TeachingMode(this.title, this.hint, this.icon);
  final String title;
  final String hint;
  final IconData icon;
}

/// One class line in the form. The teacher is per line only for separate sections.
class _ClassRow {
  _ClassRow([String name = '']) : name = TextEditingController(text: name);
  final TextEditingController name;
  int? professorId;
}

class CreateCourseScreen extends ConsumerStatefulWidget {
  final String? courseId;
  const CreateCourseScreen({super.key, this.courseId});

  @override
  ConsumerState<CreateCourseScreen> createState() => _CreateCourseScreenState();
}

class _CreateCourseScreenState extends ConsumerState<CreateCourseScreen> {
  int _currentStep = 0;
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  late final List<String> _availableSemesters = _buildSemesterOptions();

  static List<String> _buildSemesterOptions() {
    final nowYear = DateTime.now().year;
    final base = <String>{
      'Fall 2026',
      'Spring 2027',
      'Summer $nowYear',
      'Fall $nowYear',
      'Spring ${nowYear + 1}',
      'Summer ${nowYear + 1}',
      'Fall ${nowYear + 1}',
    };
    return base.toList();
  }
  final _semCtrl = TextEditingController(text: 'Fall 2026');
  final _descCtrl = TextEditingController();

  double _atRisk = 40;
  bool _loading = false;
  Map<String, dynamic>? _existing;
  _TeachingMode _mode = _TeachingMode.single;
  final List<_ClassRow> _rows = [_ClassRow('A')];
  int? _coTeacherId;
  int? _selectedMasterCourseId;
  List<Map<String, dynamic>> _masterCourses = [];
  List<Map<String, dynamic>> _departments = [];
  bool _loadingMasterCourses = false;

  late List<_CategoryItem> _categories;

  @override
  void initState() {
    super.initState();
    _categories = [
      _CategoryItem(name: 'Quizzes', weight: 15, isCustom: false),
      _CategoryItem(name: 'Assignments', weight: 15, isCustom: false),
      _CategoryItem(name: 'Midterm', weight: 20, isCustom: false, isFixed: true),
      _CategoryItem(name: 'Final Exam', weight: 50, isCustom: false, isFixed: true),
    ];
    _loadMasterCourses();
    _loadDepartments();
    if (widget.courseId != null) _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _codeCtrl.dispose();
    for (final row in _rows) {
      row.name.dispose();
    }
    _semCtrl.dispose();
    _descCtrl.dispose();
    for (var c in _categories) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMasterCourses() async {
    setState(() => _loadingMasterCourses = true);
    try {
      final list = await CourseRepository().listMasterCourses();
      if (mounted) {
        setState(() {
          _masterCourses = List<Map<String, dynamic>>.from(list);
          if (_existing != null && _existing!['master_course_id'] != null) {
            _selectedMasterCourseId = _existing!['master_course_id'] as int?;
          }
        });
      }
    } catch (_) {}
    finally {
      if (mounted) setState(() => _loadingMasterCourses = false);
    }
  }

  /// Without the list the class name can still be typed in full.
  Future<void> _loadDepartments() async {
    try {
      final list = await CourseRepository().listDepartments();
      if (mounted) {
        setState(() => _departments = List<Map<String, dynamic>>.from(list));
      }
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _existing = await CourseRepository().getCourse(int.parse(widget.courseId!));
      _titleCtrl.text = _existing!['title'] ?? '';
      _codeCtrl.text = _existing!['code'] ?? '';
      final classes = List<String>.from(_existing!['sections'] as List? ?? const []);
      if (classes.isNotEmpty) {
        for (final row in _rows) {
          row.name.dispose();
        }
        _rows
          ..clear()
          ..addAll(classes.map(_ClassRow.new));
      }
      _mode = _rows.length > 1 ? _TeachingMode.combined : _TeachingMode.single;
      _semCtrl.text = _existing!['semester'] ?? 'Spring 2027';
      if (_semCtrl.text.isNotEmpty &&
          !_availableSemesters.contains(_semCtrl.text)) {
        _availableSemesters.insert(0, _semCtrl.text);
      }
      _descCtrl.text = _existing!['description'] ?? '';
      _atRisk = (_existing!['at_risk_threshold'] as num?)?.toDouble() ?? 40;
      _rows.first.professorId = _existing!['professor_id'] as int?;
      _coTeacherId = _existing!['co_teacher_id'] as int?;
      _selectedMasterCourseId = _existing!['master_course_id'] as int?;

      final q = (_existing!['quiz_weight'] as num?)?.toDouble() ?? 15;
      final a = (_existing!['assignment_weight'] as num?)?.toDouble() ?? 15;
      final m = (_existing!['midterm_weight'] as num?)?.toDouble() ?? 20;
      final f = (_existing!['final_weight'] as num?)?.toDouble() ?? 50;

      for (var cat in _categories) {
        if (cat.nameCtrl.text == 'Quizzes') cat.weight = q;
        if (cat.nameCtrl.text == 'Assignments') cat.weight = a;
        if (cat.nameCtrl.text == 'Midterm') cat.weight = m;
        if (cat.nameCtrl.text == 'Final Exam') cat.weight = f;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ErrorParser.parse(e)),
          backgroundColor: AppColors.feedbackRed,
        ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    double q = 0, a = 0, m = 20, f = 50;
    for (var cat in _categories) {
      final name = cat.nameCtrl.text.toLowerCase().trim();
      if (name == 'quizzes' || name.startsWith('quiz')) {
        q += cat.weight;
      } else if (name == 'assignments' || name.startsWith('assign')) {
        a += cat.weight;
      } else if (name == 'midterm' || name.startsWith('mid')) {
        m = cat.weight;
      } else {
        f = cat.weight;
      }
    }

    if (m != 20) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('HEC (Higher Education Commission) rules fix the Midterm at 20 marks. Set Midterm to 20 to continue.'),
        backgroundColor: AppColors.feedbackRed,
      ));
      return;
    }
    if (f != 50) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('HEC rules fix the Final Exam at 50 marks. Set Final Exam to 50 to continue.'),
        backgroundColor: AppColors.feedbackRed,
      ));
      return;
    }
    final internalTotal = (q + a).roundToDouble();
    if (internalTotal > 30.001) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('HEC rules cap internal assessments (quizzes + assignments) at 30 marks total (currently ${internalTotal.toInt()}).'),
        backgroundColor: AppColors.feedbackRed,
      ));
      return;
    }

    final total = q + a + m + f;
    if (total != 100) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Category weights must sum to exactly 100% (currently ${total.toInt()}%)'),
        backgroundColor: AppColors.feedbackRed,
      ));
      return;
    }

    setState(() => _loading = true);
    try {
      final isAdmin = ref.read(authProvider).valueOrNull?['role'] == 'admin';
      final data = <String, dynamic>{
        if (_selectedMasterCourseId != null) 'master_course_id': _selectedMasterCourseId,
        'title': _titleCtrl.text.trim(),
        'code': _codeCtrl.text.trim().toUpperCase(),
        'semester': _semCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        // Classes and teachers are admin decisions; a professor's save leaves them alone.
        if (isAdmin) ...{
          'section': 'Section ${_activeRows.map(_className).join(' + ')}',
          'professor_id': _rows.first.professorId,
          'co_teacher_id': _coTeacherId,
        },
        'at_risk_threshold': _atRisk,
        'quiz_weight': q.toInt(),
        'assignment_weight': a.toInt(),
        'midterm_weight': m.toInt(),
        'final_weight': f.toInt(),
      };

      Map<String, dynamic>? newCourse;
      if (_existing != null) {
        await CourseRepository().updateCourse(int.parse(widget.courseId!), data);
      } else if (_mode == _TeachingMode.separate) {
        await CourseRepository().createCourses([
          for (final row in _rows)
            {
              ...data,
              'section': 'Section ${_className(row)}',
              'professor_id': row.professorId,
              'co_teacher_id': null,
            },
        ]);
      } else {
        newCourse = await CourseRepository().createCourse(data);
      }

      if (mounted) {
        ref.invalidate(courseListProvider);
        if (widget.courseId != null) {
          final cid = int.tryParse(widget.courseId!);
          if (cid != null) {
            ref.invalidate(courseDetailProvider(cid));
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_existing != null
              ? 'Course updated successfully.'
              : _mode == _TeachingMode.separate
                  ? '${_rows.length} sections created successfully.'
                  : 'Course created successfully.'),
          backgroundColor: AppColors.verified,
        ));
        final newId = newCourse?['id'] ?? widget.courseId;
        if (newId != null) {
          context.go('/courses/$newId');
        } else {
          context.go('/courses');
        }
      }
    } catch (e) {
      if (!mounted) return;
      final parsedErr = ErrorParser.parse(e);
      final errorMsg = parsedErr.trim().isNotEmpty
          ? parsedErr
          : 'Failed to create course. Please verify course section and assigned faculty.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          errorMsg,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: AppColors.feedbackRed,
      ));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = context.t;
    final bgPage = tokens.canvas;
    final surfaceColor = tokens.surface;
    final ruleColor = tokens.border;
    final inkPrimary = tokens.ink;
    final inkSecondary = tokens.ink2;
    final isMobile = MediaQuery.sizeOf(context).width < 600;

    final role = ref.watch(authProvider).valueOrNull?['role'] as String? ?? 'student';
    final isAdmin = role == 'admin';

    if (widget.courseId == null && !isAdmin) {
      return Scaffold(
        backgroundColor: bgPage,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => context.go('/courses'),
          ),
          title: Text(
            'Access Restricted',
            style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded, size: 64, color: AppColors.feedbackRed),
              const SizedBox(height: 16),
              Text(
                'Admin Permission Required',
                style: GoogleFonts.ibmPlexSans(fontSize: 22, fontWeight: FontWeight.w700, color: inkPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'Only administrators can create new courses and assign faculty.',
                style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkSecondary),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => context.go('/courses'),
                child: const Text('Back to Courses'),
              ),
            ],
          ),
        ),
      );
    }

    final isEdit = widget.courseId != null;

    return Scaffold(
      backgroundColor: bgPage,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (widget.courseId != null) {
              context.go('/courses/${widget.courseId}');
            } else {
              context.go('/courses');
            }
          },
        ),
        title: Text(
          isEdit ? 'Edit Course Offering' : 'Create Course Offering',
          style: GoogleFonts.ibmPlexSans(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: inkPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: ruleColor, height: 1),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: tokens.accent))
          : Form(
              key: _formKey,
              child: ListView(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 16 : 24,
                  vertical: isMobile ? 20 : 28,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ProfBreadcrumbs(
                            items: [
                              const BreadcrumbItem(label: 'Courses', path: '/courses'),
                              BreadcrumbItem(label: isEdit ? 'Edit Offering' : 'New Offering'),
                            ],
                          ),
                          const SizedBox(height: 20),

                          // Step indicators
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              _buildStepTab(
                                index: 0,
                                title: '1. Course Details',
                                isActive: _currentStep == 0,
                                isComplete: _currentStep > 0,
                                isDark: isDark,
                              ),
                              _buildStepTab(
                                index: 1,
                                title: '2. Weightage & OBE',
                                isActive: _currentStep == 1,
                                isComplete: false,
                                isDark: isDark,
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Step body
                          Container(
                            decoration: BoxDecoration(
                              color: surfaceColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: ruleColor),
                            ),
                            padding: EdgeInsets.all(isMobile ? 16 : 24),
                            child: _currentStep == 0
                                ? _buildStep1(isDark, inkPrimary, inkSecondary, ruleColor)
                                : _buildStep2(isDark, inkPrimary, inkSecondary, ruleColor),
                          ),

                          const SizedBox(height: 24),

                          // Actions
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              if (_currentStep == 1)
                                OutlinedButton.icon(
                                  onPressed: () => setState(() => _currentStep = 0),
                                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                                  label: const Text('Back'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                )
                              else
                                const SizedBox.shrink(),
                              ElevatedButton(
                                onPressed: _loading
                                    ? null
                                    : () {
                                        if (_currentStep == 0) {
                                          if (_formKey.currentState!.validate()) {
                                            setState(() => _currentStep = 1);
                                          }
                                        } else {
                                          _save();
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: tokens.accent,
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isMobile ? 20 : 28,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  elevation: 0,
                                ),
                                child: _loading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                      )
                                    : Text(
                                        _currentStep == 0
                                            ? 'Next: Assessment Weightage →'
                                            : (isEdit
                                                ? 'Save Changes'
                                                : _mode == _TeachingMode.separate
                                                    ? 'Create ${_rows.length} Sections'
                                                    : 'Create Course Offering'),
                                        style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w600),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildStepTab({
    required int index,
    required String title,
    required bool isActive,
    required bool isComplete,
    required bool isDark,
  }) {
    final activeBg = const Color(0xFF2648C8).withOpacity(0.1);
    const activeBorder = Color(0xFF2648C8);
    final inactiveBorder = isDark ? const Color(0xFF232935) : const Color(0xFFD5DAE4);

    return InkWell(
      onTap: () {
        if (index == 0) {
          setState(() => _currentStep = 0);
        } else if (_formKey.currentState!.validate()) {
          setState(() => _currentStep = 1);
        }
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isActive ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? activeBorder : (isComplete ? const Color(0xFF2648C8) : inactiveBorder),
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isComplete)
              const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF2648C8))
            else
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isActive ? const Color(0xFF2648C8) : Colors.grey.withOpacity(0.3),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            const SizedBox(width: 8),
            Text(
              title,
              style: GoogleFonts.ibmPlexSans(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                color: isActive ? const Color(0xFF2648C8) : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openNewMasterCourseDialog(
    BuildContext context,
    bool isDark,
    Color inkPrimary,
    Color inkSecondary,
    Color ruleColor,
  ) async {
    final codeCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final deptCtrl = TextEditingController(text: 'Computer Science');
    final formKey = GlobalKey<FormState>();
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          title: Text(
            'Add Curriculum Master Course',
            style: GoogleFonts.ibmPlexSans(fontWeight: FontWeight.w700, color: inkPrimary),
          ),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Define a canonical university course. Multiple professors and sections can then be created from this curriculum course.',
                    style: GoogleFonts.ibmPlexSans(fontSize: 12.5, color: inkSecondary),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: codeCtrl,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Course code is required' : null,
                    textCapitalization: TextCapitalization.characters,
                    style: GoogleFonts.ibmPlexMono(fontSize: 14, color: inkPrimary),
                    decoration: InputDecoration(
                      labelText: 'Course Code *',
                      hintText: 'e.g. CS3052 or SECC4010',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: titleCtrl,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Course title is required' : null,
                    style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkPrimary),
                    decoration: InputDecoration(
                      labelText: 'Course Title *',
                      hintText: 'e.g. Distributed Computing Systems',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: deptCtrl,
                    style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkPrimary),
                    decoration: InputDecoration(
                      labelText: 'Department',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDlgState(() => saving = true);
                      try {
                        final created = await CourseRepository().createMasterCourse(
                          code: codeCtrl.text.trim().toUpperCase(),
                          title: titleCtrl.text.trim(),
                          department: deptCtrl.text.trim(),
                        );
                        if (mounted) {
                          setState(() {
                            _masterCourses.add(created);
                            _selectedMasterCourseId = created['id'] as int?;
                            _titleCtrl.text = created['title'] ?? '';
                            _codeCtrl.text = created['code'] ?? '';
                          });
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('✓ Master course "${created['title']}" added to curriculum!'),
                            backgroundColor: AppColors.successGreen,
                          ));
                        }
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(ErrorParser.parse(e)),
                            backgroundColor: AppColors.feedbackRed,
                          ));
                        }
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2648C8),
                foregroundColor: Colors.white,
              ),
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Add Course'),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    titleCtrl.dispose();
    deptCtrl.dispose();
  }

  /// Rows that count in the current mode ("One class" ignores the others).
  List<_ClassRow> get _activeRows =>
      _mode == _TeachingMode.single ? [_rows.first] : _rows;

  /// "Section BSCS-6A" and "BSCS-6A" are the same class.
  String _className(_ClassRow row) => row.name.text
      .trim()
      .replaceFirst(RegExp(r'^section\s+', caseSensitive: false), '');

  /// The department code a class name starts with: "BSSE-6A" gives "BSSE".
  String? _departmentOf(_ClassRow row) {
    final prefix = _className(row).split('-').first.toUpperCase();
    return _departments.any((d) => d['code'] == prefix) ? prefix : null;
  }

  /// The name field stays the only record of the class; this swaps its prefix.
  void _setDepartment(_ClassRow row, String? code) => setState(() {
        final name = _className(row);
        final bare = _departmentOf(row) == null
            ? name
            : name.split('-').skip(1).join('-');
        row.name.text = code == null ? bare : '$code-$bare';
      });

  /// "CS-301", "cs 301" and "CS301" are one course code.
  static String _codeKey(Object? code) =>
      '$code'.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  /// Older catalogue entries that share the chosen course's code.
  List<Map<String, dynamic>> get _sameCodeCourses => [
        for (final c in _masterCourses)
          if (_selectedMasterCourseId != null &&
              c['id'] != _selectedMasterCourseId &&
              _codeKey(c['code']) == _codeKey(_codeCtrl.text))
            c,
      ];

  static String _semesterKey(Object? value) =>
      '$value'.toLowerCase().replaceAll('-', ' ').trim();

  void _setMode(_TeachingMode mode) => setState(() {
        _mode = mode;
        while (mode != _TeachingMode.single && _rows.length < 2) {
          _rows.add(_ClassRow());
        }
        if (mode == _TeachingMode.separate) _coTeacherId = null;
      });

  /// Active offerings in the chosen semester, except the one being edited.
  List<Map<String, dynamic>> _semesterCourses() {
    final all = ref.watch(courseListProvider).valueOrNull?['courses'] as List?;
    return [
      for (final c in all ?? const [])
        if (c['is_archived'] != true &&
            '${c['id']}' != widget.courseId &&
            _semesterKey(c['semester']) == _semesterKey(_semCtrl.text))
          Map<String, dynamic>.from(c as Map),
    ];
  }

  bool _isSelectedCourse(Map<String, dynamic> c) {
    final code = _codeCtrl.text.trim().toLowerCase();
    return code.isNotEmpty && '${c['code']}'.toLowerCase() == code;
  }

  String? _validateClass(_ClassRow row, List<Map<String, dynamic>> open) {
    final name = _className(row);
    if (name.isEmpty) return 'Enter the class, e.g. A or BSCS-6A';
    if (name.endsWith('-')) return 'Add the class, e.g. ${name}6A';
    if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(name)) {
      return 'Use letters, numbers and hyphens only';
    }
    final key = name.toLowerCase();
    if (_activeRows.any((o) => o != row && _className(o).toLowerCase() == key)) {
      return 'This class is listed twice';
    }
    for (final c in open) {
      final classes = c['sections'] as List? ?? const [];
      if (classes.any((s) => '$s'.toLowerCase() == key)) {
        return 'Already taught by ${c['professor_name'] ?? 'another teacher'}';
      }
    }
    if (_mode == _TeachingMode.combined &&
        'Section ${_rows.map(_className).join(' + ')}'.length > 50) {
      return 'Too many classes to combine; use shorter names';
    }
    return null;
  }

  InputDecoration _fieldDecoration({String? label, String? hint, String? helper}) {
    final t = context.t;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      errorMaxLines: 2,
      labelStyle: GoogleFonts.ibmPlexSans(color: t.ink2),
      hintStyle: GoogleFonts.ibmPlexSans(fontSize: 13, color: t.ink2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: t.canvas,
      enabledBorder: border(t.border),
      focusedBorder: border(t.accent, 1.5),
      errorBorder: border(t.critInk),
      focusedErrorBorder: border(t.critInk, 1.5),
    );
  }

  Widget _sectionTitle(String text, [String? hint]) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text,
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: context.t.ink)),
            if (hint != null)
              Text(hint,
                  style: GoogleFonts.ibmPlexSans(
                      fontSize: 12.5, height: 1.4, color: context.t.ink2)),
          ],
        ),
      );

  Widget _teacherField({
    required String label,
    required int? value,
    required ValueChanged<int?> onChanged,
    required List<Map<String, dynamic>> semesterCourses,
    bool optional = false,
    int? exclude,
  }) {
    return ref.watch(professorsListProvider).when(
          loading: () => LinearProgressIndicator(color: context.t.accent),
          error: (e, _) => Text(
              'Could not load the list of professors. ${ErrorParser.parse(e)}',
              style: TextStyle(color: context.t.critInk)),
          data: (all) {
            final profs = all.where((p) => p['id'] != exclude).toList();
            if (all.isEmpty) {
              return Text(
                  'There are no approved professors yet. Add one in User Management first.',
                  style: TextStyle(color: context.t.critInk));
            }
            String describe(dynamic p) {
              final name = p['full_name'] as String? ?? p['email'] as String;
              final load = semesterCourses
                  .where((c) =>
                      c['professor_id'] == p['id'] ||
                      c['co_teacher_id'] == p['id'])
                  .length;
              return load == 0
                  ? name
                  : '$name  •  $load ${load == 1 ? 'course' : 'courses'} this semester';
            }

            return DropdownButtonFormField<int>(
              // A new key resets the field when the value changes from outside it.
              key: ValueKey('$label-$value-$exclude'),
              value: profs.any((p) => p['id'] == value) ? value : null,
              isExpanded: true,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (v) =>
                  v == null && !optional ? 'Choose a teacher' : null,
              decoration: _fieldDecoration(label: label),
              items: [
                if (optional)
                  const DropdownMenuItem<int>(
                      value: null, child: Text('No second teacher')),
                for (final p in profs)
                  DropdownMenuItem<int>(
                    value: p['id'] as int,
                    child: Text(describe(p), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: onChanged,
            );
          },
        );
  }

  Widget _modeCard(_TeachingMode mode) {
    final t = context.t;
    final selected = _mode == mode;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        onTap: () => _setMode(mode),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? t.accentSoft : t.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected ? t.accent : t.border,
                width: selected ? 1.5 : 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(mode.icon, size: 20, color: selected ? t.accentInk : t.ink2),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mode.title,
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: selected ? t.accentInk : t.ink)),
                    const SizedBox(height: 2),
                    Text(mode.hint,
                        style: GoogleFonts.ibmPlexSans(
                            fontSize: 12.5, height: 1.4, color: t.ink2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// What is already running, so the admin sees taken sections before choosing.
  Widget _openSectionsPanel(List<Map<String, dynamic>> open) {
    final t = context.t;
    final style = GoogleFonts.ibmPlexSans(fontSize: 13, height: 1.5, color: t.ink);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: t.border),
      ),
      child: open.isEmpty
          ? Text('No other section of this course is open in ${_semCtrl.text} yet.',
              style: style)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Already open in ${_semCtrl.text}',
                    style: style.copyWith(fontWeight: FontWeight.w700)),
                for (final c in open)
                  Text(
                    '${classLabel(c)}  •  '
                    '${[c['professor_name'], c['co_teacher_name']].whereType<String>().join(' and ')}'
                    '  •  ${c['enrollment_count'] ?? 0} '
                    '${c['enrollment_count'] == 1 ? 'student' : 'students'}',
                    style: style,
                  ),
              ],
            ),
    );
  }

  Widget _classRow(
    int index,
    List<Map<String, dynamic>> open,
    List<Map<String, dynamic>> semesterCourses,
  ) {
    final row = _rows[index];
    final several = _mode != _TeachingMode.single;
    final department = _departmentOf(row);
    final departmentField = DropdownButtonFormField<String>(
      // Typing "BSSE-6A" picks the department too, so follow the name.
      key: ValueKey('department-$department'),
      value: department,
      isExpanded: true,
      decoration: _fieldDecoration(label: 'Department'),
      items: [
        const DropdownMenuItem<String>(value: null, child: Text('Not set')),
        for (final d in _departments)
          DropdownMenuItem<String>(
            value: d['code'] as String,
            child: Text(d['name'] as String, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (code) => _setDepartment(row, code),
    );
    final nameField = TextFormField(
      controller: row.name,
      // A clash with another teacher shows at once; an empty line waits for "Next".
      autovalidateMode: _className(row).isEmpty
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.always,
      validator: (_) => _validateClass(row, open),
      onChanged: (_) => setState(() {}),
      decoration: _fieldDecoration(
        label: several ? 'Class ${index + 1} *' : 'Section *',
        hint: _mode == _TeachingMode.combined
            ? 'e.g. ${index == 0 ? 'BSCS-6A' : 'BSSE-6A'}'
            : 'e.g. A or BSCS-6A',
      ),
    );
    final teacher = _mode == _TeachingMode.separate
        ? _teacherField(
            label: 'Teacher *',
            value: row.professorId,
            semesterCourses: semesterCourses,
            onChanged: (v) => setState(() => row.professorId = v),
          )
        : null;
    return Padding(
      key: ObjectKey(row),
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(builder: (context, box) {
        final parts = [
          if (_departments.isNotEmpty) (3, departmentField),
          (2, nameField),
          if (teacher != null) (3, teacher),
        ];
        final fields = box.maxWidth < 560
            ? Column(children: [
                for (final (i, (_, field)) in parts.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  field,
                ],
              ])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, (flex, field)) in parts.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(flex: flex, child: field),
                  ],
                ],
              );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: fields),
            if (several && _rows.length > 2)
              IconButton(
                tooltip: 'Remove class ${index + 1}',
                icon: Icon(Icons.close_rounded, color: context.t.ink2),
                onPressed: () {
                  setState(() => _rows.removeAt(index));
                  // The field still uses the controller until this frame is gone.
                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => row.name.dispose());
                },
              ),
          ],
        );
      }),
    );
  }

  Widget _readOnlyField(String label, String value) => InputDecorator(
        decoration: _fieldDecoration(label: label),
        child: Text(value,
            style: GoogleFonts.ibmPlexSans(
                fontSize: 14, fontWeight: FontWeight.w600, color: context.t.ink)),
      );

  Future<void> _promptCustomSemester(BuildContext context) async {
    final ctrl = TextEditingController(text: 'Fall 2026');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Academic Semester'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Academic Term',
            hintText: 'e.g. Fall 2026 or Spring 2028',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Add Semester'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && res.isNotEmpty) {
      setState(() {
        if (!_availableSemesters.contains(res)) {
          _availableSemesters.add(res);
        }
        _semCtrl.text = res;
      });
    }
  }

  Widget _buildStep1(
    bool isDark,
    Color inkPrimary,
    Color inkSecondary,
    Color ruleColor,
  ) {
    final isAdmin = ref.watch(authProvider).valueOrNull?['role'] == 'admin';
    final isEdit = widget.courseId != null;
    final semesterCourses = _semesterCourses();
    final open = semesterCourses.where(_isSelectedCourse).toList();
    final courseChosen = _codeCtrl.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isEdit ? 'Course, classes and teachers' : 'What is being taught, to whom, and by whom?',
          style: GoogleFonts.ibmPlexSans(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: inkPrimary,
          ),
        ),
        const SizedBox(height: 20),

        // Course
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            _sectionTitle('Course *'),
            if (isAdmin && !isEdit)
              TextButton.icon(
                onPressed: () => _openNewMasterCourseDialog(context, isDark, inkPrimary, inkSecondary, ruleColor),
                icon: Icon(Icons.add_rounded, size: 16, color: context.t.accentInk),
                label: Text(
                  'New Curriculum Course',
                  style: GoogleFonts.ibmPlexSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.t.accentInk),
                ),
              ),
          ],
        ),
        if (isEdit)
          _readOnlyField('Title and code', '${_titleCtrl.text} (${_codeCtrl.text})')
        else if (_loadingMasterCourses)
          LinearProgressIndicator(color: context.t.accent)
        else if (_masterCourses.isNotEmpty)
          DropdownButtonFormField<int>(
            value: _selectedMasterCourseId,
            isExpanded: true,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            validator: (v) => v == null ? 'Choose a course' : null,
            decoration: _fieldDecoration(hint: 'Choose a course'),
            items: [
              for (final c in _masterCourses)
                DropdownMenuItem<int>(
                  value: c['id'] as int,
                  child: Text('${c['title']} (${c['code']})', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (val) {
              setState(() {
                _selectedMasterCourseId = val;
                final match = _masterCourses.firstWhere((c) => c['id'] == val, orElse: () => {});
                if (match.isNotEmpty) {
                  _titleCtrl.text = match['title'] ?? '';
                  _codeCtrl.text = match['code'] ?? '';
                }
              });
            },
          )
        else ...[
          TextFormField(
            controller: _titleCtrl,
            validator: Validators.required,
            decoration: _fieldDecoration(label: 'Course title *', hint: 'e.g. Design & Analysis of Algorithms'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _codeCtrl,
            validator: Validators.required,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
            decoration: _fieldDecoration(label: 'Course code *', hint: 'e.g. CS-301'),
          ),
        ],
        const SizedBox(height: 18),

        // Semester
        _sectionTitle('Semester *'),
        if (!isAdmin)
          _readOnlyField('Set by your administrator', _semCtrl.text)
        else
          DropdownButtonFormField<String>(
            // Rebuilt after "Custom Semester", which sets the value from a dialog.
            key: ValueKey(_semCtrl.text),
            value: _availableSemesters.contains(_semCtrl.text) ? _semCtrl.text : _availableSemesters.first,
            isExpanded: true,
            decoration: _fieldDecoration(),
            items: [
              for (final sem in _availableSemesters)
                DropdownMenuItem(value: sem, child: Text(sem, overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(
                value: '__custom_sem__',
                child: Text('+ Custom Semester...',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, color: context.t.accentInk)),
              ),
            ],
            onChanged: (val) {
              if (val == '__custom_sem__') {
                _promptCustomSemester(context);
              } else if (val != null) {
                setState(() => _semCtrl.text = val);
              }
            },
          ),
        if (isAdmin && _sameCodeCourses.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            'This code is also used by '
            '${_sameCodeCourses.map((c) => '${c['title']} (${c['code']})').join(', ')}. '
            'Every subject should have its own code.',
            style: GoogleFonts.ibmPlexSans(
                fontSize: 12.5, height: 1.4, color: context.t.warnInk),
          ),
        ],
        if (isAdmin && courseChosen) ...[
          const SizedBox(height: 12),
          _openSectionsPanel(open),
        ],
        const SizedBox(height: 24),

        // Classes and teachers
        if (!isAdmin) ...[
          _sectionTitle('Classes and teachers', 'Set by your administrator.'),
          _readOnlyField('Section', _rows.map(_className).join(' + ')),
          const SizedBox(height: 12),
          _readOnlyField(
              'Teacher',
              [_existing?['professor_name'], _existing?['co_teacher_name']]
                  .whereType<String>()
                  .join(' and ')),
        ] else ...[
          _sectionTitle('How is it taught?'),
          LayoutBuilder(builder: (context, box) {
            final modes = [
              for (final m in _TeachingMode.values)
                if (!isEdit || m != _TeachingMode.separate) m,
            ];
            if (box.maxWidth < 680) {
              return Column(children: [
                for (final m in modes)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: _modeCard(m)),
              ]);
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final m in modes) ...[
                    if (m != modes.first) const SizedBox(width: 10),
                    Expanded(child: _modeCard(m)),
                  ],
                ],
              ),
            );
          }),
          const SizedBox(height: 20),
          _sectionTitle(
            switch (_mode) {
              _TeachingMode.single => 'Class and teacher',
              _TeachingMode.separate => 'Sections and their teachers',
              _TeachingMode.combined => 'Classes sitting together',
            },
            _mode == _TeachingMode.combined
                ? 'Each student is tagged with their own class, so results can be separated by department.'
                : null,
          ),
          for (var i = 0; i < _activeRows.length; i++) _classRow(i, open, semesterCourses),
          if (_mode != _TeachingMode.single && _rows.length < 10)
            TextButton.icon(
              onPressed: () => setState(() => _rows.add(_ClassRow())),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(_mode == _TeachingMode.separate ? 'Add another section' : 'Add another class'),
            ),
          if (_mode != _TeachingMode.separate) ...[
            const SizedBox(height: 8),
            _teacherField(
              label: 'Teacher *',
              value: _rows.first.professorId,
              semesterCourses: semesterCourses,
              onChanged: (v) => setState(() {
                _rows.first.professorId = v;
                if (_coTeacherId == v) _coTeacherId = null;
              }),
            ),
            const SizedBox(height: 12),
            _teacherField(
              label: 'Second teacher (optional)',
              value: _coTeacherId,
              exclude: _rows.first.professorId,
              optional: true,
              semesterCourses: semesterCourses,
              onChanged: (v) => setState(() => _coTeacherId = v),
            ),
            const SizedBox(height: 6),
            Text(
              'A second teacher shares the same students: they can create assessments, grade and manage the roster. '
              'Course settings stay with the main teacher.',
              style: GoogleFonts.ibmPlexSans(fontSize: 12.5, height: 1.4, color: inkSecondary),
            ),
          ],
        ],
        const SizedBox(height: 24),

        // Description
        Text(
          'Course Description & Syllabus Objectives (Optional)',
          style: GoogleFonts.ibmPlexSans(fontSize: 13, fontWeight: FontWeight.w600, color: inkPrimary),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: _descCtrl,
          maxLines: 3,
          style: GoogleFonts.ibmPlexSans(fontSize: 14, color: inkPrimary),
          decoration: _fieldDecoration(hint: 'What the course covers and what students will learn'),
        ),
        const SizedBox(height: 24),

        Divider(color: ruleColor),
        const SizedBox(height: 14),

        // At-risk threshold
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              'At-Risk Performance Threshold',
              style: GoogleFonts.ibmPlexSans(fontSize: 13.5, fontWeight: FontWeight.w600, color: inkPrimary),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: context.t.critBg,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${_atRisk.toInt()}% Cumulative',
                style: GoogleFonts.ibmPlexMono(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.t.critInk,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Students whose course average falls below this percentage are flagged as At-Risk on the analytics dashboard so you can follow up early.',
          style: GoogleFonts.ibmPlexSans(fontSize: 12, color: inkSecondary, height: 1.4),
        ),
        const SizedBox(height: 12),
        ProfWeightSlider(value: _atRisk, onChanged: (v) => setState(() => _atRisk = v)),
      ],
    );
  }

  Widget _buildStep2(
    bool isDark,
    Color inkPrimary,
    Color inkSecondary,
    Color ruleColor,
  ) {
    double q = 0, a = 0, m = 0, f = 0;
    for (var cat in _categories) {
      final name = cat.nameCtrl.text.toLowerCase().trim();
      if (name == 'quizzes' || name.startsWith('quiz')) {
        q += cat.weight;
      } else if (name == 'assignments' || name.startsWith('assign')) {
        a += cat.weight;
      } else if (name == 'midterm' || name.startsWith('mid')) {
        m += cat.weight;
      } else {
        f += cat.weight;
      }
    }

    final internalTotal = (q + a).roundToDouble();
    final total = (internalTotal + m + f).roundToDouble();
    final isInternalValid = internalTotal <= 30.001;
    final isTotalValid = (total - 100.0).abs() < 0.01;
    final isValid = isInternalValid && isTotalValid && (m - 20.0).abs() < 0.01 && (f - 50.0).abs() < 0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.t.accentSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.balance_rounded, color: context.t.accentInk, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Step 2: Assessment Weightage (HEC / OBE Rules)',
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: inkPrimary,
                    ),
                  ),
                  Text(
                    'HEC university rules fix Midterm at 20 and Final at 50 marks. Internal work (quizzes & assignments) totals up to 30 marks.',
                    style: GoogleFonts.ibmPlexSans(fontSize: 12.5, color: inkSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Compliance Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isValid
                ? const Color(0xFF2648C8).withOpacity(0.08)
                : AppColors.feedbackRed.withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isValid
                  ? const Color(0xFF2648C8).withOpacity(0.3)
                  : AppColors.feedbackRed.withOpacity(0.3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isValid ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                    color: isValid ? const Color(0xFF2648C8) : AppColors.feedbackRed,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isValid
                          ? 'Total Weightage: 100% (Midterm 20, Final 50, Internal ${internalTotal.toInt()}/30)'
                          : (!isInternalValid
                              ? 'Internal assessment weightage cannot exceed 30 marks (currently ${internalTotal.toInt()}).'
                              : 'Total Weightage must sum to 100% (currently ${total.toInt()}%).'),
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isValid ? const Color(0xFF2648C8) : AppColors.feedbackRed,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 32),
                child: Text(
                  'Midterm: 20 marks | Final: 50 marks | Internal (Quizzes + Assignments): max 30 marks',
                  style: GoogleFonts.ibmPlexSans(fontSize: 11.5, color: inkSecondary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Categories
        ..._categories.asMap().entries.map((entry) {
          final idx = entry.key;
          final cat = entry.value;
          final isFixedCat = cat.isFixed;

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                if (cat.isCustom)
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextFormField(
                        controller: cat.nameCtrl,
                        style: GoogleFonts.ibmPlexSans(fontSize: 13),
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  flex: 4,
                  child: ProfWeightSlider(
                    label: isFixedCat
                        ? '${cat.nameCtrl.text} (Fixed)'
                        : (cat.isCustom ? null : cat.nameCtrl.text),
                    value: cat.weight,
                    readOnly: isFixedCat,
                    onChanged: (v) => setState(() => cat.weight = v.roundToDouble()),
                  ),
                ),
                if (cat.isCustom)
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.feedbackRed),
                    onPressed: () => setState(() => _categories.removeAt(idx)),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

