import 'authenticated_download_stub.dart'
    if (dart.library.js_interop) 'authenticated_download_web.dart';

/// Downloads a protected backend asset using Bearer authentication on Web
/// (avoiding JWT exposure in URL query strings).
Future<bool> downloadAuthenticatedFile(
  String apiPath, {
  required String fallbackFilename,
}) {
  return performAuthenticatedDownload(
    apiPath,
    fallbackFilename: fallbackFilename,
  );
}
