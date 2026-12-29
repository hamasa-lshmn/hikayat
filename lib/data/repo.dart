import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/repositories.dart';
import 'db.dart';
import 'models.dart';

export '../domain/models.dart' show AlbumCard;

String newId([String prefix = 'x']) {
  final r = Random.secure();
  final b = StringBuffer(prefix);
  b.write(DateTime.now().microsecondsSinceEpoch.toRadixString(36));
  for (var i = 0; i < 6; i++) {
    b.write(r.nextInt(36).toRadixString(36));
  }
  return b.toString();
}

String newInviteCode() {
  const alphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  final r = Random.secure();
  final s = List.generate(8, (_) => alphabet[r.nextInt(alphabet.length)]).join();
  return '${s.substring(0, 4)}-${s.substring(4)}';
}

String formatInviteCode(String raw) {
  final clean = raw.trim().toUpperCase().replaceAll(RegExp(r'[\s-]+'), '');
  if (clean.length == 8) {
    return '${clean.substring(0, 4)}-${clean.substring(4)}';
  }
  return raw.trim().toUpperCase();
}

class Repo implements FamilyRepository {
  const Repo();

  static String? _deviceKey;

  @visibleForTesting
  static void clearCache() {
    _deviceKey = null;
  }

  Future<String?> setting(String key) async {
    final db = await Db.get();
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await Db.get();
    await db.insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteSetting(String key) async {
    final db = await Db.get();
    await db.delete('settings', where: 'key = ?', whereArgs: [key]);
  }

  /// This phone's persistent identity inside shared albums. Generated once
  /// with a CSPRNG and stored in SQLite settings so restarts keep the same key.
  Future<String> deviceKey() async {
    final existing = _deviceKey;
    if (existing != null && existing.length >= 32) return existing;

    final stored = await setting('device_key');
    if (stored != null && stored.length >= 32) {
      _deviceKey = stored;
      return stored;
    }

    final r = Random.secure();
    final key = List.generate(64, (_) => r.nextInt(16).toRadixString(16)).join();
    await setSetting('device_key', key);
    _deviceKey = key;
    return key;
  }

  Future<void> ensureMe(String name) async {
    final db = await Db.get();
    final rows = await db.query('people', where: 'is_me = 1', limit: 1);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (rows.isEmpty) {
      await db.insert('people', {
        'id': newId('p'),
        'name': name,
        'is_me': 1,
        'joined_at': now,
      });
    } else {
      await db.update('people', {'name': name},
          where: 'id = ?', whereArgs: [rows.first['id']]);
    }
  }

  Future<String?> myName() async {
    final db = await Db.get();
    final rows = await db.query('people', where: 'is_me = 1', limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['name'] as String?;
  }

  Future<int> peopleCount() async {
    final db = await Db.get();
    final r = await db.rawQuery('SELECT COUNT(*) AS c FROM people');
    return (r.first['c'] as int?) ?? 0;
  }

  Future<int> totalPhotos() async {
    final db = await Db.get();
    final r = await db.rawQuery('SELECT COUNT(*) AS c FROM photos');
    return (r.first['c'] as int?) ?? 0;
  }

  Future<List<AlbumCard>> albumCards() async {
    final db = await Db.get();
    final rows = await db.rawQuery('''
      SELECT a.*,
        (SELECT COUNT(*) FROM photos p WHERE p.album_id = a.id) AS pc,
        (SELECT COUNT(*) FROM stories s WHERE s.album_id = a.id) AS sc,
        (SELECT COALESCE(p.thumb_rel_path, p.rel_path) FROM photos p WHERE p.album_id = a.id
           ORDER BY p.created_at ASC LIMIT 1) AS cover_thumb
      FROM albums a
      ORDER BY a.created_at ASC
    ''');
    return rows
        .map((m) => AlbumCard(
              Album.fromMap(m),
              (m['pc'] as int?) ?? 0,
              (m['sc'] as int?) ?? 0,
              m['cover_thumb'] as String?,
            ))
        .toList();
  }

  Future<Album?> album(String id) async {
    final db = await Db.get();
    final rows = await db.query('albums', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Album.fromMap(rows.first);
  }

  Future<Album?> findAlbumByRemoteId(String remoteId) async {
    final db = await Db.get();
    final rows = await db.query('albums',
        where: 'remote_id = ?', whereArgs: [remoteId], limit: 1);
    if (rows.isEmpty) return null;
    return Album.fromMap(rows.first);
  }

  Future<Album> createAlbum({
    required String title,
    required String side,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool isOwner = false,
  }) =>
      createAlbumWithId(
        id: newId('a'),
        title: title,
        side: side,
        inviteCode: inviteCode,
        remoteId: remoteId,
        cloudToken: cloudToken,
        isOwner: isOwner,
      );

  Future<Album> createAlbumWithId({
    required String id,
    required String title,
    required String side,
    int? createdAt,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool isOwner = false,
  }) async {
    final db = await Db.get();
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanSide =
        (side == 'paternal' || side == 'maternal' || side == 'family') ? side : 'family';
    final a = Album(
      id: id,
      title: title.trim().isEmpty ? 'حكايات' : title.trim(),
      side: cleanSide,
      createdAt: createdAt ?? now,
      updatedAt: now,
      inviteCode: inviteCode == null || inviteCode.trim().isEmpty
          ? null
          : formatInviteCode(inviteCode),
      remoteId: remoteId,
      cloudToken: cloudToken,
      isOwner: isOwner,
    );
    await db.insert('albums', a.toMap());
    return a;
  }

  Future<void> updateAlbumCloud(
    String id, {
    String? remoteId,
    String? cloudToken,
    String? inviteCode,
    bool? isOwner,
    String? title,
    String? side,
  }) async {
    final db = await Db.get();
    final updates = <String, Object?>{
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    if (remoteId != null) updates['remote_id'] = remoteId;
    if (cloudToken != null) updates['cloud_token'] = cloudToken;
    if (inviteCode != null) updates['invite_code'] = formatInviteCode(inviteCode);
    if (isOwner != null) updates['is_owner'] = isOwner ? 1 : 0;
    if (title != null && title.trim().isNotEmpty) updates['title'] = title.trim();
    if (side == 'paternal' || side == 'maternal' || side == 'family') {
      updates['side'] = side;
    }
    await db.update('albums', updates, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> touchAlbum(String id) async {
    final db = await Db.get();
    await db.update(
      'albums',
      {'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Deletes the album, its photos & stories from SQLite, and removes all
  /// backing media files from disk so app storage never leaks.
  Future<void> deleteAlbum(String id) async {
    final db = await Db.get();
    final filesToDelete = <String>{};

    await db.transaction((txn) async {
      final photoRows = await txn.query(
        'photos',
        columns: ['rel_path', 'thumb_rel_path'],
        where: 'album_id = ?',
        whereArgs: [id],
      );
      for (final row in photoRows) {
        final rel = row['rel_path'] as String?;
        final thumb = row['thumb_rel_path'] as String?;
        if (rel != null) filesToDelete.add(rel);
        if (thumb != null) filesToDelete.add(thumb);
      }

      final storyRows = await txn.query(
        'stories',
        columns: ['audio_rel_path'],
        where: 'album_id = ?',
        whereArgs: [id],
      );
      for (final row in storyRows) {
        final audio = row['audio_rel_path'] as String?;
        if (audio != null) filesToDelete.add(audio);
      }

      await txn.delete('stories', where: 'album_id = ?', whereArgs: [id]);
      await txn.delete('photos', where: 'album_id = ?', whereArgs: [id]);
      await txn.delete('albums', where: 'id = ?', whereArgs: [id]);
    });

    for (final rel in filesToDelete) {
      await _deleteRelFile(rel);
    }
    await _tryDeleteEmptyAlbumDir(id);
  }

  Future<List<Photo>> photos(String albumId) async {
    final db = await Db.get();
    final rows = await db.query('photos',
        where: 'album_id = ?', whereArgs: [albumId], orderBy: 'created_at ASC');
    return rows.map(Photo.fromMap).toList();
  }

  Future<Photo?> photo(String id) async {
    final db = await Db.get();
    final rows = await db.query('photos', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Photo.fromMap(rows.first);
  }

  Future<Photo?> photoByHash(String albumId, String sha) async {
    final db = await Db.get();
    final rows = await db.query(
      'photos',
      where: 'album_id = ? AND sha256 = ?',
      whereArgs: [albumId, sha],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Photo.fromMap(rows.first);
  }

  Future<void> insertPhoto(Photo p) async {
    final db = await Db.get();
    await db.insert('photos', p.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
    await touchAlbum(p.albumId);
  }

  Future<bool> hasPhotoHash(String albumId, String sha) async {
    final db = await Db.get();
    final rows = await db.query(
      'photos',
      columns: ['id'],
      where: 'album_id = ? AND sha256 = ?',
      whereArgs: [albumId, sha],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> setCaption(String photoId, String caption) async {
    final db = await Db.get();
    await db.update('photos', {'caption': caption}, where: 'id = ?', whereArgs: [photoId]);
  }

  /// Overrides when a photo was taken. Old family photos often carry no date,
  /// or a scan date instead of the day the picture was made.
  Future<void> setTakenAt(String photoId, int? takenAt) async {
    final db = await Db.get();
    await db.update('photos', {'taken_at': takenAt}, where: 'id = ?', whereArgs: [photoId]);
  }

  /// Deletes the photo and any voice stories attached to it from SQLite and disk.
  Future<void> deletePhoto(String photoId) async {
    final db = await Db.get();
    final filesToDelete = <String>{};

    await db.transaction((txn) async {
      final photoRows = await txn.query(
        'photos',
        columns: ['rel_path', 'thumb_rel_path'],
        where: 'id = ?',
        whereArgs: [photoId],
        limit: 1,
      );
      if (photoRows.isNotEmpty) {
        final rel = photoRows.first['rel_path'] as String?;
        final thumb = photoRows.first['thumb_rel_path'] as String?;
        if (rel != null) filesToDelete.add(rel);
        if (thumb != null) filesToDelete.add(thumb);
      }

      final storyRows = await txn.query(
        'stories',
        columns: ['audio_rel_path'],
        where: 'photo_id = ?',
        whereArgs: [photoId],
      );
      for (final row in storyRows) {
        final audio = row['audio_rel_path'] as String?;
        if (audio != null) filesToDelete.add(audio);
      }

      await txn.delete('stories', where: 'photo_id = ?', whereArgs: [photoId]);
      await txn.delete('photos', where: 'id = ?', whereArgs: [photoId]);
    });

    for (final rel in filesToDelete) {
      await _deleteRelFile(rel);
    }
  }

  Future<List<Story>> storiesInAlbum(String albumId) async {
    final db = await Db.get();
    final rows = await db.query('stories',
        where: 'album_id = ? AND photo_id IS NULL',
        whereArgs: [albumId],
        orderBy: 'created_at ASC');
    return rows.map(Story.fromMap).toList();
  }

  Future<List<Story>> allStoriesInAlbum(String albumId) async {
    final db = await Db.get();
    final rows = await db.query('stories',
        where: 'album_id = ?', whereArgs: [albumId], orderBy: 'created_at ASC');
    return rows.map(Story.fromMap).toList();
  }

  Future<List<Story>> storiesOnPhoto(String photoId) async {
    final db = await Db.get();
    final rows = await db.query('stories',
        where: 'photo_id = ?', whereArgs: [photoId], orderBy: 'created_at ASC');
    return rows.map(Story.fromMap).toList();
  }

  Future<Set<String>> photoIdsWithStories(String albumId) async {
    final db = await Db.get();
    final rows = await db.rawQuery(
      'SELECT DISTINCT photo_id FROM stories WHERE album_id = ? AND photo_id IS NOT NULL',
      [albumId],
    );
    return rows
        .map((r) => r['photo_id'])
        .whereType<String>()
        .toSet();
  }

  Future<int> storyCount(String albumId) async {
    final db = await Db.get();
    final r = await db
        .rawQuery('SELECT COUNT(*) AS c FROM stories WHERE album_id = ?', [albumId]);
    return (r.first['c'] as int?) ?? 0;
  }

  Future<void> insertStory(Story s) async {
    final db = await Db.get();
    await db.insert('stories', s.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
    await touchAlbum(s.albumId);
  }

  Future<bool> hasStoryHash(String albumId, String sha) async {
    final db = await Db.get();
    final rows = await db.query(
      'stories',
      columns: ['id'],
      where: 'album_id = ? AND sha256 = ?',
      whereArgs: [albumId, sha],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Deletes the voice story row and its backing audio file on disk.
  Future<void> deleteStory(String id) async {
    final db = await Db.get();
    String? audioRel;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'stories',
        columns: ['audio_rel_path'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        audioRel = rows.first['audio_rel_path'] as String?;
      }
      await txn.delete('stories', where: 'id = ?', whereArgs: [id]);
    });
    if (audioRel != null) {
      await _deleteRelFile(audioRel!);
    }
  }

  static Future<void> _deleteRelFile(String rel) async {
    try {
      final root = p.canonicalize(await Db.root());
      final abs = p.canonicalize(p.join(root, rel));
      if (!p.isWithin(root, abs)) return;
      final file = File(abs);
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (_) {}
  }

  static Future<void> _tryDeleteEmptyAlbumDir(String albumId) async {
    try {
      final root = p.canonicalize(await Db.root());
      final dirPath = p.canonicalize(p.join(root, 'photos', albumId));
      if (!p.isWithin(root, dirPath)) return;
      final dir = Directory(dirPath);
      if (dir.existsSync() && dir.listSync().isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
  }
}
