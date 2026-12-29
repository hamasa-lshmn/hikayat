part of '../album.dart';

extension _ShareAlbum on _AlbumPageState {
  /// Turns a local-only album into a shared one: creates the album on the
  /// server, keeps the returned session on the local row, then pushes the
  /// photos and stories that are already in it.
  Future<void> _shareAlbum() async {
    final l = LocaleScope.read(context);
    final album = _album;
    if (album == null || album.isShared || _busy) return;
    if (!Cloud.configured) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('shareNeedsServer'))));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('shareAlbum')),
        content: Text(
          l.t('shareAlbumBody'),
          style: const TextStyle(fontFamily: Fonts.ui, height: 1.7),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.t('shareAlbumConfirm')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    _update(() => _busy = true);
    final repo = AppScope.read(context).repo;
    try {
      final name = (await repo.myName())?.trim() ?? '';
      final pubkey = await repo.deviceKey();
      final session = await Cloud.createAlbum(
        name: name.isEmpty ? album.title : name,
        pubkey: pubkey,
        title: album.title,
        side: album.side,
      );
      await repo.updateAlbumCloud(
        album.id,
        remoteId: session.albumId,
        cloudToken: session.token,
        inviteCode: session.inviteCode,
        isOwner: true,
      );
      if (!mounted) return;
      _update(() => _busy = false);
      await _load(triggerSync: false);
      final shared = _album;
      if (shared != null && mounted) unawaited(_syncInBackground(shared));
      await _showInviteSheet();
    } catch (_) {
      if (!mounted) return;
      _update(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('shareFailed'))));
    }
  }

  Future<void> _openMembers() async {
    final album = _album;
    if (album == null || !album.isShared) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MembersPage(album: album)),
    );
    if (mounted) await _load(triggerSync: false);
  }
}
