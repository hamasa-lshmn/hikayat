import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Everything the app owns lives under one folder in app-private storage:
/// the database, the photos, the voices. Nothing is uploaded anywhere.
class Db {
  static Database? _db;
  static String? _root;

  static Future<String> root() async {
    final cached = _root;
    if (cached != null) return cached;
    final dir = await getApplicationDocumentsDirectory();
    _root = dir.path;
    return _root!;
  }

  static Future<String> abs(String rel) async => p.join(await root(), rel);

  static Future<Database> get() async {
    final cached = _db;
    if (cached != null) return cached;
    final r = await root();
    final db = await openDatabase(
      p.join(r, 'hekayat.db'),
      version: 1,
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
            cover_photo_id TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE photos (
            id TEXT PRIMARY KEY,
            album_id TEXT NOT NULL,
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
            album_id TEXT NOT NULL,
            photo_id TEXT,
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
        await db.execute('CREATE INDEX stories_album ON stories(album_id)');
        await db.execute('CREATE INDEX stories_photo ON stories(photo_id)');
      },
    );
    _db = db;
    return db;
  }
}
