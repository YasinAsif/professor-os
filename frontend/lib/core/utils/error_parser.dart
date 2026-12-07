/// ProfessorOS – Error message parser.
/// Converts raw DioException/error objects into user-friendly strings.

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class ErrorParser {
  ErrorParser._();

  static String parse(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final detail = data['detail'];
        if (detail is String && detail.isNotEmpty) return detail;
        if (detail is List && detail.isNotEmpty) {
          return detail
              .map((e) => e is Map && e['msg'] != null
                  ? e['msg'].toString().replaceFirst('Value error, ', '')
                  : 'Some fields are invalid.')
              .toSet()
              .join(' ');
        }
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return 'Connection timed out. Check your network and try again.';
        case DioExceptionType.connectionError:
          return 'Could not reach the server. Check your network connection.';
        case DioExceptionType.badResponse:
          final code = error.response?.statusCode ?? 0;
          if (code == 401) return 'Session expired. Please log in again.';
          if (code == 403) return 'You do not have permission to do this.';
          if (code == 404) return 'The requested resource was not found.';
          if (code == 429)
            return 'Too many requests. Please wait and try again.';
          if (code >= 500) return 'Server error. Please try again later.';
          if (code == 400 || code == 409 || code == 422) {
            return 'Some of the information is not valid. Please check and try again.';
          }
          return 'Something went wrong (code $code). Please try again.';
        default:
          return 'Could not reach the server. Please try again.';
      }
    }
    // Only plain `Exception('message')` carries a message meant for people.
    // Anything else (TypeError, StateError, ...) is a code bug: keep the
    // technical text in the debug log, show a calm message to the user.
    final msg = error.toString();
    if (msg.startsWith('Exception: ') && msg.length > 11) {
      return msg.substring(11).trim();
    }
    debugPrint('ErrorParser: unexpected error: $msg');
    return genericMessage;
  }

  static const genericMessage = 'Something went wrong. Please try again.';
}
