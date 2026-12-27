import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/models.dart';
import 'package:hekayat/data/repo.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  const repo = Repo();

  setUp(() async {
    await Db.resetForTest();
    Repo.clearCache();
    tempDir = await Directory.systemTemp.createTemp('hikayat_repo_test_');
    Db.setTestRoot(tempDir.path);
  });

  tearDown(() async {
    await Db.resetForTest();
    Repo.clearCache();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('DB v1 -> v2 migration preserves albums, enables FK, and migrates cloud token', () async {
    final dbPath = p.join(tempDir.path, 'hekayat.db');
    final v1 = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)');
        await db.execute('''
          CREATE TABLE people (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, is_me INTEGER NOT NULL DEFAULT 0,
            joined_at INTEGER NOT NULL, pubkey TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE albums (
            id TEXT PRIMARY KEY, title TEXT NOT NULL, side TEXT NOT NULL,
            owner_person_id TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
            invite_code TEXT, cover_photo_id TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE photos (
            id TEXT PRIMARY KEY, album_id TEXT NOT NULL, rel_path TEXT NOT NULL,
            thumb_rel_path TEXT, width INTEGER, height INTEGER, caption TEXT,
            added_by TEXT, created_at INTEGER NOT NULL, taken_at INTEGER,
            sha256 TEXT, sync_state INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE stories (
            id TEXT PRIMARY KEY, album_id TEXT NOT NULL, photo_id TEXT, title TEXT,
            audio_rel_path TEXT NOT NULL, duration_ms INTEGER NOT NULL, peaks BLOB,
            recorded_by TEXT, created_at INTEGER NOT NULL, sha256 TEXT,
            sync_state INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );

    await v1.insert('albums', {
      'id': 'alb_legacy',
      'title': 'عيلة أبي',
      'side': 'paternal',
      'created_at': 1000,
      'updated_at': 1000,
      'invite_code': 'ABCD-1234',
    });
    await v1.insert('settings', {'key': 'cloud_album', 'value': 'alb_legacy'});
    await v1.insert('settings', {'key': 'cloud_token', 'value': 'legacy_secret_token_123'});
    await v1.close();

    // Reopen through Db.get() to trigger v1 -> v2 migration.
    final db = await Db.get();
    final fk = await db.rawQuery('PRAGMA foreign_keys');
    expect(fk.first.values.first, 1);

    final album = await repo.album('alb_legacy');
    expect(album, isNotNull);
    expect(album!.cloudToken, 'legacy_secret_token_123');
    expect(album.isShared, isTrue);
    expect(album.isOwner, isFalse);

    // Legacy singleton keys should have been cleaned up.
    expect(await repo.setting('cloud_album'), isNull);
    expect(await repo.setting('cloud_token'), isNull);
  });

  test('hasPhotoHash and hasStoryHash are scoped per album', () async {
    final a = await repo.createAlbum(title: 'Album A', side: 'paternal');
    final b = await repo.createAlbum(title: 'Album B', side: 'maternal');

    await repo.insertPhoto(Photo(
      id: 'ph1',
      albumId: a.id,
      relPath: 'photos/${a.id}/ph1.jpg',
      thumbRelPath: 'photos/${a.id}/ph1_t.jpg',
      createdAt: 1000,
      sha256: 'deadbeef' * 8,
    ));
    await repo.insertStory(Story(
      id: 'st1',
      albumId: a.id,
      photoId: 'ph1',
      audioRelPath: 'audio/st1.m4a',
      durationMs: 2500,
      createdAt: 1000,
      sha256: 'cafebabe' * 8,
    ));

    expect(await repo.hasPhotoHash(a.id, 'deadbeef' * 8), isTrue);
    expect(await repo.hasPhotoHash(b.id, 'deadbeef' * 8), isFalse);

    expect(await repo.hasStoryHash(a.id, 'cafebabe' * 8), isTrue);
    expect(await repo.hasStoryHash(b.id, 'cafebabe' * 8), isFalse);
  });

  test('deviceKey persists across RAM cache clears', () async {
    final k1 = await repo.deviceKey();
    expect(k1.length, greaterThanOrEqualTo(64));

    Repo.clearCache();
    final k2 = await repo.deviceKey();
    expect(k2, equals(k1));
  });

  test('multiple shared albums store independent per-album tokens and ownership', () async {
    final a = await repo.createAlbum(
      title: 'Paternal',
      side: 'paternal',
      inviteCode: '23456789',
      remoteId: 'remote-uuid-a',
      cloudToken: 'token-aaa',
      isOwner: true,
    );
    final b = await repo.createAlbum(
      title: 'Maternal',
      side: 'maternal',
      inviteCode: 'ABCDEFGH',
      remoteId: 'remote-uuid-b',
      cloudToken: 'token-bbb',
      isOwner: false,
    );

    final loadedA = await repo.album(a.id);
    final loadedB = await repo.album(b.id);
    expect(loadedA!.cloudToken, 'token-aaa');
    expect(loadedA.inviteCode, '2345-6789');
    expect(loadedA.isOwner, isTrue);

    expect(loadedB!.cloudToken, 'token-bbb');
    expect(loadedB.inviteCode, 'ABCD-EFGH');
    expect(loadedB.isOwner, isFalse);

    expect((await repo.findAlbumByRemoteId('remote-uuid-b'))!.id, b.id);
  });

  test('deleteStory, deletePhoto, and deleteAlbum remove backing files from disk', () async {
    final album = await repo.createAlbum(title: 'Cleanup', side: 'family');

    Future<File> writeRel(String rel, List<int> bytes) async {
      final abs = await Db.abs(rel);
      final f = File(abs);
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
      return f;
    }

    final p1Full = await writeRel('photos/${album.id}/p1.jpg', [1, 2, 3]);
    final p1Thumb = await writeRel('photos/${album.id}/p1_t.jpg', [4, 5, 6]);
    final p2Full = await writeRel('photos/${album.id}/p2.jpg', [7, 8, 9]);
    final p2Thumb = await writeRel('photos/${album.id}/p2_t.jpg', [10, 11]);
    final sStandalone = await writeRel('audio/s0.m4a', [20, 21]);
    final sOnP1 = await writeRel('audio/s1.m4a', [30, 31]);
    final sOnP2 = await writeRel('audio/s2.m4a', [40, 41]);

    await repo.insertPhoto(Photo(
      id: 'p1',
      albumId: album.id,
      relPath: 'photos/${album.id}/p1.jpg',
      thumbRelPath: 'photos/${album.id}/p1_t.jpg',
      createdAt: 100,
    ));
    await repo.insertPhoto(Photo(
      id: 'p2',
      albumId: album.id,
      relPath: 'photos/${album.id}/p2.jpg',
      thumbRelPath: 'photos/${album.id}/p2_t.jpg',
      createdAt: 200,
    ));
    await repo.insertStory(Story(
      id: 's0',
      albumId: album.id,
      audioRelPath: 'audio/s0.m4a',
      durationMs: 1000,
      peaks: Uint8List.fromList([10, 20]),
      createdAt: 100,
    ));
    await repo.insertStory(Story(
      id: 's1',
      albumId: album.id,
      photoId: 'p1',
      audioRelPath: 'audio/s1.m4a',
      durationMs: 1500,
      createdAt: 150,
    ));
    await repo.insertStory(Story(
      id: 's2',
      albumId: album.id,
      photoId: 'p2',
      audioRelPath: 'audio/s2.m4a',
      durationMs: 2000,
      createdAt: 250,
    ));

    expect(await repo.photoIdsWithStories(album.id), {'p1', 'p2'});
    expect(await repo.storyCount(album.id), 3);

    // 1. Delete standalone story -> removes its audio file.
    await repo.deleteStory('s0');
    expect(sStandalone.existsSync(), isFalse);
    expect(await repo.storyCount(album.id), 2);

    // 2. Delete photo p1 -> removes full, thumb, AND attached story audio s1.
    await repo.deletePhoto('p1');
    expect(p1Full.existsSync(), isFalse);
    expect(p1Thumb.existsSync(), isFalse);
    expect(sOnP1.existsSync(), isFalse);
    expect(p2Full.existsSync(), isTrue);
    expect(sOnP2.existsSync(), isTrue);

    // 3. Delete album -> removes remaining photo, thumb, and story audio.
    await repo.deleteAlbum(album.id);
    expect(p2Full.existsSync(), isFalse);
    expect(p2Thumb.existsSync(), isFalse);
    expect(sOnP2.existsSync(), isFalse);
    expect(await repo.album(album.id), isNull);
  });
}
