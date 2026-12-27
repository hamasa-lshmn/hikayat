import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hekayat/data/cloud.dart';
import 'package:hekayat/data/db.dart';
import 'package:hekayat/data/models.dart';
import 'package:hekayat/data/repo.dart';
import 'package:hekayat/data/storage.dart';
import 'package:hekayat/data/sync.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Builds a minimal JPEG containing an EXIF APP1 segment with optional
/// IFD0 DateTime (0x0132), ExifIFD DateTimeOriginal (0x9003), custom byte
/// order, and extra 0xFF fill bytes before the APP1 marker.
Uint8List _buildExifJpeg({
  String? dateModified,
  String? dateOriginal,
  bool littleEndian = true,
  int ffFillCount = 0,
}) {
  final tiff = BytesBuilder();
  void w16(int v) {
    if (littleEndian) {
      tiff.add([v & 0xFF, (v >> 8) & 0xFF]);
    } else {
      tiff.add([(v >> 8) & 0xFF, v & 0xFF]);
    }
  }

  void w32(int v) {
    if (littleEndian) {
      tiff.add([
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ]);
    } else {
      tiff.add([
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ]);
    }
  }

  // Header: byte order + 0x002A + offset to IFD0 (8)
  tiff.add(littleEndian ? [0x49, 0x49] : [0x4D, 0x4D]);
  w16(0x002A);
  w32(8);

  final ifd0Entries = <List<int>>[];
  final hasDateMod = dateModified != null;
  final hasDateOrig = dateOriginal != null;
  final ifd0Count = (hasDateMod ? 1 : 0) + (hasDateOrig ? 1 : 0);
  // IFD0 starts at 8: 2 bytes count + 12*ifd0Count + 4 bytes next-IFD offset
  var cursor = 8 + 2 + 12 * ifd0Count + 4;

  int? dateModOffset;
  if (hasDateMod) {
    dateModOffset = cursor;
    cursor += 20;
  }

  int? exifIfdOffset;
  int? dateOrigOffset;
  if (hasDateOrig) {
    exifIfdOffset = cursor;
    // ExifIFD: 2 bytes count (1) + 12 bytes entry + 4 bytes next = 18 bytes
    dateOrigOffset = exifIfdOffset + 18;
  }

  // Write IFD0
  w16(ifd0Count);
  if (hasDateMod) {
    w16(0x0132);
    w16(2); // ASCII
    w32(20);
    w32(dateModOffset!);
  }
  if (hasDateOrig) {
    w16(0x8769); // ExifIFD pointer
    w16(4); // LONG
    w32(1);
    w32(exifIfdOffset!);
  }
  w32(0); // next IFD
  expect(ifd0Entries, isEmpty);

  if (hasDateMod) {
    final bytes = utf8.encode('$dateModified\x00');
    tiff.add(bytes);
  }
  if (hasDateOrig) {
    w16(1);
    w16(0x9003); // DateTimeOriginal
    w16(2); // ASCII
    w32(20);
    w32(dateOrigOffset!);
    w32(0);
    tiff.add(utf8.encode('$dateOriginal\x00'));
  }

  final tiffBytes = tiff.toBytes();
  final app1Payload = BytesBuilder()
    ..add([0x45, 0x78, 0x69, 0x66, 0x00, 0x00]) // "Exif\0\0"
    ..add(tiffBytes);
  final payloadBytes = app1Payload.toBytes();
  final segLen = payloadBytes.length + 2;

  final jpeg = BytesBuilder()
    ..add([0xFF, 0xD8]) // SOI
    ..add(List<int>.filled(ffFillCount, 0xFF))
    ..add([0xFF, 0xE1, (segLen >> 8) & 0xFF, segLen & 0xFF])
    ..add(payloadBytes)
    ..add([0xFF, 0xD9]); // EOI
  return jpeg.toBytes();
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  const repo = Repo();

  setUp(() async {
    await Db.resetForTest();
    Repo.clearCache();
    Cloud.debugBaseUrlOverride = null;
    tempDir = await Directory.systemTemp.createTemp('hikayat_storage_test_');
    Db.setTestRoot(tempDir.path);
  });

  tearDown(() async {
    Cloud.debugBaseUrlOverride = null;
    await Db.resetForTest();
    Repo.clearCache();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('rejects Zip-Slip traversal archive entries and sanitizes malicious IDs', () async {
    // Case 1: Archive containing a traversal entry name `../../evil.txt`.
    final evilZip = File(p.join(tempDir.path, 'evil_entry.hky'));
    final archive1 = Archive()
      ..addFile(ArchiveFile('../../evil.txt', 4, utf8.encode('pwn!')))
      ..addFile(ArchiveFile('manifest.json', 2, utf8.encode('{}')))
      ..addFile(ArchiveFile('items.json', 2, utf8.encode('{}')));
    await evilZip.writeAsBytes(ZipEncoder().encode(archive1));

    await expectLater(
      Storage.importPackage(evilZip.path),
      throwsA(isA<FormatException>()),
    );
    expect(File(p.join(tempDir.path, '..', '..', 'evil.txt')).existsSync(), isFalse);

    // Case 2: Archive with safe zip entry names, but traversal IDs inside JSON metadata.
    final photoBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9, 1, 2, 3]);
    final maliciousIdsZip = File(p.join(tempDir.path, 'evil_ids.hky'));
    final manifest = utf8.encode(jsonEncode({
      'app': 'hekayat',
      'format': 1,
      'album': {'id': '../../escape_album', 'title': 'Safe', 'side': 'family'},
    }));
    final items = utf8.encode(jsonEncode({
      'photos': [
        {
          'id': '../../../escape_photo',
          'file': 'photos/p1.jpg',
          'sha256': sha256.convert(photoBytes).toString(),
        },
      ],
      'stories': [],
    }));
    final archive2 = Archive()
      ..addFile(ArchiveFile('manifest.json', manifest.length, manifest))
      ..addFile(ArchiveFile('items.json', items.length, items))
      ..addFile(ArchiveFile('photos/p1.jpg', photoBytes.length, photoBytes));
    await maliciousIdsZip.writeAsBytes(ZipEncoder().encode(archive2));

    final res = await Storage.importPackage(maliciousIdsZip.path);
    expect(Storage.isSafeId(res.albumId), isTrue);
    expect(res.albumId.contains('..'), isFalse);
    expect(res.photosAdded, 1);

    final photos = await repo.photos(res.albumId);
    expect(photos.length, 1);
    expect(Storage.isSafeId(photos.first.id), isTrue);
    final savedAbs = p.canonicalize(await Db.abs(photos.first.relPath));
    expect(p.isWithin(p.canonicalize(tempDir.path), savedAbs), isTrue);
  });

  test('.hky export, import, re-import merge, and story photo_id remapping by sha256', () async {
    final album = await repo.createAlbumWithId(
      id: 'alb_family_01',
      title: 'صور جدّي',
      side: 'paternal',
    );
    final img1 = Uint8List.fromList([0xFF, 0xD8, 10, 20, 30, 0xFF, 0xD9]);
    final img2 = Uint8List.fromList([0xFF, 0xD8, 40, 50, 60, 0xFF, 0xD9]);
    final aud1 = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 1]);
    final aud2 = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 2]);

    Future<void> writeRel(String rel, List<int> bytes) async {
      final f = File(await Db.abs(rel));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
    }

    await writeRel('photos/${album.id}/ph_a.jpg', img1);
    await writeRel('photos/${album.id}/ph_a_t.jpg', img1);
    await writeRel('photos/${album.id}/ph_b.jpg', img2);
    await writeRel('photos/${album.id}/ph_b_t.jpg', img2);
    await writeRel('audio/st_photo.m4a', aud1);
    await writeRel('audio/st_album.m4a', aud2);

    final phA = Photo(
      id: 'ph_a',
      albumId: album.id,
      relPath: 'photos/${album.id}/ph_a.jpg',
      thumbRelPath: 'photos/${album.id}/ph_a_t.jpg',
      caption: 'في البيت القديم',
      addedBy: 'أحمد',
      createdAt: 1000,
      sha256: sha256.convert(img1).toString(),
    );
    final phB = Photo(
      id: 'ph_b',
      albumId: album.id,
      relPath: 'photos/${album.id}/ph_b.jpg',
      thumbRelPath: 'photos/${album.id}/ph_b_t.jpg',
      createdAt: 2000,
      sha256: sha256.convert(img2).toString(),
    );
    final stPhoto = Story(
      id: 'st_photo',
      albumId: album.id,
      photoId: phA.id,
      title: 'حكاية الصورة',
      audioRelPath: 'audio/st_photo.m4a',
      durationMs: 4200,
      peaks: Uint8List.fromList([20, 100, 200]),
      recordedBy: 'أحمد',
      createdAt: 3000,
      sha256: sha256.convert(aud1).toString(),
    );
    final stAlbum = Story(
      id: 'st_album',
      albumId: album.id,
      title: 'مقدمة الألبوم',
      audioRelPath: 'audio/st_album.m4a',
      durationMs: 3100,
      recordedBy: 'أحمد',
      createdAt: 4000,
      sha256: sha256.convert(aud2).toString(),
    );

    final exported = await Storage.exportAlbum(
      album: album,
      photos: [phA, phB],
      stories: [stPhoto, stAlbum],
      myName: 'أحمد',
    );
    expect(exported.existsSync(), isTrue);

    // Import into a brand-new phone directory where phA ALREADY exists under a
    // different local photo ID — verifies album preservation AND story photo_id remapping!
    final phone2Dir = await Directory.systemTemp.createTemp('hikayat_phone2_');
    try {
      await Db.resetForTest();
      Db.setTestRoot(phone2Dir.path);

      await repo.createAlbumWithId(
        id: 'alb_family_01',
        title: 'صور جدّي',
        side: 'paternal',
      );
      final existingFile = File(await Db.abs('photos/alb_family_01/local_custom_id.jpg'));
      await existingFile.parent.create(recursive: true);
      await existingFile.writeAsBytes(img1);
      await repo.insertPhoto(Photo(
        id: 'local_custom_id',
        albumId: 'alb_family_01',
        relPath: 'photos/alb_family_01/local_custom_id.jpg',
        thumbRelPath: 'photos/alb_family_01/local_custom_id.jpg',
        createdAt: 500,
        sha256: sha256.convert(img1).toString(),
      ));

      final res1 = await Storage.importPackage(exported.path);
      expect(res1.createdAlbum, isFalse);
      expect(res1.albumId, 'alb_family_01');
      expect(res1.photosAdded, 1); // Only phB is new; phA deduplicated by sha256
      expect(res1.storiesAdded, 2); // Both stories added
      expect(res1.added, 3);
      expect(res1.exporter, 'أحمد');

      // Verify NO duplicate album was created.
      expect((await repo.albumCards()).length, 1);

      // Verify story attached to ph_a was remapped to 'local_custom_id'!
      final storiesOnExisting = await repo.storiesOnPhoto('local_custom_id');
      expect(storiesOnExisting.length, 1);
      expect(storiesOnExisting.first.title, 'حكاية الصورة');

      // Re-importing the exact same package merges cleanly with 0 duplicates.
      final res2 = await Storage.importPackage(exported.path);
      expect(res2.createdAlbum, isFalse);
      expect(res2.photosAdded, 0);
      expect(res2.storiesAdded, 0);
      expect((await repo.photos('alb_family_01')).length, 2);
      expect(await repo.storyCount('alb_family_01'), 2);
    } finally {
      await Db.resetForTest();
      if (phone2Dir.existsSync()) await phone2Dir.delete(recursive: true);
    }
  });

  test('EXIF parser prefers DateTimeOriginal (0x9003), handles 0xFF fill bytes and endianness', () {
    // Little-endian with BOTH tags and 3 0xFF fill bytes before APP1.
    final jpegLe = _buildExifJpeg(
      dateModified: '2025:01:02 03:04:05',
      dateOriginal: '1988:07:15 14:30:00',
      littleEndian: true,
      ffFillCount: 3,
    );
    final msLe = Storage.parseExifDate(jpegLe);
    expect(msLe, DateTime(1988, 7, 15, 14, 30, 0).millisecondsSinceEpoch);

    // Big-endian with DateTimeOriginal.
    final jpegBe = _buildExifJpeg(
      dateModified: '2025:01:02 03:04:05',
      dateOriginal: '1995:11:20 09:15:30',
      littleEndian: false,
      ffFillCount: 2,
    );
    final msBe = Storage.parseExifDate(jpegBe);
    expect(msBe, DateTime(1995, 11, 20, 9, 15, 30).millisecondsSinceEpoch);

    // Falls back to DateTime (0x0132) when 0x9003 is absent.
    final jpegFallback = _buildExifJpeg(
      dateModified: '2021:05:10 18:00:00',
      littleEndian: true,
    );
    expect(
      Storage.parseExifDate(jpegFallback),
      DateTime(2021, 5, 10, 18, 0, 0).millisecondsSinceEpoch,
    );

    // Non-JPEG returns null safely.
    expect(Storage.parseExifDate(Uint8List.fromList([0, 1, 2, 3])), isNull);
  });

  test('Sync fetches state once, syncs both photos & stories, verifies SHA-256, and sends takenAt', () async {
    final remotePhotoBytes = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 4, 0xFF, 0xD9]);
    final remotePhotoSha = sha256.convert(remotePhotoBytes).toString();
    final remoteStoryBytes = Uint8List.fromList([0, 0, 0, 20, 0x66, 0x74, 0x79, 0x70]);
    final remoteStorySha = sha256.convert(remoteStoryBytes).toString();
    final tamperedBytes = Uint8List.fromList([9, 9, 9, 9]);

    var stateCalls = 0;
    String? uploadedPhotoTakenAt;
    String? uploadedStoryPhotoId;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      if (req.headers.value(HttpHeaders.authorizationHeader) != 'Bearer tok_test_12345678901234567890123456') {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'error': 'token'}));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/v1/album/state') {
        stateCalls++;
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'album': {
            'id': '11111111-1111-1111-1111-111111111111',
            'title': 'عيلة أبي',
            'side': 'paternal',
            'code': '9876WXYZ',
          },
          'me': {'id': '22222222-2222-2222-2222-222222222222', 'name': 'سارة', 'is_owner': true},
          'members': [
            {'id': '22222222-2222-2222-2222-222222222222', 'name': 'سارة', 'is_owner': true}
          ],
          'photos': [
            {
              'id': '33333333-3333-3333-3333-333333333333',
              'sha256': remotePhotoSha,
              'caption': 'صورة بعيدة',
              'created_at': '2026-01-01T00:00:00Z',
              'taken_at': '1999-03-04T00:00:00Z',
              'added_by': 'عمي',
              'bytes': remotePhotoBytes.length,
            },
            {
              // Tampered photo whose bytes won't match declared SHA-256.
              'id': '44444444-4444-4444-4444-444444444444',
              'sha256': 'a' * 64,
              'created_at': '2026-01-02T00:00:00Z',
              'bytes': tamperedBytes.length,
            },
          ],
          'stories': [
            {
              'id': '55555555-5555-5555-5555-555555555555',
              'photo_id': '33333333-3333-3333-3333-333333333333',
              'sha256': remoteStorySha,
              'title': 'صوت عمي',
              'duration_ms': 3500,
              'peaks': base64Encode([10, 80, 120]),
              'recorded_by': 'عمي',
              'created_at': '2026-01-03T00:00:00Z',
              'bytes': remoteStoryBytes.length,
            },
          ],
        }));
      } else if (req.method == 'GET' && path == '/v1/album/photos/33333333-3333-3333-3333-333333333333') {
        req.response.statusCode = 200;
        req.response.add(remotePhotoBytes);
      } else if (req.method == 'GET' && path == '/v1/album/photos/44444444-4444-4444-4444-444444444444') {
        req.response.statusCode = 200;
        req.response.add(tamperedBytes);
      } else if (req.method == 'GET' && path == '/v1/album/stories/55555555-5555-5555-5555-555555555555') {
        req.response.statusCode = 200;
        req.response.add(remoteStoryBytes);
      } else if (req.method == 'POST' && path == '/v1/album/photos') {
        uploadedPhotoTakenAt = req.headers.value('x-hikayat-taken-at');
        await req.drain<void>();
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'id': '66666666-6666-6666-6666-666666666666',
          'sha256': req.headers.value('x-hikayat-sha256'),
        }));
      } else if (req.method == 'POST' && path == '/v1/album/stories') {
        uploadedStoryPhotoId = req.headers.value('x-hikayat-photo-id');
        await req.drain<void>();
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'id': '77777777-7777-7777-7777-777777777777',
          'sha256': req.headers.value('x-hikayat-sha256'),
        }));
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });

    try {
      Cloud.debugBaseUrlOverride = 'http://127.0.0.1:${server.port}';
      final album = await repo.createAlbum(
        title: 'عيلة أبي',
        side: 'paternal',
        remoteId: '11111111-1111-1111-1111-111111111111',
        cloudToken: 'tok_test_12345678901234567890123456',
      );

      // Seed 1 local photo (with takenAt) + 1 local story attached to it.
      final localImg = Uint8List.fromList([0xFF, 0xD8, 7, 7, 7, 0xFF, 0xD9]);
      final localAud = Uint8List.fromList([0, 0, 0, 16, 0x66, 0x74, 0x79, 0x70]);
      final localImgFile = File(await Db.abs('photos/${album.id}/local1.jpg'));
      await localImgFile.parent.create(recursive: true);
      await localImgFile.writeAsBytes(localImg);
      final localAudFile = File(await Db.abs('audio/local_st1.m4a'));
      await localAudFile.parent.create(recursive: true);
      await localAudFile.writeAsBytes(localAud);

      final takenMs = DateTime.utc(2001, 6, 15, 12, 0).millisecondsSinceEpoch;
      await repo.insertPhoto(Photo(
        id: 'local1',
        albumId: album.id,
        relPath: 'photos/${album.id}/local1.jpg',
        thumbRelPath: 'photos/${album.id}/local1.jpg',
        createdAt: 5000,
        takenAt: takenMs,
        sha256: sha256.convert(localImg).toString(),
      ));
      await repo.insertStory(Story(
        id: 'local_st1',
        albumId: album.id,
        photoId: 'local1',
        title: 'حكايتي',
        audioRelPath: 'audio/local_st1.m4a',
        durationMs: 2000,
        createdAt: 6000,
        sha256: sha256.convert(localAud).toString(),
      ));

      final res = await Sync.sync(
        repo: repo,
        album: album,
        token: album.cloudToken!,
      );

      // State was fetched ONCE, tampered photo rejected, valid photo + story pulled & pushed!
      expect(stateCalls, 1);
      expect(res.photosGot, 1);
      expect(res.storiesGot, 1);
      expect(res.photosSent, 1);
      expect(res.storiesSent, 1);
      expect(uploadedPhotoTakenAt, isNotNull);
      expect(uploadedPhotoTakenAt, contains('2001-06-15'));
      expect(uploadedStoryPhotoId, '66666666-6666-6666-6666-666666666666');

      // Pulled story is attached to the pulled local photo ID, and thumb path != full path.
      final pulledPhoto = await repo.photoByHash(album.id, remotePhotoSha);
      expect(pulledPhoto, isNotNull);
      expect(pulledPhoto!.thumbRelPath, isNot(equals(pulledPhoto.relPath)));
      final pulledStories = await repo.storiesOnPhoto(pulledPhoto.id);
      expect(pulledStories.length, 1);
      expect(pulledStories.first.title, 'صوت عمي');
    } finally {
      await server.close(force: true);
    }
  });
}
