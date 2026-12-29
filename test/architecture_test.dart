import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/app.dart';
import 'package:hekayat/application/providers.dart';
import 'package:hekayat/data/cloud.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/repo.dart';
import 'package:hekayat/domain/models.dart';
import 'package:hekayat/domain/repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pure in-memory [FamilyRepository] used to verify domain & application logic
/// without SQLite or filesystem access, and to validate contract parity with [Repo].
class InMemoryFamilyRepository implements FamilyRepository {
  final Map<String, String> _settings = {};
  final Map<String, Album> _albums = {};
  final Map<String, Photo> _photos = {};
  final Map<String, Story> _stories = {};
  final Set<String> _people = {};
  String _devKey = 'dev-fake-1';
  int _seq = 0;

  @override
  Future<String?> setting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<void> deleteSetting(String key) async {
    _settings.remove(key);
  }

  @override
  Future<String> deviceKey() async => _devKey;

  @override
  Future<void> ensureMe(String name) async {
    _people.add(name);
    _settings['name'] = name;
  }

  @override
  Future<String?> myName() async => _settings['name'];

  @override
  Future<int> peopleCount() async => _people.length;

  @override
  Future<int> totalPhotos() async => _photos.length;

  @override
  Future<List<AlbumCard>> albumCards() async {
    final list = _albums.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return [
      for (final a in list)
        AlbumCard(
          a,
          _photos.values.where((p) => p.albumId == a.id).length,
          _stories.values.where((s) => s.albumId == a.id).length,
          _photos.values
              .where((p) => p.albumId == a.id)
              .map((p) => p.thumbRelPath ?? p.relPath)
              .firstOrNull,
        ),
    ];
  }

  @override
  Future<Album?> album(String id) async => _albums[id];

  @override
  Future<Album?> findAlbumByRemoteId(String remoteId) async {
    for (final a in _albums.values) {
      if (a.remoteId == remoteId) return a;
    }
    return null;
  }

  @override
  Future<Album> createAlbum({
    required String title,
    required String side,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool isOwner = false,
  }) =>
      createAlbumWithId(
        id: 'mem_${++_seq}',
        title: title,
        side: side,
        inviteCode: inviteCode,
        remoteId: remoteId,
        cloudToken: cloudToken,
        isOwner: isOwner,
      );

  @override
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
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanSide =
        (side == 'paternal' || side == 'maternal' || side == 'family')
            ? side
            : 'family';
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
    _albums[id] = a;
    return a;
  }

  @override
  Future<void> updateAlbumCloud(
    String id, {
    String? remoteId,
    String? cloudToken,
    String? inviteCode,
    bool? isOwner,
    String? title,
    String? side,
  }) async {
    final cur = _albums[id];
    if (cur == null) return;
    _albums[id] = cur.copyWith(
      remoteId: remoteId,
      cloudToken: cloudToken,
      inviteCode: inviteCode == null ? null : formatInviteCode(inviteCode),
      isOwner: isOwner,
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
      side: (side == 'paternal' || side == 'maternal' || side == 'family')
          ? side
          : null,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  Future<void> touchAlbum(String id) async {
    final cur = _albums[id];
    if (cur == null) return;
    _albums[id] = cur.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch);
  }

  @override
  Future<void> deleteAlbum(String id) async {
    _albums.remove(id);
    _photos.removeWhere((_, p) => p.albumId == id);
    _stories.removeWhere((_, s) => s.albumId == id);
  }

  @override
  Future<List<Photo>> photos(String albumId) async =>
      _photos.values.where((p) => p.albumId == albumId).toList();

  @override
  Future<Photo?> photo(String id) async => _photos[id];

  @override
  Future<Photo?> photoByHash(String albumId, String sha) async {
    for (final p in _photos.values) {
      if (p.albumId == albumId && p.sha256 == sha) return p;
    }
    return null;
  }

  @override
  Future<void> insertPhoto(Photo p) async {
    _photos[p.id] = p;
  }

  @override
  Future<bool> hasPhotoHash(String albumId, String sha) async =>
      (await photoByHash(albumId, sha)) != null;

  @override
  Future<void> setCaption(String photoId, String caption) async {
    final cur = _photos[photoId];
    if (cur == null) return;
    _photos[photoId] = Photo(
      id: cur.id,
      albumId: cur.albumId,
      relPath: cur.relPath,
      thumbRelPath: cur.thumbRelPath,
      width: cur.width,
      height: cur.height,
      caption: caption,
      addedBy: cur.addedBy,
      createdAt: cur.createdAt,
      takenAt: cur.takenAt,
      sha256: cur.sha256,
    );
  }

  @override
  Future<void> setTakenAt(String photoId, int? takenAt) async {
    final cur = _photos[photoId];
    if (cur == null) return;
    _photos[photoId] = Photo(
      id: cur.id,
      albumId: cur.albumId,
      relPath: cur.relPath,
      thumbRelPath: cur.thumbRelPath,
      width: cur.width,
      height: cur.height,
      caption: cur.caption,
      addedBy: cur.addedBy,
      createdAt: cur.createdAt,
      takenAt: takenAt,
      sha256: cur.sha256,
    );
  }

  @override
  Future<void> deletePhoto(String photoId) async {
    _photos.remove(photoId);
    _stories.removeWhere((_, s) => s.photoId == photoId);
  }

  @override
  Future<List<Story>> storiesInAlbum(String albumId) async => _stories.values
      .where((s) => s.albumId == albumId && s.photoId == null)
      .toList();

  @override
  Future<List<Story>> allStoriesInAlbum(String albumId) async =>
      _stories.values.where((s) => s.albumId == albumId).toList();

  @override
  Future<List<Story>> storiesOnPhoto(String photoId) async =>
      _stories.values.where((s) => s.photoId == photoId).toList();

  @override
  Future<Set<String>> photoIdsWithStories(String albumId) async => {
        for (final s in _stories.values)
          if (s.albumId == albumId && s.photoId != null) s.photoId!,
      };

  @override
  Future<int> storyCount(String albumId) async =>
      _stories.values.where((s) => s.albumId == albumId).length;

  @override
  Future<void> insertStory(Story s) async {
    _stories[s.id] = s;
  }

  @override
  Future<bool> hasStoryHash(String albumId, String sha) async =>
      _stories.values.any((s) => s.albumId == albumId && s.sha256 == sha);

  @override
  Future<void> deleteStory(String id) async {
    _stories.remove(id);
  }
}

class _FakeSyncEngine implements SyncEngine {
  Future<SyncOutcome> Function(Album album) handler;
  int calls = 0;
  _FakeSyncEngine(this.handler);

  @override
  Future<SyncOutcome> syncAlbum(Album album) {
    calls++;
    return handler(album);
  }
}

/// Shared contract test suite run against EVERY [FamilyRepository] implementation.
void runFamilyRepositoryContract(
  String label,
  Future<FamilyRepository> Function() createRepo,
  Future<void> Function() tearDownRepo,
) {
  group('FamilyRepository contract ($label)', () {
    late FamilyRepository repo;

    setUp(() async {
      repo = await createRepo();
    });

    tearDown(() async {
      await tearDownRepo();
    });

    test('settings CRUD works cleanly', () async {
      expect(await repo.setting('lang'), isNull);
      await repo.setSetting('lang', 'en');
      expect(await repo.setting('lang'), 'en');
      await repo.deleteSetting('lang');
      expect(await repo.setting('lang'), isNull);
    });

    test('album, photo, and story lifecycle + cascade delete', () async {
      final a = await repo.createAlbum(title: 'عيلة جدو', side: 'paternal');
      expect((await repo.album(a.id))?.title, 'عيلة جدو');

      final p = Photo(
        id: 'p1',
        albumId: a.id,
        relPath: 'photos/${a.id}/p1.jpg',
        createdAt: 1000,
        sha256: 'abc123',
      );
      await repo.insertPhoto(p);
      expect(await repo.hasPhotoHash(a.id, 'abc123'), isTrue);
      await repo.setCaption('p1', 'صورة العيد');
      expect((await repo.photo('p1'))?.caption, 'صورة العيد');

      final s = Story(
        id: 's1',
        albumId: a.id,
        photoId: 'p1',
        audioRelPath: 'audio/s1.m4a',
        durationMs: 3200,
        createdAt: 2000,
        sha256: 'def456',
      );
      await repo.insertStory(s);
      expect(await repo.hasStoryHash(a.id, 'def456'), isTrue);
      expect(await repo.photoIdsWithStories(a.id), {'p1'});
      expect(await repo.storyCount(a.id), 1);

      final cards = await repo.albumCards();
      expect(cards.any((c) => c.album.id == a.id && c.photoCount == 1 && c.storyCount == 1), isTrue);

      await repo.deleteAlbum(a.id);
      expect(await repo.album(a.id), isNull);
      expect(await repo.photos(a.id), isEmpty);
      expect(await repo.allStoriesInAlbum(a.id), isEmpty);
    });
  });
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  Directory? tmpDir;
  runFamilyRepositoryContract(
    'SQLite Repo',
    () async {
      tmpDir = await Directory.systemTemp.createTemp('hikayat_contract_');
      Db.setTestRoot(tmpDir!.path);
      Repo.clearCache();
      return const Repo();
    },
    () async {
      await Db.resetForTest();
      if (tmpDir != null && tmpDir!.existsSync()) {
        tmpDir!.deleteSync(recursive: true);
      }
    },
  );

  runFamilyRepositoryContract(
    'InMemoryFamilyRepository',
    () async => InMemoryFamilyRepository(),
    () async {},
  );

  group('AppState with injected InMemoryFamilyRepository', () {
    test('boots, seeds two family boxes, and persists language/name without SQLite', () async {
      final fake = InMemoryFamilyRepository();
      final state = AppState(repo: fake);
      await state.boot();
      expect(state.ready, isTrue);
      expect((await fake.albumCards()).length, 2);

      await state.setName('أمينة');
      expect(state.myName, 'أمينة');
      expect(await fake.myName(), 'أمينة');

      await state.setLanguage(false);
      expect(state.l.ar, isFalse);
      expect(await fake.setting('lang'), 'en');

      Cloud.runtimeBaseUrl = null;
      expect(await state.setApiUrl('http://insecure.example.com'), isFalse);
      expect(await state.setApiUrl('https://hikayat-api.workers.dev'), isTrue);
      expect(Cloud.configured, isTrue);
      expect(await fake.setting('api_url'), 'https://hikayat-api.workers.dev');
      await state.setApiUrl('');
      expect(Cloud.runtimeBaseUrl, isNull);
    });
  });

  group('SyncController (Riverpod application layer)', () {
    const sharedAlbum = Album(
      id: 'a1',
      title: 'عيلة أبي',
      side: 'paternal',
      createdAt: 1,
      updatedAt: 1,
      remoteId: 'r1',
      cloudToken: 'tok1',
      isOwner: true,
    );

    test('transitions idle -> syncing -> synced and clears pending queue', () async {
      final engine = _FakeSyncEngine(
        (_) async => const SyncOutcome(photosGot: 2, storiesSent: 1),
      );
      final container = ProviderContainer(
        overrides: [syncEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(syncControllerProvider.notifier);
      ctrl.enqueuePending('a1', 'photo-1');
      expect(ctrl.statusOf('a1').pendingQueue, ['photo-1']);

      final out = await ctrl.syncAlbum(sharedAlbum);
      expect(out.ok, isTrue);
      expect(out.photosGot, 2);
      final st = ctrl.statusOf('a1');
      expect(st.phase, SyncPhase.synced);
      expect(st.pendingQueue, isEmpty);
    });

    test('preserves pending queue on offline outcome and blocks concurrent syncs', () async {
      final gate = Completer<SyncOutcome>();
      final engine = _FakeSyncEngine((_) => gate.future);
      final container = ProviderContainer(
        overrides: [syncEngineProvider.overrideWithValue(engine)],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(syncControllerProvider.notifier);
      ctrl.enqueuePending('a1', 'story-9');

      final first = ctrl.syncAlbum(sharedAlbum);
      expect(ctrl.statusOf('a1').phase, SyncPhase.syncing);

      // Concurrent sync call is ignored while first is in flight.
      await ctrl.syncAlbum(sharedAlbum);
      expect(engine.calls, 1);

      gate.complete(const SyncOutcome(offline: true));
      await first;

      final st = ctrl.statusOf('a1');
      expect(st.phase, SyncPhase.offline);
      expect(st.pendingQueue, ['story-9']);
    });
  });
}
