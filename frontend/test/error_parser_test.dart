import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:professor_os/core/utils/error_parser.dart';

DioException _bad(int code, Object? data) {
  final req = RequestOptions(path: '/x');
  return DioException(
    requestOptions: req,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: req, statusCode: code, data: data),
  );
}

void main() {
  test('server detail string is shown as-is', () {
    expect(ErrorParser.parse(_bad(400, {'detail': 'Join code expired.'})),
        'Join code expired.');
  });

  test('validation list shows messages, never raw maps', () {
    final msg = ErrorParser.parse(_bad(422, {
      'detail': [
        {'loc': ['body', 'email'], 'msg': 'Value error, Email is invalid'},
        'garbage',
      ]
    }));
    expect(msg, 'Email is invalid Some fields are invalid.');
    expect(msg, isNot(contains('{')));
  });

  test('status codes without detail get plain-language text', () {
    expect(ErrorParser.parse(_bad(403, null)),
        'You do not have permission to do this.');
    expect(ErrorParser.parse(_bad(422, null)),
        'Some of the information is not valid. Please check and try again.');
    expect(ErrorParser.parse(_bad(418, null)),
        'Something went wrong (code 418). Please try again.');
  });

  test('plain Exception message is kept, code bugs are hidden', () {
    expect(ErrorParser.parse(Exception('Upload too large')), 'Upload too large');
    expect(ErrorParser.parse(TypeError()), ErrorParser.genericMessage);
    expect(ErrorParser.parse(StateError('Bad state: no element')),
        ErrorParser.genericMessage);
    expect(ErrorParser.parse(const FormatException('Unexpected character')),
        ErrorParser.genericMessage);
  });
}
