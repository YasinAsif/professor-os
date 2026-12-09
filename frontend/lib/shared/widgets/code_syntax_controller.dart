import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Pure-Dart syntax-highlighting [TextEditingController] for Python, C, C++, and Java.
/// Zero WebView/iframe usage so proctored fullscreen exams never suffer focus-loss strikes.
class CodeSyntaxController extends TextEditingController {
  String language;
  double fontSize;

  CodeSyntaxController({
    super.text,
    this.language = 'python',
    this.fontSize = 13.0,
  });

  static const Color _defaultColor = Color(0xFFE6EDF3);
  static const Color _keywordColor = Color(0xFFFF7B72);
  static const Color _typeColor = Color(0xFF79C0FF);
  static const Color _stringColor = Color(0xFFA5D6FF);
  static const Color _commentColor = Color(0xFF8B949E);
  static const Color _numberColor = Color(0xFFD2A8FF);
  static const Color _preprocessorColor = Color(0xFFFFA657);

  static final RegExp _tokenRegex = RegExp(
    r'(#.*$|//.*$|/\*[\s\S]*?\*/|'
    r'"""[\s\S]*?"""|'
    r"'''[\s\S]*?'''|"
    r'"(?:\\.|[^"\\])*"|'
    r"'(?:\\.|[^'\\])*'|"
    r'\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b|'
    r'\b[A-Za-z_][A-Za-z0-9_]*\b)',
    multiLine: true,
  );

  static const Set<String> _pythonKeywords = {
    'False', 'None', 'True', 'and', 'as', 'assert', 'async', 'await', 'break',
    'class', 'continue', 'def', 'del', 'elif', 'else', 'except', 'finally',
    'for', 'from', 'global', 'if', 'import', 'in', 'is', 'lambda', 'nonlocal',
    'not', 'or', 'pass', 'raise', 'return', 'try', 'while', 'with', 'yield',
  };

  static const Set<String> _cLikeKeywords = {
    'auto', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default',
    'delete', 'do', 'else', 'enum', 'explicit', 'export', 'extends', 'extern',
    'false', 'final', 'finally', 'for', 'friend', 'goto', 'if', 'implements',
    'import', 'inline', 'interface', 'namespace', 'new', 'nullptr', 'null',
    'operator', 'package', 'private', 'protected', 'public', 'register',
    'return', 'sizeof', 'static', 'struct', 'super', 'switch', 'template',
    'this', 'throw', 'throws', 'true', 'try', 'typedef', 'typename', 'union',
    'using', 'virtual', 'volatile', 'while',
  };

  static const Set<String> _typesAndBuiltins = {
    'int', 'float', 'double', 'char', 'bool', 'boolean', 'void', 'long',
    'short', 'unsigned', 'signed', 'size_t', 'pid_t', 'pthread_t',
    'pthread_mutex_t', 'String', 'str', 'list', 'dict', 'set', 'tuple',
    'vector', 'string', 'map', 'List', 'Map', 'Set', 'Scanner', 'System',
    'print', 'len', 'range', 'input', 'printf', 'scanf', 'malloc', 'free',
    'fork', 'wait', 'waitpid', 'pipe', 'execvp', 'pthread_create',
    'pthread_join', 'cout', 'cin', 'endl', 'std',
  };

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = (style ?? const TextStyle()).merge(
      GoogleFonts.ibmPlexMono(
        fontSize: fontSize,
        height: 1.5,
        color: _defaultColor,
      ),
    );
    final src = text;
    if (src.isEmpty) {
      return TextSpan(style: baseStyle, text: '');
    }

    final spans = <TextSpan>[];
    var lastIndex = 0;
    final lang = language.toLowerCase();
    final keywords = lang == 'python' ? _pythonKeywords : _cLikeKeywords;

    for (final match in _tokenRegex.allMatches(src)) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(
          text: src.substring(lastIndex, match.start),
          style: baseStyle,
        ));
      }
      final token = match.group(0)!;
      Color tokenColor = _defaultColor;
      FontWeight? weight;

      if (token.startsWith('#')) {
        if (lang == 'c' || lang == 'cpp') {
          tokenColor = _preprocessorColor;
        } else {
          tokenColor = _commentColor;
        }
      } else if (token.startsWith('//') || token.startsWith('/*')) {
        tokenColor = _commentColor;
      } else if (token.startsWith('"') || token.startsWith("'")) {
        tokenColor = _stringColor;
      } else if (RegExp(r'^\d').hasMatch(token)) {
        tokenColor = _numberColor;
      } else if (keywords.contains(token)) {
        tokenColor = _keywordColor;
        weight = FontWeight.w600;
      } else if (_typesAndBuiltins.contains(token)) {
        tokenColor = _typeColor;
      }

      spans.add(TextSpan(
        text: token,
        style: baseStyle.copyWith(color: tokenColor, fontWeight: weight),
      ));
      lastIndex = match.end;
    }

    if (lastIndex < src.length) {
      spans.add(TextSpan(
        text: src.substring(lastIndex),
        style: baseStyle,
      ));
    }

    return TextSpan(style: baseStyle, children: spans);
  }
}
