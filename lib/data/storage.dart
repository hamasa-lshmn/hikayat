import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'models.dart';
import 'repo.dart';

class ImportResult {
  final String albumId;
  final int photosAdded;
  final int storiesAdded;
  final String? exporter;
  final bool createdAlbum;

  const ImportResult({
    required this.albumId,
    required this.photosAdded,
    required this.storiesAdded,
    this.exporter,
    required this.createdAlbum,
  });

  int get added => photosAdded + storiesAdded;
}

class RemotePhotoSaved {
  final String relPath;
  final String thumbRelPath;
  final int? width;
  final int? height;

  const RemotePhotoSaved({
    required this.relPath,
    required this.thumbRelPath,
    this.width,
    this.height,
  });
}

/// Files on the phone: photos, voices, and the `.hky` album file that travels on
/// WhatsApp. No network code lives in this file, on purpose.
class Storage {
  static final RegExp _safeIdRe = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

  static const int maxArchiveEntries = 2000;
  static const int maxArchiveBytes = 250 * 1024 * 1024; // 250 MB uncompressed
  static const int maxSinglePhotoBytes = 15 * 1024 * 1024; // 15 MB
  static const int maxSingleAudioBytes = 25 * 1024 * 1024; // 25 MB
  static const int maxJsonEntryBytes = 10 * 1024 * 1024; // 10 MB
  static const int _exifReadCapBytes = 128 * 1024; // 128 KB JPEG header window

  static bool isSafeId(String? value) =>
      value != null && _safeIdRe.hasMatch(value);

  static String _sanitizeId(String? raw, String prefix) =>
      isSafeId(raw) ? raw! : newId(prefix);

  static void _assertSafeArchiveName(String name) {
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.startsWith('\\') ||
        name.contains('\\') ||
        name.contains(':')) {
      throw const FormatException('unsafe archive entry path');
    }
    for (final seg in name.split('/')) {
      if (seg == '..') {
        throw const FormatException('archive path traversal rejected');
      }
    }
  }

  static String _safeResolve(String root, List<String> segments) {
    final canonicalRoot = p.canonicalize(root);
    final candidate = p.canonicalize(p.joinAll([canonicalRoot, ...segments]));
    if (!p.isWithin(canonicalRoot, candidate)) {
      throw const FormatException('path escapes storage root');
    }
    return candidate;
  }

  static Future<String> _dir(String rel) async {
    final root = await Db.root();
    final abs = _safeResolve(root, p.split(rel));
    final d = Directory(abs);
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  static Future<String> audioDir() => _dir('audio');
  static Future<String> exportDir() => _dir('exports');

  static Future<String> absolute(String rel) async {
    final root = await Db.root();
    return _safeResolve(root, p.split(rel));
  }

  /// Compresses into the app folder and returns the new photo row.
  /// Handles full-image and thumbnail compression independently so a thumbnail
  /// failure never overwrites the compressed full photo with the raw original.
  static Future<Photo?> importPhoto({
    required String sourcePath,
    required Album album,
    String? myName,
  }) async {
    final root = await Db.root();
    final safeAlbumId = _sanitizeId(album.id, 'a');
    final id = newId('ph');
    final relDir = p.join('photos', safeAlbumId);
    final dirPath = _safeResolve(root, ['photos', safeAlbumId]);
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final fullRel = p.join(relDir, '$id.jpg');
    final thumbRel = p.join(relDir, '${id}_t.jpg');
    final fullAbs = _safeResolve(root, ['photos', safeAlbumId, '$id.jpg']);
    final thumbAbs = _safeResolve(root, ['photos', safeAlbumId, '${id}_t.jpg']);

    // 1. Compress full image (independent fallback to original copy).
    bool fullCompressed = false;
    try {
      final a = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        fullAbs,
        minWidth: 2048,
        minHeight: 2048,
        quality: 85,
        keepExif: false,
      );
      fullCompressed = a != null && File(fullAbs).existsSync();
    } catch (_) {
      fullCompressed = false;
    }
    if (!fullCompressed) {
      await File(sourcePath).copy(fullAbs);
    }

    final full = File(fullAbs);
    if (!full.existsSync()) return null;

    // 2. Compress thumbnail from fullAbs (fallback to copying fullAbs, never raw original).
    bool thumbCompressed = false;
    try {
      final b = await FlutterImageCompress.compressAndGetFile(
        fullAbs,
        thumbAbs,
        minWidth: 480,
        minHeight: 480,
        quality: 78,
        keepExif: false,
      );
      thumbCompressed = b != null && File(thumbAbs).existsSync();
    } catch (_) {
      thumbCompressed = false;
    }
    if (!thumbCompressed) {
      await full.copy(thumbAbs);
    }

    final bytes = await full.readAsBytes();
    final sha = sha256.convert(bytes).toString();
    final dims = await _imageDimensions(bytes);

    // Read only the first 128 KB of the original file to extract EXIF metadata.
    final exifBytes = await _readHeadBytes(sourcePath, _exifReadCapBytes);
    final exif = exifBytes == null ? null : parseExifDate(exifBytes);
    final created = DateTime.now().millisecondsSinceEpoch;
    final fallbackTakenAt = File(sourcePath).existsSync()
        ? File(sourcePath).lastModifiedSync().millisecondsSinceEpoch
        : created;

    return Photo(
      id: id,
      albumId: album.id,
      relPath: fullRel,
      thumbRelPath: thumbRel,
      width: dims.width,
      height: dims.height,
      addedBy: myName,
      createdAt: created,
      takenAt: exif ?? fallbackTakenAt,
      sha256: sha,
    );
  }

  /// Saves a photo downloaded from a shared album and generates a real 480px thumbnail.
  static Future<RemotePhotoSaved> writeRemotePhoto(
    String albumId,
    String remoteId,
    Uint8List bytes,
  ) async {
    final root = await Db.root();
    final safeAlbum = _sanitizeId(albumId, 'a');
    final safeRemote = _sanitizeId(remoteId, 'r');
    final relDir = p.join('photos', safeAlbum);
    final dirPath = _safeResolve(root, ['photos', safeAlbum]);
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final fullName = 'r_$safeRemote.jpg';
    final thumbName = 'r_${safeRemote}_t.jpg';
    final fullRel = p.join(relDir, fullName);
    final thumbRel = p.join(relDir, thumbName);
    final fullAbs = _safeResolve(root, ['photos', safeAlbum, fullName]);
    final thumbAbs = _safeResolve(root, ['photos', safeAlbum, thumbName]);

    await File(fullAbs).writeAsBytes(bytes, flush: true);

    bool thumbCreated = false;
    try {
      final t = await FlutterImageCompress.compressAndGetFile(
        fullAbs,
        thumbAbs,
        minWidth: 480,
        minHeight: 480,
        quality: 78,
        keepExif: false,
      );
      thumbCreated = t != null && File(thumbAbs).existsSync();
    } catch (_) {
      thumbCreated = false;
    }
    if (!thumbCreated) {
      await File(fullAbs).copy(thumbAbs);
    }

    final dims = await _imageDimensions(bytes);
    return RemotePhotoSaved(
      relPath: fullRel,
      thumbRelPath: thumbRel,
      width: dims.width,
      height: dims.height,
    );
  }

  /// Saves a voice story downloaded from a shared album.
  static Future<String> writeRemoteStory(
    String albumId,
    String remoteId,
    Uint8List bytes,
  ) async {
    final root = await Db.root();
    final safeRemote = _sanitizeId(remoteId, 'st');
    final adir = Directory(_safeResolve(root, ['audio']));
    if (!adir.existsSync()) adir.createSync(recursive: true);

    final rel = p.join('audio', 'r_$safeRemote.m4a');
    final abs = _safeResolve(root, ['audio', 'r_$safeRemote.m4a']);
    await File(abs).writeAsBytes(bytes, flush: true);
    return rel;
  }

  /// Ensures a photo fits under [maxBytes] (default 4 MB) before cloud upload,
  /// iteratively re-compressing oversized photos instead of silently skipping them.
  static Future<Uint8List?> compressForUpload(
    File file, {
    int maxBytes = 4 * 1024 * 1024,
  }) async {
    if (!file.existsSync()) return null;
    final original = await file.readAsBytes();
    if (original.length <= maxBytes) return original;

    const attempts = <(int dim, int quality)>[
      (1920, 78),
      (1600, 70),
      (1280, 62),
      (1024, 52),
    ];
    for (final (dim, quality) in attempts) {
      try {
        final compressed = await FlutterImageCompress.compressWithFile(
          file.path,
          minWidth: dim,
          minHeight: dim,
          quality: quality,
          keepExif: false,
        );
        if (compressed != null && compressed.length <= maxBytes) {
          return compressed;
        }
      } catch (_) {
        break;
      }
    }
    return null;
  }

  static Future<Story?> buildStory({
    required String audioPath,
    required Album album,
    String? photoId,
    String? title,
    required int durationMs,
    required Uint8List peaks,
    String? myName,
  }) async {
    final src = File(audioPath);
    if (!src.existsSync()) return null;
    final root = await Db.root();
    final id = newId('st');
    final adir = Directory(_safeResolve(root, ['audio']));
    if (!adir.existsSync()) adir.createSync(recursive: true);
    final rel = p.join('audio', '$id.m4a');
    final abs = _safeResolve(root, ['audio', '$id.m4a']);
    await src.copy(abs);
    try {
      await src.delete();
    } catch (_) {}
    final bytes = await File(abs).readAsBytes();
    return Story(
      id: id,
      albumId: album.id,
      photoId: photoId,
      title: (title == null || title.trim().isEmpty) ? null : title.trim(),
      audioRelPath: rel,
      durationMs: durationMs,
      peaks: peaks,
      recordedBy: myName,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      sha256: sha256.convert(bytes).toString(),
    );
  }

  /// One `.hky` archive file the family can send on WhatsApp.
  /// Streams media files directly from disk via [ZipFileEncoder] to avoid OOM.
  static Future<File> exportAlbum({
    required Album album,
    required List<Photo> photos,
    required List<Story> stories,
    String? myName,
  }) async {
    final root = await Db.root();
    final outDir = await exportDir();
    final safeTitle =
        album.title.replaceAll(RegExp(r'[^\w\u0600-\u06FF ]+'), '_').trim();
    final outPath = p.join(
      outDir,
      'hekayat-${safeTitle.isEmpty ? album.id : safeTitle}.hky',
    );

    final manifest = <String, Object?>{
      'app': 'hekayat',
      'format': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'exporter': myName,
      'album': {
        'id': album.id,
        'title': album.title,
        'side': album.side,
        'created_at': album.createdAt,
      },
    };
    final photosOut = <Object?>[];
    final storiesOut = <Object?>[];

    final encoder = ZipFileEncoder();
    encoder.create(outPath, level: ZipFileEncoder.gzip);
    try {
      for (final ph in photos) {
        final fullAbs = _safeResolve(root, p.split(ph.relPath));
        final f = File(fullAbs);
        if (!f.existsSync()) continue;
        final safeId = _sanitizeId(ph.id, 'ph');
        final photoEntry = 'photos/$safeId.jpg';
        // JPEGs are already compressed; store streams straight from disk.
        await encoder.addFile(f, photoEntry, ZipFileEncoder.store);

        String? thumbEntry;
        if (ph.thumbRelPath != null) {
          final thumbAbs = _safeResolve(root, p.split(ph.thumbRelPath!));
          final tf = File(thumbAbs);
          if (tf.existsSync()) {
            thumbEntry = 'thumbs/$safeId.jpg';
            await encoder.addFile(tf, thumbEntry, ZipFileEncoder.store);
          }
        }
        photosOut.add({
          'id': safeId,
          'caption': ph.caption,
          'added_by': ph.addedBy,
          'created_at': ph.createdAt,
          'taken_at': ph.takenAt,
          'sha256': ph.sha256,
          'width': ph.width,
          'height': ph.height,
          'file': photoEntry,
          'thumb': thumbEntry,
        });
      }

      for (final st in stories) {
        final audioAbs = _safeResolve(root, p.split(st.audioRelPath));
        final f = File(audioAbs);
        if (!f.existsSync()) continue;
        final safeId = _sanitizeId(st.id, 'st');
        final audioEntry = 'audio/$safeId.m4a';
        await encoder.addFile(f, audioEntry, ZipFileEncoder.store);
        storiesOut.add({
          'id': safeId,
          'photo_id': st.photoId,
          'title': st.title,
          'duration_ms': st.durationMs,
          'peaks': st.peaks == null ? null : base64Encode(st.peaks!),
          'recorded_by': st.recordedBy,
          'created_at': st.createdAt,
          'sha256': st.sha256,
          'file': audioEntry,
        });
      }

      final items = <String, Object?>{
        'photos': photosOut,
        'stories': storiesOut,
      };
      final mb = utf8.encode(jsonEncode(manifest));
      encoder.addArchiveFile(ArchiveFile('manifest.json', mb.length, mb));
      final ib = utf8.encode(jsonEncode(items));
      encoder.addArchiveFile(ArchiveFile('items.json', ib.length, ib));
    } finally {
      await encoder.close();
    }

    return File(outPath);
  }

  /// Safely merges a `.hky` album package into this phone.
  ///
  /// Protections:
  /// - Streams zip header via [InputFileStream]
  /// - Enforces max entry count & total uncompressed byte caps
  /// - Rejects Zip-Slip entry names (`..`, leading `/`, `\`, `:`)
  /// - Sanitizes all album/photo/story IDs with `[a-zA-Z0-9_-]{1,64}` and
  ///   asserts every destination file stays inside `Db.root()`
  /// - Preserves original `albumId` so re-importing merges cleanly without
  ///   creating duplicate albums, and remaps `story.photoId` by `sha256`.
  static Future<ImportResult> importPackage(String zipPath) async {
    final input = InputFileStream(zipPath);
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } finally {
      await input.close();
    }

    if (archive.files.length > maxArchiveEntries) {
      throw const FormatException('archive has too many entries');
    }

    final entriesByName = <String, ArchiveFile>{};
    var totalDeclaredBytes = 0;
    for (final f in archive.files) {
      _assertSafeArchiveName(f.name);
      if (f.size < 0) {
        throw const FormatException('invalid archive entry size');
      }
      totalDeclaredBytes += f.size;
      if (totalDeclaredBytes > maxArchiveBytes) {
        throw const FormatException('archive exceeds size limit');
      }
      entriesByName[f.name] = f;
    }

    final manifestFile = entriesByName['manifest.json'];
    final itemsFile = entriesByName['items.json'];
    if (manifestFile == null || itemsFile == null) {
      throw const FormatException('not a hekayat box');
    }
    if (manifestFile.size > maxJsonEntryBytes || itemsFile.size > maxJsonEntryBytes) {
      throw const FormatException('manifest exceeds size limit');
    }

    final manifestBytes = manifestFile.readBytes();
    final itemsBytes = itemsFile.readBytes();
    if (manifestBytes == null || itemsBytes == null) {
      throw const FormatException('unreadable archive metadata');
    }

    final manifestDecoded = jsonDecode(utf8.decode(manifestBytes));
    final itemsDecoded = jsonDecode(utf8.decode(itemsBytes));
    if (manifestDecoded is! Map || itemsDecoded is! Map) {
      throw const FormatException('invalid archive metadata');
    }
    final manifest = manifestDecoded.cast<String, Object?>();
    final items = itemsDecoded.cast<String, Object?>();

    final albumMap =
        (manifest['album'] as Map?)?.cast<String, Object?>() ?? const {};
    final exporter = (manifest['exporter'] as String?)?.trim();
    final rawAlbumId = albumMap['id'] as String?;
    final safeAlbumId = _sanitizeId(rawAlbumId, 'a');
    final albumTitle =
        ((albumMap['title'] as String?)?.trim().isNotEmpty == true)
            ? (albumMap['title'] as String).trim()
            : 'حكايات';
    final rawSide = albumMap['side'] as String?;
    final albumSide =
        (rawSide == 'paternal' || rawSide == 'maternal' || rawSide == 'family')
            ? rawSide!
            : 'family';
    final albumCreatedAt = (albumMap['created_at'] as num?)?.toInt();

    final repo = const Repo();
    final existingAlbum = await repo.album(safeAlbumId);
    final createdAlbum = existingAlbum == null;

    final root = await Db.root();
    final photoDir = Directory(_safeResolve(root, ['photos', safeAlbumId]));
    if (!photoDir.existsSync()) photoDir.createSync(recursive: true);
    final audioDirObj = Directory(_safeResolve(root, ['audio']));
    if (!audioDirObj.existsSync()) audioDirObj.createSync(recursive: true);

    final writtenFiles = <String>[];
    final photosToInsert = <Photo>[];
    final storiesToInsert = <Story>[];
    final photoIdMap = <String, String>{};
    final pendingPhotoHashes = <String, String>{}; // sha -> local photo id
    final pendingStoryHashes = <String>{};
    var totalExtractedBytes = manifestBytes.length + itemsBytes.length;

    try {
      final rawPhotos = (items['photos'] as List?) ?? const [];
      for (final raw in rawPhotos) {
        if (raw is! Map) continue;
        final m = raw.cast<String, Object?>();
        final rawPhotoId = m['id'] as String?;
        final fileEntryName = m['file'] as String?;
        if (fileEntryName == null) continue;
        _assertSafeArchiveName(fileEntryName);

        final af = entriesByName[fileEntryName];
        if (af == null) continue;
        if (af.size > maxSinglePhotoBytes) continue;
        final data = af.readBytes();
        if (data == null || data.isEmpty || data.length > maxSinglePhotoBytes) {
          continue;
        }
        totalExtractedBytes += data.length;
        if (totalExtractedBytes > maxArchiveBytes) {
          throw const FormatException('archive exceeds size limit');
        }

        final computedSha = sha256.convert(data).toString();

        // Check if this album already has this photo (either in DB or earlier in this batch).
        final existingByBatch = pendingPhotoHashes[computedSha];
        if (existingByBatch != null) {
          if (rawPhotoId != null) photoIdMap[rawPhotoId] = existingByBatch;
          continue;
        }
        if (!createdAlbum) {
          final existingPhoto = await repo.photoByHash(safeAlbumId, computedSha);
          if (existingPhoto != null) {
            if (rawPhotoId != null) photoIdMap[rawPhotoId] = existingPhoto.id;
            continue;
          }
        }

        var localPhotoId = _sanitizeId(rawPhotoId, 'ph');
        // Avoid PK collision if another album already uses this exact photo ID.
        if (await repo.photo(localPhotoId) != null ||
            photosToInsert.any((p) => p.id == localPhotoId)) {
          localPhotoId = newId('ph');
        }

        final photoRel = p.join('photos', safeAlbumId, '$localPhotoId.jpg');
        final photoAbs =
            _safeResolve(root, ['photos', safeAlbumId, '$localPhotoId.jpg']);
        await File(photoAbs).writeAsBytes(data, flush: true);
        writtenFiles.add(photoAbs);

        String? thumbRel;
        final thumbName = m['thumb'] as String?;
        if (thumbName != null && thumbName.isNotEmpty) {
          _assertSafeArchiveName(thumbName);
          final tf = entriesByName[thumbName];
          final td = tf?.readBytes();
          if (td != null && td.isNotEmpty && td.length <= maxSinglePhotoBytes) {
            totalExtractedBytes += td.length;
            if (totalExtractedBytes > maxArchiveBytes) {
              throw const FormatException('archive exceeds size limit');
            }
            thumbRel = p.join('photos', safeAlbumId, '${localPhotoId}_t.jpg');
            final thumbAbs = _safeResolve(
                root, ['photos', safeAlbumId, '${localPhotoId}_t.jpg']);
            await File(thumbAbs).writeAsBytes(td, flush: true);
            writtenFiles.add(thumbAbs);
          }
        }

        photosToInsert.add(Photo(
          id: localPhotoId,
          albumId: safeAlbumId,
          relPath: photoRel,
          thumbRelPath: thumbRel ?? photoRel,
          width: (m['width'] as num?)?.toInt(),
          height: (m['height'] as num?)?.toInt(),
          caption: m['caption'] as String?,
          addedBy: m['added_by'] as String?,
          createdAt: (m['created_at'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
          takenAt: (m['taken_at'] as num?)?.toInt(),
          sha256: computedSha,
        ));
        pendingPhotoHashes[computedSha] = localPhotoId;
        if (rawPhotoId != null) {
          photoIdMap[rawPhotoId] = localPhotoId;
        }
      }

      // Existing photo IDs in this album (for stories referencing already-present photos).
      final existingAlbumPhotoIds = createdAlbum
          ? const <String>{}
          : (await repo.photos(safeAlbumId)).map((p) => p.id).toSet();

      final rawStories = (items['stories'] as List?) ?? const [];
      for (final raw in rawStories) {
        if (raw is! Map) continue;
        final m = raw.cast<String, Object?>();
        final fileEntryName = m['file'] as String?;
        if (fileEntryName == null) continue;
        _assertSafeArchiveName(fileEntryName);

        final af = entriesByName[fileEntryName];
        if (af == null) continue;
        if (af.size > maxSingleAudioBytes) continue;
        final data = af.readBytes();
        if (data == null || data.isEmpty || data.length > maxSingleAudioBytes) {
          continue;
        }
        totalExtractedBytes += data.length;
        if (totalExtractedBytes > maxArchiveBytes) {
          throw const FormatException('archive exceeds size limit');
        }

        final computedSha = sha256.convert(data).toString();
        if (pendingStoryHashes.contains(computedSha)) continue;
        if (!createdAlbum && await repo.hasStoryHash(safeAlbumId, computedSha)) {
          continue;
        }

        var localStoryId = _sanitizeId(m['id'] as String?, 'st');
        final db = await Db.get();
        final existingStory = await db.query(
          'stories',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [localStoryId],
          limit: 1,
        );
        if (existingStory.isNotEmpty ||
            storiesToInsert.any((s) => s.id == localStoryId)) {
          localStoryId = newId('st');
        }

        // Remap photo_id via sha256-resolved map so stories stay attached on re-import.
        final rawStoryPhotoId = m['photo_id'] as String?;
        String? resolvedPhotoId;
        if (rawStoryPhotoId != null && rawStoryPhotoId.isNotEmpty) {
          if (photoIdMap.containsKey(rawStoryPhotoId)) {
            resolvedPhotoId = photoIdMap[rawStoryPhotoId];
          } else if (existingAlbumPhotoIds.contains(rawStoryPhotoId)) {
            resolvedPhotoId = rawStoryPhotoId;
          }
        }

        final audioRel = p.join('audio', '$localStoryId.m4a');
        final audioAbs = _safeResolve(root, ['audio', '$localStoryId.m4a']);
        await File(audioAbs).writeAsBytes(data, flush: true);
        writtenFiles.add(audioAbs);

        Uint8List? peaks;
        final peaksB64 = m['peaks'] as String?;
        if (peaksB64 != null && peaksB64.isNotEmpty) {
          try {
            peaks = base64Decode(peaksB64);
          } catch (_) {}
        }

        storiesToInsert.add(Story(
          id: localStoryId,
          albumId: safeAlbumId,
          photoId: resolvedPhotoId,
          title: m['title'] as String?,
          audioRelPath: audioRel,
          durationMs: (m['duration_ms'] as num?)?.toInt() ?? 0,
          peaks: peaks,
          recordedBy: m['recorded_by'] as String?,
          createdAt: (m['created_at'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
          sha256: computedSha,
        ));
        pendingStoryHashes.add(computedSha);
      }

      // Commit album, photos, and stories atomically in one SQLite transaction.
      final db = await Db.get();
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.transaction((txn) async {
        if (createdAlbum) {
          final album = Album(
            id: safeAlbumId,
            title: albumTitle,
            side: albumSide,
            createdAt: albumCreatedAt ?? now,
            updatedAt: now,
          );
          await txn.insert('albums', album.toMap());
        } else {
          await txn.update(
            'albums',
            {'updated_at': now},
            where: 'id = ?',
            whereArgs: [safeAlbumId],
          );
        }
        for (final ph in photosToInsert) {
          await txn.insert(
            'photos',
            ph.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        for (final st in storiesToInsert) {
          await txn.insert(
            'stories',
            st.toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      });

      return ImportResult(
        albumId: safeAlbumId,
        photosAdded: photosToInsert.length,
        storiesAdded: storiesToInsert.length,
        exporter: exporter,
        createdAlbum: createdAlbum,
      );
    } catch (_) {
      for (final filePath in writtenFiles) {
        try {
          final f = File(filePath);
          if (f.existsSync()) await f.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<({int? width, int? height})> _imageDimensions(
    Uint8List bytes,
  ) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      return (width: w, height: h);
    } catch (_) {
      return (width: null, height: null);
    }
  }

  static Future<Uint8List?> _readHeadBytes(String path, int maxBytes) async {
    try {
      final raf = await File(path).open();
      try {
        final len = await raf.length();
        final toRead = len < maxBytes ? len : maxBytes;
        if (toRead <= 0) return null;
        return await raf.read(toRead);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// Minimal JPEG EXIF reader preferring DateTimeOriginal (0x9003) over
  /// DateTime (0x0132), properly handling 0xFF fill bytes before markers.
  /// Returns null rather than guessing when the file has no usable date.
  @visibleForTesting
  static int? parseExifDate(Uint8List bytes) {
    try {
      if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
      var i = 2;
      while (i < bytes.length) {
        if (bytes[i] != 0xFF) return null;
        // Skip any number of 0xFF fill bytes before the marker byte.
        while (i < bytes.length && bytes[i] == 0xFF) {
          i++;
        }
        if (i >= bytes.length) return null;
        final marker = bytes[i++];
        // Standalone markers without length fields (RST0..RST7, SOI, EOI, TEM).
        if (marker == 0xD9 || marker == 0xDA) return null;
        if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
          continue;
        }
        if (i + 2 > bytes.length) return null;
        final len = (bytes[i] << 8) | bytes[i + 1];
        if (len < 2 || i + len > bytes.length) return null;
        if (marker == 0xE1) {
          final s = i + 2;
          if (s + 6 <= i + len &&
              bytes[s] == 0x45 && // E
              bytes[s + 1] == 0x78 && // x
              bytes[s + 2] == 0x69 && // i
              bytes[s + 3] == 0x66 && // f
              bytes[s + 4] == 0x00 &&
              bytes[s + 5] == 0x00) {
            final d = _tiffDate(bytes, s + 6, i + len);
            if (d != null) return d;
          }
        }
        i += len;
      }
    } catch (_) {}
    return null;
  }

  static int? _tiffDate(Uint8List b, int base, int limit) {
    if (base + 8 > limit) return null;
    final bool le;
    if (b[base] == 0x49 && b[base + 1] == 0x49) {
      le = true;
    } else if (b[base] == 0x4D && b[base + 1] == 0x4D) {
      le = false;
    } else {
      return null;
    }
    int u16(int o) => le ? (b[o] | (b[o + 1] << 8)) : ((b[o] << 8) | b[o + 1]);
    int u32(int o) => le
        ? (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) &
            0xFFFFFFFF
        : ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) &
            0xFFFFFFFF;

    if (u16(base + 2) != 0x002A) return null;
    final ifd0 = base + u32(base + 4);
    int? exifIfd;
    String? dateOriginal; // 0x9003 (preferred)
    String? dateModified; // 0x0132 (fallback)

    void scan(int ifdOffset) {
      if (ifdOffset < base || ifdOffset + 2 > limit) return;
      final n = u16(ifdOffset);
      for (var k = 0; k < n; k++) {
        final e = ifdOffset + 2 + k * 12;
        if (e + 12 > limit) return;
        final tag = u16(e);
        final type = u16(e + 2);
        final count = u32(e + 4);
        if (tag == 0x8769) {
          exifIfd = base + u32(e + 8);
        } else if (tag == 0x9003 || tag == 0x0132) {
          if (type == 2 && count >= 19) {
            final off = base + u32(e + 8);
            if (off >= base && off + 19 <= limit) {
              final str = String.fromCharCodes(b.sublist(off, off + 19));
              if (tag == 0x9003) {
                dateOriginal = str;
              } else {
                dateModified ??= str;
              }
            }
          }
        }
      }
    }

    scan(ifd0);
    final ex = exifIfd;
    if (ex != null) scan(ex);
    final s = dateOriginal ?? dateModified;
    if (s == null) return null;
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})')
        .firstMatch(s);
    if (m == null) return null;
    try {
      final dt = DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
        int.parse(m.group(4)!),
        int.parse(m.group(5)!),
        int.parse(m.group(6)!),
      );
      if (dt.year < 1900) return null;
      return dt.millisecondsSinceEpoch;
    } catch (_) {
      return null;
    }
  }
}
