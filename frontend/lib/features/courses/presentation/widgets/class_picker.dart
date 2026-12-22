/// Choosing a class (e.g. BSCS-6A or BSSE-6A) inside a combined course.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../data/course_repository.dart';

/// Lets the user pick one class; null when they close the dialog.
Future<String?> pickClass(
  BuildContext context, {
  required String title,
  required List<String> classes,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        for (final name in classes)
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(ctx, name),
            child: Text(name, style: const TextStyle(fontSize: 16)),
          ),
      ],
    ),
  );
}

/// Joins a course by code. For a combined class the server asks which class the
/// student belongs to; this asks them and joins again. False if they back out.
Future<bool> joinCourseAskingClass(
  BuildContext context,
  String code, {
  CourseRepository? repository,
}) async {
  final repo = repository ?? CourseRepository();
  try {
    await repo.joinCourse(code);
    return true;
  } on DioException catch (e) {
    final data = e.response?.data;
    final detail = data is Map ? data['detail'] : null;
    if (detail is! Map || detail['sections'] is! List || !context.mounted) {
      rethrow;
    }
    final picked = await pickClass(
      context,
      title: 'Which class are you in?',
      classes: List<String>.from(detail['sections'] as List),
    );
    if (picked == null) return false;
    await repo.joinCourse(code, section: picked);
    return true;
  }
}
