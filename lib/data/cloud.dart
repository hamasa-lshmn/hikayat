import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'cloud_dtos.dart';

export 'cloud_dtos.dart';

class Cloud {
  static const String _apiUrl = String.fromEnvironment('HIKAYAT_API_URL');
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _requestTimeout = Duration(seconds: 30);
  static const Duration _mediaTimeout = Duration(seconds: 60);
  static const int _maxRetries = 2;

  @visibleForTesting
  static String? debugBaseUrlOverride;

  /// Optional HTTPS gateway URL configured by the user at runtime (persisted
  /// in local settings) when `HIKAYAT_API_URL` was not baked into the build.
  static String? runtimeBaseUrl;

  static bool isValidHttpsUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  static String get _baseUrl {
    final runtime = runtimeBaseUrl?.trim();
    final raw = (debugBaseUrlOverride ??
            ((runtime != null && runtime.isNotEmpty) ? runtime : _apiUrl))
        .trim();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  /// Active base URL currently used for cloud requests (empty if unconfigured).
  static String get activeBaseUrl => _baseUrl;

  /// True when a valid HTTPS URL was baked in via `--dart-define=HIKAYAT_API_URL`.
  static bool get hasBuildTimeUrl => isValidHttpsUrl(_apiUrl);

  /// True when an HTTPS API gateway URL is configured (build-time or runtime).
  static bool get configured {
    final override = debugBaseUrlOverride;
    if (override != null && override.trim().isNotEmpty) {
      final uri = Uri.tryParse(override.trim());
      return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty;
    }
    final runtime = runtimeBaseUrl?.trim();
    if (runtime != null && runtime.isNotEmpty) {
      return isValidHttpsUrl(runtime);
    }
    if (_apiUrl.trim().isEmpty) return false;
    return isValidHttpsUrl(_apiUrl);
  }

  /// Calls `GET /health` against [urlOverride] (or the active configured URL)
  /// to verify the Cloudflare Worker is live and reachable before saving.
  static Future<bool> checkHealth([String? urlOverride]) async {
    final raw = (urlOverride ?? _baseUrl).trim();
    if (raw.isEmpty) return false;
    final allowHttp = debugBaseUrlOverride != null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.host.isEmpty) return false;
    if (parsed.scheme != 'https' && !(allowHttp && parsed.scheme == 'http')) {
      return false;
    }
    final clean = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    try {
      final res = await _send(
        method: 'GET',
        uri: Uri.parse('$clean/health'),
        timeout: const Duration(seconds: 8),
        retryable: false,
      );
      if (res.status != 200) return false;
      final data = _decodeJsonResponse(res.status, res.body);
      return data['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  static Uri _endpoint(String path) {
    if (!configured) {
      throw const CloudException('not_configured');
    }
    return Uri.parse('$_baseUrl$path');
  }

  static HttpClient _newClient() {
    final client = HttpClient();
    client.connectionTimeout = _connectTimeout;
    client.userAgent = 'Hikayat-Android/1.0';
    return client;
  }

  static bool _isTransientStatus(int status) =>
      status == 429 || status == 502 || status == 503 || status == 504;

  static Future<({int status, Map<String, String> headers, Uint8List body})> _send({
    required String method,
    required Uri uri,
    String? token,
    Map<String, String>? headers,
    List<int>? body,
    Duration timeout = _requestTimeout,
    bool retryable = true,
  }) async {
    Object? lastErr;
    final attempts = retryable ? (_maxRetries + 1) : 1;

    for (var attempt = 0; attempt < attempts; attempt++) {
      final client = _newClient();
      try {
        final req = await client.openUrl(method, uri).timeout(timeout);
        if (token != null && token.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        headers?.forEach((k, v) => req.headers.set(k, v));
        if (body != null) {
          req.contentLength = body.length;
          req.add(body);
        }
        final res = await req.close().timeout(timeout);
        final builder = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(timeout)) {
          builder.add(chunk);
        }
        final bytes = builder.takeBytes();
        final resHeaders = <String, String>{};
        res.headers.forEach((name, values) {
          if (values.isNotEmpty) resHeaders[name.toLowerCase()] = values.first;
        });

        if (_isTransientStatus(res.statusCode) && attempt + 1 < attempts) {
          await Future<void>.delayed(Duration(milliseconds: 300 * (1 << attempt)));
          continue;
        }
        return (status: res.statusCode, headers: resHeaders, body: bytes);
      } on TimeoutException catch (e) {
        lastErr = e;
      } on SocketException catch (e) {
        lastErr = e;
      } on HttpException catch (e) {
        lastErr = e;
      } on HandshakeException catch (e) {
        // Never silently retry TLS handshake failures.
        throw CloudException('tls_error', message: e.message);
      } finally {
        client.close(force: true);
      }

      if (attempt + 1 < attempts) {
        await Future<void>.delayed(Duration(milliseconds: 300 * (1 << attempt)));
      }
    }

    throw CloudException('network', message: lastErr?.toString());
  }

  static Map<String, Object?> _decodeJsonResponse(
    int status,
    Uint8List body,
  ) {
    Map<String, Object?> data = const {};
    if (body.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(body));
        if (decoded is Map) {
          data = decoded.cast<String, Object?>();
        }
      } catch (_) {}
    }
    final err = data['error'] as String?;
    if (status < 200 || status >= 300 || err != null) {
      throw CloudException(err ?? 'http_$status', statusCode: status);
    }
    return data;
  }

  /// POST /v1/albums — Creates a shared album and returns the owner session.
  static Future<CloudSession> createAlbum({
    required String name,
    required String pubkey,
    required String title,
    required String side,
  }) async {
    final payload = utf8.encode(jsonEncode({
      'name': name,
      'pubkey': pubkey,
      'title': title,
      'side': side,
    }));
    final res = await _send(
      method: 'POST',
      uri: _endpoint('/v1/albums'),
      headers: const {'Content-Type': 'application/json; charset=utf-8'},
      body: payload,
      retryable: false,
    );
    return CloudSession.fromJson(_decodeJsonResponse(res.status, res.body));
  }

  /// POST /v1/albums/join — Joins a shared album by invite code.
  static Future<CloudSession> join({
    required String code,
    required String name,
    required String pubkey,
    String? existingToken,
  }) async {
    final payload = utf8.encode(jsonEncode({
      'code': code,
      'name': name,
      'pubkey': pubkey,
      'existing_token': ?existingToken,
    }));
    final res = await _send(
      method: 'POST',
      uri: _endpoint('/v1/albums/join'),
      headers: const {'Content-Type': 'application/json; charset=utf-8'},
      body: payload,
      retryable: false,
    );
    return CloudSession.fromJson(_decodeJsonResponse(res.status, res.body));
  }

  /// GET /v1/album/state — Fetches album metadata, members, photos, and stories.
  static Future<CloudState> state(String token) async {
    final res = await _send(
      method: 'GET',
      uri: _endpoint('/v1/album/state'),
      token: token,
      retryable: true,
    );
    return CloudState.fromJson(_decodeJsonResponse(res.status, res.body));
  }

  /// POST /v1/album/photos — Uploads binary photo bytes (with SHA-256 verification)
  /// or completes a presigned upload URL flow if returned by the gateway.
  static Future<CloudUploadResult> addPhoto({
    required String token,
    required String sha,
    required int width,
    required int height,
    String? caption,
    DateTime? takenAt,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final headers = <String, String>{
      'Content-Type': contentType,
      'X-Hikayat-Sha256': sha,
      'X-Hikayat-Width': '$width',
      'X-Hikayat-Height': '$height',
      if (caption != null && caption.isNotEmpty)
        'X-Hikayat-Caption-B64': base64Encode(utf8.encode(caption)),
      if (takenAt != null) 'X-Hikayat-Taken-At': takenAt.toUtc().toIso8601String(),
    };
    final res = await _send(
      method: 'POST',
      uri: _endpoint('/v1/album/photos'),
      token: token,
      headers: headers,
      body: bytes,
      timeout: _mediaTimeout,
      retryable: true,
    );
    final data = _decodeJsonResponse(res.status, res.body);
    final uploadUrl = data['upload_url'] as String?;
    if (uploadUrl != null && uploadUrl.isNotEmpty) {
      final putUri = Uri.parse(uploadUrl);
      final putRes = await _send(
        method: 'PUT',
        uri: putUri,
        headers: {'Content-Type': contentType},
        body: bytes,
        timeout: _mediaTimeout,
        retryable: true,
      );
      if (putRes.status < 200 || putRes.status >= 300) {
        throw CloudException('upload_failed', statusCode: putRes.status);
      }
    }
    final id = data['id'] as String?;
    if (id == null || id.isEmpty) {
      throw const CloudException('invalid_response');
    }
    return CloudUploadResult(id: id, sha256: (data['sha256'] as String?) ?? sha);
  }

  /// GET /v1/album/photos/:id — Downloads raw binary photo bytes directly.
  static Future<Uint8List?> photoBytes(String token, String photoId) async {
    final res = await _send(
      method: 'GET',
      uri: _endpoint('/v1/album/photos/${Uri.encodeComponent(photoId)}'),
      token: token,
      timeout: _mediaTimeout,
      retryable: true,
    );
    if (res.status == 404) return null;
    if (res.status < 200 || res.status >= 300) {
      _decodeJsonResponse(res.status, res.body);
    }
    return res.body.isEmpty ? null : res.body;
  }

  /// POST /v1/album/stories — Uploads binary voice story audio (with SHA-256 verification).
  static Future<CloudUploadResult> addStory({
    required String token,
    required String? photoId,
    String? title,
    required int durationMs,
    Uint8List? peaks,
    required Uint8List audioBytes,
    required String sha,
    String contentType = 'audio/mp4',
  }) async {
    final headers = <String, String>{
      'Content-Type': contentType,
      'X-Hikayat-Sha256': sha,
      'X-Hikayat-Duration-Ms': '$durationMs',
      if (photoId != null && photoId.isNotEmpty) 'X-Hikayat-Photo-Id': photoId,
      if (title != null && title.isNotEmpty)
        'X-Hikayat-Title-B64': base64Encode(utf8.encode(title)),
      if (peaks != null && peaks.isNotEmpty)
        'X-Hikayat-Peaks-B64': base64Encode(peaks),
    };
    final res = await _send(
      method: 'POST',
      uri: _endpoint('/v1/album/stories'),
      token: token,
      headers: headers,
      body: audioBytes,
      timeout: _mediaTimeout,
      retryable: true,
    );
    final data = _decodeJsonResponse(res.status, res.body);
    final uploadUrl = data['upload_url'] as String?;
    if (uploadUrl != null && uploadUrl.isNotEmpty) {
      final putRes = await _send(
        method: 'PUT',
        uri: Uri.parse(uploadUrl),
        headers: {'Content-Type': contentType},
        body: audioBytes,
        timeout: _mediaTimeout,
        retryable: true,
      );
      if (putRes.status < 200 || putRes.status >= 300) {
        throw CloudException('upload_failed', statusCode: putRes.status);
      }
    }
    final id = data['id'] as String?;
    if (id == null || id.isEmpty) {
      throw const CloudException('invalid_response');
    }
    return CloudUploadResult(id: id, sha256: (data['sha256'] as String?) ?? sha);
  }

  /// GET /v1/album/stories/:id — Downloads raw binary voice story bytes directly.
  static Future<Uint8List?> storyBytes(String token, String storyId) async {
    final res = await _send(
      method: 'GET',
      uri: _endpoint('/v1/album/stories/${Uri.encodeComponent(storyId)}'),
      token: token,
      timeout: _mediaTimeout,
      retryable: true,
    );
    if (res.status == 404) return null;
    if (res.status < 200 || res.status >= 300) {
      _decodeJsonResponse(res.status, res.body);
    }
    return res.body.isEmpty ? null : res.body;
  }

  /// DELETE /v1/album/photos/:id — Owner-only photo deletion.
  static Future<void> deletePhoto(String token, String photoId) async {
    final res = await _send(
      method: 'DELETE',
      uri: _endpoint('/v1/album/photos/${Uri.encodeComponent(photoId)}'),
      token: token,
      retryable: false,
    );
    _decodeJsonResponse(res.status, res.body);
  }

  /// DELETE /v1/album/stories/:id — Owner-only voice story deletion.
  static Future<void> deleteStory(String token, String storyId) async {
    final res = await _send(
      method: 'DELETE',
      uri: _endpoint('/v1/album/stories/${Uri.encodeComponent(storyId)}'),
      token: token,
      retryable: false,
    );
    _decodeJsonResponse(res.status, res.body);
  }

  /// POST /v1/album/rotate-code — Owner-only invite code rotation.
  static Future<CloudRotatedCode> rotateCode(String token) async {
    final res = await _send(
      method: 'POST',
      uri: _endpoint('/v1/album/rotate-code'),
      token: token,
      retryable: false,
    );
    final data = _decodeJsonResponse(res.status, res.body);
    final code = data['invite_code'] as String?;
    if (code == null || code.isEmpty) {
      throw const CloudException('invalid_response');
    }
    return CloudRotatedCode(
      inviteCode: code,
      inviteExpiresAt: parseCloudDate(data['invite_expires_at']),
    );
  }

  /// DELETE /v1/album/members/:id — Owner-only member removal.
  static Future<void> removeMember(String token, String memberId) async {
    final res = await _send(
      method: 'DELETE',
      uri: _endpoint('/v1/album/members/${Uri.encodeComponent(memberId)}'),
      token: token,
      retryable: false,
    );
    _decodeJsonResponse(res.status, res.body);
  }
}
