import 'models.dart';

/// Pure-Dart repository interface for family albums, photos, stories, and settings.
/// Implemented by SQLite [Repo] in production and by in-memory fakes in tests.
abstract interface class FamilyRepository {
  Future<String?> setting(String key);
  Future<void> setSetting(String key, String value);
  Future<void> deleteSetting(String key);

  Future<String> deviceKey();
  Future<void> ensureMe(String name);
  Future<String?> myName();
  Future<int> peopleCount();
  Future<int> totalPhotos();

  Future<List<AlbumCard>> albumCards();
  Future<Album?> album(String id);
  Future<Album?> findAlbumByRemoteId(String remoteId);

  Future<Album> createAlbum({
    required String title,
    required String side,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool isOwner = false,
  });

  Future<Album> createAlbumWithId({
    required String id,
    required String title,
    required String side,
    int? createdAt,
    String? inviteCode,
    String? remoteId,
    String? cloudToken,
    bool isOwner = false,
  });

  Future<void> updateAlbumCloud(
    String id, {
    String? remoteId,
    String? cloudToken,
    String? inviteCode,
    bool? isOwner,
    String? title,
    String? side,
  });

  Future<void> touchAlbum(String id);
  Future<void> deleteAlbum(String id);

  Future<List<Photo>> photos(String albumId);
  Future<Photo?> photo(String id);
  Future<Photo?> photoByHash(String albumId, String sha);
  Future<void> insertPhoto(Photo p);
  Future<bool> hasPhotoHash(String albumId, String sha);
  Future<void> setCaption(String photoId, String caption);
  Future<void> setTakenAt(String photoId, int? takenAt);
  Future<void> deletePhoto(String photoId);

  Future<List<Story>> storiesInAlbum(String albumId);
  Future<List<Story>> allStoriesInAlbum(String albumId);
  Future<List<Story>> storiesOnPhoto(String photoId);
  Future<Set<String>> photoIdsWithStories(String albumId);
  Future<int> storyCount(String albumId);
  Future<void> insertStory(Story s);
  Future<bool> hasStoryHash(String albumId, String sha);
  Future<void> deleteStory(String id);
}

enum SyncPhase { idle, syncing, synced, offline, failed }

/// Outcome returned by a [SyncEngine] run for a single shared album.
class SyncOutcome {
  final int photosGot;
  final int storiesGot;
  final int photosSent;
  final int storiesSent;
  final bool offline;
  final String? error;

  const SyncOutcome({
    this.photosGot = 0,
    this.storiesGot = 0,
    this.photosSent = 0,
    this.storiesSent = 0,
    this.offline = false,
    this.error,
  });

  bool get changed =>
      photosGot > 0 || storiesGot > 0 || photosSent > 0 || storiesSent > 0;
  bool get ok => !offline && error == null;
}

/// Abstracts background synchronization of shared albums so controllers and UI
/// never couple directly to network or storage internals.
abstract interface class SyncEngine {
  Future<SyncOutcome> syncAlbum(Album album);
}
