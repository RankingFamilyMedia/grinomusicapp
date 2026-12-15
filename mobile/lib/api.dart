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

const instrumentalAccounts = {'rankingfamily', 'grinomusic'};

class Api {
  static const defaultBase = String.fromEnvironment(
    'API_URL',
    // Do not silently use the GrinoMusic website as the GrinoBeats API.
    // Keep the production release safe even if a build command omits the
    // dart-define. A user update must not open with an empty catalogue.
    defaultValue: 'https://beats.grinomusic.org',
  );
  static const grinoMusicDefault = String.fromEnvironment(
    'GRINOMUSIC_URL',
    defaultValue: 'https://grinomusic.org',
  );
  String base = defaultBase;
  String grinoMusicBase = grinoMusicDefault;
  final storage = const FlutterSecureStorage();
  final http.Client client = http.Client();
  String? token;
  Map<String, dynamic>? user;
  Map<String, dynamic> config = {};
  Uri uri(String path) =>
      Uri.parse('${base.replaceAll(RegExp(r'/$'), '')}$path');
  Uri grinoMusicUri(String path) => Uri.parse(
        '${grinoMusicBase.replaceAll(RegExp(r'/$'), '')}$path',
      );
  Map<String, String> get headers => {
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<void> init() async {
    final savedServer = await storage.read(key: 'server');
    base = savedServer ?? defaultBase;
    // Older releases were mistakenly pointed at the GrinoMusic website rather
    // than the deployed GrinoBeats API. Migrate that persisted setting so an
    // in-place Play Store update does not keep requesting an empty catalogue.
    if (defaultBase == 'https://beats.grinomusic.org' &&
        (savedServer == 'https://grinomusic.org' ||
            savedServer == 'https://grinomusic.org/')) {
      base = defaultBase;
      await storage.write(key: 'server', value: defaultBase);
      await clear();
    }
    if (base.trim().isEmpty) {
      throw ApiException(
        'The GrinoBeats API address is not configured. Please update the app or contact support.',
      );
    }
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
      final dynamic parsed = _decodeResponse(response);
      if (response.statusCode >= 400) {
        if (parsed is! Map &&
            (response.statusCode == 403 || response.statusCode == 419)) {
          throw ApiException(
            'The configured server rejected the GrinoBeats API request. '
            'Use the deployed GrinoBeats backend URL, not the GrinoMusic website.',
            response.statusCode,
          );
        }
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

  Future<Map<String, dynamic>> nativeCatalogue({String query = ''}) async {
    final target = grinoMusicUri('/native/catalog').replace(
      queryParameters: <String, String>{
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'offset': '0',
      },
    );
    return _nativeMap(target);
  }

  Future<Map<String, dynamic>> initialNotification() async {
    final result = await call('GET', '/notifications/initial');
    if (result is! Map) {
      throw ApiException('The notification response was invalid.');
    }
    return Map<String, dynamic>.from(result);
  }

  Future<List<Map<String, dynamic>>> nativeInstrumentals({
    String query = '',
  }) async {
    // The main platform catalogue contains songs and beats. Request the
    // Instrumentals search set, then enforce the category locally so ordinary
    // songs can never appear in the beat marketplace feed.
    final result = await nativeCatalogue(query: 'instrumentals');
    final needle = query.trim().toLowerCase();
    return (result['tracks'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .where(_isInstrumental)
        .where((row) => needle.isEmpty || _matches(row, needle))
        .toList();
  }

  Future<List<Map<String, dynamic>>> nativeSpotlight() async {
    final result = await _nativeMap(grinoMusicUri('/native/spotlight'));
    return (result['tracks'] as List? ?? [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> nativeInstrumentalSpotlight() async {
    final rows = await nativeSpotlight();
    return rows.where(_isInstrumental).toList();
  }

  bool _isInstrumental(Map<String, dynamic> row) {
    final account = (row['artist']?.toString() ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final labels = [row['genre'], row['category'], row['type']]
        .map((value) => value?.toString().trim().toLowerCase() ?? '')
        .where((value) => value.isNotEmpty);
    return instrumentalAccounts.contains(account) &&
        labels.any((value) => value.contains('instrumental'));
  }

  bool _matches(Map<String, dynamic> row, String needle) {
    final tags = row['tags'] is List ? row['tags'] as List : const [];
    final values = [
      row['title'],
      row['artist'],
      row['genre'],
      row['category'],
      row['type'],
      ...tags,
    ];
    return values.any(
      (value) => value?.toString().toLowerCase().contains(needle) ?? false,
    );
  }

  Future<Map<String, dynamic>> _nativeMap(Uri target) async {
    try {
      final response = await client
          .get(target, headers: headers)
          .timeout(const Duration(seconds: 35));
      final dynamic parsed = _decodeResponse(response);
      if (response.statusCode >= 400) {
        final detail = parsed is Map ? parsed['detail'] : 'Request failed';
        throw ApiException(
          detail is String ? detail : jsonEncode(detail),
          response.statusCode,
        );
      }
      if (parsed is! Map) {
        throw ApiException('The GrinoMusic response was invalid.');
      }
      return Map<String, dynamic>.from(parsed);
    } on TimeoutException {
      throw ApiException('GrinoMusic catalogue timed out.');
    } on SocketException {
      throw ApiException('Could not reach the GrinoMusic catalogue.');
    } on http.ClientException {
      throw ApiException('Could not connect to the GrinoMusic catalogue.');
    }
  }

  dynamic _decodeResponse(http.Response response) {
    if (response.body.trim().isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      final body = response.body.trimLeft().toLowerCase();
      if (body.startsWith('<!doctype html') || body.startsWith('<html')) {
        throw ApiException(
          'The configured server returned a web page instead of the GrinoBeats API. '
          'Connect this release to the deployed GrinoBeats HTTPS backend.',
          response.statusCode,
        );
      }
      throw ApiException(
        'The GrinoBeats server returned an invalid response. Try again later.',
        response.statusCode,
      );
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
    );
    if (result is! Map ||
        result['token'] is! String ||
        result['user'] is! Map) {
      throw ApiException(
        'The GrinoBeats authentication service returned an incomplete response. '
        'Check the configured backend and try again.',
      );
    }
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
      dynamic body;
      try {
        body = _decodeResponse(response);
      } catch (e) {
        throw ApiException(e.toString(), response.statusCode);
      }
      final detail = body is Map ? body['detail'] : null;
      throw ApiException(
        detail is String
            ? detail
            : 'The server rejected this upload. Try again with a smaller, valid file.',
        response.statusCode,
      );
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
      dynamic body;
      try {
        body = _decodeResponse(response);
      } catch (e) {
        throw ApiException(e.toString(), response.statusCode);
      }
      final detail = body is Map ? body['detail'] : null;
      throw ApiException(
        detail is String
            ? detail
            : 'The server rejected this profile image. Use a PNG or JPEG and try again.',
        response.statusCode,
      );
    }
    final decoded = _decodeResponse(response);
    if (decoded is! Map) {
      throw ApiException('The profile response was invalid.');
    }
    user = Map<String, dynamic>.from(decoded);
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
