import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'models.dart';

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

class AlbumCard {
  final Album album;
  final int photoCount;
  final int storyCount;
  final String? coverThumb;
  const AlbumCard(this.album, this.photoCount, this.storyCount, this.coverThumb);
}

class Repo {
  const Repo();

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

  /// This phone's identity inside shared albums. Not a login: a random key
  /// the phone makes once and keeps.
  String deviceKey() {
    final existing = _deviceKey;
    if (existing != null) return existing;
    final r = Random.secure();
    final key = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
    _deviceKey = key;
    return key;
  }

  static String? _deviceKey;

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
      await db.update('people', {'name': name}, where: 'id = ?', whereArgs: [rows.first['id']]);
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
        (SELECT p.thumb_rel_path FROM photos p WHERE p.album_id = a.id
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

  Future<Album> createAlbum({required String title, required String side}) async {
    final db = await Db.get();
    final now = DateTime.now().millisecondsSinceEpoch;
    final a = Album(
      id: newId('a'),
      title: title.trim(),
      side: side,
      createdAt: now,
      updatedAt: now,
      inviteCode: newInviteCode(),
    );
    await db.insert('albums', a.toMap());
    return a;
  }

  Future<void> touchAlbum(String id) async {
    final db = await Db.get();
    await db.update('albums', {'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAlbum(String id) async {
    final db = await Db.get();
    await db.delete('stories', where: 'album_id = ?', whereArgs: [id]);
    await db.delete('photos', where: 'album_id = ?', whereArgs: [id]);
    await db.delete('albums', where: 'id = ?', whereArgs: [id]);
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

  Future<void> insertPhoto(Photo p) async {
    final db = await Db.get();
    await db.insert('photos', p.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
    await touchAlbum(p.albumId);
  }

  Future<bool> hasPhotoHash(String sha) async {
    final db = await Db.get();
    final rows = await db.query('photos', where: 'sha256 = ?', whereArgs: [sha], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> setCaption(String photoId, String caption) async {
    final db = await Db.get();
    await db.update('photos', {'caption': caption}, where: 'id = ?', whereArgs: [photoId]);
  }

  Future<void> deletePhoto(String photoId) async {
    final db = await Db.get();
    await db.delete('stories', where: 'photo_id = ?', whereArgs: [photoId]);
    await db.delete('photos', where: 'id = ?', whereArgs: [photoId]);
  }

  Future<List<Story>> storiesInAlbum(String albumId) async {
    final db = await Db.get();
    final rows = await db.query('stories',
        where: 'album_id = ? AND photo_id IS NULL',
        whereArgs: [albumId],
        orderBy: 'created_at ASC');
    return rows.map(Story.fromMap).toList();
  }

  Future<List<Story>> storiesOnPhoto(String photoId) async {
    final db = await Db.get();
    final rows = await db.query('stories',
        where: 'photo_id = ?', whereArgs: [photoId], orderBy: 'created_at ASC');
    return rows.map(Story.fromMap).toList();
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

  Future<bool> hasStoryHash(String sha) async {
    final db = await Db.get();
    final rows = await db.query('stories', where: 'sha256 = ?', whereArgs: [sha], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> deleteStory(String id) async {
    final db = await Db.get();
    await db.delete('stories', where: 'id = ?', whereArgs: [id]);
  }
}
