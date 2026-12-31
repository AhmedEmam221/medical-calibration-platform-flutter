import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'model.dart';

const demo = bool.fromEnvironment('DEMO_MODE');
const base = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);
String endpoint(String value, {bool debug = kDebugMode}) {
  final uri = Uri.parse(value.replaceAll(RegExp(r'/+$'), ''));
  if (uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !(uri.scheme == 'https' ||
          debug &&
              uri.scheme == 'http' &&
              RegExp(
                r'^(localhost|127\.0\.0\.1|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+)$',
              ).hasMatch(uri.host))) {
    throw Fault(0, 'Use HTTPS or a local debug address');
  }
  return '${uri.toString().replaceAll(RegExp(r"(/api/v1)+$"), "")}/api/v1';
}

class Fault implements Exception {
  final int status;
  final String code;
  final Json fields;
  Fault(this.status, this.code, [this.fields = const {}]);
  @override
  String toString() => switch (status) {
    401 => 'Sign in again · $code',
    403 =>
      code == 'ACCOUNT_DISABLED' ? 'Account disabled' : 'Access denied · $code',
    404 => 'Record unavailable',
    409 => 'Conflict · $code',
    422 => 'Check entries · $code',
    429 => 'Too many requests. Retry later.',
    _ => code,
  };
}

class Api {
  final String url;
  final http.Client client;
  String? token;
  void Function()? expired;
  Api(this.url, [http.Client? transport]) : client = transport ?? http.Client();
  Future<Json> call(
    String path, {
    String method = 'GET',
    Json? body,
    Map<String, String>? query,
    String? filename,
    List<int>? bytes,
    bool binary = false,
  }) async {
    final uri = Uri.parse('$url/$path').replace(queryParameters: query);
    final http.BaseRequest request;
    if (filename != null) {
      request = http.MultipartRequest('POST', uri)
        ..fields.addAll(body!.cast<String, String>())
        ..files.add(
          http.MultipartFile.fromBytes('file', bytes!, filename: filename),
        );
    } else {
      final req = http.Request(method, uri);
      if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      request = req;
    }
    request.followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      final status = response.statusCode;
      if (status == 401 && token != null) expired?.call();
      if (binary && status == 200) {
        return {'data': Uint8List.fromList(response.bodyBytes)};
      }
      Json j = {};
      try {
        j = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
      } catch (_) {
        throw Fault(status, 'Unexpected response ($status)');
      }
      if (status >= 300 || j['success'] != true) {
        final error = j['error'];
        if (error?['code'] == 'ACCOUNT_DISABLED' && token != null) {
          expired?.call();
        }
        throw Fault(
          status,
          error?['code'] ?? 'HTTP $status',
          error?['details'] is Json ? error['details'] : {},
        );
      }
      return j;
    } on Fault {
      rethrow;
    } catch (_) {
      throw Fault(0, 'Network unavailable. Retry when connected.');
    }
  }

  Future<List<Json>> tasks(Map<String, String> filters) async {
    final all = <Json>[];
    for (int page = 1; ; page++) {
      final res = await call(
        'engineer/tasks',
        query: {...filters, 'page': '$page', 'per_page': '100'},
      );
      all.addAll(rows(res['data']));
      if (page >= (res['meta']['last_page'] as int)) return all;
    }
  }

  Future<Json> get(String path) async => (await call(path))['data'];
  Future<Json> post(String path, [Json? body]) async =>
      (await call(path, method: 'POST', body: body))['data'] ?? {};
  Future<Json> login(String email, String password) async {
    final data = await post('auth/login', {
      'email': email,
      'password': password,
      'device_name': 'MedCalibrate Android',
    });
    token = data['token'];
    final user = await get('auth/me');
    if (user['role'] != 'field_engineer' || user['is_active'] != true) {
      try {
        await post('auth/logout');
      } catch (_) {}
      token = null;
      throw Fault(403, 'Field engineers only');
    }
    return {'id': user['id'], 'name': user['name'], 'token': token};
  }
}
