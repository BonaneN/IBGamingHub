import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiResponse {
  const ApiResponse({required this.ok, this.data = const {}, this.error, this.code, this.offline = false});
  final bool ok;
  final Map<String, dynamic> data;
  final String? error;
  final String? code; // 'auth' | 'locked' | 'pin' | 'rule' | 'server' | null
  final bool offline; // could not reach the server

  bool get isAuthError => code == 'auth';

  static ApiResponse offlineWith(String msg) => ApiResponse(ok: false, error: msg, offline: true);
}

abstract class RemoteApi {
  Future<ApiResponse> call(String action, [Map<String, Object?> body = const {}]);
}

/// Talks to the server (one POST endpoint, JSON in and out).
class HttpApi implements RemoteApi {
  HttpApi({required this.url, required this.token, http.Client? client, this.timeout = const Duration(seconds: 25)})
      : _client = client ?? http.Client();

  final Uri url;
  final String? Function() token;
  final http.Client _client;
  final Duration timeout;

  @override
  Future<ApiResponse> call(String action, [Map<String, Object?> body = const {}]) async {
    try {
      final res = await _client
          .post(url, headers: {'Content-Type': 'application/json'}, body: jsonEncode({'action': action, 'token': token(), ...body}))
          .timeout(timeout);
      final map = jsonDecode(utf8.decode(res.bodyBytes));
      if (map is! Map<String, dynamic>) return const ApiResponse(ok: false, error: 'Unexpected answer from the server.', code: 'server');
      if (res.statusCode >= 500 && map['error'] == null) return const ApiResponse(ok: false, error: 'The server had a problem. Try again.', code: 'server');
      return ApiResponse(ok: map['ok'] == true, data: map, error: map['error'] as String?, code: map['code'] as String?);
    } on TimeoutException {
      return ApiResponse.offlineWith('This is taking too long. Check your connection.');
    } on FormatException {
      return const ApiResponse(ok: false, error: 'The server did not answer properly. Try again in a moment.', code: 'server');
    } catch (_) {
      return ApiResponse.offlineWith('No connection. Check your internet and try again.');
    }
  }
}
