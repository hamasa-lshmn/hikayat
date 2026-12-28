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

    final pull = await _pullMissing(
      repo: repo,
      album: album,
      token: token,
      state: state,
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
  }) async {
    var photosGot = 0;
    var storiesGot = 0;

    // Map remote photo UUID -> local photo ID (populated from existing & newly pulled).
    final remotePhotoToLocal = <String, String>{};

    for (final rp in state.photos) {
      if (rp.id.isEmpty || rp.sha256.isEmpty) continue;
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
