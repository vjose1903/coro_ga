import 'dart:convert';
import 'dart:io';

/// Checks access to the internet, including when Wi-Fi requires a login.
class InternetConnectionService {
  static const _timeout = Duration(seconds: 4);

  static Future<bool> hasConnection() async {
    // Use a second provider if the first endpoint is unavailable.
    if (await _check(Uri.https('www.google.com', '/generate_204'), 204)) {
      return true;
    }
    return _check(
      Uri.https('www.cloudflare.com', '/cdn-cgi/trace'),
      200,
      expectedContent: 'fl=',
    );
  }

  static Future<bool> _check(
    Uri uri,
    int expectedStatus, {
    String? expectedContent,
  }) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      return await (() async {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        final response = await request.close();
        if (response.statusCode != expectedStatus) return false;
        if (expectedContent == null) return true;
        final body = await utf8.decoder.bind(response).join();
        return body.contains(expectedContent);
      })().timeout(_timeout);
    } on Exception {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
