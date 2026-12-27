import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

class CloudException implements Exception {
  final String code;
  final int? statusCode;
  final String? message;

  const CloudException(this.code, {this.statusCode, this.message});

  @override
  String toString() =>
      'CloudException($code${statusCode == null ? '' : ', status=$statusCode'})';
}

class CloudSession {
  final String albumId;
  final String title;
  final String side;
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  final String memberId;
  final bool isOwner;
  final String token;

  const CloudSession({
    required this.albumId,
    required this.title,
    required this.side,
    required this.inviteCode,
    this.inviteExpiresAt,
    required this.memberId,
    required this.isOwner,
    required this.token,
  });

  factory CloudSession.fromJson(Map<String, Object?> m) {
    final token = m['token'] as String?;
    final albumId = m['album_id'] as String?;
    if (token == null || token.isEmpty || albumId == null || albumId.isEmpty) {
      throw const CloudException('invalid_response');
    }
    return CloudSession(
      albumId: albumId,
      title: (m['title'] as String?) ?? 'حكايات',
      side: (m['side'] as String?) ?? 'family',
      inviteCode: (m['invite_code'] as String?) ?? '',
      inviteExpiresAt: _parseDate(m['invite_expires_at']),
      memberId: (m['member_id'] as String?) ?? '',
      isOwner: (m['is_owner'] as bool?) ?? false,
      token: token,
    );
  }
}

class CloudMember {
  final String id;
  final String name;
  final bool isOwner;
  final DateTime? joinedAt;

  const CloudMember({
    required this.id,
    required this.name,
    required this.isOwner,
    this.joinedAt,
  });

  factory CloudMember.fromJson(Map<String, Object?> m) => CloudMember(
        id: (m['id'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        isOwner: (m['is_owner'] as bool?) ?? false,
        joinedAt: _parseDate(m['joined_at']),
      );
}

class CloudRemotePhoto {
  final String id;
  final String sha256;
  final String? caption;
  final DateTime? takenAt;
  final DateTime? createdAt;
  final int? width;
  final int? height;
  final int bytes;
  final String? addedBy;

  const CloudRemotePhoto({
    required this.id,
    required this.sha256,
    this.caption,
    this.takenAt,
    this.createdAt,
    this.width,
    this.height,
    required this.bytes,
    this.addedBy,
  });

  factory CloudRemotePhoto.fromJson(Map<String, Object?> m) => CloudRemotePhoto(
        id: (m['id'] as String?) ?? '',
        sha256: (m['sha256'] as String?) ?? '',
        caption: m['caption'] as String?,
        takenAt: _parseDate(m['taken_at']),
        createdAt: _parseDate(m['created_at']),
        width: (m['width'] as num?)?.toInt(),
        height: (m['height'] as num?)?.toInt(),
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        addedBy: m['added_by'] as String?,
      );
}

class CloudRemoteStory {
  final String id;
  final String? photoId;
  final String sha256;
  final String? title;
  final int durationMs;
  final Uint8List? peaks;
  final int bytes;
  final String? recordedBy;
  final DateTime? createdAt;

  const CloudRemoteStory({
    required this.id,
    this.photoId,
    required this.sha256,
    this.title,
    required this.durationMs,
    this.peaks,
    required this.bytes,
    this.recordedBy,
    this.createdAt,
  });

  factory CloudRemoteStory.fromJson(Map<String, Object?> m) {
    final peaksB64 = m['peaks'] as String?;
    Uint8List? peaks;
    if (peaksB64 != null && peaksB64.isNotEmpty) {
      try {
        peaks = base64Decode(peaksB64);
      } catch (_) {}
    }
    return CloudRemoteStory(
      id: (m['id'] as String?) ?? '',
      photoId: m['photo_id'] as String?,
      sha256: (m['sha256'] as String?) ?? '',
      title: m['title'] as String?,
      durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
      peaks: peaks,
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      recordedBy: m['recorded_by'] as String?,
      createdAt: _parseDate(m['created_at']),
    );
  }
}

class CloudState {
  final String albumId;
  final String title;
  final String side;
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  final String myMemberId;
  final String myName;
  final bool isOwner;
  final List<CloudMember> members;
  final List<CloudRemotePhoto> photos;
  final List<CloudRemoteStory> stories;

  const CloudState({
    required this.albumId,
    required this.title,
    required this.side,
    required this.inviteCode,
    this.inviteExpiresAt,
    required this.myMemberId,
    required this.myName,
    required this.isOwner,
    required this.members,
    required this.photos,
    required this.stories,
  });

  factory CloudState.fromJson(Map<String, Object?> m) {
    final album = (m['album'] as Map?)?.cast<String, Object?>() ?? const {};
    final me = (m['me'] as Map?)?.cast<String, Object?>() ?? const {};
    final membersRaw = (m['members'] as List?) ?? const [];
    final photosRaw = (m['photos'] as List?) ?? const [];
    final storiesRaw = (m['stories'] as List?) ?? const [];

    return CloudState(
      albumId: (album['id'] as String?) ?? '',
      title: (album['title'] as String?) ?? 'حكايات',
      side: (album['side'] as String?) ?? 'family',
      inviteCode: (album['code'] as String?) ?? '',
      inviteExpiresAt: _parseDate(album['invite_expires_at']),
      myMemberId: (me['id'] as String?) ?? '',
      myName: (me['name'] as String?) ?? '',
      isOwner: (me['is_owner'] as bool?) ?? false,
      members: membersRaw
          .whereType<Map>()
          .map((e) => CloudMember.fromJson(e.cast<String, Object?>()))
          .toList(),
      photos: photosRaw
          .whereType<Map>()
          .map((e) => CloudRemotePhoto.fromJson(e.cast<String, Object?>()))
          .toList(),
      stories: storiesRaw
          .whereType<Map>()
          .map((e) => CloudRemoteStory.fromJson(e.cast<String, Object?>()))
          .toList(),
    );
  }
}

class CloudUploadResult {
  final String id;
  final String sha256;
  const CloudUploadResult({required this.id, required this.sha256});
}

class CloudRotatedCode {
  final String inviteCode;
  final DateTime? inviteExpiresAt;
  const CloudRotatedCode({required this.inviteCode, this.inviteExpiresAt});
}

DateTime? _parseDate(Object? v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v);
}

/// HTTPS REST client talking to the Hikayat API Gateway (Cloudflare Workers +
/// Neon + R2). No database driver or DB credentials ever exist in the APK.
class Cloud {
  static const String _apiUrl = String.fromEnvironment('HIKAYAT_API_URL');
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _requestTimeout = Duration(seconds: 30);
  static const Duration _mediaTimeout = Duration(seconds: 60);
  static const int _maxRetries = 2;

  @visibleForTesting
  static String? debugBaseUrlOverride;

  static String get _baseUrl {
    final raw = (debugBaseUrlOverride ?? _apiUrl).trim();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  /// True only when an HTTPS API gateway URL is configured (empty = local-only mode).
  static bool get configured {
    final override = debugBaseUrlOverride;
    if (override != null && override.trim().isNotEmpty) {
      final uri = Uri.tryParse(override.trim());
      return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty;
    }
    if (_apiUrl.trim().isEmpty) return false;
    final uri = Uri.tryParse(_apiUrl.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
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
      inviteExpiresAt: _parseDate(data['invite_expires_at']),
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
