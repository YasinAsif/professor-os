/// Wording shared by every screen that names a class or a quiz.

/// "Software Engineering  •  Section BSSE-6A", or just the section when no
/// department is known.
String classLabel(Map course) => [
      (course['departments'] as List? ?? const []).join(' and '),
      '${course['section'] ?? 'Section A'}',
    ].where((s) => s.isNotEmpty).join('  •  ');

/// "Extra quiz" or "Practice quiz"; null for work that counts normally.
String? countingLabel(Map assignment) => switch (assignment['counting']) {
      'extra' => 'Extra quiz',
      'practice' => 'Practice quiz',
      _ => null,
    };
