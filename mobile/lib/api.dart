import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ApiException implements Exception {
  final String message;
  final int status;
  ApiException(this.message, [this.status = 0]);
  @override
  String toString() => message;
}

class Api {
  static const defaultBase = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
  String base = defaultBase;
  final storage = const FlutterSecureStorage();
  final http.Client client = http.Client();
  String? token;
  Map<String, dynamic>? user;
  Map<String, dynamic> config = {};
  Uri uri(String path) =>
      Uri.parse('${base.replaceAll(RegExp(r'/$'), '')}$path');
  Map<String, String> get headers => {
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<void> init() async {
    base = await storage.read(key: 'server') ?? defaultBase;
    config = Map<String, dynamic>.from(await call('GET', '/config') as Map);
    token = await storage.read(key: 'session');
    if (token != null) {
      try {
        user = Map<String, dynamic>.from(await call('GET', '/me') as Map);
      } on ApiException catch (e) {
        if (e.status == 401) {
          await clear();
        } else {
          rethrow;
        }
      }
    }
  }

  static String normalizeServerUrl(
    String value, {
    bool requireHttps = kReleaseMode,
  }) {
    final parsed = Uri.tryParse(value.trim());
    if (parsed == null ||
        !parsed.hasAuthority ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        (parsed.path.isNotEmpty && parsed.path != '/') ||
        !['http', 'https'].contains(parsed.scheme)) {
      throw ApiException(
        'Enter the backend origin only, for example https://beats.example.com.',
      );
    }
    if (requireHttps && parsed.scheme != 'https') {
      throw ApiException('Release builds require an HTTPS server.');
    }
    return parsed.replace(path: '').toString();
  }

  Future<void> changeServer(String value) async {
    final destination = normalizeServerUrl(value);
    if (destination != base) {
      await clear(); // Never send a previous server's session to a new host.
      base = destination;
      config = {};
      await storage.write(key: 'server', value: destination);
    }
  }

  Future<dynamic> call(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      final request = http.Request(method, uri('/api$path'));
      request.headers.addAll({...headers, 'Content-Type': 'application/json'});
      if (body != null) request.body = jsonEncode(body);
      final response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 35)),
      );
      final dynamic parsed =
          response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode >= 400) {
        final detail = parsed is Map ? parsed['detail'] : 'Request failed';
        throw ApiException(
          detail is String ? detail : jsonEncode(detail),
          response.statusCode,
        );
      }
      return parsed;
    } on TimeoutException {
      throw ApiException(
        'Connection timed out. Check your network and try again.',
      );
    } on SocketException {
      throw ApiException('Could not reach GrinoBeats. Check your network.');
    } on http.ClientException {
      throw ApiException('Could not connect to GrinoBeats.');
    }
  }

  Future<void> signIn(
    Map<String, dynamic> body, {
    bool register = false,
  }) async {
    final result = await call(
      'POST',
      register ? '/auth/register' : '/auth/login',
      body,
    ) as Map;
    token = result['token'] as String;
    user = Map<String, dynamic>.from(result['user'] as Map);
    await storage.write(key: 'session', value: token);
  }

  Future<void> clear() async {
    token = null;
    user = null;
    await storage.delete(key: 'session');
  }

  Future<void> logout() async {
    try {
      await call('POST', '/auth/logout');
    } finally {
      await clear();
    }
  }

  Future<void> upload(String id, String kind, PlatformFile file) async {
    final request = http.MultipartRequest(
      'POST',
      uri('/api/producer/beats/$id/asset'),
    );
    request.headers.addAll(headers);
    request.fields['kind'] = kind;
    if (file.path != null) {
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path!,
          filename: file.name,
        ),
      );
    } else if (file.bytes != null) {
      request.files.add(
        http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name),
      );
    } else {
      throw ApiException(
        'Could not read this file. Pick it again from your device.',
      );
    }
    final response = await http.Response.fromStream(
      await client.send(request).timeout(const Duration(minutes: 8)),
    );
    if (response.statusCode >= 400) {
      final body = jsonDecode(response.body) as Map;
      throw ApiException(body['detail'].toString(), response.statusCode);
    }
  }

  Future<void> uploadProfileImage(PlatformFile file) async {
    final request = http.MultipartRequest(
      'POST',
      uri('/api/me/profile-image'),
    );
    request.headers.addAll(headers);
    if (file.path != null) {
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          file.path!,
          filename: file.name,
        ),
      );
    } else if (file.bytes != null) {
      request.files.add(
        http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name),
      );
    } else {
      throw ApiException(
        'Could not read this image. Pick it again from your device.',
      );
    }
    final response = await http.Response.fromStream(
      await client.send(request).timeout(const Duration(minutes: 2)),
    );
    if (response.statusCode >= 400) {
      final body = jsonDecode(response.body) as Map;
      throw ApiException(body['detail'].toString(), response.statusCode);
    }
    user = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Uint8List> download(String id, {bool pdf = false}) async {
    final response = await client
        .get(
          uri('/api/orders/$id/${pdf ? 'licence.pdf' : 'download'}'),
          headers: headers,
        )
        .timeout(const Duration(minutes: 5));
    if (response.statusCode != 200) {
      throw ApiException('Download unavailable. Check your payment status.');
    }
    return response.bodyBytes;
  }

  void dispose() {
    client.close();
  }
}
