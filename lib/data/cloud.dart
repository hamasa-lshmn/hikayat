import 'dart:convert';

import 'package:postgres/postgres.dart';

/// The shared album, over the database's own functions. The app never holds
/// table rights: every call is one of the hk_* functions, which know who is
/// calling from the device token.
class Cloud {
  static const String _dsn = String.fromEnvironment('NEON_DSN');

  static bool get configured => _dsn.isNotEmpty;

  static Connection? _conn;

  static Future<Connection> _connection() async {
    final open = _conn;
    if (open != null && open.isOpen) return open;
    final uri = Uri.parse(_dsn);
    final userInfo = uri.userInfo.split(':');
    final conn = await Connection.open(
      Endpoint(
        host: uri.host,
        port: uri.hasPort ? uri.port : 5432,
        database: uri.pathSegments.isEmpty ? 'neondb' : uri.pathSegments.first,
        username: userInfo.first,
        password: Uri.decodeComponent(userInfo.last),
      ),
      settings: const ConnectionSettings(sslMode: SslMode.require),
    );
    _conn = conn;
    return conn;
  }

  static Future<Object?> _call(String fn, List<Object?> args) async {
    final conn = await _connection();
    final params = <String, Object?>{};
    final names = <String>[];
    for (var i = 0; i < args.length; i++) {
      params['p$i'] = args[i];
      names.add('@p$i');
    }
    final sql = Sql.named('select $fn(${names.join(', ')}) as r');
    final result = await conn.execute(sql, parameters: params);
    final value = result.first.first;
    if (value is String) {
      final decoded = jsonDecode(value);
      return decoded;
    }
    return value;
  }

  static Map<String, Object?> _asMap(Object? v) {
    if (v is Map) return v.cast<String, Object?>();
    return <String, Object?>{};
  }

  /// Creates an album on this phone and makes this phone its owner.
  static Future<Map<String, Object?>> createAlbum({
    required String name,
    required String pubkey,
    required String title,
    required String side,
  }) async {
    return _asMap(await _call('hk_create_album', [name, pubkey, title, side]));
  }

  /// Joins with a code someone sent. No email, no phone number.
  static Future<Map<String, Object?>> join({
    required String code,
    required String name,
    required String pubkey,
  }) async {
    return _asMap(await _call('hk_join', [code, name, pubkey]));
  }

  static Future<Map<String, Object?>> state(String token) async {
    return _asMap(await _call('hk_state', [token]));
  }

  static Future<String?> addPhoto({
    required String token,
    required String sha,
    required int width,
    required int height,
    String? caption,
    required String blobBase64,
  }) async {
    final r = _asMap(await _call('hk_add_photo',
        [token, sha, width, height, caption, null, blobBase64]));
    return r['id'] as String?;
  }

  static Future<String?> photoBytes(String token, String photoId) async {
    final r = _asMap(await _call('hk_get_photo', [token, photoId]));
    return r['blob_b64'] as String?;
  }

  static Future<void> addStory({
    required String token,
    required String? photoId,
    required String title,
    required int durationMs,
    required String peaksBase64,
    required String audioBase64,
    required String sha,
  }) async {
    await _call('hk_add_story',
        [token, photoId, title, durationMs, peaksBase64, audioBase64, sha]);
  }
}
