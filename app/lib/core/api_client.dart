import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'storage.dart';

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.details]);
  final int status;
  final String code;
  final String message;
  final Object? details;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}

/// Thin JSON client with transparent refresh-token rotation.
class ApiClient {
  ApiClient({required this.storage, required this.baseUrl});

  final AppStorage storage;
  String baseUrl;
  String? accessToken;
  String? refreshToken;

  /// Called after a refresh so the app can persist the rotated tokens.
  Future<void> Function(String accessToken, String refreshToken)? onTokensRefreshed;
  Future<void> Function()? onSessionExpired;

  final http.Client _client = http.Client();

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(baseUrl);
    final normalized = path.startsWith('/') ? path : '/$path';
    return base.replace(
      path: '${base.path}/api$normalized'.replaceAll('//api', '/api'),
      queryParameters: query,
    );
  }

  Map<String, String> _headers({bool auth = true}) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (auth && accessToken != null) 'Authorization': 'Bearer $accessToken',
      };

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async {
    final result = await _request('GET', path, query: query);
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) async {
    final result = await _request('POST', path, body: body);
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> patch(String path, [Map<String, dynamic>? body]) async {
    final result = await _request('PATCH', path, body: body);
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> put(String path, [Map<String, dynamic>? body]) async {
    final result = await _request('PUT', path, body: body);
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  Future<void> delete(String path) => _request('DELETE', path);

  Future<Map<String, dynamic>> refreshSession() async {
    if (refreshToken == null) {
      throw ApiException(401, 'NO_REFRESH', 'Please sign in again');
    }
    final response = await _send(
      'POST',
      '/auth/refresh',
      body: {'refreshToken': refreshToken},
      auth: false,
    );
    final payload = _decode(response);
    _applyTokens(payload);
    return payload;
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool retry = true,
  }) async {
    var response = await _send(method, path, body: body, query: query);
    if (response.statusCode == 401 && retry && !path.startsWith('/auth/')) {
      try {
        await refreshSession();
      } catch (_) {
        await onSessionExpired?.call();
        throw ApiException(401, 'SESSION_EXPIRED', 'Your session expired, please sign in again');
      }
      response = await _send(method, path, body: body, query: query);
    }
    return _decode(response);
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool auth = true,
  }) async {
    final uri = _uri(path, query);
    final headers = _headers(auth: auth);
    final encoded = body == null ? null : jsonEncode(body);
    try {
      final future = switch (method) {
        'GET' => _client.get(uri, headers: headers),
        'POST' => _client.post(uri, headers: headers, body: encoded),
        'PATCH' => _client.patch(uri, headers: headers, body: encoded),
        'PUT' => _client.put(uri, headers: headers, body: encoded),
        'DELETE' => _client.delete(uri, headers: headers),
        _ => throw ArgumentError('Unsupported method $method'),
      };
      return await future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ApiException(0, 'TIMEOUT', 'The server took too long to respond');
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(0, 'NETWORK', 'Cannot reach the server. Check your connection.');
    }
  }

  dynamic _decode(http.Response response) {
    final text = response.body;
    dynamic payload;
    if (text.isNotEmpty) {
      try {
        payload = jsonDecode(text);
      } catch (_) {
        payload = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return payload;
    }
    final error = payload is Map ? payload['error'] : null;
    throw ApiException(
      response.statusCode,
      error is Map ? (error['code'] as String? ?? 'ERROR') : 'ERROR',
      error is Map ? (error['message'] as String? ?? 'Request failed') : 'Request failed (${response.statusCode})',
      error is Map ? error['details'] : null,
    );
  }

  void _applyTokens(dynamic payload) {
    if (payload is! Map) return;
    final tokens = payload['tokens'];
    if (tokens is! Map) return;
    final access = tokens['accessToken'] as String?;
    final refresh = tokens['refreshToken'] as String?;
    if (access == null || refresh == null) return;
    accessToken = access;
    refreshToken = refresh;
    unawaited(onTokensRefreshed?.call(access, refresh) ?? Future.value());
  }

  void close() => _client.close();
}
