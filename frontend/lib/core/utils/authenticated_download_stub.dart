import 'package:url_launcher/url_launcher.dart';

import '../network/api_constants.dart';
import '../network/dio_client.dart';

/// Fallback download helper for non-web platforms.
Future<bool> performAuthenticatedDownload(
  String apiPath, {
  required String fallbackFilename,
}) async {
  // shortcut: non-web platforms use external launchUrl until mobile file-saver or short-lived download-ticket endpoint is added
  final token = await DioClient.getAccessToken();
  if (token == null || token.isEmpty) return false;
  final sep = apiPath.contains('?') ? '&' : '?';
  final url = Uri.parse('${ApiConstants.baseUrl}$apiPath${sep}token=$token');
  if (await canLaunchUrl(url)) {
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }
  return false;
}
