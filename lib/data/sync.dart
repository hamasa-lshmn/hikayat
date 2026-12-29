import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'cloud.dart';
import 'db.dart';
import 'models.dart';
import '../domain/repositories.dart';
import 'repo.dart';
import 'storage.dart';

class SyncResult {
  final int photosGot;
  final int storiesGot;
  final int photosSent;
  final int storiesSent;
  final List<CloudMember> members;
  final String? inviteCode;
  final bool isOwner;

  const SyncResult({
    required this.photosGot,
    required this.storiesGot,
    required this.photosSent,
    required this.storiesSent,
    required this.members,
    this.inviteCode,
    required this.isOwner,
  });

  int get got => photosGot + storiesGot;
  int get sent => photosSent + storiesSent;
}

/// Synchronizes photos and voice stories for a shared album over HTTPS.
/// Fetches remote album state ONCE per sync round trip and verifies SHA-256
/// integrity on every downloaded binary before persisting locally.
class Sync {
  static const int maxAudioUploadBytes = 15 * 1024 * 1024;

  static String _photoTombKey(String albumId) => 'tomb_photos_$albumId';
  static String _storyTombKey(String albumId) => 'tomb_stories_$albumId';

  static Future<Set<String>> _readTombstones(FamilyRepository repo, String key) async {
    final raw = await repo.setting(key);
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => e.toString().toLowerCase()).toSet();
    } catch (_) {}
    return <String>{};
  }

  static Future<void> _writeTombstones(FamilyRepository repo, String key, Set<String> shas) =>
      shas.isEmpty ? repo.deleteSetting(key) : repo.setSetting(key, jsonEncode(shas.toList()));

  static Future<void> clearPhotoTombstone(FamilyRepository repo, String albumId, String? sha) async {
    final clean = sha?.trim().toLowerCase();
    if (clean == null || clean.isEmpty) return;
    final key = _photoTombKey(albumId);
    final set = await _readTombstones(repo, key);
    if (set.remove(clean)) await _writeTombstones(repo, key, set);
  }

  /// Deletes a photo locally, records a local tombstone for shared albums so
  /// pull-to-refresh never resurrects it, and deletes it from the cloud when
  /// the user is the album owner and online.
  static Future<void> deletePhoto({
    required FamilyRepository repo,
    required Album? album,
    required Photo photo,
  }) async {
    final childStories = await repo.storiesOnPhoto(photo.id);
    await repo.deletePhoto(photo.id);
    if (album == null || !album.isShared) return;

    final photoSha = photo.sha256?.trim().toLowerCase();
    final photoKey = _photoTombKey(album.id);
    if (photoSha != null && photoSha.isNotEmpty) {
      final set = await _readTombstones(repo, photoKey)..add(photoSha);
      await _writeTombstones(repo, photoKey, set);
    }

    final storyShas = [
      for (final s in childStories)
        if (s.sha256 != null && s.sha256!.trim().isNotEmpty) s.sha256!.trim().toLowerCase(),
    ];
    final storyKey = _storyTombKey(album.id);
    if (storyShas.isNotEmpty) {
      final set = await _readTombstones(repo, storyKey)..addAll(storyShas);
      await _writeTombstones(repo, storyKey, set);
    }

    final token = album.cloudToken;
    if (album.isOwner && Cloud.configured && token != null && token.isNotEmpty &&
        photoSha != null && photoSha.isNotEmpty) {
      try {
        final state = await Cloud.state(token);
        final remote = state.photos.where((rp) => rp.sha256.toLowerCase() == photoSha).firstOrNull;
        if (remote != null) await Cloud.deletePhoto(token, remote.id);
        final pSet = await _readTombstones(repo, photoKey)..remove(photoSha);
        await _writeTombstones(repo, photoKey, pSet);
        if (storyShas.isNotEmpty) {
          final sSet = await _readTombstones(repo, storyKey)..removeAll(storyShas);
          await _writeTombstones(repo, storyKey, sSet);
        }
      } catch (_) {}
    }
  }

  /// Deletes a voice story locally, records a tombstone for shared albums, and
  /// deletes it on the cloud when owner & online.
  static Future<void> deleteStory({
    required FamilyRepository repo,
    required Album? album,
    required Story story,
  }) async {
    await repo.deleteStory(story.id);
    if (album == null || !album.isShared) return;
    final sha = story.sha256?.trim().toLowerCase();
    if (sha == null || sha.isEmpty) return;

    final storyKey = _storyTombKey(album.id);
    await _writeTombstones(repo, storyKey, (await _readTombstones(repo, storyKey))..add(sha));

    final token = album.cloudToken;
    if (album.isOwner && Cloud.configured && token != null && token.isNotEmpty) {
      try {
        final state = await Cloud.state(token);
        final remote = state.stories.where((rs) => rs.sha256.toLowerCase() == sha).firstOrNull;
        if (remote != null) await Cloud.deleteStory(token, remote.id);
        final updated = await _readTombstones(repo, storyKey)..remove(sha);
        await _writeTombstones(repo, storyKey, updated);
      } catch (_) {}
    }
  }

  static Future<SyncResult> sync({
    required FamilyRepository repo,
    required Album album,
    required String token,
  }) async {
    // Single GET /v1/album/state call per sync cycle.
    final state = await Cloud.state(token);

    // Keep local album metadata (e.g. rotated invite code / ownership) fresh.
    await repo.updateAlbumCloud(
      album.id,
      remoteId: state.albumId.isNotEmpty ? state.albumId : null,
      inviteCode: state.inviteCode.isNotEmpty ? state.inviteCode : null,
      isOwner: state.isOwner,
      title: state.title.isNotEmpty ? state.title : null,
      side: state.side,
    );

    final tombstones = await _reconcileTombstones(
      repo: repo,
      album: album,
      token: token,
      state: state,
    );

    final pull = await _pullMissing(
      repo: repo,
      album: album,
      token: token,
      state: state,
      deletedPhotoShas: tombstones.photos,
      deletedStoryShas: tombstones.stories,
    );
    final push = await _pushNew(
      repo: repo,
      album: album,
      token: token,
      state: state,
    );

    return SyncResult(
      photosGot: pull.photosGot,
      storiesGot: pull.storiesGot,
      photosSent: push.photosSent,
      storiesSent: push.storiesSent,
      members: state.members,
      inviteCode: state.inviteCode.isNotEmpty ? state.inviteCode : album.inviteCode,
      isOwner: state.isOwner,
    );
  }

  /// Retries deferred cloud deletions for owners and prunes tombstones that are
  /// already absent from remote state.
  static Future<({Set<String> photos, Set<String> stories})> _reconcileTombstones({
    required FamilyRepository repo,
    required Album album,
    required String token,
    required CloudState state,
  }) async {
    final photoKey = _photoTombKey(album.id);
    final storyKey = _storyTombKey(album.id);
    final photoTombs = await _readTombstones(repo, photoKey);
    final storyTombs = await _readTombstones(repo, storyKey);

    final remotePhotoBySha = {
      for (final rp in state.photos)
        if (rp.sha256.isNotEmpty) rp.sha256.toLowerCase(): rp.id,
    };
    final remoteStoryBySha = {
      for (final rs in state.stories)
        if (rs.sha256.isNotEmpty) rs.sha256.toLowerCase(): rs.id,
    };

    final skipPhotos = <String>{...photoTombs};
    final skipStories = <String>{...storyTombs};
    var photosDirty = false;
    var storiesDirty = false;

    for (final sha in photoTombs.toList()) {
      final remoteId = remotePhotoBySha[sha];
      if (remoteId == null) {
        photoTombs.remove(sha);
        photosDirty = true;
      } else if (state.isOwner) {
        try {
          await Cloud.deletePhoto(token, remoteId);
          photoTombs.remove(sha);
          photosDirty = true;
        } catch (_) {}
      }
    }

    for (final sha in storyTombs.toList()) {
      final remoteId = remoteStoryBySha[sha];
      if (remoteId == null) {
        storyTombs.remove(sha);
        storiesDirty = true;
      } else if (state.isOwner) {
        try {
          await Cloud.deleteStory(token, remoteId);
          storyTombs.remove(sha);
          storiesDirty = true;
        } catch (_) {}
      }
    }

    if (photosDirty) await _writeTombstones(repo, photoKey, photoTombs);
    if (storiesDirty) await _writeTombstones(repo, storyKey, storyTombs);

    return (photos: skipPhotos, stories: skipStories);
  }

  /// Convenience helper to push newly added local items without pulling.
  static Future<({int photosSent, int storiesSent})> pushNew({
    required FamilyRepository repo,
    required Album album,
    required String token,
  }) async {
    final state = await Cloud.state(token);
    return _pushNew(repo: repo, album: album, token: token, state: state);
  }

  static Future<({int photosGot, int storiesGot})> _pullMissing({
    required FamilyRepository repo,
    required Album album,
    required String token,
    required CloudState state,
    Set<String> deletedPhotoShas = const {},
    Set<String> deletedStoryShas = const {},
  }) async {
    var photosGot = 0;
    var storiesGot = 0;

    // Map remote photo UUID -> local photo ID (populated from existing & newly pulled).
    final remotePhotoToLocal = <String, String>{};

    for (final rp in state.photos) {
      if (rp.id.isEmpty || rp.sha256.isEmpty) continue;
      if (deletedPhotoShas.contains(rp.sha256.toLowerCase())) continue;
      final existing = await repo.photoByHash(album.id, rp.sha256);
      if (existing != null) {
        remotePhotoToLocal[rp.id] = existing.id;
        continue;
      }

      final bytes = await Cloud.photoBytes(token, rp.id);
      if (bytes == null || bytes.isEmpty) continue;

      // Verify content integrity before writing to disk or database.
      final actualSha = sha256.convert(bytes).toString();
      if (actualSha != rp.sha256.toLowerCase()) continue;

      final saved = await Storage.writeRemotePhoto(album.id, rp.id, bytes);
      final localId = 'ph_${rp.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}';
      final finalId = (await repo.photo(localId)) == null ? localId : newId('ph');

      await repo.insertPhoto(Photo(
        id: finalId,
        albumId: album.id,
        relPath: saved.relPath,
        thumbRelPath: saved.thumbRelPath,
        width: rp.width ?? saved.width,
        height: rp.height ?? saved.height,
        caption: rp.caption,
        addedBy: rp.addedBy,
        createdAt: rp.createdAt?.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch,
        takenAt: rp.takenAt?.millisecondsSinceEpoch,
        sha256: actualSha,
      ));
      remotePhotoToLocal[rp.id] = finalId;
      photosGot++;
    }

    for (final rs in state.stories) {
      if (rs.id.isEmpty || rs.sha256.isEmpty) continue;
      if (deletedStoryShas.contains(rs.sha256.toLowerCase())) continue;
      if (await repo.hasStoryHash(album.id, rs.sha256)) continue;

      final audioBytes = await Cloud.storyBytes(token, rs.id);
      if (audioBytes == null || audioBytes.isEmpty) continue;

      // Verify SHA-256 integrity of downloaded audio.
      final actualSha = sha256.convert(audioBytes).toString();
      if (actualSha != rs.sha256.toLowerCase()) continue;

      final localPhotoId =
          rs.photoId == null ? null : remotePhotoToLocal[rs.photoId!];
      final audioRel = await Storage.writeRemoteStory(album.id, rs.id, audioBytes);

      final localStoryId =
          'st_${rs.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '')}';
      await repo.insertStory(Story(
        id: localStoryId,
        albumId: album.id,
        photoId: localPhotoId,
        title: rs.title,
        audioRelPath: audioRel,
        durationMs: rs.durationMs,
        peaks: rs.peaks,
        recordedBy: rs.recordedBy,
        createdAt: rs.createdAt?.millisecondsSinceEpoch ??
            DateTime.now().millisecondsSinceEpoch,
        sha256: actualSha,
      ));
      storiesGot++;
    }

    return (photosGot: photosGot, storiesGot: storiesGot);
  }

  static Future<({int photosSent, int storiesSent})> _pushNew({
    required FamilyRepository repo,
    required Album album,
    required String token,
    required CloudState state,
  }) async {
    // Map sha256 -> remote photo UUID for photos already on server.
    final remotePhotoBySha = <String, String>{};
    for (final rp in state.photos) {
      if (rp.sha256.isNotEmpty && rp.id.isNotEmpty) {
        remotePhotoBySha[rp.sha256.toLowerCase()] = rp.id;
      }
    }
    final remoteStoryHashes = <String>{
      for (final rs in state.stories)
        if (rs.sha256.isNotEmpty) rs.sha256.toLowerCase(),
    };

    final localPhotos = await repo.photos(album.id);
    final localPhotoToRemote = <String, String>{};
    var photosSent = 0;

    for (final photo in localPhotos) {
      final localSha = photo.sha256?.toLowerCase();
      if (localSha != null && remotePhotoBySha.containsKey(localSha)) {
        localPhotoToRemote[photo.id] = remotePhotoBySha[localSha]!;
        continue;
      }

      final file = File(await Db.abs(photo.relPath));
      if (!file.existsSync()) continue;

      // Re-compress oversized photos so they never get silently skipped.
      final bytes = await Storage.compressForUpload(file);
      if (bytes == null || bytes.isEmpty) continue;

      final uploadSha = sha256.convert(bytes).toString();
      if (remotePhotoBySha.containsKey(uploadSha)) {
        localPhotoToRemote[photo.id] = remotePhotoBySha[uploadSha]!;
        continue;
      }

      final uploaded = await Cloud.addPhoto(
        token: token,
        sha: uploadSha,
        width: photo.width ?? 0,
        height: photo.height ?? 0,
        caption: photo.caption,
        takenAt: photo.takenAt == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(photo.takenAt!, isUtc: true),
        bytes: bytes,
      );
      remotePhotoBySha[uploadSha] = uploaded.id;
      localPhotoToRemote[photo.id] = uploaded.id;
      photosSent++;
    }

    final localStories = await repo.allStoriesInAlbum(album.id);
    var storiesSent = 0;

    for (final story in localStories) {
      final storySha = story.sha256?.toLowerCase();
      if (storySha != null && remoteStoryHashes.contains(storySha)) continue;

      String? remotePhotoId;
      if (story.photoId != null) {
        remotePhotoId = localPhotoToRemote[story.photoId!];
        // Wait until the parent photo has been synced before uploading its story.
        if (remotePhotoId == null) continue;
      }

      final file = File(await Db.abs(story.audioRelPath));
      if (!file.existsSync()) continue;
      final audioBytes = await file.readAsBytes();
      if (audioBytes.isEmpty || audioBytes.length > maxAudioUploadBytes) {
        continue;
      }

      final uploadSha = sha256.convert(audioBytes).toString();
      if (remoteStoryHashes.contains(uploadSha)) continue;

      await Cloud.addStory(
        token: token,
        photoId: remotePhotoId,
        title: story.title,
        durationMs: story.durationMs > 0 ? story.durationMs : 1000,
        peaks: story.peaks,
        audioBytes: audioBytes,
        sha: uploadSha,
      );
      remoteStoryHashes.add(uploadSha);
      storiesSent++;
    }

    return (photosSent: photosSent, storiesSent: storiesSent);
  }
}
