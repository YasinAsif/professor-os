import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/error_parser.dart';
import '../../features/courses/data/course_repository.dart';
import 'code_syntax_controller.dart';

/// Default starter templates matching backend `SUPPORTED_LANGUAGES`.
const Map<String, String> kDefaultCodeStarters = {
  'python':
      "def solve():\n    # Read input and write your solution\n    pass\n\n\nif __name__ == '__main__':\n    solve()\n",
  'c':
      '#include <stdio.h>\n#include <stdlib.h>\n\nint main(void) {\n    // Write your C solution here\n    return 0;\n}\n',
  'cpp':
      '#include <iostream>\nusing namespace std;\n\nint main() {\n    ios::sync_with_stdio(false);\n    cin.tie(nullptr);\n    // Write your C++ solution here\n    return 0;\n}\n',
  'java':
      'import java.util.*;\n\npublic class Main {\n    public static void main(String[] args) {\n        // Write your Java solution here\n    }\n}\n',
};

const Map<String, String> kLanguageLabels = {
  'python': 'Python 3',
  'c': 'C (GCC)',
  'cpp': 'C++ (G++17)',
  'java': 'Java 17',
};

const Map<String, String> kProfileLabels = {
  'standard': 'Standard Sandbox',
  'data_science': 'Python Data Science',
  'systems_os': 'OS Kernel Sandbox',
};

typedef CodeRunExecutor = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> payload,
);

/// Interview-grade split-pane coding IDE widget for assignments and proctored exams.
class CodeWorkbenchWidget extends StatefulWidget {
  final int courseId;
  final int assignmentId;
  final int questionIndex;
  final List<String> allowedLanguages;
  final String initialLanguage;
  final Map<String, String> starterCodeByLanguage;
  final List<Map<String, dynamic>> sampleTestCases;
  final int hiddenTestCasesCount;
  final String executionProfile;
  final TextEditingController? externalController;
  final void Function(String language, String code)? onChanged;
  final bool examMode;
  final bool readOnly;
  final CodeRunExecutor? customExecutor;

  const CodeWorkbenchWidget({
    super.key,
    required this.courseId,
    required this.assignmentId,
    this.questionIndex = 0,
    this.allowedLanguages = const ['python', 'c', 'cpp', 'java'],
    this.initialLanguage = 'python',
    this.starterCodeByLanguage = const {},
    this.sampleTestCases = const [],
    this.hiddenTestCasesCount = 0,
    this.executionProfile = 'standard',
    this.externalController,
    this.onChanged,
    this.examMode = false,
    this.readOnly = false,
    this.customExecutor,
  });

  @override
  State<CodeWorkbenchWidget> createState() => _CodeWorkbenchWidgetState();
}

class _CodeWorkbenchWidgetState extends State<CodeWorkbenchWidget>
    with SingleTickerProviderStateMixin {
  late CodeSyntaxController _editorCtrl;
  final _stdinCtrl = TextEditingController();
  final _editorScrollCtrl = ScrollController();
  final _gutterScrollCtrl = ScrollController();
  final _editorFocusNode = FocusNode();
  late TabController _consoleTabCtrl;

  late String _selectedLang;
  double _fontSize = 13.0;
  bool _running = false;
  String? _runError;
  Map<String, dynamic>? _lastRunResult;
  int _lineCount = 1;

  List<String> get _langs => widget.allowedLanguages.isNotEmpty
      ? widget.allowedLanguages
      : const ['python', 'c', 'cpp', 'java'];

  @override
  void initState() {
    super.initState();
    _selectedLang = _langs.contains(widget.initialLanguage)
        ? widget.initialLanguage
        : _langs.first;
    final initialText = (widget.externalController?.text.isNotEmpty == true)
        ? widget.externalController!.text
        : _starterFor(_selectedLang);

    _editorCtrl = CodeSyntaxController(
      text: initialText,
      language: _selectedLang,
      fontSize: _fontSize,
    );
    if (widget.externalController != null &&
        widget.externalController!.text.isEmpty &&
        initialText.isNotEmpty) {
      widget.externalController!.text = initialText;
    }

    _editorCtrl.addListener(_onEditorChanged);
    _editorScrollCtrl.addListener(_syncGutterScroll);
    _lineCount = _computeLineCount(_editorCtrl.text);

    _consoleTabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.sampleTestCases.isNotEmpty ? 0 : 2,
    );
  }

  @override
  void didUpdateWidget(covariant CodeWorkbenchWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLanguage != widget.initialLanguage &&
        _langs.contains(widget.initialLanguage) &&
        widget.initialLanguage != _selectedLang) {
      _selectedLang = widget.initialLanguage;
      _editorCtrl.language = _selectedLang;
    }
    if (widget.externalController != null &&
        widget.externalController!.text != _editorCtrl.text) {
      final extText = widget.externalController!.text;
      if (extText.isNotEmpty) {
        _editorCtrl.value = TextEditingValue(
          text: extText,
          selection: TextSelection.collapsed(offset: extText.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _editorCtrl.removeListener(_onEditorChanged);
    _editorCtrl.dispose();
    _stdinCtrl.dispose();
    _editorScrollCtrl.dispose();
    _gutterScrollCtrl.dispose();
    _editorFocusNode.dispose();
    _consoleTabCtrl.dispose();
    super.dispose();
  }

  String _starterFor(String lang) {
    final custom = widget.starterCodeByLanguage[lang];
    if (custom != null && custom.isNotEmpty) return custom;
    return kDefaultCodeStarters[lang] ?? '';
  }

  int _computeLineCount(String text) {
    if (text.isEmpty) return 1;
    return '\n'.allMatches(text).length + 1;
  }

  void _syncGutterScroll() {
    if (_gutterScrollCtrl.hasClients && _editorScrollCtrl.hasClients) {
      _gutterScrollCtrl.jumpTo(_editorScrollCtrl.offset);
    }
  }

  void _onEditorChanged() {
    final txt = _editorCtrl.text;
    final lines = _computeLineCount(txt);
    if (lines != _lineCount && mounted) {
      setState(() => _lineCount = lines);
    }
    if (widget.externalController != null &&
        widget.externalController!.text != txt) {
      widget.externalController!.text = txt;
    }
    widget.onChanged?.call(_selectedLang, txt);
  }

  void _changeLanguage(String newLang) {
    if (newLang == _selectedLang) return;
    final currentText = _editorCtrl.text.trim();
    final oldStarter = _starterFor(_selectedLang).trim();
    setState(() {
      _selectedLang = newLang;
      _editorCtrl.language = newLang;
      if (currentText.isEmpty || currentText == oldStarter) {
        final nextStarter = _starterFor(newLang);
        _editorCtrl.value = TextEditingValue(
          text: nextStarter,
          selection: TextSelection.collapsed(offset: nextStarter.length),
        );
      }
    });
    widget.onChanged?.call(_selectedLang, _editorCtrl.text);
  }

  Future<void> _resetToStarter() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Code?'),
        content: const Text(
          'This will replace your current code with the starter template.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerRose,
              foregroundColor: Colors.white,
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final starter = _starterFor(_selectedLang);
      _editorCtrl.value = TextEditingValue(
        text: starter,
        selection: TextSelection.collapsed(offset: starter.length),
      );
      widget.onChanged?.call(_selectedLang, starter);
    }
  }

  void _insertTab() {
    final sel = _editorCtrl.selection;
    if (!sel.isValid) return;
    final text = _editorCtrl.text;
    final newText = text.replaceRange(sel.start, sel.end, '    ');
    _editorCtrl.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: sel.start + 4),
    );
  }

  void _unindentLine() {
    final sel = _editorCtrl.selection;
    if (!sel.isValid) return;
    final text = _editorCtrl.text;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    var removeCount = 0;
    for (int i = 0; i < 4 && lineStart + i < text.length; i++) {
      if (text[lineStart + i] == ' ') {
        removeCount++;
      } else {
        break;
      }
    }
    if (removeCount > 0) {
      final newText = text.replaceRange(lineStart, lineStart + removeCount, '');
      final newOffset = (sel.start - removeCount).clamp(lineStart, newText.length);
      _editorCtrl.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: newOffset),
      );
    }
  }

  void _insertAutoIndentedNewline() {
    final sel = _editorCtrl.selection;
    if (!sel.isValid) return;
    final text = _editorCtrl.text;
    final lineStart = text.lastIndexOf('\n', sel.start > 0 ? sel.start - 1 : 0) + 1;
    final lineSlice = text.substring(lineStart, sel.start);
    final indentMatch = RegExp(r'^([ \t]*)').firstMatch(lineSlice);
    var indent = indentMatch?.group(1) ?? '';
    final trimmed = lineSlice.trimRight();
    if (trimmed.endsWith('{') || trimmed.endsWith(':')) {
      indent += '    ';
    }
    final insertStr = '\n$indent';
    final newText = text.replaceRange(sel.start, sel.end, insertStr);
    _editorCtrl.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: sel.start + insertStr.length),
    );
  }

  Future<void> _executeCode({required String mode}) async {
    if (_running) return;
    setState(() {
      _running = true;
      _runError = null;
    });

    final payload = {
      'question_index': widget.questionIndex,
      'language': _selectedLang,
      'source_code': _editorCtrl.text,
      'mode': mode,
      'custom_stdin': _stdinCtrl.text,
    };

    try {
      final result = widget.customExecutor != null
          ? await widget.customExecutor!(payload)
          : await CourseRepository().runCode(
              widget.courseId,
              widget.assignmentId,
              payload,
            );
      if (mounted) {
        setState(() {
          _lastRunResult = result;
          _consoleTabCtrl.animateTo(mode == 'sample_tests' ? 0 : 2);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _runError = ErrorParser.parse(e);
          _consoleTabCtrl.animateTo(2);
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF30363D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildToolbar(),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 900;
              if (isWide) {
                return SizedBox(
                  height: 460,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 6, child: _buildEditorPane()),
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Color(0xFF30363D),
                      ),
                      Expanded(flex: 5, child: _buildConsolePane()),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 320, child: _buildEditorPane()),
                  const Divider(height: 1, thickness: 1, color: Color(0xFF30363D)),
                  SizedBox(height: 260, child: _buildConsolePane()),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    final profileLabel =
        kProfileLabels[widget.executionProfile] ?? 'Standard Sandbox';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
        border: Border(bottom: BorderSide(color: Color(0xFF30363D))),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Language Picker
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D1117),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF30363D)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedLang,
                    isDense: true,
                    dropdownColor: const Color(0xFF161B22),
                    style: GoogleFonts.ibmPlexSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFE6EDF3),
                    ),
                    items: _langs
                        .map((lang) => DropdownMenuItem(
                              value: lang,
                              child: Text(kLanguageLabels[lang] ?? lang),
                            ))
                        .toList(),
                    onChanged: widget.readOnly
                        ? null
                        : (val) {
                            if (val != null) _changeLanguage(val);
                          },
                  ),
                ),
              ),
              // Runtime profile badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: widget.executionProfile == 'systems_os'
                      ? const Color(0xFF1F6FEB).withValues(alpha: 0.2)
                      : const Color(0xFF21262D),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF30363D)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.executionProfile == 'systems_os'
                          ? Icons.memory_rounded
                          : Icons.terminal_rounded,
                      size: 13,
                      color: const Color(0xFF79C0FF),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      profileLabel,
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFFC9D1D9),
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.examMode)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3D2E00),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF9E6A03)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline_rounded,
                          size: 12, color: Color(0xFFE3B341)),
                      const SizedBox(width: 4),
                      Text(
                        'Proctored · Paste Blocked',
                        style: GoogleFonts.ibmPlexSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFE3B341),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Font size controls
              IconButton(
                tooltip: 'Decrease font size',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.text_decrease_rounded,
                    size: 16, color: Color(0xFF8B949E)),
                onPressed: () {
                  setState(() {
                    _fontSize = (_fontSize - 1).clamp(11.0, 18.0);
                    _editorCtrl.fontSize = _fontSize;
                  });
                },
              ),
              IconButton(
                tooltip: 'Increase font size',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.text_increase_rounded,
                    size: 16, color: Color(0xFF8B949E)),
                onPressed: () {
                  setState(() {
                    _fontSize = (_fontSize + 1).clamp(11.0, 18.0);
                    _editorCtrl.fontSize = _fontSize;
                  });
                },
              ),
              if (!widget.readOnly)
                TextButton.icon(
                  onPressed: _resetToStarter,
                  icon: const Icon(Icons.restart_alt_rounded, size: 15),
                  label: const Text('Reset'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF8B949E),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _running
                    ? null
                    : () => _executeCode(mode: 'custom'),
                icon: _running
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('Run Code'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFE6EDF3),
                  side: const BorderSide(color: Color(0xFF30363D)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
              if (widget.sampleTestCases.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: _running
                      ? null
                      : () => _executeCode(mode: 'sample_tests'),
                  icon: const Icon(Icons.checklist_rounded, size: 16),
                  label: Text('Run Tests (${widget.sampleTestCases.length})'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF238636),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEditorPane() {
    final gutterStyle = GoogleFonts.ibmPlexMono(
      fontSize: _fontSize,
      height: 1.5,
      color: const Color(0xFF6E7681),
    );
    return Focus(
      onKeyEvent: (node, event) {
        if (widget.readOnly || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        final keys = HardwareKeyboard.instance;
        if (event.logicalKey == LogicalKeyboardKey.tab) {
          if (keys.isShiftPressed) {
            _unindentLine();
          } else {
            _insertTab();
          }
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter &&
            (keys.isControlPressed || keys.isMetaPressed)) {
          _executeCode(
              mode: widget.sampleTestCases.isNotEmpty ? 'sample_tests' : 'custom');
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter &&
            !keys.isControlPressed &&
            !keys.isShiftPressed) {
          _insertAutoIndentedNewline();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Line-number gutter
          Container(
            width: 46,
            color: const Color(0xFF0D1117),
            padding: const EdgeInsets.only(top: 12, right: 8),
            child: ListView.builder(
              controller: _gutterScrollCtrl,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _lineCount,
              itemBuilder: (_, idx) => Text(
                '${idx + 1}',
                textAlign: TextAlign.right,
                style: gutterStyle,
              ),
            ),
          ),
          Container(width: 1, color: const Color(0xFF21262D)),
          // Editable syntax-highlighted surface
          Expanded(
            child: TextField(
              controller: _editorCtrl,
              focusNode: _editorFocusNode,
              scrollController: _editorScrollCtrl,
              readOnly: widget.readOnly,
              maxLines: null,
              expands: true,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: GoogleFonts.ibmPlexMono(
                fontSize: _fontSize,
                height: 1.5,
                color: const Color(0xFFE6EDF3),
              ),
              cursorColor: const Color(0xFF79C0FF),
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConsolePane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: const Color(0xFF161B22),
          child: TabBar(
            controller: _consoleTabCtrl,
            labelColor: const Color(0xFFE6EDF3),
            unselectedLabelColor: const Color(0xFF8B949E),
            indicatorColor: const Color(0xFF58A6FF),
            labelStyle: GoogleFonts.ibmPlexSans(
                fontSize: 12, fontWeight: FontWeight.w600),
            tabs: [
              Tab(text: 'Sample Tests (${widget.sampleTestCases.length})'),
              const Tab(text: 'Custom Input'),
              const Tab(text: 'Output'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _consoleTabCtrl,
            children: [
              _buildSampleTestsTab(),
              _buildCustomInputTab(),
              _buildOutputTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSampleTestsTab() {
    final outcomes = (_lastRunResult?['mode'] == 'sample_tests')
        ? (_lastRunResult?['outcomes'] as List?) ?? []
        : [];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.hiddenTestCasesCount > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF161B22),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF30363D)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.visibility_off_outlined,
                      size: 14, color: Color(0xFF8B949E)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${widget.hiddenTestCasesCount} hidden grading test(s) will execute on submission.',
                      style: GoogleFonts.ibmPlexSans(
                        fontSize: 11.5,
                        color: const Color(0xFF8B949E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (widget.sampleTestCases.isEmpty)
            Text(
              'No public sample test cases configured. Use Custom Input + Run Code to test your program.',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 12.5, color: const Color(0xFF8B949E)),
            ),
          if (_lastRunResult?['mode'] == 'sample_tests' &&
              (_lastRunResult?['compile_error'] ?? '').toString().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF3B1219),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFF85149)),
              ),
              child: SelectableText(
                _lastRunResult!['compile_error'].toString(),
                style: GoogleFonts.ibmPlexMono(
                    fontSize: 12, color: const Color(0xFFFFA198)),
              ),
            ),
          for (int i = 0; i < widget.sampleTestCases.length; i++) ...[
            _buildSampleCaseCard(
              widget.sampleTestCases[i],
              i < outcomes.length
                  ? Map<String, dynamic>.from(outcomes[i] as Map)
                  : null,
              i,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSampleCaseCard(
    Map<String, dynamic> tc,
    Map<String, dynamic>? outcome,
    int index,
  ) {
    final passed = outcome?['passed'] == true;
    final hasOutcome = outcome != null;
    final statusColor = !hasOutcome
        ? const Color(0xFF8B949E)
        : (passed ? const Color(0xFF3FB950) : const Color(0xFFF85149));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasOutcome ? statusColor.withValues(alpha: 0.6) : const Color(0xFF30363D),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                !hasOutcome
                    ? Icons.circle_outlined
                    : (passed ? Icons.check_circle_rounded : Icons.cancel_rounded),
                size: 15,
                color: statusColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  (tc['name'] ?? 'Sample Test ${index + 1}').toString(),
                  style: GoogleFonts.ibmPlexSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFE6EDF3),
                  ),
                ),
              ),
              if (outcome?['time_ms'] != null)
                Text(
                  '${outcome!['time_ms']} ms',
                  style: GoogleFonts.ibmPlexMono(
                      fontSize: 11, color: const Color(0xFF8B949E)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _monoKv('Input', (tc['stdin'] ?? '').toString()),
          _monoKv('Expected', (tc['expected_output'] ?? '').toString()),
          if (hasOutcome)
            _monoKv(
              'Actual',
              (outcome['actual_output'] ?? '').toString(),
              highlightColor: passed ? const Color(0xFF3FB950) : const Color(0xFFFFA198),
            ),
          if (hasOutcome && (outcome['stderr'] ?? '').toString().isNotEmpty)
            _monoKv('Stderr', outcome['stderr'].toString(),
                highlightColor: const Color(0xFFFFA198)),
        ],
      ),
    );
  }

  Widget _monoKv(String label, String value, {Color? highlightColor}) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 66,
            child: Text(
              '$label:',
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 11, color: const Color(0xFF8B949E)),
            ),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '(empty)' : value,
              style: GoogleFonts.ibmPlexMono(
                fontSize: 11.5,
                color: highlightColor ?? const Color(0xFFC9D1D9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomInputTab() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Standard Input (stdin)',
            style: GoogleFonts.ibmPlexSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFFC9D1D9),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TextField(
              controller: _stdinCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: GoogleFonts.ibmPlexMono(
                fontSize: 12.5,
                color: const Color(0xFFE6EDF3),
              ),
              decoration: InputDecoration(
                hintText: 'Enter stdin lines here, then click Run Code...',
                hintStyle: GoogleFonts.ibmPlexMono(
                    fontSize: 12, color: const Color(0xFF6E7681)),
                filled: true,
                fillColor: const Color(0xFF161B22),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFF30363D)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOutputTab() {
    if (_running) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 10),
            Text('Compiling & running in sandbox...',
                style: TextStyle(color: Color(0xFF8B949E), fontSize: 12)),
          ],
        ),
      );
    }
    if (_runError != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF3B1219),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFF85149)),
          ),
          child: SelectableText(
            _runError!,
            style: GoogleFonts.ibmPlexMono(
                fontSize: 12, color: const Color(0xFFFFA198)),
          ),
        ),
      );
    }
    if (_lastRunResult == null) {
      return Center(
        child: Text(
          'Click "Run Code" (Ctrl+Enter) to view program output.',
          style: GoogleFonts.ibmPlexSans(
              fontSize: 12.5, color: const Color(0xFF8B949E)),
        ),
      );
    }
    final res = _lastRunResult!;
    final status = (res['status'] ?? '').toString();
    final stdout = (res['stdout'] ?? '').toString();
    final stderr = (res['stderr'] ?? '').toString();
    final compileOut = (res['compile_output'] ?? res['compile_error'] ?? '').toString();
    final timeMs = res['time_ms'] ?? res['total_time_ms'];
    final memKb = res['memory_kb'] ?? res['max_memory_kb'];
    final warning = res['warning']?.toString();
    final isOk = status == 'accepted';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isOk
                      ? const Color(0xFF132F1C)
                      : const Color(0xFF3B1219),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  status.toUpperCase(),
                  style: GoogleFonts.ibmPlexMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isOk
                        ? const Color(0xFF3FB950)
                        : const Color(0xFFFFA198),
                  ),
                ),
              ),
              if (timeMs != null)
                Text('Time: ${timeMs}ms',
                    style: GoogleFonts.ibmPlexMono(
                        fontSize: 11.5, color: const Color(0xFF8B949E))),
              if (memKb != null)
                Text('Mem: ${(memKb / 1024).toStringAsFixed(1)} MB',
                    style: GoogleFonts.ibmPlexMono(
                        fontSize: 11.5, color: const Color(0xFF8B949E))),
              if (res['provider'] != null)
                Text('Sandbox: ${res['provider']}',
                    style: GoogleFonts.ibmPlexMono(
                        fontSize: 11.5, color: const Color(0xFF8B949E))),
            ],
          ),
          if (warning != null && warning.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              warning,
              style: GoogleFonts.ibmPlexSans(
                  fontSize: 11.5, color: const Color(0xFFE3B341)),
            ),
          ],
          if (compileOut.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Compiler Output',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFFFA198))),
            const SizedBox(height: 4),
            SelectableText(
              compileOut,
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: const Color(0xFFFFA198)),
            ),
          ],
          if (stdout.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Stdout',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF8B949E))),
            const SizedBox(height: 4),
            SelectableText(
              stdout,
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12.5, color: const Color(0xFFE6EDF3)),
            ),
          ],
          if (stderr.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Stderr',
                style: GoogleFonts.ibmPlexSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFFFA198))),
            const SizedBox(height: 4),
            SelectableText(
              stderr,
              style: GoogleFonts.ibmPlexMono(
                  fontSize: 12, color: const Color(0xFFFFA198)),
            ),
          ],
        ],
      ),
    );
  }
}
