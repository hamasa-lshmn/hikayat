import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/storage.dart';
import '../data/sync.dart';
import '../i18n.dart';
import '../theme.dart';
import 'photo_page.dart';
import 'record_sheet.dart';
import 'widgets.dart';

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
  bool _loading = true;
  bool _busy = false;
  bool _showFirstHint = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final album = await state.repo.album(widget.albumId);
    if (album == null) return;
    final photos = await state.repo.photos(album.id);
    final stories = await state.repo.storiesInAlbum(album.id);
    final seen = await state.repo.setting('hint_first_photo');
    final sharedId = await state.repo.setting('cloud_album');
    final token = await state.repo.setting('cloud_token');
    if (sharedId == album.id && token != null) {
      try {
        final r = await Sync.sync(repo: state.repo, album: album, token: token);
        if (r.got > 0) {
          final fresh = await state.repo.photos(album.id);
          if (mounted) setState(() => _photos = fresh);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _album = album;
      _photos = photos;
      _stories = stories;
      _showFirstHint = photos.isNotEmpty && seen == null;
      _loading = false;
    });
  }

  Future<void> _addPhotos() async {
    final l = LocaleScope.of(context);
    final album = _album;
    if (album == null || _busy) return;
    setState(() => _busy = true);
    try {
      final picked = await ImagePicker().pickMultiImage(imageQuality: null);
      if (picked.isEmpty) return;
      final repo = AppScope.of(context).repo;
      final name = AppScope.of(context).myName;
      var added = 0;
      for (final x in picked) {
        final photo = await Storage.importPhoto(
          sourcePath: x.path,
          album: album,
          myName: name,
        );
        if (photo == null) continue;
        await repo.insertPhoto(photo);
        added++;
      }
      await _load();
      final shared = await AppScope.of(context).repo.setting('cloud_album');
      final token = await AppScope.of(context).repo.setting('cloud_token');
      if (shared == album.id && token != null) {
        try {
          await Sync.pushNew(repo: AppScope.of(context).repo, album: album, token: token);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added == 1 ? l.t('photoSaved') : '$added ${l.t('photosAdded')}'),
      ));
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
    await AppScope.of(context).repo.insertStory(story);
    await _load();
  }

  Future<void> _export() async {
    final l = LocaleScope.of(context);
    final album = _album;
    if (album == null) return;
    setState(() => _busy = true);
    try {
      final all = <Story>[];
      for (final p in _photos) {
        all.addAll(await AppScope.of(context).repo.storiesOnPhoto(p.id));
      }
      all.addAll(_stories);
      final file = await Storage.exportAlbum(
        album: album,
        photos: _photos,
        stories: all,
        myName: AppScope.of(context).myName,
      );
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/x-hikayat')],
        text: album.title,
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('importFailed'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive() async {
    final l = LocaleScope.of(context);
    final picked = await FilePicker.pickFile(type: FileType.any);
    final path = picked?.path;
    if (path == null) return;
    try {
      final res = await Storage.importPackage(path);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l.t('imported')}: ${res.added}')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.t('importFailed'))));
    }
  }

  Future<void> _deleteAlbum() async {
    final l = LocaleScope.of(context);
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
            child: Text(l.t('delete'), style: const TextStyle(color: PaperInk.redPen)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await AppScope.of(context).repo.deleteAlbum(album.id);
    if (!mounted) return;
    Navigator.of(context).pop();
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
                    child: CircularProgressIndicator(strokeWidth: 1.6, color: PaperInk.inkFaint),
                  ),
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                        child: Row(
                          children: [
                            IconButton(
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
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: Fonts.ruqaa,
                                      fontSize: 30,
                                      height: 1.2,
                                      color: PaperInk.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      SideStamp(side: album.side, small: true),
                                      const SizedBox(width: 10),
                                      Text(
                                        '${_photos.length} ${l.t('photos')} · ${_stories.length} ${l.t('stories')}',
                                        style: const TextStyle(
                                          fontFamily: Fonts.ui,
                                          fontSize: 11.5,
                                          color: PaperInk.inkSoft,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert_rounded),
                              color: PaperInk.paper,
                              onSelected: (v) {
                                if (v == 'export') _export();
                                if (v == 'import') _receive();
                                if (v == 'delete') _deleteAlbum();
                              },
                              itemBuilder: (ctx) => [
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
                                  child: Text(l.t('delete'),
                                      style: const TextStyle(color: PaperInk.redPen)),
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
                                    await AppScope.of(context)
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
                                  story: s,
                                  deleteLabel: l.t('delete'),
                                  onDelete: () async {
                                    await AppScope.of(context).repo.deleteStory(s.id);
                                    await _load();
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
                            padding: const EdgeInsets.symmetric(horizontal: 40),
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
                                angle: (i.isEven ? -1 : 1) * 0.012,
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => PhotoPage(photoId: p.id),
                                    ),
                                  );
                                  await _load();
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
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final Photo photo;
  final double angle;
  final VoidCallback onTap;
  const _PhotoTile({required this.photo, required this.angle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: Db.abs(photo.thumbRelPath ?? photo.relPath),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) return const SizedBox.shrink();
        return PrintFrame(
          path: path,
          angle: angle,
          onTap: onTap,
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
