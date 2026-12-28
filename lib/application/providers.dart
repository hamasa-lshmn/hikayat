import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cloud.dart';
import '../data/repo.dart';
import '../data/sync.dart';
import '../domain/models.dart';
import '../domain/repositories.dart';
import 'sync_controller.dart';

/// Concrete [SyncEngine] backed by [Sync.sync].
class DefaultSyncEngine implements SyncEngine {
  const DefaultSyncEngine();

  @override
  Future<SyncOutcome> syncAlbum(Album album) async {
    final token = album.cloudToken;
    if (token == null || token.isEmpty) {
      return const SyncOutcome();
    }
    try {
      final res = await Sync.sync(
        repo: const Repo(),
        album: album,
        token: token,
      );
      return SyncOutcome(
        photosGot: res.photosGot,
        storiesGot: res.storiesGot,
        photosSent: res.photosSent,
        storiesSent: res.storiesSent,
      );
    } on SocketException {
      return const SyncOutcome(offline: true);
    } on CloudException catch (e) {
      return SyncOutcome(error: e.message);
    } catch (e) {
      return SyncOutcome(error: '$e');
    }
  }
}

final familyRepositoryProvider = Provider<FamilyRepository>(
  (ref) => const Repo(),
);

final syncEngineProvider = Provider<SyncEngine>(
  (ref) => const DefaultSyncEngine(),
);

final albumCardsProvider = FutureProvider<List<AlbumCard>>((ref) {
  return ref.watch(familyRepositoryProvider).albumCards();
});

final syncControllerProvider =
    NotifierProvider<SyncController, Map<String, AlbumSyncState>>(
  SyncController.new,
);
