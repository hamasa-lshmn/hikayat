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
import 'members_page.dart';
import 'photo_page.dart';
import 'record_sheet.dart';
import 'widgets.dart';

part 'album/album_body.dart';
part 'album/share_album.dart';
part 'album/album_widgets.dart';


enum _SyncStatus { idle, syncing, synced, offline, failed }

class AlbumPage extends StatefulWidget {
  final String albumId;
  const AlbumPage({super.key, required this.albumId});

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  void _update(VoidCallback fn) => setState(fn);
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

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: PaperInk.paper,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.t('addPhotoSourceTitle'),
                style: const TextStyle(
                  fontFamily: Fonts.ruqaa,
                  fontSize: 22,
                  color: PaperInk.ink,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_camera_outlined,
                    color: PaperInk.redPen),
                title: Text(
                  l.t('takePhoto'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: PaperInk.ink,
                  ),
                ),
                subtitle: Text(
                  l.t('takePhotoHint'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12.5,
                    color: PaperInk.inkSoft,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              const Divider(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.photo_library_outlined,
                    color: PaperInk.stampBlue),
                title: Text(
                  l.t('chooseFromGallery'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: PaperInk.ink,
                  ),
                ),
                subtitle: Text(
                  l.t('chooseFromGalleryHint'),
                  style: const TextStyle(
                    fontFamily: Fonts.ui,
                    fontSize: 12.5,
                    color: PaperInk.inkSoft,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final List<XFile> picked;
      if (source == ImageSource.camera) {
        final shot = await ImagePicker().pickImage(
          source: ImageSource.camera,
          imageQuality: null,
        );
        picked = shot == null ? const [] : [shot];
      } else {
        picked = await ImagePicker().pickMultiImage(imageQuality: null);
      }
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
        await Sync.clearPhotoTombstone(state.repo, album.id, photo.sha256);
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
    } catch (_) {
      if (mounted && source == ImageSource.camera) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.t('cameraFailed'))),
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
  Widget build(BuildContext context) => _buildAlbumBody(context);
}
