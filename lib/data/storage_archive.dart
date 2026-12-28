part of 'storage.dart';

/// One `.hky` archive file the family can send on WhatsApp.
/// Streams media files directly from disk via [ZipFileEncoder] to avoid OOM.
Future<File> _exportAlbumImpl({
  required Album album,
  required List<Photo> photos,
  required List<Story> stories,
  String? myName,
}) async {
  final root = await Db.root();
  final outDir = await Storage.exportDir();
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
      final fullAbs = Storage._safeResolve(root, p.split(ph.relPath));
      final f = File(fullAbs);
      if (!f.existsSync()) continue;
      final safeId = Storage._sanitizeId(ph.id, 'ph');
      final photoEntry = 'photos/$safeId.jpg';
      // JPEGs are already compressed; store streams straight from disk.
      await encoder.addFile(f, photoEntry, ZipFileEncoder.store);

      String? thumbEntry;
      if (ph.thumbRelPath != null) {
        final thumbAbs = Storage._safeResolve(root, p.split(ph.thumbRelPath!));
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
      final audioAbs = Storage._safeResolve(root, p.split(st.audioRelPath));
      final f = File(audioAbs);
      if (!f.existsSync()) continue;
      final safeId = Storage._sanitizeId(st.id, 'st');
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
Future<ImportResult> _importPackageImpl(String zipPath) async {
  final input = InputFileStream(zipPath);
  final Archive archive;
  try {
    archive = ZipDecoder().decodeStream(input);
  } finally {
    await input.close();
  }

  if (archive.files.length > Storage.maxArchiveEntries) {
    throw const FormatException('archive has too many entries');
  }

  final entriesByName = <String, ArchiveFile>{};
  var totalDeclaredBytes = 0;
  for (final f in archive.files) {
    Storage._assertSafeArchiveName(f.name);
    if (f.size < 0) {
      throw const FormatException('invalid archive entry size');
    }
    totalDeclaredBytes += f.size;
    if (totalDeclaredBytes > Storage.maxArchiveBytes) {
      throw const FormatException('archive exceeds size limit');
    }
    entriesByName[f.name] = f;
  }

  final manifestFile = entriesByName['manifest.json'];
  final itemsFile = entriesByName['items.json'];
  if (manifestFile == null || itemsFile == null) {
    throw const FormatException('not a hekayat box');
  }
  if (manifestFile.size > Storage.maxJsonEntryBytes || itemsFile.size > Storage.maxJsonEntryBytes) {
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
  final safeAlbumId = Storage._sanitizeId(rawAlbumId, 'a');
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
  final photoDir = Directory(Storage._safeResolve(root, ['photos', safeAlbumId]));
  if (!photoDir.existsSync()) photoDir.createSync(recursive: true);
  final audioDirObj = Directory(Storage._safeResolve(root, ['audio']));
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
      Storage._assertSafeArchiveName(fileEntryName);

      final af = entriesByName[fileEntryName];
      if (af == null) continue;
      if (af.size > Storage.maxSinglePhotoBytes) continue;
      final data = af.readBytes();
      if (data == null || data.isEmpty || data.length > Storage.maxSinglePhotoBytes) {
        continue;
      }
      totalExtractedBytes += data.length;
      if (totalExtractedBytes > Storage.maxArchiveBytes) {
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

      var localPhotoId = Storage._sanitizeId(rawPhotoId, 'ph');
      // Avoid PK collision if another album already uses this exact photo ID.
      if (await repo.photo(localPhotoId) != null ||
          photosToInsert.any((p) => p.id == localPhotoId)) {
        localPhotoId = newId('ph');
      }

      final photoRel = p.join('photos', safeAlbumId, '$localPhotoId.jpg');
      final photoAbs =
          Storage._safeResolve(root, ['photos', safeAlbumId, '$localPhotoId.jpg']);
      await File(photoAbs).writeAsBytes(data, flush: true);
      writtenFiles.add(photoAbs);

      String? thumbRel;
      final thumbName = m['thumb'] as String?;
      if (thumbName != null && thumbName.isNotEmpty) {
        Storage._assertSafeArchiveName(thumbName);
        final tf = entriesByName[thumbName];
        final td = tf?.readBytes();
        if (td != null && td.isNotEmpty && td.length <= Storage.maxSinglePhotoBytes) {
          totalExtractedBytes += td.length;
          if (totalExtractedBytes > Storage.maxArchiveBytes) {
            throw const FormatException('archive exceeds size limit');
          }
          thumbRel = p.join('photos', safeAlbumId, '${localPhotoId}_t.jpg');
          final thumbAbs = Storage._safeResolve(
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
      Storage._assertSafeArchiveName(fileEntryName);

      final af = entriesByName[fileEntryName];
      if (af == null) continue;
      if (af.size > Storage.maxSingleAudioBytes) continue;
      final data = af.readBytes();
      if (data == null || data.isEmpty || data.length > Storage.maxSingleAudioBytes) {
        continue;
      }
      totalExtractedBytes += data.length;
      if (totalExtractedBytes > Storage.maxArchiveBytes) {
        throw const FormatException('archive exceeds size limit');
      }

      final computedSha = sha256.convert(data).toString();
      if (pendingStoryHashes.contains(computedSha)) continue;
      if (!createdAlbum && await repo.hasStoryHash(safeAlbumId, computedSha)) {
        continue;
      }

      var localStoryId = Storage._sanitizeId(m['id'] as String?, 'st');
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
      final audioAbs = Storage._safeResolve(root, ['audio', '$localStoryId.m4a']);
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

