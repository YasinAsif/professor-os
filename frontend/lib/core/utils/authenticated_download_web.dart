import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:web/web.dart' as web;

import '../network/dio_client.dart';

String? _extractFilename(Headers headers) {
  final disposition = headers.value('content-disposition');
  if (disposition == null || disposition.isEmpty) return null;
  final utf8Match = RegExp(
    r"filename\*=UTF-8''([^;\r\n]+)",
    caseSensitive: false,
  ).firstMatch(disposition);
  if (utf8Match != null) {
    final decoded = Uri.decodeComponent(utf8Match.group(1)!.trim());
    if (decoded.isNotEmpty) return decoded;
  }
  final quotedMatch = RegExp(
    r'filename="?([^";\r\n]+)"?',
    caseSensitive: false,
  ).firstMatch(disposition);
  final raw = quotedMatch?.group(1)?.trim();
  return (raw != null && raw.isNotEmpty) ? raw : null;
}

/// Fetches binary bytes via `DioClient` (with Bearer header + 401 refresh)
/// and triggers a browser Blob download so JWTs never appear in URLs.
Future<bool> performAuthenticatedDownload(
  String apiPath, {
  required String fallbackFilename,
}) async {
  final response = await DioClient.instance.get<List<int>>(
    apiPath,
    options: Options(responseType: ResponseType.bytes),
  );
  final bytes = response.data;
  if (bytes == null) return false;

  final contentType =
      response.headers.value('content-type') ?? 'application/octet-stream';
  final filename = _extractFilename(response.headers) ?? fallbackFilename;

  final uint8 = Uint8List.fromList(bytes);
  final blob = web.Blob(
    <JSAny>[uint8.toJS].toJS,
    web.BlobPropertyBag(type: contentType),
  );
  final blobUrl = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = blobUrl
    ..download = filename
    ..style.display = 'none';

  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(blobUrl);
  return true;
}
