import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/data/cloud.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/models.dart';
import 'package:hekayat/data/repo.dart';
import 'package:hekayat/data/sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;

  setUp(() async {
    await Db.resetForTest();
    Repo.clearCache();
    Cloud.debugBaseUrlOverride = null;
    Cloud.runtimeBaseUrl = null;
    tempDir = await Directory.systemTemp.createTemp('hikayat_sync_del_');
    Db.setTestRoot(tempDir.path);
  });

  tearDown(() async {
    Cloud.debugBaseUrlOverride = null;
    Cloud.runtimeBaseUrl = null;
    await Db.resetForTest();
    Repo.clearCache();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Cloud health check & tombstone-backed delete sync', () {
    test('Cloud.checkHealth returns true for /health {ok:true} and false on 503', () async {
      var healthy = true;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        if (req.uri.path == '/health') {
          req.response.statusCode = healthy ? 200 : 503;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'ok': healthy}));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final url = 'http://127.0.0.1:${server.port}';
      Cloud.debugBaseUrlOverride = url;

      expect(await Cloud.checkHealth(url), isTrue);
      healthy = false;
      expect(await Cloud.checkHealth(url), isFalse);
    });

    test('Deferred owner photo delete reconciles on next sync without resurrecting', () async {
      final photoSha = sha256.convert(_tinyPng).toString();
      const remotePhotoId = '11111111-1111-1111-1111-111111111111';
      final deletedRemotePhotos = <String>[];
      var remoteHasPhoto = true;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        if (req.method == 'GET' && req.uri.path == '/v1/album/state') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'album': {
              'id': 'remote-alb-1',
              'title': 'عيلة أبي',
              'side': 'paternal',
              'code': '4F7K-2M9Q',
            },
            'me': {'id': 'm1', 'name': 'منى', 'is_owner': true},
            'members': [],
            'photos': remoteHasPhoto
                ? [
                    {
                      'id': remotePhotoId,
                      'sha256': photoSha,
                      'width': 1,
                      'height': 1,
                      'caption': 'صورة قديمة',
                      'added_by': 'منى',
                    }
                  ]
                : [],
            'stories': [],
          }));
        } else if (req.method == 'DELETE' &&
            req.uri.path == '/v1/album/photos/$remotePhotoId') {
          deletedRemotePhotos.add(remotePhotoId);
          remoteHasPhoto = false;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'deleted': true, 'id': remotePhotoId}));
        } else if (req.method == 'GET' &&
            req.uri.path == '/v1/album/photos/$remotePhotoId') {
          req.response.add(_tinyPng);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      const repo = Repo();
      final album = await repo.createAlbum(
        title: 'عيلة أبي',
        side: 'paternal',
        inviteCode: '4F7K-2M9Q',
        remoteId: 'remote-alb-1',
        cloudToken: 'tok_0123456789abcdef0123456789abcdef',
        isOwner: true,
      );
      final photoFile = File(await Db.abs('photos/${album.id}/p1.png'));
      await photoFile.parent.create(recursive: true);
      await photoFile.writeAsBytes(_tinyPng);
      final photo = Photo(
        id: 'p1',
        albumId: album.id,
        relPath: 'photos/${album.id}/p1.png',
        thumbRelPath: 'photos/${album.id}/p1.png',
        createdAt: 1000,
        sha256: photoSha,
      );
      await repo.insertPhoto(photo);

      // Delete while offline (Cloud.configured == false) -> creates local tombstone.
      await Sync.deletePhoto(repo: repo, album: album, photo: photo);
      expect(await repo.photos(album.id), isEmpty);

      // Now go online and sync: server must receive DELETE and photo must NOT resurrect!
      Cloud.debugBaseUrlOverride = 'http://127.0.0.1:${server.port}';
      final res = await Sync.sync(
        repo: repo,
        album: album,
        token: album.cloudToken!,
      );
      expect(deletedRemotePhotos, [remotePhotoId]);
      expect(res.photosGot, 0);
      expect(await repo.photos(album.id), isEmpty);
    });

    test('Non-owner deleted story stays suppressed on subsequent sync', () async {
      final audioBytes = Uint8List.fromList([5, 6, 7, 8, 9]);
      final storySha = sha256.convert(audioBytes).toString();
      const remoteStoryId = '22222222-2222-2222-2222-222222222222';

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        if (req.method == 'GET' && req.uri.path == '/v1/album/state') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'album': {
              'id': 'remote-alb-2',
              'title': 'عيلة أمي',
              'side': 'maternal',
              'code': 'AAAA-BBBB',
            },
            'me': {'id': 'm2', 'name': 'منى', 'is_owner': false},
            'members': [],
            'photos': [],
            'stories': [
              {
                'id': remoteStoryId,
                'sha256': storySha,
                'title': 'حكاية قديمة',
                'duration_ms': 2000,
                'recorded_by': 'خالي',
              }
            ],
          }));
        } else if (req.method == 'GET' &&
            req.uri.path == '/v1/album/stories/$remoteStoryId') {
          req.response.add(audioBytes);
        } else {
          req.response.statusCode = 403;
        }
        await req.response.close();
      });

      const repo = Repo();
      final album = await repo.createAlbum(
        title: 'عيلة أمي',
        side: 'maternal',
        inviteCode: 'AAAA-BBBB',
        remoteId: 'remote-alb-2',
        cloudToken: 'tok_0123456789abcdef0123456789abcdef',
        isOwner: false,
      );
      final story = Story(
        id: 's1',
        albumId: album.id,
        title: 'حكاية قديمة',
        audioRelPath: 'audio/s1.m4a',
        durationMs: 2000,
        createdAt: 1000,
        sha256: storySha,
      );
      await repo.insertStory(story);

      Cloud.debugBaseUrlOverride = 'http://127.0.0.1:${server.port}';
      await Sync.deleteStory(repo: repo, album: album, story: story);
      expect(await repo.allStoriesInAlbum(album.id), isEmpty);

      final res = await Sync.sync(
        repo: repo,
        album: album,
        token: album.cloudToken!,
      );
      expect(res.storiesGot, 0);
      expect(await repo.allStoriesInAlbum(album.id), isEmpty);
    });
  });
}
