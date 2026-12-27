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
import 'record_sheet.dart';
import 'widgets.dart';

class PhotoPage extends StatefulWidget {
  final String photoId;
  const PhotoPage({super.key, required this.photoId});

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<PhotoPage> {
  Photo? _photo;
  Album? _album;
  List<Story> _stories = const [];
  String? _absPath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = AppScope.read(context).repo;
    final photo = await repo.photo(widget.photoId);
    if (photo == null || !mounted) return;
    final album = await repo.album(photo.albumId);
    final stories = await repo.storiesOnPhoto(photo.id);
    final abs = await Db.abs(photo.relPath);
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _album = album;
      _stories = stories;
      _absPath = abs;
    });
  }

  Future<void> _editCaption() async {
    final photo = _photo;
    if (photo == null) return;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _CaptionDialog(initialText: photo.caption ?? ''),
    );
    if (text == null || !mounted) return;
    await AppScope.read(context).repo.setCaption(photo.id, text.trim());
    if (mounted) await _load();
  }

  Future<void> _record() async {
    final album = _album;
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

  Future<void> _delete() async {
    final l = LocaleScope.read(context);
    final photo = _photo;
    if (photo == null) return;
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
    await AppScope.read(context).repo.deletePhoto(photo.id);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    final photo = _photo;
    final maxPhotoHeight = MediaQuery.sizeOf(context).height * 0.62;

    return Scaffold(
      body: Paper(
        child: SafeArea(
          child: photo == null
              ? const Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                        strokeWidth: 1.6, color: PaperInk.inkFaint),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: l.t('back'),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: l.t('delete'),
                          onPressed: _delete,
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: PaperInk.inkFaint),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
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
                              ? Container(
                                  height: 240,
                                  color: PaperInk.paperDeep,
                                )
                              : InteractiveViewer(
                                  minScale: 1.0,
                                  maxScale: 4.0,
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
                        if (photo.addedBy != null &&
                            photo.addedBy!.trim().isNotEmpty)
                          Text(
                            '${l.t('addedBy')} ${photo.addedBy!.trim()} ·',
                            style: const TextStyle(
                              fontFamily: Fonts.ui,
                              fontSize: 12,
                              color: PaperInk.inkSoft,
                            ),
                          ),
                        Text(
                          _dateLabel(photo, l),
                          style: const TextStyle(
                            fontFamily: Fonts.ui,
                            fontSize: 12,
                            color: PaperInk.inkFaint,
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
                        Expanded(
                            child: Container(
                                height: 1, color: PaperInk.paperEdge)),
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
                            await AppScope.read(context).repo.deleteStory(s.id);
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
                ),
        ),
      ),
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

class _CaptionDialog extends StatefulWidget {
  final String initialText;
  const _CaptionDialog({required this.initialText});

  @override
  State<_CaptionDialog> createState() => _CaptionDialogState();
}

class _CaptionDialogState extends State<_CaptionDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = LocaleScope.of(context);
    return AlertDialog(
      backgroundColor: PaperInk.paper,
      title: Text(l.t('photoCaption')),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        maxLines: 3,
        decoration: InputDecoration(hintText: l.t('captionHint')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.t('cancel')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _ctrl.text),
          child: Text(l.t('save')),
        ),
      ],
    );
  }
}
