import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/courses/utils/exam_draft_serializer.dart';
import 'package:professor_os/features/courses/utils/mcq_parser.dart';

void main() {
  test('ExamDraftSerializer round-trips coding_multi and mixed text answers', () {
    final serialized = ExamDraftSerializer.serialize(
      assignmentType: 'text',
      hasOptions: false,
      text: 'Question 1: Explain deadlock.\nFour Coffman conditions.',
      codingAnswers: {
        1: {'language': 'c', 'code': '#include <pthread.h>\nint main(){return 0;}'},
        2: {'language': 'python', 'code': 'print(42)'},
      },
    );

    final restored = ExamDraftSerializer.deserialize(
      serialized,
      assignmentType: 'text',
      hasOptions: false,
    );

    expect(restored.kind, 'coding_multi');
    expect(restored.text, contains('Four Coffman conditions.'));
    expect(restored.codingAnswers[1]?['language'], 'c');
    expect(restored.codingAnswers[1]?['code'], contains('pthread.h'));
    expect(restored.codingAnswers[2]?['language'], 'python');
    expect(restored.codingAnswers[2]?['code'], 'print(42)');
  });

  test('ExamDraftSerializer preserves legacy single-string programming drafts', () {
    final restored = ExamDraftSerializer.deserialize(
      'int main() { return 0; }',
      assignmentType: 'programming',
      hasOptions: false,
    );
    expect(restored.kind, 'programming');
    expect(restored.code, 'int main() { return 0; }');
  });

  test('parseAllExamQuestions & parseCodingQuestions keep mixed order and isolate text questions', () {
    final desc = jsonEncode({
      'type': 'text',
      'category': 'midterm',
      'questions': [
        {'type': 'text', 'question': 'Explain virtual memory.', 'marks': 5.0},
        {
          'type': 'coding',
          'question': 'Implement producer-consumer.',
          'marks': 5.0,
          'allowed_languages': ['c', 'python'],
          'execution_profile': 'systems_os',
        },
        {'type': 'text', 'question': 'Explain paging.', 'marks': 5.0},
        {
          'type': 'coding',
          'question': 'Implement round robin.',
          'marks': 5.0,
          'allowed_languages': ['cpp'],
        },
      ],
    });

    final all = parseAllExamQuestions(desc);
    final codingOnly = parseCodingQuestions(desc);
    final textOnly = parseStructuredExamQuestions(desc);

    expect(all.length, 4);
    expect(all.map((q) => q['resolved_type']).toList(),
        ['text', 'coding', 'text', 'coding']);

    expect(codingOnly.length, 2);
    expect(codingOnly[0]['question_index'], 1);
    expect(codingOnly[1]['question_index'], 3);

    // Written-only parser must exclude coding questions
    expect(textOnly.length, 2);
    expect(textOnly[0]['question'], 'Explain virtual memory.');
    expect(textOnly[1]['question'], 'Explain paging.');
  });
}
