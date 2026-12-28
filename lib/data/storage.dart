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

part 'storage_archive.dart';
part 'storage_exif.dart';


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


  static Future<File> exportAlbum({
    required Album album,
    required List<Photo> photos,
    required List<Story> stories,
    String? myName,
  }) =>
      _exportAlbumImpl(
        album: album,
        photos: photos,
        stories: stories,
        myName: myName,
      );

  static Future<ImportResult> importPackage(String zipPath) =>
      _importPackageImpl(zipPath);

  static Future<({int? width, int? height})> _imageDimensions(
    Uint8List bytes,
  ) =>
      _imageDimensionsImpl(bytes);

  static Future<Uint8List?> _readHeadBytes(String path, int maxBytes) =>
      _readHeadBytesImpl(path, maxBytes);

  static int? parseExifDate(Uint8List bytes) => _parseExifDateImpl(bytes);

  static int? _tiffDate(Uint8List b, int base, int limit) =>
      _tiffDateImpl(b, base, limit);

}
