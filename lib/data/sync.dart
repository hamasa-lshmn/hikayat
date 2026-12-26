import 'dart:convert';
import 'dart:io';


import 'cloud.dart';
import 'db.dart';
import 'models.dart';
import 'repo.dart';
import 'storage.dart';

/// Moving photos between the phones of one album.
class Sync {
  /// Photos on the album that this phone does not have yet.
  static Future<int> pullMissing({
    required Repo repo,
    required Album album,
    required String token,
  }) async {
    final state = await Cloud.state(token);
    final list = (state['photos'] as List?) ?? const [];
    var added = 0;
    for (final raw in list) {
      final m = (raw as Map).cast<String, Object?>();
      final sha = m['sha256'] as String?;
      final remoteId = m['id'] as String?;
      if (sha == null || remoteId == null) continue;
      if (await repo.hasPhotoHash(sha)) continue;
      final b64 = await Cloud.photoBytes(token, remoteId);
      if (b64 == null || b64.isEmpty) continue;
      final bytes = base64Decode(b64);
      final rel = await Storage.writeRemotePhoto(album.id, remoteId, bytes);
      await repo.insertPhoto(Photo(
        id: 'ph-$remoteId',
        albumId: album.id,
        relPath: rel,
        thumbRelPath: rel,
        width: m['width'] as int?,
        height: m['height'] as int?,
        caption: m['caption'] as String?,
        addedBy: m['added_by'] as String?,
        createdAt: DateTime.tryParse('${m['created_at']}')?.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch,
        takenAt: DateTime.tryParse('${m['taken_at']}')?.millisecondsSinceEpoch,
        sha256: sha,
      ));
      added++;
    }
    return added;
  }

  /// Photos on this phone that the album does not have yet.
  static Future<int> pushNew({
    required Repo repo,
    required Album album,
    required String token,
  }) async {
    final state = await Cloud.state(token);
    final list = (state['photos'] as List?) ?? const [];
    final remote = <String>{};
    for (final raw in list) {
      final m = (raw as Map).cast<String, Object?>();
      final sha = m['sha256'] as String?;
      if (sha != null) remote.add(sha);
    }
    final local = await repo.photos(album.id);
    var sent = 0;
    for (final photo in local) {
      final sha = photo.sha256;
      if (sha == null || remote.contains(sha)) continue;
      final file = File(await Db.abs(photo.relPath));
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      if (bytes.length > 4 * 1024 * 1024) continue;
      await Cloud.addPhoto(
        token: token,
        sha: sha,
        width: photo.width ?? 0,
        height: photo.height ?? 0,
        caption: photo.caption,
        blobBase64: base64Encode(bytes),
      );
      sent++;
    }
    return sent;
  }

  /// One round trip: take what is missing, then give what the album is missing.
  static Future<({int got, int sent})> sync({
    required Repo repo,
    required Album album,
    required String token,
  }) async {
    final got = await pullMissing(repo: repo, album: album, token: token);
    final sent = await pushNew(repo: repo, album: album, token: token);
    return (got: got, sent: sent);
  }
}
