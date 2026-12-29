import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app.dart';
import '../data/cloud.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/sync.dart';
import '../i18n.dart';
import '../theme.dart';
import 'photo/photo_dialogs.dart';
import 'record_sheet.dart';
import 'widgets.dart';

class PhotoPage extends StatefulWidget {
  final String photoId;
  final List<String>? photoIds;
  const PhotoPage({super.key, required this.photoId, this.photoIds});

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<PhotoPage> {
  Album? _album;
  List<String> _photoIds = const [];
  int _index = 0;
  PageController? _pageCtrl;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _pageCtrl?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final repo = AppScope.read(context).repo;
    final initial = await repo.photo(widget.photoId);
    if (initial == null || !mounted) return;
    final album = await repo.album(initial.albumId);

    List<String> ids;
    if (widget.photoIds != null && widget.photoIds!.contains(widget.photoId)) {
      ids = List<String>.from(widget.photoIds!);
    } else {
      final all = await repo.photos(initial.albumId);
      ids = all.map((p) => p.id).toList();
      if (!ids.contains(widget.photoId)) ids = [widget.photoId];
    }

    final startIdx = ids.indexOf(widget.photoId).clamp(0, ids.length - 1);
    if (!mounted) return;
    _pageCtrl?.dispose();
    _pageCtrl = PageController(initialPage: startIdx);
    setState(() {
      _album = album;
      _photoIds = ids;
      _index = startIdx;
      _ready = true;
    });
  }

  Future<void> _deleteCurrent() async {
    if (_photoIds.isEmpty) return;
    final l = LocaleScope.read(context);
    final currentId = _photoIds[_index];
    final repo = AppScope.read(context).repo;
    final photo = await repo.photo(currentId);
    if (photo == null || !mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PaperInk.paper,
        title: Text(l.t('deletePhoto')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              l.t('delete'),
              style: const TextStyle(color: PaperInk.redPen),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    await Sync.deletePhoto(repo: repo, album: _album, photo: photo);
    if (!mounted) return;

    final remaining = List<String>.from(_photoIds)..removeAt(_index);
    if (remaining.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final nextIdx = _index.clamp(0, remaining.length - 1);
    setState(() {
      _photoIds = remaining;
      _index = nextIdx;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageCtrl != null && _pageCtrl!.hasClients) {
        _pageCtrl!.jumpToPage(nextIdx);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);

    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: !_ready || _photoIds.isEmpty
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: PaperInk.inkFaint,
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: l.t('back'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                          const Spacer(),
                          if (_photoIds.length > 1)
                            Text(
                              '${_index + 1} / ${_photoIds.length}',
                              style: const TextStyle(
                                fontFamily: Fonts.ui,
                                fontSize: 13,
                                color: PaperInk.inkSoft,
                              ),
                            ),
                          const Spacer(),
                          IconButton(
                            tooltip: l.t('delete'),
                            onPressed: _deleteCurrent,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: PaperInk.inkFaint,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: PageView.builder(
                        controller: _pageCtrl,
                        itemCount: _photoIds.length,
                        onPageChanged: (i) => setState(() => _index = i),
                        itemBuilder: (_, i) => _PhotoSlide(
                          key: ValueKey(_photoIds[i]),
                          photoId: _photoIds[i],
                          album: _album,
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

class _PhotoSlide extends StatefulWidget {
  final String photoId;
  final Album? album;
  const _PhotoSlide({super.key, required this.photoId, required this.album});

  @override
  State<_PhotoSlide> createState() => _PhotoSlideState();
}

class _PhotoSlideState extends State<_PhotoSlide> {
  final TransformationController _zoomCtrl = TransformationController();
  Photo? _photo;
  List<Story> _stories = const [];
  String? _absPath;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _zoomCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final photo = await repo.photo(widget.photoId);
    if (photo == null || !mounted) return;
    final stories = await repo.storiesOnPhoto(photo.id);
    final abs = await Db.abs(photo.relPath);
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _stories = stories;
      _absPath = abs;
    });
  }

  Future<void> _editCaption() async {
    final photo = _photo;
    if (photo == null) return;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => PhotoCaptionDialog(initialText: photo.caption ?? ''),
    );
    if (text == null || !mounted) return;
    await AppScope.read(context).repo.setCaption(photo.id, text.trim());
    if (mounted) await _load();
  }

  /// Old family photos often arrive with no date or a scan date; this sets it.
  Future<void> _editDate() async {
    final photo = _photo;
    if (photo == null) return;
    final l = LocaleScope.read(context);
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => PhotoDateDialog(initialMs: photo.takenAt),
    );
    if (picked == null || !mounted) return;
    int? ms;
    if (picked.isNotEmpty) {
      final parts = picked.split('-');
      if (parts.length != 3) return;
      final d = int.tryParse(parts[0]);
      final mo = int.tryParse(parts[1]);
      final y = int.tryParse(parts[2]);
      if (d == null || mo == null || y == null) return;
      if (mo < 1 || mo > 12 || d < 1 || d > 31 || y < 1800 || y > 2200) return;
      ms = DateTime(y, mo, d).millisecondsSinceEpoch;
    }
    await AppScope.read(context).repo.setTakenAt(photo.id, ms);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('dateSaved'))));
    await _load();
  }

  Future<void> _record() async {
    final album = widget.album;
    final photo = _photo;
    if (album == null || photo == null) return;
    final story = await showModalBottomSheet<Story>(
      context: context,
      isScrollControlled: true,
      builder: (_) => RecordSheet(album: album, photo: photo),
    );
    if (story == null || !mounted) return;
    final repo = AppScope.read(context).repo;
    await repo.insertStory(story);
    await _load();
    if (album.isShared && Cloud.configured && album.cloudToken != null) {
      unawaited(
        Sync.pushNew(repo: repo, album: album, token: album.cloudToken!)
            .catchError((_) => (photosSent: 0, storiesSent: 0)),
      );
    }
  }

  void _onInteractionEnd(ScaleEndDetails _) {
    final scale = _zoomCtrl.value.getMaxScaleOnAxis();
    final isZoomed = scale > 1.05;
    if (isZoomed != _zoomed) {
      setState(() => _zoomed = isZoomed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final photo = _photo;
    if (photo == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 1.5,
            color: PaperInk.inkFaint,
          ),
        ),
      );
    }

    final maxPhotoHeight = MediaQuery.sizeOf(context).height * 0.58;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: PaperInk.printWhite,
              boxShadow: [
                BoxShadow(
                  color: PaperInk.ink.withValues(alpha: 0.2),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: maxPhotoHeight,
                minHeight: 160,
                minWidth: 160,
              ),
              child: _absPath == null
                  ? Container(height: 240, color: PaperInk.paperDeep)
                  : InteractiveViewer(
                      transformationController: _zoomCtrl,
                      panEnabled: _zoomed,
                      minScale: 1.0,
                      maxScale: 4.0,
                      onInteractionEnd: _onInteractionEnd,
                      child: Image.file(
                        File(_absPath!),
                        fit: BoxFit.contain,
                        errorBuilder: (c, e, s) => Container(
                          height: 220,
                          width: double.infinity,
                          color: PaperInk.paperDeep,
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            size: 40,
                            color: PaperInk.inkFaint,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: _editCaption,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  photo.caption?.isNotEmpty == true
                      ? photo.caption!
                      : l.t('photoCaption'),
                  style: TextStyle(
                    fontFamily: Fonts.naskh,
                    fontSize: 17,
                    height: 1.6,
                    color: photo.caption?.isNotEmpty == true
                        ? PaperInk.ink
                        : PaperInk.inkFaint,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.edit_outlined,
                  size: 17, color: PaperInk.inkFaint),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (photo.addedBy != null && photo.addedBy!.trim().isNotEmpty)
              Text(
                '${l.t('addedBy')} ${photo.addedBy!.trim()} ·',
                style: const TextStyle(
                  fontFamily: Fonts.ui,
                  fontSize: 12,
                  color: PaperInk.inkSoft,
                ),
              ),
            InkWell(
              onTap: _editDate,
              borderRadius: BorderRadius.circular(3),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _dateLabel(photo, l),
                      style: const TextStyle(
                        fontFamily: Fonts.ui,
                        fontSize: 12,
                        color: PaperInk.inkFaint,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.edit_outlined,
                      size: 13,
                      color: PaperInk.inkFaint,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Text(
              l.t('storiesOn'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 12,
                letterSpacing: 0.6,
                color: PaperInk.inkFaint,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Container(height: 1, color: PaperInk.paperEdge)),
          ],
        ),
        if (_stories.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              l.t('noStoryOnPhoto'),
              style: const TextStyle(
                fontFamily: Fonts.ui,
                fontSize: 13,
                height: 1.7,
                color: PaperInk.inkSoft,
              ),
            ),
          )
        else
          for (final s in _stories)
            StoryTape(
              key: ValueKey(s.id),
              story: s,
              deleteLabel: l.t('delete'),
              onDelete: () async {
                await Sync.deleteStory(
                    repo: AppScope.read(context).repo, album: widget.album, story: s);
                if (mounted) await _load();
              },
            ),
        const SizedBox(height: 18),
        InkButton(
          label: l.t('tellStoryBtn'),
          icon: Icons.mic_none_rounded,
          filled: true,
          onTap: _record,
        ),
      ],
    );
  }

  String _dateLabel(Photo photo, L l) {
    final ms = photo.takenAt;
    if (ms == null) return l.t('noDate');
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.t('takenOn')}: ${two(d.day)}/${two(d.month)}/${d.year}';
  }
}
