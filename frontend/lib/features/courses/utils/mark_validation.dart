/// Validates an entered mark against the assignment's own score scale.
String? validateMark(String raw, double maxMarks) {
  final text = raw.trim();
  if (text.isEmpty) return 'Enter a mark.';

  final score = double.tryParse(text);
  if (score == null || !score.isFinite) return 'Enter a valid number.';
  if (score < 0) return 'Mark must be 0 or higher.';
  if (!maxMarks.isFinite || maxMarks <= 0) {
    return 'This assignment has an invalid maximum mark.';
  }
  if (score > maxMarks) {
    final maximum = maxMarks == maxMarks.roundToDouble()
        ? maxMarks.toStringAsFixed(0)
        : maxMarks.toString();
    return 'Mark cannot exceed $maximum.';
  }
  return null;
}
