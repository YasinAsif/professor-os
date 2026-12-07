import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/features/courses/utils/mark_validation.dart';

void main() {
  group('validateMark', () {
    test('accepts zero and the assignment maximum', () {
      expect(validateMark('0', 10), isNull);
      expect(validateMark('10', 10), isNull);
      expect(validateMark('7.5', 10), isNull);
    });

    test('requires a mark', () {
      expect(validateMark('  ', 10), 'Enter a mark.');
    });

    test('rejects invalid, non-finite, negative, and over-maximum marks', () {
      expect(validateMark('abc', 10), 'Enter a valid number.');
      expect(validateMark('NaN', 10), 'Enter a valid number.');
      expect(validateMark('-0.1', 10), 'Mark must be 0 or higher.');
      expect(validateMark('10.01', 10), 'Mark cannot exceed 10.');
    });
  });
}
