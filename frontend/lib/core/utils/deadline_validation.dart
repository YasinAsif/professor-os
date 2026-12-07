String? validateAssignmentDeadline(DateTime? deadline,
    {required DateTime now}) {
  if (deadline == null || !deadline.isBefore(now)) return null;
  return 'Due date and time must be now or later.';
}
