import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;

import 'db.dart';
import 'models.dart';
import 'repo.dart';

class ImportResult {
  final String albumId;
  final int added;
  final String? exporter;
  final bool createdAlbum;
  const ImportResult(this.albumId, this.added, this.exporter, this.createdAlbum);
}

/// Files on the phone: photos, voices, and the album file that travels on
/// WhatsApp. No network code lives in this file, on purpose.
class Storage {
  static Future<String> _dir(String rel) async {
    final root = await Db.root();
    final d = Directory(p.join(root, rel));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  static Future<String> audioDir() => _dir('audio');
  static Future<String> exportDir() => _dir('exports');

  static Future<String> absolute(String rel) async {
    final root = await Db.root();
    return p.join(root, rel);
  }

  /// Compresses into the app folder and returns the new photo row.
  /// Falls back to a plain copy when the native compressor refuses a file.
  static Future<Photo?> importPhoto({
    required String sourcePath,
    required Album album,
    String? myName,
  }) async {
    final root = await Db.root();
    final id = newId('ph');
    final relDir = p.join('photos', album.id);
    final dir = Directory(p.join(root, relDir));
    if (!dir.existsSync()) dir.createSync(recursive: true);

    final fullRel = p.join(relDir, '$id.jpg');
    final thumbRel = p.join(relDir, '${id}_t.jpg');
    final fullAbs = p.join(root, fullRel);
    final thumbAbs = p.join(root, thumbRel);

    try {
      final a = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        fullAbs,
        minWidth: 2048,
        minHeight: 2048,
        quality: 85,
        keepExif: false,
      );
      final b = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        thumbAbs,
        minWidth: 480,
        minHeight: 480,
        quality: 78,
        keepExif: false,
      );
      if (a == null || b == null) {
        File(sourcePath).copySync(fullAbs);
      }
    } catch (_) {
      File(sourcePath).copySync(fullAbs);
      File(sourcePath).copySync(thumbAbs);
    }

    final full = File(fullAbs);
    if (!full.existsSync()) return null;
    if (!File(thumbAbs).existsSync()) {
      full.copySync(thumbAbs);
    }

    final bytes = await full.readAsBytes();
    final sha = sha256.convert(bytes).toString();
    int? w;
    int? h;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      w = frame.image.width;
      h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
    } catch (_) {}

    final sourceBytes = await File(sourcePath).readAsBytes();
    final exif = _exifDate(sourceBytes);
    final created = DateTime.now().millisecondsSinceEpoch;

    final photo = Photo(
      id: id,
      albumId: album.id,
      relPath: fullRel,
      thumbRelPath: thumbRel,
      width: w,
      height: h,
      addedBy: myName,
      createdAt: created,
      takenAt: exif ?? File(sourcePath).lastModifiedSync().millisecondsSinceEpoch,
      sha256: sha,
    );
    return photo;
  }

  /// Saves a photo that came from the album onto this phone.
  static Future<String> writeRemotePhoto(String albumId, String remoteId, List<int> bytes) async {
    final root = await Db.root();
    final relDir = p.join('photos', albumId);
    final dir = Directory(p.join(root, relDir));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final rel = p.join(relDir, 'r_$remoteId.jpg');
    await File(p.join(root, rel)).writeAsBytes(bytes, flush: true);
    return rel;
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
    final id = newId('st');
    final relDir = 'audio';
    final dir = Directory(p.join(await Db.root(), relDir));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final rel = p.join(relDir, '$id.m4a');
    final abs = p.join(await Db.root(), rel);
    src.copySync(abs);
    try {
      src.deleteSync();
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

  /// One file the family can send on WhatsApp.
  static Future<File> exportAlbum({
    required Album album,
    required List<Photo> photos,
    required List<Story> stories,
    String? myName,
  }) async {
    final root = await Db.root();
    final archive = Archive();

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
    final items = <String, Object?>{
      'photos': <Object?>[],
      'stories': <Object?>[],
    };

    final photosOut = <Object?>[];
    for (final ph in photos) {
      final f = File(p.join(root, ph.relPath));
      if (!f.existsSync()) continue;
      final data = await f.readAsBytes();
      archive.addFile(ArchiveFile('photos/${ph.id}.jpg', data.length, data));
      String? thumbName;
      if (ph.thumbRelPath != null) {
        final tf = File(p.join(root, ph.thumbRelPath!));
        if (tf.existsSync()) {
          final td = await tf.readAsBytes();
          thumbName = 'thumbs/${ph.id}.jpg';
          archive.addFile(ArchiveFile(thumbName, td.length, td));
        }
      }
      photosOut.add({
        'id': ph.id,
        'caption': ph.caption,
        'added_by': ph.addedBy,
        'created_at': ph.createdAt,
        'taken_at': ph.takenAt,
        'sha256': ph.sha256,
        'width': ph.width,
        'height': ph.height,
        'file': 'photos/${ph.id}.jpg',
        'thumb': thumbName,
      });
    }
    items['photos'] = photosOut;

    final storiesOut = <Object?>[];
    for (final st in stories) {
      final f = File(p.join(root, st.audioRelPath));
      if (!f.existsSync()) continue;
      final data = await f.readAsBytes();
      final name = 'audio/${st.id}.m4a';
      archive.addFile(ArchiveFile(name, data.length, data));
      storiesOut.add({
        'id': st.id,
        'photo_id': st.photoId,
        'title': st.title,
        'duration_ms': st.durationMs,
        'peaks': st.peaks == null ? null : base64Encode(st.peaks!),
        'recorded_by': st.recordedBy,
        'created_at': st.createdAt,
        'sha256': st.sha256,
        'file': name,
      });
    }
    items['stories'] = storiesOut;

    final mb = utf8.encode(jsonEncode(manifest));
    archive.addFile(ArchiveFile('manifest.json', mb.length, mb));
    final ib = utf8.encode(jsonEncode(items));
    archive.addFile(ArchiveFile('items.json', ib.length, ib));

    final zipped = ZipEncoder().encode(archive);
    final outDir = await exportDir();
    final safe = album.title.replaceAll(RegExp(r'[^\w\u0600-\u06FF ]+'), '_').trim();
    final out = File(p.join(outDir, 'hekayat-${safe.isEmpty ? album.id : safe}.hky'));
    await out.writeAsBytes(zipped, flush: true);
    return out;
  }

  /// Merges a box file into this phone. Returns how many photos were added.
  static Future<ImportResult> importPackage(String zipPath) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? manifestFile;
    ArchiveFile? itemsFile;
    for (final f in archive.files) {
      if (f.name == 'manifest.json') manifestFile = f;
      if (f.name == 'items.json') itemsFile = f;
    }
    if (manifestFile == null || itemsFile == null) {
      throw const FormatException('not a hekayat box');
    }
    final manifest = jsonDecode(utf8.decode(manifestFile.readBytes() ?? <int>[]))
        as Map<String, Object?>;
    final items = jsonDecode(utf8.decode(itemsFile.readBytes() ?? <int>[]))
        as Map<String, Object?>;

    final albumMap = (manifest['album'] as Map?)?.cast<String, Object?>() ?? {};
    final exporter = (manifest['exporter'] as String?)?.trim();
    final albumId = (albumMap['id'] as String?) ?? newId('a');
    final repo = const Repo();
    var album = await repo.album(albumId);
    final createdAlbum = album == null;
    album ??= await repo.createAlbum(
      title: (albumMap['title'] as String?) ?? 'حكايات',
      side: (albumMap['side'] as String?) ?? 'family',
    );

    final root = await Db.root();
    final dir = Directory(p.join(root, 'photos', album.id));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final adir = Directory(p.join(root, 'audio'));
    if (!adir.existsSync()) adir.createSync(recursive: true);

    var added = 0;

    for (final raw in (items['photos'] as List? ?? const [])) {
      final m = (raw as Map).cast<String, Object?>();
      final sha = m['sha256'] as String?;
      if (sha != null && await repo.hasPhotoHash(sha)) continue;
      final file = m['file'] as String?;
      if (file == null) continue;
      ArchiveFile? af;
      for (final f in archive.files) {
        if (f.name == file) af = f;
      }
      final data = af?.readBytes();
      if (data == null) continue;
      final id = (m['id'] as String?) ?? newId('ph');
      final rel = p.join('photos', album.id, '$id.jpg');
      await File(p.join(root, rel)).writeAsBytes(data, flush: true);
      String? thumbRel;
      final thumbName = m['thumb'] as String?;
      if (thumbName != null) {
        ArchiveFile? tf;
        for (final f in archive.files) {
          if (f.name == thumbName) tf = f;
        }
        final td = tf?.readBytes();
        if (td != null) {
          thumbRel = p.join('photos', album.id, '${id}_t.jpg');
          await File(p.join(root, thumbRel)).writeAsBytes(td, flush: true);
        }
      }
      await repo.insertPhoto(Photo(
        id: id,
        albumId: album.id,
        relPath: rel,
        thumbRelPath: thumbRel ?? rel,
        width: m['width'] as int?,
        height: m['height'] as int?,
        caption: m['caption'] as String?,
        addedBy: m['added_by'] as String?,
        createdAt: (m['created_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
        takenAt: m['taken_at'] as int?,
        sha256: sha,
      ));
      added++;
    }

    for (final raw in (items['stories'] as List? ?? const [])) {
      final m = (raw as Map).cast<String, Object?>();
      final sha = m['sha256'] as String?;
      if (sha != null && await repo.hasStoryHash(sha)) continue;
      final file = m['file'] as String?;
      if (file == null) continue;
      ArchiveFile? af;
      for (final f in archive.files) {
        if (f.name == file) af = f;
      }
      final data = af?.readBytes();
      if (data == null) continue;
      final id = (m['id'] as String?) ?? newId('st');
      final rel = p.join('audio', '$id.m4a');
      await File(p.join(root, rel)).writeAsBytes(data, flush: true);
      final peaksB64 = m['peaks'] as String?;
      await repo.insertStory(Story(
        id: id,
        albumId: album.id,
        photoId: m['photo_id'] as String?,
        title: m['title'] as String?,
        audioRelPath: rel,
        durationMs: (m['duration_ms'] as int?) ?? 0,
        peaks: peaksB64 == null ? null : base64Decode(peaksB64),
        recordedBy: m['recorded_by'] as String?,
        createdAt: (m['created_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
        sha256: sha,
      ));
    }

    return ImportResult(album.id, added, exporter, createdAlbum);
  }

  /// Minimal JPEG EXIF reader for DateTimeOriginal (0x9003) / DateTime (0x0132).
  /// Returns null rather than guessing when the file has no usable date.
  static int? _exifDate(Uint8List bytes) {
    try {
      if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
      var i = 2;
      while (i + 4 < bytes.length) {
        if (bytes[i] != 0xFF) return null;
        final marker = bytes[i + 1];
        final len = (bytes[i + 2] << 8) | bytes[i + 3];
        if (len < 2) return null;
        if (marker == 0xE1) {
          final s = i + 4;
          if (s + 6 < bytes.length &&
              bytes[s] == 0x45 &&
              bytes[s + 1] == 0x78 &&
              bytes[s + 2] == 0x69 &&
              bytes[s + 3] == 0x66) {
            final d = _tiffDate(bytes, s + 6);
            if (d != null) return d;
          }
        }
        if (marker == 0xDA) return null;
        i += 2 + len;
      }
    } catch (_) {}
    return null;
  }

  static int? _tiffDate(Uint8List b, int base) {
    if (base + 8 > b.length) return null;
    final le = b[base] == 0x49 && b[base + 1] == 0x49;
    int u16(int o) => le ? (b[o] | (b[o + 1] << 8)) : ((b[o] << 8) | b[o + 1]);
    int u32(int o) => le
        ? (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) & 0xFFFFFFFF
        : ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) & 0xFFFFFFFF;

    final ifd0 = base + u32(base + 4);
    int? exifIfd;
    String? dateStr;

    void scan(int ifdOffset) {
      if (ifdOffset + 2 > b.length) return;
      final n = u16(ifdOffset);
      for (var k = 0; k < n; k++) {
        final e = ifdOffset + 2 + k * 12;
        if (e + 12 > b.length) return;
        final tag = u16(e);
        final type = u16(e + 2);
        final count = u32(e + 4);
        if (tag == 0x8769) {
          exifIfd = base + u32(e + 8);
        } else if (tag == 0x0132 || tag == 0x9003) {
          if (type == 2 && count >= 19) {
            final off = base + u32(e + 8);
            if (off + 19 <= b.length) {
              dateStr = String.fromCharCodes(b.sublist(off, off + 19));
            }
          }
        }
      }
    }

    scan(ifd0);
    final ex = exifIfd;
    if (ex != null) scan(ex);
    final s = dateStr;
    if (s == null) return null;
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})').firstMatch(s);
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
