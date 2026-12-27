import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Everything the app owns lives under one folder in app-private storage:
/// the database, the photos, and the voice stories.
class Db {
  static const int schemaVersion = 2;

  static Database? _db;
  static Future<Database>? _opening;
  static String? _root;
  static Future<String>? _rootLoading;

  @visibleForTesting
  static void setTestRoot(String path) {
    _root = path;
    _rootLoading = null;
  }

  @visibleForTesting
  static Future<void> resetForTest() async {
    final pending = _opening;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
    final db = _db;
    _db = null;
    _opening = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
    _root = null;
    _rootLoading = null;
  }

  static Future<String> root() {
    final cached = _root;
    if (cached != null) return Future.value(cached);
    return _rootLoading ??= getApplicationDocumentsDirectory().then((dir) {
      _root = dir.path;
      return dir.path;
    }).whenComplete(() => _rootLoading = null);
  }

  static Future<String> abs(String rel) async => p.join(await root(), rel);

  static Future<Database> get() {
    final cached = _db;
    if (cached != null && cached.isOpen) return Future.value(cached);
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  static Future<Database> _open() async {
    final r = await root();
    final db = await openDatabase(
      p.join(r, 'hekayat.db'),
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)
        ''');
        await db.execute('''
          CREATE TABLE people (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            is_me INTEGER NOT NULL DEFAULT 0,
            joined_at INTEGER NOT NULL,
            pubkey TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE albums (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            side TEXT NOT NULL,
            owner_person_id TEXT,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            invite_code TEXT,
            cover_photo_id TEXT,
            remote_id TEXT,
            cloud_token TEXT,
            is_owner INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE photos (
            id TEXT PRIMARY KEY,
            album_id TEXT NOT NULL REFERENCES albums(id) ON DELETE CASCADE,
            rel_path TEXT NOT NULL,
            thumb_rel_path TEXT,
            width INTEGER,
            height INTEGER,
            caption TEXT,
            added_by TEXT,
            created_at INTEGER NOT NULL,
            taken_at INTEGER,
            sha256 TEXT,
            sync_state INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE stories (
            id TEXT PRIMARY KEY,
            album_id TEXT NOT NULL REFERENCES albums(id) ON DELETE CASCADE,
            photo_id TEXT REFERENCES photos(id) ON DELETE CASCADE,
            title TEXT,
            audio_rel_path TEXT NOT NULL,
            duration_ms INTEGER NOT NULL,
            peaks BLOB,
            recorded_by TEXT,
            created_at INTEGER NOT NULL,
            sha256 TEXT,
            sync_state INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('CREATE INDEX photos_album ON photos(album_id)');
        await db.execute('CREATE INDEX photos_album_sha ON photos(album_id, sha256)');
        await db.execute('CREATE INDEX stories_album ON stories(album_id)');
        await db.execute('CREATE INDEX stories_photo ON stories(photo_id)');
        await db.execute('CREATE INDEX stories_album_sha ON stories(album_id, sha256)');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE albums ADD COLUMN remote_id TEXT');
          await db.execute('ALTER TABLE albums ADD COLUMN cloud_token TEXT');
          await db.execute(
            'ALTER TABLE albums ADD COLUMN is_owner INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS photos_album_sha ON photos(album_id, sha256)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS stories_album_sha ON stories(album_id, sha256)',
          );

          // Migrate legacy singleton cloud settings onto the matching album row.
          final albumRow = await db.query(
            'settings',
            where: 'key = ?',
            whereArgs: ['cloud_album'],
            limit: 1,
          );
          final tokenRow = await db.query(
            'settings',
            where: 'key = ?',
            whereArgs: ['cloud_token'],
            limit: 1,
          );
          final legacyAlbumId =
              albumRow.isEmpty ? null : albumRow.first['value'] as String?;
          final legacyToken =
              tokenRow.isEmpty ? null : tokenRow.first['value'] as String?;
          if (legacyAlbumId != null &&
              legacyAlbumId.isNotEmpty &&
              legacyToken != null &&
              legacyToken.isNotEmpty) {
            await db.update(
              'albums',
              {'cloud_token': legacyToken},
              where: 'id = ?',
              whereArgs: [legacyAlbumId],
            );
          }
          await db.delete(
            'settings',
            where: 'key IN (?, ?)',
            whereArgs: ['cloud_album', 'cloud_token'],
          );
        }
      },
    );
    _db = db;
    return db;
  }
}
