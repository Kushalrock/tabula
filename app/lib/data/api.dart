import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiError implements Exception {
  final int status;
  final String message;
  final Map<String, dynamic> body;
  ApiError(this.status, this.message, [this.body = const {}]);
  @override
  String toString() => message;
}

/// Talks to the Tabula server. Server address and session token live in secure storage.
class Api {
  static const _storage = FlutterSecureStorage();
  String? baseUrl;
  String? token;

  Future<void> load() async {
    baseUrl = await _storage.read(key: 'server');
    token = await _storage.read(key: 'token');
  }

  Future<void> save() async {
    await _storage.write(key: 'server', value: baseUrl);
    if (token == null) {
      await _storage.delete(key: 'token');
    } else {
      await _storage.write(key: 'token', value: token);
    }
  }

  Future<Map<String, dynamic>> call(String path, {String? method, Object? body}) async {
    if (baseUrl == null) throw ApiError(0, 'No server set');
    final uri = Uri.parse('${baseUrl!.replaceAll(RegExp(r'/+$'), '')}/api$path');
    final headers = {
      if (body != null) 'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    final m = method ?? (body != null ? 'POST' : 'GET');
    final http.Response res;
    try {
      final req = http.Request(m, uri)..headers.addAll(headers);
      if (body != null) req.body = jsonEncode(body);
      res = await http.Response.fromStream(await req.send()).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError(0, 'Could not reach the server.');
    }
    Map<String, dynamic> json;
    try {
      json = res.body.isEmpty ? {} : jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      json = {};
    }
    if (res.statusCode >= 400) throw ApiError(res.statusCode, (json['error'] ?? 'Server error ${res.statusCode}').toString(), json);
    return json;
  }
}
