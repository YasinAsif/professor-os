import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/utils/deadline_validation.dart';

void main() {
  final now = DateTime(2026, 12, 4, 12, 30);

  test('optional deadline stays valid when omitted', () {
    expect(validateAssignmentDeadline(null, now: now), isNull);
  });

  test('future deadline stays valid', () {
    expect(
      validateAssignmentDeadline(DateTime(2026, 12, 4, 12, 31), now: now),
      isNull,
    );
  });

  test('same-day deadline before current time is rejected', () {
    expect(
      validateAssignmentDeadline(DateTime(2026, 12, 4, 12, 29), now: now),
      'Due date and time must be now or later.',
    );
  });

  test('past-day deadline is rejected', () {
    expect(
      validateAssignmentDeadline(DateTime(2026, 12, 3, 23, 59), now: now),
      'Due date and time must be now or later.',
    );
  });

  test('deadline exactly at now remains valid for the submission boundary', () {
    expect(validateAssignmentDeadline(now, now: now), isNull);
  });
}
