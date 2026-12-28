import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models.dart';
import '../domain/repositories.dart';
import 'providers.dart';

class AlbumSyncState {
  final SyncPhase phase;
  final SyncOutcome? lastOutcome;
  final List<String> pendingQueue;

  const AlbumSyncState({
    this.phase = SyncPhase.idle,
    this.lastOutcome,
    this.pendingQueue = const [],
  });

  AlbumSyncState copyWith({
    SyncPhase? phase,
    SyncOutcome? lastOutcome,
    List<String>? pendingQueue,
  }) =>
      AlbumSyncState(
        phase: phase ?? this.phase,
        lastOutcome: lastOutcome ?? this.lastOutcome,
        pendingQueue: pendingQueue ?? this.pendingQueue,
      );
}

/// Coordinates per-album sync state and offline retry queue without coupling
/// to Flutter widgets or SQLite/HTTP implementations.
class SyncController extends Notifier<Map<String, AlbumSyncState>> {
  @override
  Map<String, AlbumSyncState> build() => const {};

  AlbumSyncState statusOf(String albumId) =>
      state[albumId] ?? const AlbumSyncState();

  void enqueuePending(String albumId, String itemId) {
    final cur = statusOf(albumId);
    if (cur.pendingQueue.contains(itemId)) return;
    state = {
      ...state,
      albumId: cur.copyWith(pendingQueue: [...cur.pendingQueue, itemId]),
    };
  }

  Future<SyncOutcome> syncAlbum(Album album) async {
    final cur = statusOf(album.id);
    if (cur.phase == SyncPhase.syncing) {
      return cur.lastOutcome ?? const SyncOutcome();
    }
    state = {
      ...state,
      album.id: cur.copyWith(phase: SyncPhase.syncing),
    };
    try {
      final outcome = await ref.read(syncEngineProvider).syncAlbum(album);
      final nextPhase = outcome.offline
          ? SyncPhase.offline
          : outcome.error != null
              ? SyncPhase.failed
              : SyncPhase.synced;
      state = {
        ...state,
        album.id: AlbumSyncState(
          phase: nextPhase,
          lastOutcome: outcome,
          pendingQueue: outcome.ok ? const [] : cur.pendingQueue,
        ),
      };
      return outcome;
    } catch (e) {
      final failed = SyncOutcome(error: '$e');
      state = {
        ...state,
        album.id: cur.copyWith(phase: SyncPhase.failed, lastOutcome: failed),
      };
      return failed;
    }
  }
}
