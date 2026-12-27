import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/repo.dart';
import '../data/storage.dart';
import '../data/sync.dart';
import '../i18n.dart';
import '../theme.dart';
import 'photo_page.dart';
import 'record_sheet.dart';
import 'widgets.dart';

enum _SyncStatus { idle, syncing, synced, offline, failed }

class AlbumPage extends StatefulWidget {
  final String albumId;
  const AlbumPage({super.key, required this.albumId});

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  Album? _album;
  List<Photo> _photos = const [];
  List<Story> _stories = const [];
  int _totalStories = 0;
  Set<String> _photosWithStories = const {};
  bool _loading = true;
  bool _busy = false;
  bool _showFirstHint = false;
  _SyncStatus _syncStatus = _SyncStatus.idle;
  bool _syncInFlight = false;

  @override
  void initState() {
    super.initState();
    _load(triggerSync: true);
  }

  /// Loads local SQLite data immediately (never blocking on network),
  /// then triggers background sync for shared albums without overwriting
  /// fresher synced results with stale data.
  Future<void> _load({bool triggerSync = false}) async {
    final repo = AppScope.read(context).repo;
    final album = await repo.album(widget.albumId);
    if (album == null || !mounted) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final photos = await repo.photos(album.id);
    final stories = await repo.storiesInAlbum(album.id);
    final totalStories = await repo.storyCount(album.id);
    final withStories = await repo.photoIdsWithStories(album.id);
    final seen = await repo.setting('hint_first_photo');
    if (!mounted) return;

    setState(() {
      _album = album;
      _photos = photos;
      _stories = stories;
      _totalStories = totalStories;
      _photosWithStories = withStories;
      _showFirstHint = photos.isNotEmpty && seen == null;
      _loading = false;
      if (album.isShared && !Cloud.configured) {
        _syncStatus = _SyncStatus.offline;
      }
    });

    if (triggerSync && album.isShared && Cloud.configured) {
      unawaited(_syncInBackground(album));
    }
  }

  Future<void> _syncInBackground(Album album) async {
    final token = album.cloudToken;
    if (token == null || token.isEmpty || !Cloud.configured || _syncInFlight) {
      return;
    }
    _syncInFlight = true;
    if (mounted) setState(() => _syncStatus = _SyncStatus.syncing);
    final repo = AppScope.read(context).repo;
    try {
      await Sync.sync(repo: repo, album: album, token: token);
      if (!mounted) return;
      // Reload fresh state from SQLite AFTER sync finishes.
      await _load(triggerSync: false);
      if (mounted) setState(() => _syncStatus = _SyncStatus.synced);
    } catch (_) {
      if (mounted) setState(() => _syncStatus = _SyncStatus.failed);
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> _onRefresh() async {
    final album = _album;
    if (album != null && album.isShared && Cloud.configured) {
      await _syncInBackground(album);
    } else {
      await _load(triggerSync: false);
    }
  }

  Future<void> _addPhotos() async {
    final l = LocaleScope.read(context);
    final album = _album;
    if (album == null || _busy) return;
    setState(() => _busy = true);
    try {
      final picked = await ImagePicker().pickMultiImage(imageQuality: null);
      if (picked.isEmpty || !mounted) return;
      final state = AppScope.read(context);
      var added = 0;
      for (final x in picked) {
        final photo = await Storage.importPhoto(
          sourcePath: x.path,
          album: album,
          myName: state.myName,
        );
        if (photo == null) continue;
        await state.repo.insertPhoto(photo);
        added++;
      }
      if (!mounted) return;
      await _load(triggerSync: false);
      if (album.isShared && Cloud.configured) {
        unawaited(_syncInBackground(album));
      }
      if (!mounted) return;
      if (added > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.photosAddedLabel(added))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordAlbumStory() async {
    final album = _album;
    if (album == null) return;
    final story = await showModalBottomSheet<Story>(
      context: context,
      isScrollControlled: true,
      builder: (_) => RecordSheet(album: album),
    );
    if (story == null || !mounted) return;
    await AppScope.read(context).repo.insertStory(story);
    await _load(triggerSync: false);
    if (album.isShared && Cloud.configured) {
      unawaited(_syncInBackground(album));
    }
  }

  Future<void> _export() async {
    final l = LocaleScope.read(context);
    final album = _album;
    if (album == null) return;
    setState(() => _busy = true);
    try {
      final state = AppScope.read(context);
      final allStories = await state.repo.allStoriesInAlbum(album.id);
      final file = await Storage.exportAlbum(
        album: album,
        photos: _photos,
        stories: allStories,
        myName: state.myName,
      );
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/x-hikayat')],
        text: album.title,
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('exportFailed'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive() async {
    final l = LocaleScope.read(context);
    final picked = await FilePicker.pickFile(type: FileType.any);
    final path = picked?.path;
    if (path == null) return;
    try {
      final res = await Storage.importPackage(path);
      await _load(triggerSync: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.importedSummary(res.photosAdded, res.storiesAdded)),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('importFailed'))));
    }
  }

  Future<void> _showInviteSheet() async {
    final album = _album;
    if (album == null || !album.isShared) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _InviteCodeSheet(
        album: album,
        onCodeRotated: (newCode) async {
          await AppScope.read(context).repo.updateAlbumCloud(
                album.id,
                inviteCode: newCode,
              );
          if (mounted) await _load(triggerSync: false);
        },
      ),
    );
  }

  Future<void> _deleteAlbum() async {
    final l = LocaleScope.read(context);
    final album = _album;
    if (album == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('deleteAlbum')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.t('delete'),
                style: const TextStyle(color: PaperInk.redPen)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.read(context).repo.deleteAlbum(album.id);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Widget _buildSyncChip(L l, Album album) {
    if (!album.isShared) return const SizedBox.shrink();
    final (IconData? icon, String text, Color color, bool spinning) =
        switch (_syncStatus) {
      _SyncStatus.syncing => (null, l.t('syncing'), PaperInk.stampBlue, true),
      _SyncStatus.synced =>
        (Icons.cloud_done_outlined, l.t('synced'), PaperInk.stampBlue, false),
      _SyncStatus.offline =>
        (Icons.cloud_off_outlined, l.t('syncOffline'), PaperInk.inkFaint, false),
      _SyncStatus.failed =>
        (Icons.sync_problem_rounded, l.t('syncFailed'), PaperInk.redPen, false),
      _SyncStatus.idle => (
          Icons.group_outlined,
          l.t('sharedAlbum'),
          PaperInk.stampBlue,
          false
        ),
    };

    return GestureDetector(
      onTap: Cloud.configured ? () => _syncInBackground(album) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: PaperInk.paperDeep.withValues(alpha: 0.75),
          border: Border.all(color: PaperInk.paperEdge),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinning)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: PaperInk.stampBlue,
                ),
              )
            else if (icon != null)
              Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
            Text(
              text,
              style: TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 11,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final album = _album;

    return Scaffold(
      floatingActionButton: album == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'story',
                  tooltip: l.t('tellStory'),
                  backgroundColor: PaperInk.printWhite,
                  foregroundColor: PaperInk.redPen,
                  onPressed: _recordAlbumStory,
                  child: const Icon(Icons.mic_none_rounded),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'add',
                  backgroundColor: PaperInk.redPen,
                  foregroundColor: PaperInk.printWhite,
                  onPressed: _busy ? null : _addPhotos,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    l.t('addPhotos'),
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
      body: Paper(
        child: SafeArea(
          bottom: false,
          child: _loading || album == null
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 1.6, color: PaperInk.inkFaint),
                  ),
                )
              : RefreshIndicator(
                  color: PaperInk.redPen,
                  backgroundColor: PaperInk.paper,
                  onRefresh: _onRefresh,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              IconButton(
                                tooltip: l.t('back'),
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      album.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: Fonts.ruqaa,
                                        fontSize: 30,
                                        height: 1.2,
                                        color: PaperInk.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        SideStamp(side: album.side, small: true),
                                        Text(
                                          '${l.photosCount(_photos.length)} · ${l.storiesCount(_totalStories)}',
                                          style: const TextStyle(
                                            fontFamily: Fonts.ui,
                                            fontSize: 11.5,
                                            color: PaperInk.inkSoft,
                                          ),
                                        ),
                                        if (album.isShared)
                                          _buildSyncChip(l, album),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              if (album.isShared)
                                IconButton(
                                  tooltip: l.t('inviteCodeTitle'),
                                  onPressed: _showInviteSheet,
                                  icon: const Icon(
                                    Icons.vpn_key_outlined,
                                    color: PaperInk.stampBlue,
                                  ),
                                ),
                              PopupMenuButton<String>(
                                tooltip: l.t('albumMenu'),
                                icon: const Icon(Icons.more_vert_rounded),
                                color: PaperInk.paper,
                                onSelected: (v) {
                                  if (v == 'invite') _showInviteSheet();
                                  if (v == 'export') _export();
                                  if (v == 'import') _receive();
                                  if (v == 'delete') _deleteAlbum();
                                },
                                itemBuilder: (ctx) => [
                                  if (album.isShared)
                                    PopupMenuItem(
                                      value: 'invite',
                                      child: Text(l.t('inviteCodeTitle')),
                                    ),
                                  PopupMenuItem(
                                    value: 'export',
                                    child: Text(l.t('shareOnWhatsapp')),
                                  ),
                                  PopupMenuItem(
                                    value: 'import',
                                    child: Text(l.t('receiveBox')),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(
                                      l.t('delete'),
                                      style: const TextStyle(
                                          color: PaperInk.redPen),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showFirstHint)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                              decoration: BoxDecoration(
                                color: PaperInk.paperDeep.withValues(alpha: 0.7),
                                border: Border.all(color: PaperInk.paperEdge),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.touch_app_outlined,
                                      size: 20, color: PaperInk.redPen),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      l.t('firstPhotoHint'),
                                      style: const TextStyle(
                                        fontFamily: Fonts.ui,
                                        fontSize: 13,
                                        height: 1.6,
                                        color: PaperInk.ink,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      await AppScope.read(context)
                                          .repo
                                          .setSetting('hint_first_photo', '1');
                                      if (mounted) {
                                        setState(() => _showFirstHint = false);
                                      }
                                    },
                                    child: Text(l.t('gotIt')),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (_stories.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  l.t('storiesInAlbum'),
                                  style: const TextStyle(
                                    fontFamily: Fonts.ui,
                                    fontSize: 12,
                                    color: PaperInk.inkFaint,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                for (final s in _stories)
                                  StoryTape(
                                    key: ValueKey(s.id),
                                    story: s,
                                    deleteLabel: l.t('delete'),
                                    onDelete: () async {
                                      await AppScope.read(context)
                                          .repo
                                          .deleteStory(s.id);
                                      if (mounted) {
                                        await _load(triggerSync: false);
                                      }
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (_photos.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 40),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.photo_outlined,
                                      size: 44, color: PaperInk.inkFaint),
                                  const SizedBox(height: 16),
                                  Text(
                                    l.t('emptyAlbum'),
                                    style: const TextStyle(
                                      fontFamily: Fonts.ruqaa,
                                      fontSize: 22,
                                      color: PaperInk.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    l.t('emptyAlbumShort'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: Fonts.ui,
                                      fontSize: 13.5,
                                      height: 1.7,
                                      color: PaperInk.inkSoft,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  InkButton(
                                    label: l.t('addFromPhone'),
                                    icon: Icons.add_photo_alternate_outlined,
                                    filled: true,
                                    onTap: _busy ? null : _addPhotos,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 96),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 14,
                              childAspectRatio: 0.86,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, i) {
                                final p = _photos[i];
                                return _PhotoTile(
                                  photo: p,
                                  hasStory: _photosWithStories.contains(p.id),
                                  angle: (i.isEven ? -1 : 1) * 0.012,
                                  onTap: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            PhotoPage(photoId: p.id),
                                      ),
                                    );
                                    if (mounted) {
                                      await _load(triggerSync: false);
                                    }
                                  },
                                );
                              },
                              childCount: _photos.length,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final Photo photo;
  final bool hasStory;
  final double angle;
  final VoidCallback onTap;
  const _PhotoTile({
    required this.photo,
    required this.hasStory,
    required this.angle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return FutureBuilder<String>(
      future: Db.abs(photo.thumbRelPath ?? photo.relPath),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return const SizedBox.shrink();
        return PrintFrame(
          path: path,
          angle: angle,
          onTap: onTap,
          semanticsLabel: hasStory
              ? '${photo.caption ?? l.t('photos')} · ${l.t('photoHasStories')}'
              : photo.caption,
          badge: hasStory
              ? Semantics(
                  label: l.t('photoHasStories'),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: PaperInk.redPen.withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: PaperInk.ink.withValues(alpha: 0.25),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 15,
                      color: PaperInk.printWhite,
                    ),
                  ),
                )
              : null,
          footer: photo.caption == null || photo.caption!.isEmpty
              ? null
              : Text(
                  photo.caption!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: Fonts.naskh,
                    fontSize: 13,
                    color: PaperInk.inkSoft,
                  ),
                ),
        );
      },
    );
  }
}

class _InviteCodeSheet extends StatefulWidget {
  final Album album;
  final Future<void> Function(String newCode) onCodeRotated;
  const _InviteCodeSheet({
    required this.album,
    required this.onCodeRotated,
  });

  @override
  State<_InviteCodeSheet> createState() => _InviteCodeSheetState();
}

class _InviteCodeSheetState extends State<_InviteCodeSheet> {
  late String _code;
  bool _rotating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _code = widget.album.inviteCode ?? '';
  }

  Future<void> _copy() async {
    if (_code.isEmpty) return;
    final l = LocaleScope.read(context);
    await Clipboard.setData(ClipboardData(text: _code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('codeCopied'))));
  }

  Future<void> _share() async {
    if (_code.isEmpty) return;
    final l = LocaleScope.read(context);
    await SharePlus.instance.share(
      ShareParams(
        text: '${widget.album.title}\n${l.t('inviteCode')}: $_code',
      ),
    );
  }

  Future<void> _rotate() async {
    final token = widget.album.cloudToken;
    if (token == null || _rotating || !Cloud.configured) return;
    final l = LocaleScope.read(context);
    setState(() {
      _rotating = true;
      _error = null;
    });
    try {
      final rotated = await Cloud.rotateCode(token);
      final formatted = formatInviteCode(rotated.inviteCode);
      await widget.onCodeRotated(formatted);
      if (!mounted) return;
      setState(() {
        _code = formatted;
        _rotating = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('codeRotated'))));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _rotating = false;
        _error = l.t('joinFailed');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 22,
        right: 22,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 26,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(width: 42, height: 4, color: PaperInk.paperEdge),
          ),
          const SizedBox(height: 16),
          Text(
            l.t('inviteCodeTitle'),
            style: const TextStyle(
              fontFamily: Fonts.ruqaa,
              fontSize: 25,
              color: PaperInk.ink,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: PaperInk.printWhite,
              border:
                  Border.all(color: PaperInk.redPen.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.t('yourCode'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12,
                    color: PaperInk.inkFaint,
                  ),
                ),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    _code.isEmpty ? '—' : _code,
                    style: const TextStyle(
                      fontFamily: Fonts.ui,
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 4,
                      color: PaperInk.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l.t('codeShareHint'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12.5,
                    height: 1.6,
                    color: PaperInk.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: InkButton(
                  label: l.t('copyCode'),
                  icon: Icons.copy_rounded,
                  onTap: _code.isEmpty ? null : _copy,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkButton(
                  label: l.t('shareCode'),
                  icon: Icons.share_outlined,
                  filled: true,
                  onTap: _code.isEmpty ? null : _share,
                ),
              ),
            ],
          ),
          if (widget.album.isOwner && Cloud.configured) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _rotating ? null : _rotate,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_rotating ? l.t('saving') : l.t('rotateCode')),
            ),
            Text(
              l.t('rotateCodeHint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 11.5,
                color: PaperInk.inkFaint,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12.5,
                color: PaperInk.redPen,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
