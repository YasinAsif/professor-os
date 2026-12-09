import 'dart:convert';

/// Tagged draft answer result decoded from server draft or envelope.
class ExamDraftResult {
  final String kind; // 'text' | 'programming' | 'coding_multi' | 'mcq' | 'file'
  final String? text;
  final String? code;
  final Map<int, int> mcqAnswers;
  final Map<int, Map<String, String>> codingAnswers;
  final String? fileName;

  ExamDraftResult({
    required this.kind,
    this.text,
    this.code,
    Map<int, int>? mcqAnswers,
    Map<int, Map<String, String>>? codingAnswers,
    this.fileName,
  })  : mcqAnswers = mcqAnswers ?? {},
        codingAnswers = codingAnswers ?? {};
}

/// Canonical tagged envelope serializer & compatibility reader (Item 1.1).
class ExamDraftSerializer {
  /// Serialize current answers into tagged envelope: `{"v":1,"kind":"...","data":...}`.
  static String serialize({
    required String assignmentType,
    required bool hasOptions,
    String? text,
    String? code,
    Map<int, int>? mcqAnswers,
    Map<int, Map<String, String>>? codingAnswers,
    String? fileName,
  }) {
    if (codingAnswers != null && codingAnswers.isNotEmpty) {
      final answersMap = <String, dynamic>{};
      codingAnswers.forEach((idx, entry) {
        answersMap[idx.toString()] = {
          'type': 'coding',
          'language': entry['language'] ?? 'python',
          'code': entry['code'] ?? '',
        };
      });
      final payload = <String, dynamic>{
        'v': 2,
        'kind': 'coding_multi',
        'answers': answersMap,
      };
      if (text != null && text.trim().isNotEmpty) {
        payload['text'] = text;
      }
      return jsonEncode(payload);
    }

    String kind = assignmentType;
    dynamic data;

    if (assignmentType == 'mcq') {
      if (!hasOptions) {
        kind = 'text';
        data = text ?? '';
      } else {
        kind = 'mcq';
        final map = <String, int>{};
        if (mcqAnswers != null) {
          mcqAnswers.forEach((k, v) => map[k.toString()] = v);
        }
        data = map;
      }
    } else if (assignmentType == 'programming') {
      kind = 'programming';
      data = code ?? '';
    } else if (assignmentType == 'file') {
      kind = 'file';
      data = fileName ?? '';
    } else {
      kind = 'text';
      data = text ?? '';
    }

    final payload = <String, dynamic>{
      'v': 1,
      'kind': kind,
      'data': data,
    };
    if (kind == 'mcq' && text != null && text.trim().isNotEmpty) {
      payload['text'] = text;
    }
    return jsonEncode(payload);
  }

  /// Compatibility reader for tagged envelope and legacy drafts.
  static ExamDraftResult deserialize(
    String? raw, {
    required String assignmentType,
    required bool hasOptions,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return ExamDraftResult(kind: assignmentType);
    }

    final trimmed = raw.trim();

    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          // Multi-question coding / mixed envelope (v: 2)
          if (decoded['kind'] == 'coding_multi' ||
              decoded['kind'] == 'mixed') {
            final rawAnswers = decoded['answers'];
            final codingMap = <int, Map<String, String>>{};
            if (rawAnswers is Map) {
              rawAnswers.forEach((k, v) {
                final idx = int.tryParse(k.toString());
                if (idx != null && v is Map) {
                  final vType = v['type']?.toString() ?? 'coding';
                  if (vType == 'coding' || v.containsKey('code')) {
                    codingMap[idx] = {
                      'language': v['language']?.toString() ?? 'python',
                      'code': v['code']?.toString() ?? '',
                    };
                  }
                }
              });
            }
            return ExamDraftResult(
              kind: 'coding_multi',
              codingAnswers: codingMap,
              text: decoded['text']?.toString(),
              code: codingMap[0]?['code'],
            );
          }

          // Tagged envelope format: {"v": 1, "kind": "...", "data": ...}
          if (decoded.containsKey('v') && decoded.containsKey('kind')) {
            final kind = decoded['kind']?.toString() ?? assignmentType;
            final data = decoded['data'];

            if (kind == 'mcq' && data is Map) {
              final answers = <int, int>{};
              data.forEach((k, v) {
                final intKey = int.tryParse(k.toString());
                final intVal = int.tryParse(v.toString());
                if (intKey != null && intVal != null) {
                  answers[intKey] = intVal;
                }
              });
              return ExamDraftResult(
                kind: 'mcq',
                mcqAnswers: answers,
                text: decoded['text']?.toString(),
              );
            } else if (kind == 'programming') {
              return ExamDraftResult(
                  kind: 'programming', code: data?.toString() ?? '');
            } else if (kind == 'file') {
              return ExamDraftResult(
                  kind: 'file', fileName: data?.toString());
            } else {
              return ExamDraftResult(
                  kind: 'text', text: data?.toString() ?? '');
            }
          }

          // Legacy JSON map {"0": 1, "1": 2} for MCQ
          if (assignmentType == 'mcq' && hasOptions) {
            final answers = <int, int>{};
            var allNumeric = true;
            decoded.forEach((k, v) {
              final intKey = int.tryParse(k.toString());
              final intVal = int.tryParse(v.toString());
              if (intKey != null && intVal != null) {
                answers[intKey] = intVal;
              } else {
                allNumeric = false;
              }
            });
            if (allNumeric && answers.isNotEmpty) {
              return ExamDraftResult(kind: 'mcq', mcqAnswers: answers);
            }
          }

          if (!hasOptions || assignmentType != 'mcq') {
            return ExamDraftResult(kind: 'text', text: raw);
          }
        }
      } catch (_) {
        // Fall through to raw string treatment
      }
    }

    if (assignmentType == 'mcq') {
      if (!hasOptions) {
        return ExamDraftResult(kind: 'text', text: raw);
      }
      return ExamDraftResult(kind: 'mcq');
    } else if (assignmentType == 'programming') {
      return ExamDraftResult(kind: 'programming', code: raw);
    } else if (assignmentType == 'file') {
      return ExamDraftResult(kind: 'file', fileName: raw);
    } else {
      return ExamDraftResult(kind: 'text', text: raw);
    }
  }
}
